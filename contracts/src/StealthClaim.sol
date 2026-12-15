// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {EIP712} from "./lib/EIP712.sol";
import {ECDSA} from "./lib/ECDSA.sol";
import {SafeERC20} from "./lib/SafeERC20.sol";

interface IERC20Permit {
    function permit(address owner, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s)
        external;
}

interface IStealthClaimDelegate {
    function pull(address token, address to, uint256 amount) external returns (bool);
}

/// @title StealthClaim
/// @notice Moves an ERC-20 out of a one-time stealth address that holds no BNB. The stealth key signs a Claim
///         off-chain. Any relayer submits it and pays the gas. Tokens go straight from the stealth address to the
///         recipient and to the relayer: this contract never holds user funds, not even inside the transaction.
///         Pull modes: EIP-2612 permit, or an EIP-7702 delegation to StealthClaimDelegate (works for any ERC-20,
///         including tokens without permit such as BEP20 USDT).
///         No owner, no admin, no upgrade, no oracle, no bond. Anyone may relay. The relayer fee is capped by the
///         signature (maxFee) and by an immutable share of the amount (MAX_FEE_BPS).
///         Native BNB is out of scope: an address holding BNB can pay its own gas.
///         New code with no independent security review.
contract StealthClaim is EIP712 {
    using SafeERC20 for address;

    enum Mode {
        PERMIT,
        DELEGATE
    }

    struct Claim {
        address stealth; // the one-time address that holds the token
        address token;
        uint256 amount; // total debited from the stealth address
        address recipient; // receives amount - fee
        uint256 maxFee; // most the relayer may take, in the claimed token
        uint256 nonce; // free salt chosen by the wallet; each signed claim can run once
        uint64 notBefore; // earliest execution time (lets the user add a random delay)
        uint64 deadline;
        address exclusiveRelayer; // optional: only this relayer may execute before exclusiveUntil
        uint64 exclusiveUntil;
    }

    struct Pull {
        Mode mode;
        // PERMIT: EIP-2612 signature by the stealth key, spender = this contract, value >= amount
        uint256 permitDeadline;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    bytes32 public constant CLAIM_TYPEHASH = keccak256(
        "Claim(address stealth,address token,uint256 amount,address recipient,uint256 maxFee,uint256 nonce,uint64 notBefore,uint64 deadline,address exclusiveRelayer,uint64 exclusiveUntil)"
    );

    /// @dev Transient slot: set once a claim ran in the current transaction.
    bytes32 private constant ONCE_SLOT = keccak256("ephemeral.pay.bnb.claim.once");

    /// @notice Hard cap on the relayer fee as a share of the claimed amount, in basis points.
    uint256 public immutable MAX_FEE_BPS;

    struct Execution {
        uint64 at;
        address by;
    }

    /// @notice When and by whom each signed claim ran. Doubles as replay protection.
    mapping(bytes32 => Execution) public executions;

    event Claimed(
        bytes32 indexed claim,
        address indexed stealth,
        address indexed relayer,
        address token,
        uint256 amount,
        uint256 fee,
        Mode mode
    );

    error OneClaimPerTx();
    error NotYet();
    error Expired();
    error Exclusive();
    error AlreadyExecuted();
    error BadSigner();
    /// @dev The stealth address holds contract code or an ECDSA-disabled delegation (0xef0101). Under EIP-8151
    ///      ecrecover returns nothing for such an account, so its ECDSA signature cannot be checked here.
    error SignerCodeRestricted(address stealth);
    error FeeTooHigh();
    error DelegateFailed();
    error BadFeeCap();

    constructor(uint256 maxFeeBps) EIP712("ephemeral StealthClaim", "1") {
        if (maxFeeBps == 0 || maxFeeBps > 1000) revert BadFeeCap();
        MAX_FEE_BPS = maxFeeBps;
    }

    function hashClaim(Claim calldata c) public view returns (bytes32) {
        return _hashTyped(
            keccak256(
                abi.encode(
                    CLAIM_TYPEHASH,
                    c.stealth,
                    c.token,
                    c.amount,
                    c.recipient,
                    c.maxFee,
                    c.nonce,
                    c.notBefore,
                    c.deadline,
                    c.exclusiveRelayer,
                    c.exclusiveUntil
                )
            )
        );
    }

    /// @notice Execute a signed claim. msg.sender is the relayer and receives `fee` in the token.
    /// @param fee Chosen by the relayer, at most c.maxFee and at most MAX_FEE_BPS of c.amount.
    function claim(Claim calldata c, bytes calldata stealthSig, Pull calldata p, uint256 fee)
        external
        returns (bytes32 digest)
    {
        _once();
        if (block.timestamp < c.notBefore) revert NotYet();
        if (block.timestamp > c.deadline) revert Expired();
        if (c.exclusiveRelayer != address(0) && block.timestamp < c.exclusiveUntil && msg.sender != c.exclusiveRelayer) {
            revert Exclusive();
        }
        if (fee > c.maxFee || fee * 10_000 > c.amount * MAX_FEE_BPS) revert FeeTooHigh();

        digest = hashClaim(c);
        if (executions[digest].at != 0) revert AlreadyExecuted();
        address signer = ECDSA.recoverRaw(digest, stealthSig);
        if (signer != c.stealth) {
            if (signer == address(0)) {
                if (_isRestrictedCode(c.stealth)) revert SignerCodeRestricted(c.stealth);
                revert ECDSA.BadSignature();
            }
            revert BadSigner();
        }
        executions[digest] = Execution(uint64(block.timestamp), msg.sender);

        _pull(c, p, fee);

        emit Claimed(digest, c.stealth, msg.sender, c.token, c.amount, fee, p.mode);
    }

    function executedAt(bytes32 digest) external view returns (uint64) {
        return executions[digest].at;
    }

    /// @dev EIP-8151 class check on raw code (EXTCODECOPY does not follow a delegation): empty code and exactly
    ///      0xef0100 plus 20 bytes pass, everything else, including 0xef0101 plus 20 bytes, is restricted.
    function _isRestrictedCode(address a) internal view returns (bool) {
        bytes memory c = a.code;
        if (c.length == 0) return false;
        if (c.length != 23) return true;
        return !(c[0] == 0xef && c[1] == 0x01 && c[2] == 0x00);
    }

    function _pull(Claim calldata c, Pull calldata p, uint256 fee) private {
        uint256 net = c.amount - fee;
        if (p.mode == Mode.PERMIT) {
            // A front-run permit only sets the same allowance, so a failing permit is not fatal.
            try IERC20Permit(c.token).permit(c.stealth, address(this), c.amount, p.permitDeadline, p.v, p.r, p.s) {} catch {}
            c.token.safeTransferFrom(c.stealth, c.recipient, net);
            if (fee != 0) c.token.safeTransferFrom(c.stealth, msg.sender, fee);
        } else {
            if (!IStealthClaimDelegate(c.stealth).pull(c.token, c.recipient, net)) revert DelegateFailed();
            if (fee != 0 && !IStealthClaimDelegate(c.stealth).pull(c.token, msg.sender, fee)) revert DelegateFailed();
        }
    }

    /// @dev One claim per transaction. Batching two stealth addresses in one transaction would publish that
    ///      one party handled both, which is exactly the link the user is trying to avoid.
    function _once() private {
        bytes32 slot = ONCE_SLOT;
        uint256 used;
        assembly {
            used := tload(slot)
        }
        if (used != 0) revert OneClaimPerTx();
        assembly {
            tstore(slot, 1)
        }
    }
}
