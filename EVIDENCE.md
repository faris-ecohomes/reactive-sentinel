# SENTINEL — Live Evidence (testnet run, 20 Nov 2026)

AI-gated cross-chain stop-loss: a Reactive contract on **Lasna** watches an
AMM pool on **Base Sepolia**. An off-chain AI verdict (HOLD / EXIT) is posted
on-chain; the contract only fires the exit callback when the AI says EXIT
(or when a hard floor breaks). Full loop proven live, both paths.

## Contracts

| Contract | Chain | Address |
|---|---|---|
| MockETH (mETH) | Base Sepolia (84532) | 0xc12666AabE0b848E98f0d15A25CC5894d17D139E |
| MockUSD (mUSD) | Base Sepolia (84532) | 0xeA40AB54661dcD3BC4958452cF5A2254532aE676 |
| MiniAMM | Base Sepolia (84532) | 0xAfD2f46894473E2bdf22A5e26694D3b039f19019 |
| VaultExecutor | Base Sepolia (84532) | 0x5BEea539Fc4afA7959289e18D589A11acd6395CA |
| SentinelReactive | Lasna (5318007) | 0xEf46329234eC4a56e3E512fCbe7BA23316A2eAC1 |

Callback proxy (Base Sepolia): 0x476F44b11F5C942c58f4c8E3d0300E5710743585.
Thresholds: soft drop 3% (AI decides), hard floor 15% (unconditional exit).

## Setup

- Seed liquidity 10 mETH / 30,000 mUSD → price 3,000 mUSD/mETH.
  Tx: 0x23fdd00822b618850c77d79484355c34442be54498e3b29be0c176173d859631
- Vault position opened: 2 mETH. Sentinel's first reaction set its
  baseline price (lastPrice = 3,000).

## Scenario 1 — soft drop, AI says HOLD → position protected

- Sell 0.25 mETH → price 2,855.65 (−4.81%, inside the soft band).
  Tx: 0xe3e3065306b05e7f480731e0a172d9e6a256e510d00319243c9a77679ae9232b
- Sentinel reacted (reactions = 2), breach parked as pending
  (pendingDropBps = 481) awaiting a verdict.
- Verdict HOLD posted (confidence 80):
  Tx: 0x45aeafa314ca685be32f0ae847534311e7b97590e31d54cff3c5cb6a75052d89
- Result: `HeldPosition` emitted, pending cleared, `triggered` stayed
  false, vault position untouched at 2 mETH. The AI veto saved the
  position from a stop-out on a shallow dip.

## Scenario 2 — deeper drop, AI says EXIT → callback exits the vault

- Sell 0.45 mETH → price 2,620.84.
  Tx: 0xd7b32ef11e865a84029b7db7cc76f2863d4f726c0502bf563ea2a87363ddc0f6
- Operational note: delivery of this reaction stalled because the
  Sentinel had accrued 0.0245 lREACT of fee debt against 0.0143 lREACT
  reserves. After a 0.06 lREACT top-up and `coverDebt()`, debt read 0
  and delivery resumed — reserves must stay ahead of reaction fees.
- Verdict EXIT posted (confidence 85):
  Tx: 0x63d88097e2225ec31d3a36af7fbb7dbf313680987bf065b4ef5f7f1ec01c8f3e
- Sell 0.35 mETH → price 2,457.68.
  Tx: 0x9f6958803701dc026366c51a106deeff04895db0860fc780cc57ef61829c3625
- Result: reactions = 4, `triggered` = true, callbackNonce = 1. The
  Base Sepolia callback proxy delivered `executeExit` to VaultExecutor:
  vault position 2 mETH → 0, vault received 4,151.46 mUSD. Final debts:
  0 on both chains.

## Verification

- 21/21 Foundry unit + integration tests pass locally (forge test).
- All state transitions above were read back on-chain with cast
  (pendingActive, verdictCount, triggered, positionBalance, balances).

## Run 2 — re-armed, agent on watch (2026-11-20 ~12:00 WIB)

Setup: `resetTrigger` (Lasna tx
`0x7bbb7c58c090506c1abea84c8ce42eeb4e512f3eb1dc00619ebc155b2905ed28`),
Sentinel topped up with 0.03 lREACT (tx
`0x58f9a3f4b6fc76ed3c22d97b07909df0d65bf634d8f0cd852fb4e3e9cd3a9826`),
fresh vault position of 1.5 mETH opened (Base tx
`0x153b178ca4efb7af2b6b6c2ccf471eef869e664060110475601f03f013535355`).
`agent.py` ran in watch mode (Ollama judge, majority-of-3 sampling).
A 0.02 mETH seed swap set the reference at 1,757.5 (tx
`0x4d799bc892e7843722e06c07fd2445599b3f3c7d7fdf718e070553ff7aa9570b`).

Test move: sell 0.30 mETH (tx
`0x70da290785e9adda6da57cb94022429186577e17542472584a286d8db750ac5b`)
→ price 1,679.6 (−4.7%). Outcome: `triggered=true`,
`callbackNonce=2`, `reactions=7`, vault position 1.5 mETH → 0,
vault MockUSD balance 6,410.67 total, Sentinel debt 0.

**Finding — verdict freshness.** The exit fired within seconds,
faster than the agent's judging cycle: the reaction consumed the
EXIT verdict still stored on-chain from Run 1. The agent's own
fresh verdict (verdict #3, EXIT, reasonCode 2 = llm_regime, posted
~5 minutes after the move) independently agreed with the action —
but a stored verdict should not stay live indefinitely. Fix for the
next iteration: expire verdicts (e.g. ignore a verdict older than
~120 seconds when a breach forms). Recorded here rather than
patched silently: it is exactly the kind of flaw a live run exists
to catch.
