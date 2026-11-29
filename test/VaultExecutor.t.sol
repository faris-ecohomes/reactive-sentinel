// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { TestLite } from "./helpers/TestLite.sol";
import { MockSystemContract } from "./MockSystemContract.sol";
import { MockUSD, MockETH } from "../src/mocks/MockERC20.sol";
import { MiniAMM } from "../src/MiniAMM.sol";
import { VaultExecutor } from "../src/VaultExecutor.sol";
import { SentinelReactive } from "../src/SentinelReactive.sol";
import { IReactive } from "reactive-lib-omni/interfaces/IReactive.sol";

contract VaultExecutorTest is TestLite {
    address internal constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    address internal constant PROXY = address(0x476F); // stands in for the Base Sepolia callback proxy
    address internal constant REACTIVE = address(0x12EA57); // stands in for SentinelReactive on Lasna
    address internal constant LP = address(0x1111);
    address internal constant KEEPER = address(0x3333);

    MockUSD internal usd;
    MockETH internal eth;
    MiniAMM internal amm;
    VaultExecutor internal vault;

    function setUp() public {
        usd = new MockUSD();
        eth = new MockETH();
        amm = new MiniAMM(address(eth), address(usd));
        vault = new VaultExecutor(PROXY, REACTIVE, address(amm), address(eth), address(usd));

        // Liquidity: 100 ETH / 200,000 USD -> price 2000 USD per ETH.
        eth.mint(LP, 100 ether);
        usd.mint(LP, 200_000 ether);
        vm.prank(LP);
        eth.approve(address(amm), type(uint256).max);
        vm.prank(LP);
        usd.approve(address(amm), type(uint256).max);
        vm.prank(LP);
        amm.addLiquidity(100 ether, 200_000 ether);

        // Position: 10 ETH held by the vault.
        eth.mint(KEEPER, 10 ether);
        vm.prank(KEEPER);
        eth.approve(address(vault), type(uint256).max);
        vm.prank(KEEPER);
        vault.openPosition(10 ether);
    }

    function testOpenPosition() public view {
        assertEq(vault.positionBalance(), 10 ether, "position held");
        assertEq(eth.balanceOf(address(vault)), 10 ether, "vault eth");
    }

    function testExecuteExitViaProxySwapsToUsd() public {
        vm.prank(PROXY);
        uint256 out = vault.executeExit(REACTIVE, 0);

        assertGt(out, 0, "proceeds positive");
        assertEq(vault.positionBalance(), 0, "position closed");
        assertEq(usd.balanceOf(address(vault)), out, "vault holds usd proceeds");
        assertEq(vault.exitCount(), 1, "one exit");
        assertEq(vault.nextNonce(), 1, "nonce advanced");
        assertEq(vault.lastExitAmountIn(), 10 ether, "exit amount in");
    }

    function testExecuteExitDirectCallReverts() public {
        // Correct arg0 and nonce, but caller is not the callback proxy.
        vm.prank(KEEPER);
        vm.expectRevert();
        vault.executeExit(REACTIVE, 0);
    }

    function testExecuteExitWrongReactiveArgReverts() public {
        // Called by the proxy, but arg0 is not the reactive contract.
        vm.prank(PROXY);
        vm.expectRevert();
        vault.executeExit(address(0xBAD), 0);
    }

    function testExecuteExitReplayNonceReverts() public {
        vm.prank(PROXY);
        vault.executeExit(REACTIVE, 0);
        // Replaying nonce 0 must fail even though the proxy calls again.
        vm.prank(PROXY);
        vm.expectRevert();
        vault.executeExit(REACTIVE, 0);
    }

    function testExecuteExitSkippedNonceReverts() public {
        vm.prank(PROXY);
        vm.expectRevert();
        vault.executeExit(REACTIVE, 5);
    }
}

/// @notice End-to-end wiring test: real SentinelReactive + real VaultExecutor
/// + real MiniAMM. The callback delivery step is simulated by calling the
/// vault as the proxy with arg0 = the reactive contract address, exactly as
/// the Reactive Network would after replacing the address(0) placeholder.
contract SentinelIntegrationTest is TestLite {
    address internal constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    address internal constant PROXY = address(0x476F);
    address internal constant LP = address(0x1111);
    address internal constant AGENT = address(0xA6E77);

    uint256 internal constant PRICE_TOPIC0 =
        uint256(keccak256("PriceUpdated(uint256,uint256,uint256,uint256)"));

    MockUSD internal usd;
    MockETH internal eth;
    MiniAMM internal amm;
    SentinelReactive internal sentinel;
    VaultExecutor internal vault;
    MockSystemContract internal system;

    function setUp() public {
        MockSystemContract mock = new MockSystemContract();
        vm.etch(SYSTEM_ADDR, address(mock).code);
        system = MockSystemContract(payable(SYSTEM_ADDR));

        usd = new MockUSD();
        eth = new MockETH();
        amm = new MiniAMM(address(eth), address(usd));
        sentinel = new SentinelReactive{ value: 1 ether }(address(amm));
        vault = new VaultExecutor(PROXY, address(sentinel), address(amm), address(eth), address(usd));
        sentinel.setRecipient(address(vault));
        sentinel.setAgent(AGENT);

        eth.mint(LP, 100 ether);
        usd.mint(LP, 200_000 ether);
        vm.prank(LP);
        eth.approve(address(amm), type(uint256).max);
        vm.prank(LP);
        usd.approve(address(amm), type(uint256).max);
        vm.prank(LP);
        amm.addLiquidity(100 ether, 200_000 ether);

        eth.mint(address(this), 10 ether);
        eth.approve(address(vault), type(uint256).max);
        vault.openPosition(10 ether);
    }

    function _react(uint256 price, uint256 txHash) internal {
        IReactive.LogRecord memory log_ = IReactive.LogRecord({
            chainId: 84532,
            contractAddress: address(amm),
            topic0: PRICE_TOPIC0,
            topic1: 0,
            topic2: 0,
            topic3: 0,
            data: abi.encode(price, uint256(100 ether), uint256(200_000 ether), block.timestamp),
            blockNumber: 1,
            opCode: 0,
            blockHash: 0,
            txHash: txHash,
            logIndex: 0
        });
        vm.prank(SYSTEM_ADDR);
        sentinel.react(log_);
    }

    function testFullLoopExit() public {
        // Agent verdict: EXIT. Baseline price observation.
        vm.prank(AGENT);
        sentinel.postVerdict(sentinel.REGIME_EXIT(), 9000, 7);
        _react(2000e18, 1);
        // Soft drop of 4% -> sentinel requests the exit callback.
        _react(1920e18, 2);
        assertEq(system.callbackRequests(), 1, "callback requested");
        assertEq(system.lastCallbackRecipient(), address(vault), "callback addressed to vault");

        // Network delivers the callback: proxy calls, arg0 replaced by the
        // reactive contract address, nonce taken from the recorded payload.
        (, uint256 nonce) = abi.decode(_stripSelector(system.lastCallbackPayload()), (address, uint256));
        vm.prank(PROXY);
        uint256 out = vault.executeExit(address(sentinel), nonce);

        assertGt(out, 0, "exit proceeds");
        assertEq(vault.positionBalance(), 0, "position closed");
        assertEq(usd.balanceOf(address(vault)), out, "vault holds usd");
    }

    function _stripSelector(bytes memory payload) internal pure returns (bytes memory args) {
        require(payload.length > 4, "payload short");
        args = new bytes(payload.length - 4);
        for (uint256 i = 0; i < args.length; i++) {
            args[i] = payload[i + 4];
        }
    }
}
