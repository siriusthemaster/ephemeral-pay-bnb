// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {StealthClaim} from "../src/StealthClaim.sol";

/// @notice Fixed vector shared with the TypeScript builder (test/claim.test.ts): same Claim, same domain, same digest.
contract VectorTest is Test {
    address constant CLAIM_AT = 0x1111111111111111111111111111111111111111;

    function test_vector() public {
        vm.chainId(56);
        deployCodeTo("StealthClaim.sol:StealthClaim", abi.encode(uint256(500)), CLAIM_AT);
        StealthClaim.Claim memory c = StealthClaim.Claim({
            stealth: 0x2222222222222222222222222222222222222222,
            token: 0x55d398326f99059fF775485246999027B3197955,
            amount: 1_000_000_000_000_000_000_000,
            recipient: 0x3333333333333333333333333333333333333333,
            maxFee: 20_000_000_000_000_000_000,
            nonce: 7,
            notBefore: 1_765_000_000,
            deadline: 1_765_003_600,
            exclusiveRelayer: 0x4444444444444444444444444444444444444444,
            exclusiveUntil: 1_765_000_300
        });
        assertEq(StealthClaim(CLAIM_AT).DOMAIN_SEPARATOR(), 0x7f94e42d56d6425924910606b65c169872578906e8f09c4cfda2952b53fb8ff7);
        assertEq(StealthClaim(CLAIM_AT).hashClaim(c), 0x828b94d2ec0f9de050ae156557d4108f723c57e9d773f4106a2de85afb7b9510);
    }
}
