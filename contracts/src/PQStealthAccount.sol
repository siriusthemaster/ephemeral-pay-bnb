// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SafeERC20} from "./lib/SafeERC20.sol";

enum PQAlgorithm {
    MLDSA65,
    SLHDSASHA2128s
}

/// @title PQStealthAccount
/// @notice Post-quantum spendable stealth account for BNB Chain from the Hooke hard fork (BEP-736).
///         Each payment gets a minimal proxy (clone) of this implementation. The clone carries its algorithm
///         and owner key hash as immutable args appended to its code, so its CREATE2 address commits to the
///         recipient's post-quantum key. The clone spends only when an ML-DSA-65 (precompile 0x71) or
///         SLH-DSA-SHA2-128s (precompile 0x72) signature over the spend verifies. Anyone, a relayer included,
///         may submit a signed spend and pay the gas, so the stealth account never needs BNB and is never
///         funded from a known wallet.
///         Funds sit on an address that holds contract code once spent, and no secp256k1 key controls it:
///         spending is post-quantum. Receiving is post-quantum through ERC-8441 (hybrid ML-KEM-768).
///         No owner, no admin, no upgrade. New code with no independent security review.
contract PQStealthAccount {
    using SafeERC20 for address;

    address private constant ML_DSA_65_PRECOMPILE = address(0x71);
    uint256 private constant ML_DSA_65_PUBLIC_KEY_LENGTH = 1952;
    uint256 private constant ML_DSA_65_SIGNATURE_LENGTH = 3309;

    address private constant SLH_DSA_SHA2_128S_PRECOMPILE = address(0x72);
    uint256 private constant SLH_DSA_SHA2_128S_PUBLIC_KEY_LENGTH = 32;
    uint256 private constant SLH_DSA_SHA2_128S_SIGNATURE_LENGTH = 7856;

    /// @dev Runtime length of a clone without args (ERC-1167 proxy, 45 bytes). Args follow at offset 0x2d.
    uint256 private constant CLONE_BASE_LENGTH = 0x2d;
    /// @dev Immutable args: algorithm (1 byte) || ownerKeyHash (32 bytes).
    uint256 private constant ARGS_LENGTH = 33;

    bytes32 public constant SPEND_TYPEHASH =
        keccak256("PQStealthSpend(address account,uint256 chainId,uint256 nonce,uint64 deadline,Call[] calls)");
    bytes32 public constant CALL_TYPEHASH = keccak256("Call(address target,uint256 value,bytes data)");

    /// @notice This implementation. A clone's address differs from it.
    address public immutable implementation;

    struct Call {
        address target;
        uint256 value;
        bytes data;
    }

    struct Spend {
        Call[] calls;
        uint256 nonce;
        uint64 deadline;
    }

    /// @dev Per clone, because every clone has its own storage.
    mapping(uint256 => bool) public nonceUsed;

    event Spent(uint256 indexed nonce, address indexed submitter, bytes32 digest);

    error IsImplementation();
    error NotAClone();
    error BadNonce();
    error Expired();
    error BadSignature();
    error PrecompileUnavailable();
    error CallFailed(uint256 index);
    error NativeTransferFailed();
    error ZeroRecipient();

    constructor() {
        implementation = address(this);
    }

    modifier onlyClone() {
        if (address(this) == implementation) revert IsImplementation();
        if (address(this).code.length != CLONE_BASE_LENGTH + ARGS_LENGTH) revert NotAClone();
        _;
    }

    receive() external payable {}

    /// @notice The post-quantum key this clone accepts, read from its immutable args.
    function owner() public view returns (PQAlgorithm algorithm, bytes32 ownerKeyHash) {
        uint8 a;
        bytes32 h;
        assembly {
            extcodecopy(address(), 0x00, 0x2d, 33)
            a := byte(0, mload(0x00))
            h := mload(0x01)
        }
        algorithm = PQAlgorithm(a);
        ownerKeyHash = h;
    }

    /// @notice Digest the post-quantum key signs for a spend of this clone. Binds the clone and the chain.
    function spendDigest(Spend calldata s) public view returns (bytes32) {
        bytes32[] memory callHashes = new bytes32[](s.calls.length);
        for (uint256 i = 0; i < s.calls.length; i++) {
            callHashes[i] =
                keccak256(abi.encode(CALL_TYPEHASH, s.calls[i].target, s.calls[i].value, keccak256(s.calls[i].data)));
        }
        return keccak256(
            abi.encode(
                SPEND_TYPEHASH, address(this), block.chainid, s.nonce, s.deadline, keccak256(abi.encodePacked(callHashes))
            )
        );
    }

    /// @notice Check a signature field `publicKey || signature` against a digest, through the Hooke precompile.
    function isValidSignature(bytes32 digest, bytes calldata pqSignature) public view returns (bool) {
        (PQAlgorithm algorithm, bytes32 ownerKeyHash) = owner();
        bool mlDsa = algorithm == PQAlgorithm.MLDSA65;
        uint256 pkLen = mlDsa ? ML_DSA_65_PUBLIC_KEY_LENGTH : SLH_DSA_SHA2_128S_PUBLIC_KEY_LENGTH;
        uint256 sigLen = mlDsa ? ML_DSA_65_SIGNATURE_LENGTH : SLH_DSA_SHA2_128S_SIGNATURE_LENGTH;
        if (pqSignature.length != pkLen + sigLen) return false;
        if (keccak256(pqSignature[:pkLen]) != ownerKeyHash) return false;

        address verifier = mlDsa ? ML_DSA_65_PRECOMPILE : SLH_DSA_SHA2_128S_PRECOMPILE;
        (bool ok, bytes memory result) =
            verifier.staticcall(abi.encodePacked(pqSignature[:pkLen], digest, pqSignature[pkLen:]));
        // Before Hooke the address has no code and a call to it succeeds with empty return data.
        if (ok && result.length == 0) revert PrecompileUnavailable();
        return ok && result.length == 32 && abi.decode(result, (uint256)) == 1;
    }

    /// @notice Run a post-quantum signed spend. Anyone may submit it and pay the gas.
    /// @param pqSignature publicKey || signature, FIPS 204 (ML-DSA-65) or FIPS 205 (SLH-DSA-SHA2-128s) encoding.
    function execute(Spend calldata s, bytes calldata pqSignature) external onlyClone {
        if (nonceUsed[s.nonce]) revert BadNonce();
        if (block.timestamp > s.deadline) revert Expired();
        bytes32 digest = spendDigest(s);
        if (!isValidSignature(digest, pqSignature)) revert BadSignature();
        nonceUsed[s.nonce] = true;

        for (uint256 i = 0; i < s.calls.length; i++) {
            (bool ok,) = s.calls[i].target.call{value: s.calls[i].value}(s.calls[i].data);
            if (!ok) revert CallFailed(i);
        }
        emit Spent(s.nonce, msg.sender, digest);
    }

    /// @notice Send native BNB held by this clone. Only the clone itself, inside a signed spend.
    function transferNative(address payable to, uint256 amount) external {
        if (msg.sender != address(this)) revert NotAClone();
        if (to == address(0)) revert ZeroRecipient();
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert NativeTransferFailed();
    }

    /// @notice Send an ERC-20 held by this clone, including tokens with no return value. Only the clone itself.
    function transferToken(address token, address to, uint256 amount) external {
        if (msg.sender != address(this)) revert NotAClone();
        if (to == address(0)) revert ZeroRecipient();
        token.safeTransfer(to, amount);
    }
}
