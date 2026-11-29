// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "reactive-lib-omni/interfaces/ISystemContract.sol";

/// @notice Test double for the Reactive Network system contract, etched at
/// 0x8888888888888888888888888888888888888888 in tests. Records subscriptions
/// and callback requests so tests can assert on them. No immutables and no
/// constructor state, so vm.etch of its runtime code behaves correctly.
contract MockSystemContract {
    uint256 public subscribeCalls;
    uint256 public callbackRequests;
    uint256 public lastCallbackChainId;
    address public lastCallbackRecipient;
    uint64 public lastCallbackGasLimit;
    bytes public lastCallbackPayload;

    function subscribe(uint256, address, uint256, uint256, uint256, uint256) external {
        subscribeCalls++;
    }

    function unsubscribe(uint256, address, uint256, uint256, uint256, uint256) external {}

    function requestCallback(ISystemContract.CallbackVersion, bytes memory) external {}

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory config) external {
        callbackRequests++;
        lastCallbackChainId = config.chainId;
        lastCallbackRecipient = config.recipient;
        lastCallbackGasLimit = config.gasLimit;
        lastCallbackPayload = config.payload;
    }

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    receive() external payable {}
}
