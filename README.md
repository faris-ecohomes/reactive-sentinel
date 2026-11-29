# Sentinel — an AI-gated cross-chain stop-loss

**Reactive Omni Buildathon · Every Second Counts + Reactive Meets AI**

A price crash does not wait for a human to wake up — but a blind
stop-loss also sells every harmless dip. Sentinel splits the job:

- a **Reactive contract on Lasna** watches an AMM pool on
  **Base Sepolia** tick by tick and never sleeps;
- a local **AI agent** (Ollama, llama3.2:3b) judges each breach —
  noise or regime change — and posts its verdict on-chain;
- the Reactive contract fires the exit callback **only** when the AI
  says EXIT, or when a hard floor (−15%) breaks with no debate;
- a vault executor on Base Sepolia performs the exit, and only from
  the Reactive Network callback proxy.

Soft band: −3% (below it, nothing happens). Hard floor: −15%
(circuit breaker, no AI needed). Between them, the AI decides.

## How it works

```
MiniAMM (Base Sepolia)                SentinelReactive (Lasna)
  PriceUpdated event  ──subscribe──▶  reaction: compute drop vs ref
                                          │ soft breach, no verdict
                                          ▼
                                      pending breach state
AI agent (off-chain, Ollama)              │
  reads prices, judges noise vs           │ postVerdict(EXIT/HOLD,
  regime, self-consistency vote x3  ──────┘ confidence, reasonCode)
                                          │ EXIT (or hard floor)
                                          ▼ SYSTEM.requestCallback
VaultExecutor (Base Sepolia)
  verifies proxy + reactive address + sequential nonce
  → executeExit(): position sold into the pool, proceeds held
```

The AI is not decoration: a soft breach with a HOLD verdict emits
`HeldPosition` and the vault keeps its position — proven live
(see EVIDENCE.md). A soft breach with no verdict stays pending;
the next verdict decides it.

## Contracts (all testnet, verified live 2026-11-20)

| Contract | Chain | Address |
|---|---|---|
| MiniAMM | Base Sepolia (84532) | `0xAfD2f46894473E2bdf22A5e26694D3b039f19019` |
| MockETH / MockUSD | Base Sepolia | `0xc12666AabE0b848E98f0d15A25CC5894d17D139E` / `0xeA40AB54661dcD3BC4958452cF5A2254532aE676` |
| VaultExecutor | Base Sepolia | `0x5BEea539Fc4afA7959289e18D589A11acd6395CA` |
| SentinelReactive | Lasna (5318007) | `0xEf46329234eC4a56e3E512fCbe7BA23316A2eAC1` |

Full transaction hashes for both live scenarios (HOLD and EXIT) are
in **EVIDENCE.md**.

## Run it

```bash
forge build && forge test        # 21 tests, incl. the full loop locally
python3 agent.py --demo          # judge two canned scenarios, no chain
python3 agent.py --once          # dry-run against the live pool state
python3 agent.py                 # watch mode: judges real breaches
```

The agent needs `cast` (Foundry) and a local Ollama with
`llama3.2:3b`. If the model is unreachable it falls back to a
deterministic rule — the stop-loss never stalls waiting for the AI.

## Operational notes (learned live, not from docs)

- A reactive contract with unpaid fee debt stops receiving events.
  Keep its lREACT reserve well above per-reaction cost (~0.01 lREACT
  per reaction in our runs) and call `coverDebt()` promptly.
- Lasna gas estimation underestimates large deployments
  (EIP-7623 floor-data gas); deploy with an explicit generous
  `--gas-limit`.
- The callback payload's first argument must be `address(0)`; the
  destination-side guard (proxy + reactive address + nonce) lives in
  `VaultExecutor`.

## Layout

- `src/` — MiniAMM, mock tokens, VaultExecutor, SentinelReactive
- `test/` — unit + full-loop integration tests
- `agent.py` — the AI judge (Ollama, self-consistency majority vote)
- `EVIDENCE.md` — the live-run proof, tx by tx
