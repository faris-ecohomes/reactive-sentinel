# Sentinel demo video — script & shot list (< 3:00)

Goal: show the full loop live — watch, judge, hold, exit — with the
tx hashes from EVIDENCE.md on screen. Record as terminal capture
(asciinema) + title/end cards; narration as burned-in captions
(safer than TTS for technical terms), optional voiceover later.

## Structure

**0:00–0:15 — Title card**
"SENTINEL — an AI-gated cross-chain stop-loss. Reactive Network
(Lasna) × Base Sepolia. Every Second Counts."

**0:15–0:45 — The problem + architecture (diagram card)**
Blind stop-losses sell every dip; humans are too slow for crashes.
Sentinel splits the job: a Reactive contract watches the pool, an
AI agent judges noise vs regime change, the contract exits only on
EXIT — or on a hard −15% floor.

**0:45–1:30 — Live run 1, HOLD (terminal + explorer)**
- `cast` reads: pool seeded at 3,000; vault holds 2 mETH.
- Swap −4.8% → Sentinel parks a pending breach.
- `agent.py` verdict appears: HOLD (majority-of-3, Ollama).
- On-chain: `HeldPosition` event; vault still holds 2 mETH.
- Caption: "The AI said noise. The vault stayed in."

**1:30–2:15 — Live run 1, EXIT (terminal + explorer)**
- Deeper swap → price 2,457 (−18% from reference).
- Verdict: EXIT, confidence 85.
- Callback fires Lasna → Base; vault position 2 mETH → 0;
  4,151.46 mUSD received; debt 0 on both sides.
- Caption: "Verdict on-chain. Exit executed cross-chain, no human."

**2:15–2:40 — Run 2 + the honest bug (caption over EVIDENCE.md)**
Run 2 re-armed with the agent on watch — and exposed a real flaw:
a stored verdict never expired, so the exit consumed run 1's
verdict. Documented in EVIDENCE.md with the fix (verdict TTL).
Caption: "Live runs catch what tests don't. That's the point."

**2:40–3:00 — End card**
Contract addresses (Base + Lasna), repo link, "Built for Reactive
Omni Buildathon — Every Second Counts / Reactive Meets AI."

## Production notes
- Terminal footage: re-run `agent.py --demo` and the read-only
  `cast call` state reads against the live contracts (no new
  transactions needed; the state on-chain is the post-run state).
- Explorer shots: lasna.reactscan.net + sepolia.basescan.org pages
  for the tx hashes in EVIDENCE.md.
- Hosting: UNDECIDED — YouTube upload likely needs Faris's account;
  fallback: attach the MP4 to the DoraHacks submission if the form
  accepts file links (e.g. a public file link).
