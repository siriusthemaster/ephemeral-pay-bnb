// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {PQStealthFactory} from "../src/PQStealthFactory.sol";

/// @notice Deploys PQStealthFactory (which deploys the PQStealthAccount implementation) on BSC Chapel testnet
///         (chainId 97), for the Hooke testnet demo. Refuses any other chain: BSC mainnet deploys are done by
///         Sirius himself, and nothing here targets mainnet. Use a fresh testnet-only keystore on the CLI:
///         forge script script/DeployPQStealthTestnet.s.sol --rpc-url "$BSC_TESTNET_RPC_URL" --account <testnet-keystore> --broadcast
contract DeployPQStealthTestnet is Script {
    uint256 internal constant HOOKE_TESTNET_TIME = 1_797_834_600; // 2026-12-21 06:30:00 UTC

    function run() external {
        require(block.chainid == 97, "not BSC Chapel testnet");

        vm.startBroadcast();
        PQStealthFactory factory = new PQStealthFactory();
        vm.stopBroadcast();

        address implementation = address(factory.implementation());
        require(implementation.code.length > 0, "implementation");

        console.log("chainId               ", block.chainid);
        console.log("PQStealthFactory      ", address(factory));
        console.log("PQStealthAccount impl ", implementation);
        console.log("Hooke active          ", block.timestamp >= HOOKE_TESTNET_TIME);

        string memory out = vm.envOr("OUT_FILE", string("deployments/bsc-testnet-pq.json"));
        string memory k = "deployment";
        vm.serializeUint(k, "chainId", block.chainid);
        vm.serializeAddress(k, "pqStealthFactory", address(factory));
        string memory json = vm.serializeAddress(k, "pqStealthAccountImplementation", implementation);
        vm.writeJson(json, out);
    }
}
