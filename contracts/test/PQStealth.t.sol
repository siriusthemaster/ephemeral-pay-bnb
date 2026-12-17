// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {PQStealthAccount, PQAlgorithm} from "../src/PQStealthAccount.sol";
import {PQStealthFactory} from "../src/PQStealthFactory.sol";
import {HookeMock} from "./HookePrecompileMock.sol";
import {PlainToken, NoReturnToken} from "./Mocks.sol";

/// @dev Vectors written by pq/offchain (real ERC-8441 derivation, real ML-DSA-65 and SLH-DSA signatures).
contract PQStealthTest is Test {
    string constant VECTORS = "../pq/offchain/vectors.json";

    PQStealthFactory factory;
    PQStealthAccount account;
    PlainToken token;
    NoReturnToken usdt;
    string json;

    address payable recipient = payable(address(0xBEEF));
    address relayer = address(0xB0B);

    function setUp() public {
        vm.chainId(97);
        vm.warp(1_797_840_000); // after Hooke testnet activation, 2026-12-21 06:30 UTC
        factory = new PQStealthFactory();
        account = factory.implementation();
        token = new PlainToken();
        usdt = new NoReturnToken();
        // Real ERC-8441 derivation and real PQ signatures for the addresses deployed in this test.
        string[] memory cmd = new string[](7);
        cmd[0] = "node";
        cmd[1] = "../pq/offchain/vectors.mjs";
        cmd[2] = vm.toString(address(factory));
        cmd[3] = vm.toString(address(account));
        cmd[4] = vm.toString(block.chainid);
        cmd[5] = vm.toString(block.timestamp);
        cmd[6] = vm.toString(address(token));
        vm.ffi(cmd);
        json = vm.readFile(VECTORS);
        HookeMock.install();
    }

    struct V {
        PQAlgorithm alg;
        bytes32 ownerKeyHash;
        bytes32 salt;
        address predicted;
        bytes signature;
        string name;
    }

    function _v(string memory name) internal view returns (V memory v) {
        v.name = name;
        v.alg = PQAlgorithm(vm.parseJsonUint(json, string.concat(".", name, ".algorithm")));
        v.ownerKeyHash = vm.parseJsonBytes32(json, string.concat(".", name, ".ownerKeyHash"));
        v.salt = vm.parseJsonBytes32(json, string.concat(".", name, ".salt"));
        v.predicted = vm.parseJsonAddress(json, string.concat(".", name, ".account"));
        v.signature = vm.parseJsonBytes(json, string.concat(".", name, ".signature"));
    }

    function _spend(address acct, address tokenAddr, uint256 amount, uint256 nonce)
        internal
        view
        returns (PQStealthAccount.Spend memory s)
    {
        s.calls = new PQStealthAccount.Call[](1);
        s.calls[0] = PQStealthAccount.Call({
            target: acct,
            value: 0,
            data: abi.encodeCall(PQStealthAccount.transferToken, (tokenAddr, recipient, amount))
        });
        s.nonce = nonce;
        s.deadline = uint64(block.timestamp + 1 hours);
    }

    function test_MockAnswersInHookeFormat() public {
        V memory v = _v("mldsa");
        bytes32 d = vm.parseJsonBytes32(json, ".mldsa.digest");
        uint256 pkLen = 1952;
        (bool ok, bytes memory r) = address(0x71).staticcall(bytes.concat(_slice(v.signature, 0, pkLen), abi.encodePacked(d), _slice(v.signature, pkLen, v.signature.length)));
        assertTrue(ok);
        assertEq(r.length, 32);
        assertEq(abi.decode(r, (uint256)), 1);
        // wrong length: 0, no revert
        (ok, r) = address(0x71).staticcall(hex"1234");
        assertTrue(ok);
        assertEq(abi.decode(r, (uint256)), 0);
    }

    function _slice(bytes memory b, uint256 from, uint256 to) internal pure returns (bytes memory out) {
        out = new bytes(to - from);
        for (uint256 i = from; i < to; i++) out[i - from] = b[i];
    }

    function _run(string memory name) internal {
        V memory v = _v(name);
        address predicted = factory.getAddress(v.alg, v.ownerKeyHash, v.salt);
        assertEq(predicted, v.predicted, "off-chain CREATE2 prediction");
        assertEq(predicted.code.length, 0, "counterfactual before deploy");

        // payment arrives before the clone exists
        vm.deal(predicted, 1 ether);
        token.mint(predicted, 100e18);
        usdt.mint(predicted, 50e18);

        factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        assertEq(predicted.code.length, 45 + 33, "clone code length");
        (PQAlgorithm a, bytes32 h) = PQStealthAccount(payable(predicted)).owner();
        assertEq(uint8(a), uint8(v.alg));
        assertEq(h, v.ownerKeyHash);

        PQStealthAccount.Spend memory s = _spend(predicted, address(token), 100e18, 0);
        s.calls = new PQStealthAccount.Call[](2);
        s.calls[0] = PQStealthAccount.Call({
            target: predicted, value: 0,
            data: abi.encodeCall(PQStealthAccount.transferToken, (address(token), recipient, 100e18))
        });
        s.calls[1] = PQStealthAccount.Call({
            target: predicted, value: 0,
            data: abi.encodeCall(PQStealthAccount.transferNative, (recipient, 1 ether))
        });
        bytes32 digest = PQStealthAccount(payable(predicted)).spendDigest(s);
        assertEq(digest, vm.parseJsonBytes32(json, string.concat(".", name, ".digest")), "off-chain digest");

        vm.prank(relayer);
        PQStealthAccount(payable(predicted)).execute(s, v.signature);
        assertEq(token.balanceOf(recipient), 100e18);
        assertEq(recipient.balance, 1 ether);
        assertEq(predicted.balance, 0);

        // replay
        vm.expectRevert(PQStealthAccount.BadNonce.selector);
        PQStealthAccount(payable(predicted)).execute(s, v.signature);
    }

    function test_MlDsa65_ReceiveAndSpend() public {
        _run("mldsa");
    }

    function test_SlhDsa_ReceiveAndSpend() public {
        _run("slhdsa");
    }

    function test_TamperedSignatureRejected() public {
        V memory v = _v("mldsa");
        address predicted = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        token.mint(predicted, 1e18);
        PQStealthAccount.Spend memory s = _spend(predicted, address(token), 1e18, 0);
        bytes memory bad = v.signature;
        bad[2500] ^= 0x01;
        vm.expectRevert(PQStealthAccount.BadSignature.selector);
        PQStealthAccount(payable(predicted)).execute(s, bad);
    }

    function test_ChangedRecipientRejected() public {
        V memory v = _v("mldsa");
        address predicted = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        PQStealthAccount.Spend memory s = _spend(predicted, address(token), 1e18, 0);
        s.calls[0].data = abi.encodeCall(PQStealthAccount.transferToken, (address(token), payable(address(0xBAD)), 1e18));
        vm.expectRevert(PQStealthAccount.BadSignature.selector);
        PQStealthAccount(payable(predicted)).execute(s, v.signature);
    }

    function test_OtherPqKeyRejected() public {
        V memory v = _v("mldsa");
        V memory other = _v("mldsa2");
        // same salt, different owner key: different address, and the other key cannot spend this clone
        address predicted = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        assertTrue(factory.getAddress(v.alg, other.ownerKeyHash, v.salt) != predicted);
        PQStealthAccount.Spend memory s = _spend(predicted, address(token), 1e18, 0);
        vm.expectRevert(PQStealthAccount.BadSignature.selector);
        PQStealthAccount(payable(predicted)).execute(s, other.signature);
    }

    function test_NoReturnTokenAndExpired() public {
        V memory v = _v("slhdsa");
        address predicted = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        usdt.mint(predicted, 5e18);
        PQStealthAccount.Spend memory s = _spend(predicted, address(usdt), 5e18, 7);
        vm.warp(uint256(s.deadline) + 1);
        vm.expectRevert(PQStealthAccount.Expired.selector);
        PQStealthAccount(payable(predicted)).execute(s, v.signature);
    }

    function test_BeforeHookeReverts() public {
        V memory v = _v("mldsa");
        address predicted = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        vm.etch(address(0x71), "");
        PQStealthAccount.Spend memory s = _spend(predicted, address(token), 1e18, 0);
        vm.expectRevert(PQStealthAccount.PrecompileUnavailable.selector);
        PQStealthAccount(payable(predicted)).execute(s, v.signature);
    }

    function test_OnlyCloneCanMoveFunds() public {
        vm.expectRevert(PQStealthAccount.NotAClone.selector);
        account.transferNative(recipient, 0);
        V memory v = _v("mldsa");
        PQStealthAccount.Spend memory s = _spend(address(account), address(token), 1, 0);
        vm.expectRevert(PQStealthAccount.IsImplementation.selector);
        account.execute(s, v.signature);
    }

    function test_CreateIsIdempotent() public {
        V memory v = _v("mldsa");
        address a = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        address b = factory.createAccount(v.alg, v.ownerKeyHash, v.salt);
        assertEq(a, b);
    }
}
