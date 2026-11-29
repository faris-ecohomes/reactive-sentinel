// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { TestLite } from "./helpers/TestLite.sol";
import { MockUSD, MockETH } from "../src/mocks/MockERC20.sol";
import { MiniAMM } from "../src/MiniAMM.sol";

contract MiniAMMTest is TestLite {
    address internal constant LP = address(0x1111);
    address internal constant TRADER = address(0x2222);

    MockUSD internal usd;
    MockETH internal eth;
    MiniAMM internal amm;

    event PriceUpdated(uint256 price, uint256 reserveA, uint256 reserveB, uint256 timestamp);

    function setUp() public {
        usd = new MockUSD();
        eth = new MockETH();
        amm = new MiniAMM(address(eth), address(usd));

        eth.mint(LP, 1000 ether);
        usd.mint(LP, 2_000_000 ether);
        vm.prank(LP);
        eth.approve(address(amm), type(uint256).max);
        vm.prank(LP);
        usd.approve(address(amm), type(uint256).max);
    }

    function _seed() internal {
        vm.prank(LP);
        amm.addLiquidity(100 ether, 200_000 ether);
    }

    function testAddLiquiditySetsPrice() public {
        _seed();
        assertEq(amm.getPrice(), 2000e18, "price 2000");
        assertEq(amm.reserveA(), 100 ether, "reserveA");
        assertEq(amm.reserveB(), 200_000 ether, "reserveB");
    }

    function testSwapAForBMovesPriceDownAndEmits() public {
        _seed();
        eth.mint(TRADER, 10 ether);
        vm.prank(TRADER);
        eth.approve(address(amm), type(uint256).max);

        vm.expectEmit(false, false, false, false, address(amm));
        emit PriceUpdated(0, 0, 0, 0); // only the emission itself is checked
        vm.prank(TRADER);
        uint256 out = amm.swapAForB(10 ether);

        assertGt(out, 0, "swap out");
        assertTrue(amm.getPrice() < 2000e18, "price fell");
        assertEq(usd.balanceOf(TRADER), out, "trader received usd");
    }

    function testSwapBForAMovesPriceUp() public {
        _seed();
        usd.mint(TRADER, 20_000 ether);
        vm.prank(TRADER);
        usd.approve(address(amm), type(uint256).max);

        vm.prank(TRADER);
        uint256 out = amm.swapBForA(20_000 ether);

        assertGt(out, 0, "swap out");
        assertTrue(amm.getPrice() > 2000e18, "price rose");
        assertEq(eth.balanceOf(TRADER), out, "trader received eth");
    }
}
