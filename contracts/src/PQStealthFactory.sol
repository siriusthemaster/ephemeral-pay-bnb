// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {PQStealthAccount, PQAlgorithm} from "./PQStealthAccount.sol";

/// @title PQStealthFactory
/// @notice Deploys minimal proxy clones of one PQStealthAccount, with `algorithm || ownerKeyHash` as immutable
///         args. Anyone may deploy a clone, a relayer included, and deploying an existing clone returns it.
///         The clone address is CREATE2 over the clone code, so it commits to the implementation, the
///         algorithm and the owner key hash. No owner, no admin, no upgrade.
contract PQStealthFactory {
    /// @notice Domain for the salt and the payment commitment. Off-chain code derives both from the ERC-8441
    ///         payment secret; see pq/README.md.
    PQStealthAccount public immutable implementation;

    event AccountCreated(address indexed account, PQAlgorithm indexed algorithm, bytes32 indexed ownerKeyHash, bytes32 salt);

    error DeploymentFailed();
    error BadAlgorithm();

    constructor() {
        implementation = new PQStealthAccount();
    }

    function args(PQAlgorithm algorithm, bytes32 ownerKeyHash) public pure returns (bytes memory) {
        return abi.encodePacked(uint8(algorithm), ownerKeyHash);
    }

    /// @notice The counterfactual stealth account address for this key and salt.
    function getAddress(PQAlgorithm algorithm, bytes32 ownerKeyHash, bytes32 salt) public view returns (address) {
        bytes32 h = keccak256(_initCode(args(algorithm, ownerKeyHash)));
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), address(this), salt, h)))));
    }

    /// @notice Deploy the clone if it does not exist yet. Returns the clone address.
    function createAccount(PQAlgorithm algorithm, bytes32 ownerKeyHash, bytes32 salt) external returns (address account) {
        account = getAddress(algorithm, ownerKeyHash, salt);
        if (account.code.length != 0) return account;
        bytes memory code = _initCode(args(algorithm, ownerKeyHash));
        address deployed;
        assembly {
            deployed := create2(0, add(code, 0x20), mload(code), salt)
        }
        if (deployed != account) revert DeploymentFailed();
        emit AccountCreated(account, algorithm, ownerKeyHash, salt);
    }

    /// @dev Solady LibClone "clone with immutable args" creation code (MIT):
    ///      61 (0x2d + n) 3d 81 60 0a 3d 39 f3 | 3d 3d 3d 36 3d 73 <impl> 5af43d82803e903d91602b57fd5bf3 | args
    function _initCode(bytes memory a) internal view returns (bytes memory code) {
        address impl = address(implementation);
        uint256 n = a.length;
        code = abi.encodePacked(
            hex"61",
            uint16(0x2d + n),
            hex"3d81600a3d39f3363d3d373d3d3d363d73",
            impl,
            hex"5af43d82803e903d91602b57fd5bf3",
            a
        );
    }
}
