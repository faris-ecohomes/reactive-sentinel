// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @notice Minimal subset of Foundry cheatcodes used by these tests.
/// forge-std is not vendored in this project, so tests talk to the cheatcode
/// address directly.
interface Vm {
    function prank(address msgSender) external;
    function etch(address target, bytes calldata newRuntimeBytecode) external;
    function expectEmit(bool checkTopic1, bool checkTopic2, bool checkTopic3, bool checkData, address emitter)
        external;
    function expectRevert() external;
    function deal(address account, uint256 newBalance) external;
    function warp(uint256 newTimestamp) external;
}

/// @notice Tiny assertion base for Foundry tests without forge-std.
abstract contract TestLite {
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    function assertTrue(bool cond, string memory msg_) internal pure {
        if (!cond) revert(msg_);
    }

    function assertEq(uint256 a, uint256 b, string memory msg_) internal pure {
        if (a != b) revert(msg_);
    }

    function assertEq(address a, address b, string memory msg_) internal pure {
        if (a != b) revert(msg_);
    }

    function assertGt(uint256 a, uint256 b, string memory msg_) internal pure {
        if (a <= b) revert(msg_);
    }

    function assertGe(uint256 a, uint256 b, string memory msg_) internal pure {
        if (a < b) revert(msg_);
    }
}
