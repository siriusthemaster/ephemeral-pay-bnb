// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface VmFfi {
    function ffi(string[] calldata commandInput) external returns (bytes memory result);
    function etch(address target, bytes calldata newRuntimeBytecode) external;
    function getCode(address target) external view returns (bytes memory);
}

/// @dev Foundry mock of a BEP-736 precompile, etched at 0x71 (ML-DSA-65) or 0x72 (SLH-DSA-SHA2-128s).
///      It takes the exact Hooke input `publicKey || message(32) || signature` as raw calldata and returns
///      one 32-byte word, 1 or 0, never reverting, like the real precompile. The verification itself runs in
///      `pqverify`, a Go helper built on cloudflare/circl v1.6.5, the library and version bsc v1.8.3 uses.
///      The real precompiles are also tested on a local bsc-geth v1.8.3 node (pq/scripts/local-hooke-node.sh).
contract HookePrecompileMock {
    VmFfi constant vm = VmFfi(address(uint160(uint256(keccak256("hevm cheat code")))));

    fallback() external {
        string[] memory cmd = new string[](3);
        cmd[0] = vmEnvOr("PQVERIFY", string("../pq/bin/pqverify"));
        cmd[1] = address(this) == address(0x71) ? "71" : "72";
        cmd[2] = _hex(msg.data);
        bytes memory out = vm.ffi(cmd);
        uint256 r = (out.length > 0 && out[0] == 0x01) ? 1 : 0;
        assembly {
            mstore(0x00, r)
            return(0x00, 0x20)
        }
    }

    function vmEnvOr(string memory key, string memory def) internal returns (string memory) {
        (bool ok, bytes memory ret) =
            address(vm).call(abi.encodeWithSignature("envOr(string,string)", key, def));
        if (!ok) return def;
        return abi.decode(ret, (string));
    }

    function _hex(bytes memory data) internal pure returns (string memory) {
        bytes memory table = "0123456789abcdef";
        bytes memory out = new bytes(2 + data.length * 2);
        out[0] = "0";
        out[1] = "x";
        for (uint256 i = 0; i < data.length; i++) {
            out[2 + i * 2] = table[uint8(data[i]) >> 4];
            out[3 + i * 2] = table[uint8(data[i]) & 0x0f];
        }
        return string(out);
    }
}

library HookeMock {
    VmFfi constant vm = VmFfi(address(uint160(uint256(keccak256("hevm cheat code")))));

    /// @dev Etch the mock at 0x71 and 0x72.
    function install() internal {
        bytes memory code = type(HookePrecompileMock).runtimeCode;
        vm.etch(address(0x71), code);
        vm.etch(address(0x72), code);
    }
}
