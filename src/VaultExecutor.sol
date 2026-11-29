// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractCallback } from "reactive-lib-omni/base/AbstractCallback.sol";
import { IPayable } from "reactive-lib-omni/interfaces/IPayable.sol";
import { IERC20 } from "./IERC20.sol";
import { MiniAMM } from "./MiniAMM.sol";

/// @notice Vault on Base Sepolia holding a MockETH position. The position can
/// only be exited through a Reactive Network callback: executeExit() must be
/// called by the callback proxy (msg.sender == _SERVICE_PROVIDER), its first
/// argument must be the SentinelReactive contract address (injected by the
/// network in place of the address(0) placeholder), and each exit carries a
/// strictly sequential nonce as a replay guard.
contract VaultExecutor is AbstractCallback {
    IERC20 public immutable asset; // position asset (MockETH)
    IERC20 public immutable quote; // exit proceeds asset (MockUSD)
    MiniAMM public immutable amm;

    address public owner;

    /// @notice Next exit nonce expected; incremented on every successful exit.
    uint256 public nextNonce;
    uint256 public exitCount;
    uint256 public lastExitAmountIn;
    uint256 public lastExitAmountOut;

    event PositionOpened(address indexed from, uint256 amount);
    event ExitExecuted(
        address indexed reactiveContract, uint256 indexed nonce, uint256 amountIn, uint256 amountOut
    );

    /// @param callbackProxy_ Base Sepolia callback proxy (0x476F44b11F5C942c58f4c8E3d0300E5710743585).
    /// @param reactiveContract_ SentinelReactive address on Lasna.
    constructor(
        address callbackProxy_,
        address reactiveContract_,
        address amm_,
        address asset_,
        address quote_
    ) AbstractCallback(IPayable(payable(callbackProxy_)), reactiveContract_) {
        require(amm_ != address(0) && asset_ != address(0) && quote_ != address(0), "zero addr");
        owner = msg.sender;
        amm = MiniAMM(amm_);
        asset = IERC20(asset_);
        quote = IERC20(quote_);
    }

    function coverDebt() external {
        _coverDebt();
    }

    /// @notice Fund the vault position with the position asset.
    function openPosition(uint256 amount) external {
        require(amount > 0, "zero amount");
        require(asset.transferFrom(msg.sender, address(this), amount), "transfer");
        emit PositionOpened(msg.sender, amount);
    }

    /// @notice Current position size in the position asset.
    function positionBalance() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    /// @notice Exit the whole position into MockUSD through MiniAMM.
    /// @dev Only callable by the callback proxy with arg0 == SentinelReactive
    /// and the next sequential nonce. The proxy address check plus the
    /// library's onlyCallbackSender check plus the nonce together make direct
    /// or replayed calls revert.
    function executeExit(address reactiveContract, uint256 nonce)
        external
        onlyCallbackSender(reactiveContract)
        returns (uint256 amountOut)
    {
        require(msg.sender == address(_SERVICE_PROVIDER), "only callback proxy");
        require(nonce == nextNonce, "bad nonce");
        nextNonce++;

        uint256 amountIn = asset.balanceOf(address(this));
        require(amountIn > 0, "no position");
        require(asset.approve(address(amm), amountIn), "approve");
        amountOut = amm.swapAForB(amountIn);

        exitCount++;
        lastExitAmountIn = amountIn;
        lastExitAmountOut = amountOut;
        emit ExitExecuted(reactiveContract, nonce, amountIn, amountOut);
    }
}
