// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractReactive } from "reactive-lib-omni/base/AbstractReactive.sol";
import { ISystemContract } from "reactive-lib-omni/interfaces/ISystemContract.sol";

/// @notice Skeleton reactive contract on Lasna: watches OriginPing.Ping on
/// Base Sepolia and requests a callback to SkeletonReceiver.pong().
contract SkeletonReactive is AbstractReactive {
    uint256 internal constant BASE_SEPOLIA = 84532;
    uint256 internal constant PING_TOPIC0 =
        uint256(keccak256("Ping(uint256,uint256)"));

    address public owner;
    address public recipient;
    uint256 public reactions;

    event ReactionSeen(uint256 value, uint256 originTxHash);
    event RecipientSet(address recipient);

    constructor(address originPing) payable {
        owner = msg.sender;
        SYSTEM.subscribe(
            BASE_SEPOLIA,
            originPing,
            PING_TOPIC0,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE
        );
    }

    function setRecipient(address recipient_) external {
        require(msg.sender == owner, "not owner");
        recipient = recipient_;
        emit RecipientSet(recipient_);
    }

    function coverDebt() external {
        _coverDebt();
    }

    function react(LogRecord calldata log_) external override onlySystem {
        uint256 value = abi.decode(log_.data, (uint256));
        reactions++;
        emit ReactionSeen(value, log_.txHash);
        address to = recipient;
        require(to != address(0), "recipient not set");
        bytes memory payload = abi.encodeWithSignature(
            "pong(address,uint256)",
            address(0),
            value
        );
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: BASE_SEPOLIA,
                recipient: to,
                gasLimit: 1_000_000,
                payload: payload
            })
        );
    }
}
