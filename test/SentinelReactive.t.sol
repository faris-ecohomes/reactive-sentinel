// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { TestLite } from "./helpers/TestLite.sol";
import { MockSystemContract } from "./MockSystemContract.sol";
import { SentinelReactive } from "../src/SentinelReactive.sol";
import { IReactive } from "reactive-lib-omni/interfaces/IReactive.sol";

contract SentinelReactiveTest is TestLite {
    address internal constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    address internal constant AMM = address(0xA11CE);
    address internal constant VAULT = address(0xB0B);
    address internal constant AGENT = address(0xA6E77);

    uint256 internal constant PRICE_TOPIC0 =
        uint256(keccak256("PriceUpdated(uint256,uint256,uint256,uint256)"));
    uint256 internal constant BASE_PRICE = 2000e18; // 2000 USD per ETH

    SentinelReactive internal sentinel;
    MockSystemContract internal system;

    // Re-declared for expectEmit matching.
    event HeldPosition(uint256 refPrice, uint256 price, uint256 dropBps, uint256 originTxHash);
    event ExitRequested(
        uint256 refPrice, uint256 price, uint256 dropBps, bool hardFloor, uint256 nonce, uint256 originTxHash
    );

    function setUp() public {
        MockSystemContract mock = new MockSystemContract();
        vm.etch(SYSTEM_ADDR, address(mock).code);
        system = MockSystemContract(payable(SYSTEM_ADDR));

        sentinel = new SentinelReactive{ value: 1 ether }(AMM);
        sentinel.setRecipient(VAULT);
        sentinel.setAgent(AGENT);
    }

    function _log(uint256 price, uint256 txHash) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: 84532,
            contractAddress: AMM,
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
    }

    function _react(uint256 price, uint256 txHash) internal {
        vm.prank(SYSTEM_ADDR);
        sentinel.react(_log(price, txHash));
    }

    function _baseline() internal {
        _react(BASE_PRICE, 111);
        assertEq(sentinel.lastPrice(), BASE_PRICE, "baseline price");
        assertEq(system.callbackRequests(), 0, "no callback on baseline");
    }

    function testConstructorSubscribes() public view {
        assertEq(system.subscribeCalls(), 1, "one subscription");
        assertEq(sentinel.softThresholdBps(), 300, "soft default");
        assertEq(sentinel.hardFloorBps(), 1500, "hard default");
    }

    function testSoftDropWithExitVerdictRequestsCallback() public {
        vm.prank(AGENT);
        sentinel.postVerdict(sentinel.REGIME_EXIT(), 9000, 7);
        _baseline();
        _react(1920e18, 222); // -4%: soft breach, EXIT verdict on record

        assertEq(system.callbackRequests(), 1, "callback requested");
        assertEq(system.lastCallbackChainId(), 84532, "callback to Base Sepolia");
        assertEq(system.lastCallbackRecipient(), VAULT, "callback to vault");
        // Payload: executeExit(address(0), nonce 0) — arg0 must be the placeholder.
        bytes memory expected = abi.encodeWithSignature("executeExit(address,uint256)", address(0), uint256(0));
        assertTrue(keccak256(system.lastCallbackPayload()) == keccak256(expected), "payload mismatch");
        assertTrue(sentinel.triggered(), "latched after exit");
    }

    function testSoftDropWithHoldVerdictEmitsHeldNoCallback() public {
        vm.prank(AGENT);
        sentinel.postVerdict(sentinel.REGIME_HOLD(), 8000, 3);
        _baseline();

        vm.expectEmit(false, false, false, true, address(sentinel));
        emit HeldPosition(BASE_PRICE, 1920e18, 400, 333);
        _react(1920e18, 333); // -4%: soft breach, HOLD verdict vetoes

        assertEq(system.callbackRequests(), 0, "no callback on hold");
        assertTrue(!sentinel.triggered(), "not latched");
        assertTrue(!sentinel.pendingActive(), "no pending after hold");
    }

    function testHardFloorDropWithoutVerdictRequestsCallback() public {
        _baseline();
        _react(1600e18, 444); // -20%: hard floor, no verdict ever posted

        assertEq(sentinel.verdictCount(), 0, "no verdicts");
        assertEq(system.callbackRequests(), 1, "hard floor callback");
        assertTrue(sentinel.triggered(), "latched");
    }

    function testSoftDropPendingThenExitVerdictFires() public {
        _baseline();
        _react(1920e18, 555); // soft breach, no verdict yet -> pending
        assertTrue(sentinel.pendingActive(), "pending recorded");
        assertEq(system.callbackRequests(), 0, "no callback while pending");

        vm.prank(AGENT);
        sentinel.postVerdict(sentinel.REGIME_EXIT(), 9500, 9);
        assertEq(system.callbackRequests(), 1, "verdict fired callback");
        assertTrue(!sentinel.pendingActive(), "pending cleared");
        assertTrue(sentinel.triggered(), "latched");
    }

    function testSoftDropPendingThenHoldVerdictEmitsHeld() public {
        _baseline();
        _react(1920e18, 666);
        assertTrue(sentinel.pendingActive(), "pending recorded");

        vm.expectEmit(false, false, false, true, address(sentinel));
        emit HeldPosition(BASE_PRICE, 1920e18, 400, 0);
        vm.prank(AGENT);
        sentinel.postVerdict(sentinel.REGIME_HOLD(), 7000, 4);

        assertEq(system.callbackRequests(), 0, "no callback");
        assertTrue(!sentinel.pendingActive(), "pending cleared");
    }

    function testSmallDropDoesNothing() public {
        _baseline();
        _react(1980e18, 777); // -1%: below soft threshold
        assertEq(system.callbackRequests(), 0, "no callback");
        assertTrue(!sentinel.pendingActive(), "no pending");
    }

    function testPostVerdictUnauthorizedReverts() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        sentinel.postVerdict(1, 5000, 1);
    }

    function testReactNonSystemReverts() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        sentinel.react(_log(BASE_PRICE, 888));
    }

    function testSetRecipientNonOwnerReverts() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        sentinel.setRecipient(address(0x1234));
    }

    function testDebtAndReservesExposure() public view {
        assertEq(sentinel.debt(), 0, "mock debt zero");
        assertEq(sentinel.reserves(), 1 ether, "reserves = funded balance");
    }
}
