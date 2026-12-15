// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {StealthClaim} from "../src/StealthClaim.sol";
import {StealthClaimDelegate} from "../src/StealthClaimDelegate.sol";

interface IERC20Like {
    function balanceOf(address) external view returns (uint256);
}

/// @notice Runs only when BSC_RPC_URL is set. Uses the real BEP20 USDT and FDUSD on a BNB Chain fork.
contract StealthClaimForkTest is Test {
    address constant USDT = 0x55d398326f99059fF775485246999027B3197955;
    address constant FDUSD = 0xc5f0f7b66764F6ec8C8Dff7BA683102295E16409;

    StealthClaim claimC;
    StealthClaimDelegate delegate;
    uint256 stealthPk = 0xA11CE;
    address stealth;
    address recipient = makeAddr("recipient");
    address relayer = makeAddr("relayer");

    function setUp() public {
        string memory rpc = vm.envOr("BSC_RPC_URL", string(""));
        if (bytes(rpc).length == 0) vm.skip(true);
        vm.createSelectFork(rpc);
        require(block.chainid == 56, "not BNB Chain");
        stealth = vm.addr(stealthPk);
        claimC = new StealthClaim(500);
        delegate = new StealthClaimDelegate(address(claimC));
    }

    function _run(address token) internal {
        deal(token, stealth, 100e18);
        assertEq(stealth.balance, 0);
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = StealthClaim.Claim({
            stealth: stealth, token: token, amount: 100e18, recipient: recipient, maxFee: 2e18, nonce: 1,
            notBefore: 0, deadline: uint64(block.timestamp + 1 hours), exclusiveRelayer: address(0), exclusiveUntil: 0
        });
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(stealthPk, claimC.hashClaim(c));
        bytes memory sig = abi.encodePacked(r, s, v);
        vm.prank(relayer);
        claimC.claim(c, sig, StealthClaim.Pull(StealthClaim.Mode.DELEGATE, 0, 0, 0, 0), 1e18);
        assertEq(IERC20Like(token).balanceOf(recipient), 99e18);
        assertEq(IERC20Like(token).balanceOf(relayer), 1e18);
        assertEq(IERC20Like(token).balanceOf(stealth), 0);
    }

    function test_fork_usdt() public { _run(USDT); }
    function test_fork_fdusd() public { _run(FDUSD); }
}
