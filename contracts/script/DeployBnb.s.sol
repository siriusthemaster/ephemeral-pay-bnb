// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {StealthClaim} from "../src/StealthClaim.sol";
import {StealthClaimDelegate} from "../src/StealthClaimDelegate.sol";

/// @notice Deploys StealthClaim and StealthClaimDelegate on BNB Chain mainnet (chainId 56). Two transactions.
///         Nothing is owned or configurable afterwards. The signer comes from the foundry keystore on the CLI.
contract DeployBnb is Script {
    /// @dev Relayer fee cap as a share of the claimed amount, in basis points. Immutable once deployed.
    uint256 internal constant MAX_FEE_BPS = 500;

    function run() external {
        require(block.chainid == 56, "not BNB Chain mainnet");

        vm.startBroadcast();
        StealthClaim claimContract = new StealthClaim(MAX_FEE_BPS);
        StealthClaimDelegate delegate = new StealthClaimDelegate(address(claimContract));
        vm.stopBroadcast();

        require(delegate.claimContract() == address(claimContract), "delegate wiring");
        require(claimContract.MAX_FEE_BPS() == MAX_FEE_BPS, "fee cap");

        console.log("StealthClaim         ", address(claimContract));
        console.log("StealthClaimDelegate ", address(delegate));
        console.log("MAX_FEE_BPS          ", MAX_FEE_BPS);

        string memory out = vm.envOr("OUT_FILE", string("deployments/bnb-mainnet.json"));
        string memory k = "deployment";
        vm.serializeUint(k, "chainId", block.chainid);
        vm.serializeAddress(k, "stealthClaim", address(claimContract));
        vm.serializeAddress(k, "stealthClaimDelegate", address(delegate));
        string memory json = vm.serializeUint(k, "maxFeeBps", MAX_FEE_BPS);
        vm.writeJson(json, out);
    }
}
