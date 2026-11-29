// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractCallback } from "reactive-lib-omni/base/AbstractCallback.sol";
import { IPayable } from "reactive-lib-omni/interfaces/IPayable.sol";

/// @notice Trivial callback recipient on Base Sepolia for the skeleton loop.
contract SkeletonReceiver is AbstractCallback {
    uint256 public pongs;
    uint256 public lastValue;

    event PongReceived(address reactiveContract, uint256 value);

    constructor(address callbackProxy, address reactiveContract)
        AbstractCallback(IPayable(payable(callbackProxy)), reactiveContract)
    {}

    function coverDebt() external {
        _coverDebt();
    }

    function pong(address reactiveContract, uint256 value)
        external
        onlyCallbackSender(reactiveContract)
    {
        pongs++;
        lastValue = value;
        emit PongReceived(reactiveContract, value);
    }
}
