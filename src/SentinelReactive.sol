// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractReactive } from "reactive-lib-omni/base/AbstractReactive.sol";
import { ISystemContract } from "reactive-lib-omni/interfaces/ISystemContract.sol";

/// @notice SENTINEL reactive contract on Lasna (chain 5318007).
/// Watches MiniAMM.PriceUpdated on Base Sepolia (84532). An off-chain AI agent
/// posts HOLD/EXIT verdicts on-chain; this contract only requests the exit
/// callback when a soft price drop is confirmed by an EXIT verdict, when a
/// drop breaches the hard floor (unconditional), and it records a
/// HeldPosition event when a HOLD verdict vetoes a soft drop.
///
/// Decision flow:
/// - drop >= hardFloorBps           -> exit callback, no verdict needed.
/// - drop >= softThresholdBps and latest verdict == EXIT -> exit callback.
/// - drop >= softThresholdBps and latest verdict == HOLD -> HeldPosition, no callback.
/// - drop >= softThresholdBps and no verdict yet -> breach recorded as pending;
///   the next postVerdict() resolves it (EXIT fires the callback, HOLD emits
///   HeldPosition).
/// After an exit is requested the contract latches (`triggered`) until the
/// owner resets it, so the exit swap's own PriceUpdated event cannot loop.
contract SentinelReactive is AbstractReactive {
    uint256 internal constant BASE_SEPOLIA = 84532;
    uint256 internal constant PRICE_UPDATED_TOPIC0 =
        uint256(keccak256("PriceUpdated(uint256,uint256,uint256,uint256)"));
    uint64 internal constant CALLBACK_GAS_LIMIT = 1_000_000;

    uint8 public constant REGIME_HOLD = 0;
    uint8 public constant REGIME_EXIT = 1;

    address public owner;
    address public agent;
    /// @notice MiniAMM address on Base Sepolia whose PriceUpdated events are watched.
    address public immutable amm;
    /// @notice VaultExecutor address on Base Sepolia (callback recipient).
    address public recipient;

    uint256 public softThresholdBps = 300; // 3%
    uint256 public hardFloorBps = 1500; // 15%

    uint256 public lastPrice;
    uint256 public reactions;

    struct Verdict {
        uint8 regime;
        uint256 confidence; // basis points, 0..10000
        uint32 reasonCode;
        uint256 timestamp;
    }

    Verdict public latestVerdict;
    uint256 public verdictCount;

    // Pending soft-drop breach waiting for an AI verdict.
    bool public pendingActive;
    uint256 public pendingRefPrice;
    uint256 public pendingPrice;
    uint256 public pendingDropBps;
    uint256 public pendingAt;

    /// @notice Sequential nonce embedded in every exit callback payload.
    uint256 public callbackNonce;
    /// @notice Latched once an exit has been requested; owner resets.
    bool public triggered;

    event ReactionSeen(uint256 price, uint256 originTxHash);
    event VerdictPosted(uint8 regime, uint256 confidence, uint32 reasonCode, uint256 timestamp);
    event DropPending(uint256 refPrice, uint256 price, uint256 dropBps, uint256 originTxHash);
    event HeldPosition(uint256 refPrice, uint256 price, uint256 dropBps, uint256 originTxHash);
    event ExitRequested(
        uint256 refPrice, uint256 price, uint256 dropBps, bool hardFloor, uint256 nonce, uint256 originTxHash
    );
    event RecipientSet(address recipient);
    event AgentSet(address agent);
    event ThresholdsUpdated(uint256 softThresholdBps, uint256 hardFloorBps);
    event TriggerReset();

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    constructor(address amm_) payable {
        require(amm_ != address(0), "zero amm");
        owner = msg.sender;
        agent = msg.sender;
        amm = amm_;
        SYSTEM.subscribe(
            BASE_SEPOLIA, amm_, PRICE_UPDATED_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    // ---- owner / agent administration ----

    function setRecipient(address recipient_) external onlyOwner {
        require(recipient_ != address(0), "zero recipient");
        recipient = recipient_;
        emit RecipientSet(recipient_);
    }

    function setAgent(address agent_) external onlyOwner {
        require(agent_ != address(0), "zero agent");
        agent = agent_;
        emit AgentSet(agent_);
    }

    function setThresholds(uint256 softBps, uint256 hardBps) external onlyOwner {
        require(softBps > 0 && softBps < hardBps && hardBps <= 10_000, "bad thresholds");
        softThresholdBps = softBps;
        hardFloorBps = hardBps;
        emit ThresholdsUpdated(softBps, hardBps);
    }

    /// @notice Re-arm the sentinel after an exit (e.g. a new position was opened).
    function resetTrigger() external onlyOwner {
        triggered = false;
        pendingActive = false;
        emit TriggerReset();
    }

    // ---- Reactive Network payment surface (AbstractPayer patterns) ----

    function coverDebt() external {
        _coverDebt();
    }

    /// @notice Outstanding fee debt to the system contract.
    function debt() external view returns (uint256) {
        return SYSTEM.debt(address(this));
    }

    /// @notice Operational reserve: this contract's own lREACT balance.
    /// @dev reactive-lib-omni's IPayable exposes debt() only; there is no
    /// reserves() on the system contract, so reserves are reported as the
    /// contract balance that funds coverDebt()/pay().
    function reserves() external view returns (uint256) {
        return address(this).balance;
    }

    // ---- AI verdict intake ----

    /// @notice Post the AI agent's latest verdict on-chain.
    /// @param regime REGIME_HOLD (0) or REGIME_EXIT (1).
    /// @param confidence Basis points, 0..10000.
    /// @param reasonCode Agent-defined code explaining the verdict.
    function postVerdict(uint8 regime, uint256 confidence, uint32 reasonCode) external {
        require(msg.sender == agent || msg.sender == owner, "not agent");
        require(regime <= REGIME_EXIT, "bad regime");
        require(confidence <= 10_000, "bad confidence");
        latestVerdict = Verdict({
            regime: regime, confidence: confidence, reasonCode: reasonCode, timestamp: block.timestamp
        });
        verdictCount++;
        emit VerdictPosted(regime, confidence, reasonCode, block.timestamp);

        // Resolve a pending soft-drop breach with this fresh verdict.
        if (pendingActive && !triggered) {
            uint256 ref = pendingRefPrice;
            uint256 price = pendingPrice;
            uint256 dropBps = pendingDropBps;
            pendingActive = false;
            if (regime == REGIME_EXIT) {
                _requestExit(ref, price, dropBps, false, 0);
            } else {
                emit HeldPosition(ref, price, dropBps, 0);
            }
        }
    }

    // ---- Reactive entry point ----

    function react(LogRecord calldata log_) external override onlySystem {
        reactions++;
        (uint256 price,,,) = abi.decode(log_.data, (uint256, uint256, uint256, uint256));
        emit ReactionSeen(price, log_.txHash);

        if (lastPrice == 0) {
            // First observation only establishes the baseline price.
            lastPrice = price;
            return;
        }

        uint256 ref = lastPrice;
        lastPrice = price;

        if (triggered) {
            return;
        }

        if (price >= ref) {
            // Recovery back to/above the pending reference clears the breach.
            if (pendingActive && price >= pendingRefPrice) {
                pendingActive = false;
            }
            return;
        }

        uint256 dropBps = ((ref - price) * 10_000) / ref;

        if (dropBps >= hardFloorBps) {
            pendingActive = false;
            _requestExit(ref, price, dropBps, true, log_.txHash);
        } else if (dropBps >= softThresholdBps) {
            if (verdictCount > 0 && latestVerdict.regime == REGIME_EXIT) {
                pendingActive = false;
                _requestExit(ref, price, dropBps, false, log_.txHash);
            } else if (verdictCount > 0 && latestVerdict.regime == REGIME_HOLD) {
                // The AI has already judged this regime: hold, do not exit.
                pendingActive = false;
                emit HeldPosition(ref, price, dropBps, log_.txHash);
            } else {
                // No verdict yet: park the breach until the agent posts one.
                pendingActive = true;
                pendingRefPrice = ref;
                pendingPrice = price;
                pendingDropBps = dropBps;
                pendingAt = block.timestamp;
                emit DropPending(ref, price, dropBps, log_.txHash);
            }
        }
    }

    // ---- internals ----

    function _requestExit(uint256 ref, uint256 price, uint256 dropBps, bool hard, uint256 originTxHash)
        internal
    {
        address to = recipient;
        require(to != address(0), "recipient not set");
        triggered = true;
        uint256 nonce = callbackNonce++;
        // First payload argument MUST be address(0): the Reactive Network
        // replaces it with this contract's address for recipient auth.
        bytes memory payload = abi.encodeWithSignature("executeExit(address,uint256)", address(0), nonce);
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: BASE_SEPOLIA, recipient: to, gasLimit: CALLBACK_GAS_LIMIT, payload: payload
            })
        );
        emit ExitRequested(ref, price, dropBps, hard, nonce, originTxHash);
    }
}
