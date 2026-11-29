// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @notice Trivial origin contract on Base Sepolia for the skeleton loop test.
/// Emits a Ping event that the reactive contract on Lasna subscribes to.
contract OriginPing {
    event Ping(uint256 value, uint256 timestamp);

    function poke(uint256 value) external {
        emit Ping(value, block.timestamp);
    }
}
