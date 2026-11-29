// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IERC20 } from "./IERC20.sol";

/// @notice Minimal constant-product AMM (x * y = k, 0.3% fee) for the SENTINEL demo.
/// tokenA is the base asset (MockETH), tokenB the quote asset (MockUSD).
/// Emits PriceUpdated on every liquidity change and swap; SentinelReactive on
/// Lasna subscribes to that event. Price is quote-per-base scaled by 1e18.
contract MiniAMM {
    IERC20 public immutable tokenA;
    IERC20 public immutable tokenB;

    uint256 public reserveA;
    uint256 public reserveB;

    uint256 internal constant FEE_NUM = 997;
    uint256 internal constant FEE_DEN = 1000;

    event PriceUpdated(uint256 price, uint256 reserveA, uint256 reserveB, uint256 timestamp);
    event LiquidityAdded(address indexed provider, uint256 amountA, uint256 amountB);
    event Swap(address indexed trader, bool aToB, uint256 amountIn, uint256 amountOut);

    constructor(address tokenA_, address tokenB_) {
        require(tokenA_ != address(0) && tokenB_ != address(0), "zero token");
        require(tokenA_ != tokenB_, "same token");
        tokenA = IERC20(tokenA_);
        tokenB = IERC20(tokenB_);
    }

    /// @notice Current price: MockUSD per MockETH, scaled by 1e18.
    function getPrice() public view returns (uint256) {
        require(reserveA > 0, "no liquidity");
        return (reserveB * 1e18) / reserveA;
    }

    function addLiquidity(uint256 amountA, uint256 amountB) external {
        require(amountA > 0 && amountB > 0, "zero amount");
        require(tokenA.transferFrom(msg.sender, address(this), amountA), "transferA");
        require(tokenB.transferFrom(msg.sender, address(this), amountB), "transferB");
        reserveA += amountA;
        reserveB += amountB;
        emit LiquidityAdded(msg.sender, amountA, amountB);
        _emitPrice();
    }

    /// @notice Swap base (MockETH) for quote (MockUSD). Lowers the price.
    function swapAForB(uint256 amountIn) external returns (uint256 amountOut) {
        require(amountIn > 0, "zero in");
        require(reserveA > 0 && reserveB > 0, "no liquidity");
        require(tokenA.transferFrom(msg.sender, address(this), amountIn), "transferIn");
        amountOut = _quote(amountIn, reserveA, reserveB);
        require(amountOut > 0 && amountOut < reserveB, "bad out");
        reserveA += amountIn;
        reserveB -= amountOut;
        require(tokenB.transfer(msg.sender, amountOut), "transferOut");
        emit Swap(msg.sender, true, amountIn, amountOut);
        _emitPrice();
    }

    /// @notice Swap quote (MockUSD) for base (MockETH). Raises the price.
    function swapBForA(uint256 amountIn) external returns (uint256 amountOut) {
        require(amountIn > 0, "zero in");
        require(reserveA > 0 && reserveB > 0, "no liquidity");
        require(tokenB.transferFrom(msg.sender, address(this), amountIn), "transferIn");
        amountOut = _quote(amountIn, reserveB, reserveA);
        require(amountOut > 0 && amountOut < reserveA, "bad out");
        reserveB += amountIn;
        reserveA -= amountOut;
        require(tokenA.transfer(msg.sender, amountOut), "transferOut");
        emit Swap(msg.sender, false, amountIn, amountOut);
        _emitPrice();
    }

    function _quote(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256)
    {
        uint256 inWithFee = amountIn * FEE_NUM;
        return (inWithFee * reserveOut) / ((reserveIn * FEE_DEN) + inWithFee);
    }

    function _emitPrice() internal {
        emit PriceUpdated(getPrice(), reserveA, reserveB, block.timestamp);
    }
}
