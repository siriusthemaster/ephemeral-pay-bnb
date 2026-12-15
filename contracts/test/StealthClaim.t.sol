// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {StealthClaim} from "../src/StealthClaim.sol";
import {StealthClaimDelegate} from "../src/StealthClaimDelegate.sol";
import {ECDSA} from "../src/lib/ECDSA.sol";
import {SafeERC20} from "../src/lib/SafeERC20.sol";
import {PlainToken, NoReturnToken, FalseToken, PermitToken} from "./Mocks.sol";

contract TwoClaims {
    function run(StealthClaim c, StealthClaim.Claim calldata a, bytes calldata sa, StealthClaim.Claim calldata b, bytes calldata sb)
        external
    {
        StealthClaim.Pull memory p = StealthClaim.Pull(StealthClaim.Mode.DELEGATE, 0, 0, 0, 0);
        c.claim(a, sa, p, 0);
        c.claim(b, sb, p, 0);
    }
}

contract StealthClaimTest is Test {
    StealthClaim claimC;
    StealthClaimDelegate delegate;
    PlainToken plain;
    NoReturnToken noret;
    PermitToken permitTok;

    address recipient = makeAddr("recipient");
    uint256 stealthPk = 0xA11CE;
    address stealth;
    address relayer = makeAddr("relayer");

    function setUp() public {
        vm.warp(1_765_000_000);
        stealth = vm.addr(stealthPk);
        claimC = new StealthClaim(500);
        delegate = new StealthClaimDelegate(address(claimC));
        plain = new PlainToken();
        noret = new NoReturnToken();
        permitTok = new PermitToken();
        plain.mint(stealth, 1_000e18);
        noret.mint(stealth, 1_000e18);
        permitTok.mint(stealth, 1_000e18);
    }

    function _c(address token, uint256 amount, uint256 maxFee) internal view returns (StealthClaim.Claim memory c) {
        c = StealthClaim.Claim({
            stealth: stealth, token: token, amount: amount, recipient: recipient, maxFee: maxFee, nonce: 1,
            notBefore: 0, deadline: uint64(block.timestamp + 1 hours), exclusiveRelayer: address(0), exclusiveUntil: 0
        });
    }

    function _sign(StealthClaim.Claim memory c) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(stealthPk, claimC.hashClaim(c));
        return abi.encodePacked(r, s, v);
    }

    function _del() internal pure returns (StealthClaim.Pull memory) {
        return StealthClaim.Pull(StealthClaim.Mode.DELEGATE, 0, 0, 0, 0);
    }

    function test_delegate_plainToken_stealthHoldsNoBnb() public {
        assertEq(stealth.balance, 0);
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 1_000e18, 20e18);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 15e18);
        assertEq(plain.balanceOf(recipient), 985e18);
        assertEq(plain.balanceOf(relayer), 15e18);
        assertEq(plain.balanceOf(stealth), 0);
        assertEq(stealth.balance, 0);
        assertEq(plain.balanceOf(address(claimC)), 0);
    }

    function test_delegate_noReturnToken() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(noret), 500e18, 0);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 0);
        assertEq(noret.balanceOf(recipient), 500e18);
    }

    function test_delegate_falseTokenReverts() public {
        FalseToken ft = new FalseToken();
        ft.mint(stealth, 10e18);
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(ft), 10e18, 0);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        vm.expectRevert(SafeERC20.TransferFailed.selector);
        claimC.claim(c, sig, _del(), 0);
    }

    function test_permit_path() public {
        StealthClaim.Claim memory c = _c(address(permitTok), 1_000e18, 20e18);
        (uint8 pv, bytes32 pr, bytes32 ps) = vm.sign(
            stealthPk,
            keccak256(
                abi.encodePacked(
                    "\x19\x01", permitTok.DOMAIN_SEPARATOR(),
                    keccak256(
                        abi.encode(
                            keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"),
                            stealth, address(claimC), c.amount, uint256(0), uint256(block.timestamp + 1 hours)
                        )
                    )
                )
            )
        );
        StealthClaim.Pull memory p = StealthClaim.Pull(StealthClaim.Mode.PERMIT, block.timestamp + 1 hours, pv, pr, ps);
        bytes memory csig = _sign(c);
        vm.prank(relayer);
        claimC.claim(c, csig, p, 10e18);
        assertEq(permitTok.balanceOf(recipient), 990e18);
        assertEq(permitTok.balanceOf(relayer), 10e18);
    }

    function test_replayReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 0);
        assertGt(claimC.executedAt(claimC.hashClaim(c)), 0);
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.AlreadyExecuted.selector);
        claimC.claim(c, sig, _del(), 0);
    }

    function test_feeAboveSignedMaxReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 1_000e18, 5e18);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.FeeTooHigh.selector);
        claimC.claim(c, sig, _del(), 6e18);
    }

    function test_feeAboveBpsCapReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 1_000e18, 1_000e18);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.FeeTooHigh.selector);
        claimC.claim(c, sig, _del(), 51e18); // cap 5 percent of 1000 is 50
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 50e18);
        assertEq(plain.balanceOf(relayer), 50e18);
    }

    function test_tamperedRecipientReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        bytes memory sig = _sign(c);
        c.recipient = makeAddr("attacker");
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.BadSigner.selector);
        claimC.claim(c, sig, _del(), 0);
    }

    function test_wrongKeyReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(0xB0B, claimC.hashClaim(c));
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.BadSigner.selector);
        claimC.claim(c, abi.encodePacked(r, s, v), _del(), 0);
    }

    function test_malleableSignatureReverts() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(stealthPk, claimC.hashClaim(c));
        uint256 n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        bytes32 sHigh = bytes32(n - uint256(s));
        uint8 vFlip = v == 27 ? 28 : 27;
        vm.prank(relayer);
        vm.expectRevert(ECDSA.BadSignature.selector);
        claimC.claim(c, abi.encodePacked(r, sHigh, vFlip), _del(), 0);
    }

    function test_timeWindow() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        c.notBefore = uint64(block.timestamp + 10 minutes);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.NotYet.selector);
        claimC.claim(c, sig, _del(), 0);
        vm.warp(block.timestamp + 10 minutes);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 0);
        StealthClaim.Claim memory d = _c(address(plain), 100e18, 0);
        d.nonce = 2;
        d.deadline = uint64(block.timestamp + 1);
        bytes memory sig2 = _sign(d);
        vm.warp(block.timestamp + 2);
        vm.prank(relayer);
        vm.expectRevert(StealthClaim.Expired.selector);
        claimC.claim(d, sig2, _del(), 0);
    }

    function test_exclusiveRelayer() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), 100e18, 0);
        c.exclusiveRelayer = relayer;
        c.exclusiveUntil = uint64(block.timestamp + 5 minutes);
        bytes memory sig = _sign(c);
        vm.prank(makeAddr("other"));
        vm.expectRevert(StealthClaim.Exclusive.selector);
        claimC.claim(c, sig, _del(), 0);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), 0);
        assertEq(plain.balanceOf(recipient), 100e18);
    }

    function test_onlyClaimContractCanPull() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        vm.prank(relayer);
        vm.expectRevert(StealthClaimDelegate.OnlyClaimContract.selector);
        StealthClaimDelegate(stealth).pull(address(plain), relayer, 1e18);
        assertEq(plain.balanceOf(stealth), 1_000e18);
    }

    function test_onePerTx() public {
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory a = _c(address(plain), 10e18, 0);
        StealthClaim.Claim memory b = _c(address(plain), 20e18, 0);
        TwoClaims t = new TwoClaims();
        bytes memory sa = _sign(a);
        bytes memory sb = _sign(b);
        vm.expectRevert(StealthClaim.OneClaimPerTx.selector);
        t.run(claimC, a, sa, b, sb);
    }

    function test_noDelegationMeansNothingMoves() public {
        // delegate mode without a 7702 delegation: the stealth address has no code, so the call to pull() fails
        StealthClaim.Claim memory c = _c(address(plain), 10e18, 0);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        vm.expectRevert();
        claimC.claim(c, sig, _del(), 0);
    }

    function test_constructorBounds() public {
        vm.expectRevert(StealthClaim.BadFeeCap.selector);
        new StealthClaim(0);
        vm.expectRevert(StealthClaim.BadFeeCap.selector);
        new StealthClaim(1001);
    }

    function testFuzz_conservation(uint96 amount, uint96 maxFee, uint96 feeSeed) public {
        amount = uint96(bound(amount, 1, 1_000e18));
        uint256 cap = (uint256(amount) * 500) / 10_000;
        maxFee = uint96(bound(maxFee, 0, amount));
        uint256 fee = bound(feeSeed, 0, cap < maxFee ? cap : maxFee);
        vm.signAndAttachDelegation(address(delegate), stealthPk);
        StealthClaim.Claim memory c = _c(address(plain), amount, maxFee);
        bytes memory sig = _sign(c);
        vm.prank(relayer);
        claimC.claim(c, sig, _del(), fee);
        assertEq(plain.balanceOf(recipient), amount - fee);
        assertEq(plain.balanceOf(relayer), fee);
        assertEq(plain.balanceOf(stealth), 1_000e18 - amount);
        assertEq(plain.balanceOf(address(claimC)), 0);
    }
}
