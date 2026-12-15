// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SafeERC20} from "./lib/SafeERC20.sol";

/// @title StealthClaimDelegate
/// @notice EIP-7702 delegation target for a one-time stealth address. One function, and only the claim contract
///         may call it. The claim contract calls it only after checking the stealth key's signature over the exact
///         token, amount, recipient and fee cap. Works for any ERC-20, with or without permit. No storage.
contract StealthClaimDelegate {
    using SafeERC20 for address;

    address public immutable claimContract;

    error OnlyClaimContract();

    constructor(address claimContract_) {
        claimContract = claimContract_;
    }

    function pull(address token, address to, uint256 amount) external returns (bool) {
        if (msg.sender != claimContract) revert OnlyClaimContract();
        token.safeTransfer(to, amount);
        return true;
    }
}
