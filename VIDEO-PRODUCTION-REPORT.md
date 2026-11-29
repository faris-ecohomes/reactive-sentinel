# Sentinel — Demo Video Production Report

**Output:** `~/workspace/reactive-sentinel/project/demo-video.mp4`
**Produced:** 22 Nov 2026 (WIB), draft production only — no upload, no
submission, no on-chain transactions were made for this video.

## Specs

| | |
|---|---|
| Duration | 172.0 s (2:52) — under the 3:00 limit |
| Resolution | 1280×720 (720p), 25 fps |
| Codec | H.264, yuv420p, faststart — plays on phones |
| Size | 2,030,985 bytes (~1.94 MiB) |
| Audio | None — narration is burned-in captions (per script: safer than TTS) |

## Segments (final timeline)

| Time | Segment | Content |
|---|---|---|
| 0:00–0:12 | Title card | "SENTINEL — an AI-gated cross-chain stop-loss", Lasna × Base Sepolia |
| 0:12–0:40 | Problem + architecture card | WATCH / JUDGE / ACT split, −3% soft band, −15% hard floor, flow diagram from README |
| 0:40–0:45 | Mini card | "Run 1 · Scenario 1 — HOLD" |
| 0:45–1:07 | Terminal (asciinema) | `agent.py` judge replaying run 1's dip (−4.81%): verdict **HOLD** (majority-of-3, Ollama llama3.2:3b); EVIDENCE comment lines show the real run-1 HOLD verdict tx |
| 1:07–1:22 | Proof card — HOLD | Swap tx + HOLD verdict tx (full hashes), pendingDropBps 481, HeldPosition result, vault kept 2 mETH |
| 1:22–1:27 | Mini card | "Run 1 · Scenario 2 — EXIT" |
| 1:27–1:49 | Terminal (asciinema) | Judge replaying the deep slide: verdict **EXIT**; EVIDENCE lines show the real run-1 EXIT verdict tx + callback result |
| 1:49–2:04 | Proof card — EXIT | Both swap txs + EXIT verdict tx (full hashes), reactions 4, callbackNonce 1, vault 2 mETH → 0, 4,151.46 mUSD received |
| 2:04–2:34 | Terminal (asciinema) | **Live read-only `cast call` state reads** (see below) + run-2 verdict-TTL finding as closing comments |
| 2:34–2:52 | End card | All 5 contract addresses (full), EVIDENCE.md pointer, 21/21 tests, buildathon credit |

12 burned-in captions carry the narration, timed to the segments above.

## Tools

- asciinema 2.4.0 (installed in a workspace venv — system had none)
- agg 1.5.0 (asciinema → GIF renderer, user-space binary in the build dir)
- ffmpeg 8.1.2 (segment assembly, caption burn-in)
- PIL / Pillow (title, architecture, proof and end cards)
- Foundry cast 1.9.0 — **read-only `cast call` only**

## Numbers: live vs EVIDENCE.md

**Read live on-chain during production (22 Nov 2026)** — full log in
`demo-video-build/live-state-2026-11-22.txt`, and the state segment of
the video is a real recording of these calls:

- MiniAMM `getPrice()` = 1,358.28 (post-run-2 state; Sentinel `lastPrice` agrees)
- VaultExecutor `positionBalance()` = 0 · `exitCount()` = 2 ·
  `lastExitAmountIn()` = 1.5 mETH · `lastExitAmountOut()` = 2,259.20 mUSD ·
  MockUSD `balanceOf(vault)` = **6,410.67** (matches EVIDENCE run-2 total exactly)
- SentinelReactive `reactions()` = 7 · `triggered()` = true ·
  `callbackNonce()` = 2 · `verdictCount()` = 3 · `pendingActive()` = false ·
  `debt()` = 0 · `reserves()` = 0.0041089 lREACT

**From EVIDENCE.md (live runs, 20 Nov 2026)** — everything on the proof
cards and in captions about run 1 / run 2: prices 3,000 → 2,855.65 →
2,620.84 → 2,457.68, HOLD conf 80, EXIT conf 85, 4,151.46 mUSD,
pendingDropBps 481, and all tx hashes (shown in full).

**Judge outputs in the terminal clips** are genuine fresh dry-run
judgements recorded during production: HOLD conf 80 (coincidentally
equal to run 1's on-chain confidence) and EXIT conf 95. Captions never
present the replay numbers as the run-1 numbers; run-1 facts are
labeled "On-chain record (EVIDENCE.md)" on screen.

## Deviations from VIDEO-SCRIPT.md (and why)

1. **No explorer screenshots.** The script suggested lasna.reactscan /
   basescan shots; this environment has no browser capture, so the full
   tx hashes are shown on proof cards and in the terminal instead —
   independently verifiable on the explorers by hash.
2. **Demo scenarios recorded separately.** `agent.py --demo` runs both
   scenarios in one pass; for editing, each scenario was replayed via a
   small driver calling the *same* `agent.evaluate(..., dry_run=True)`
   code path on the *same* `agent.DEMO` price paths (which are run 1's
   real prices). No chain writes — dry-run never calls postVerdict.
3. **Segment timings tightened** (title 12 s vs 15 s, etc.) to land at
   2:52 total; structure and order are unchanged.
4. **No repo URL on the end card.** No public repo URL exists in
   README/EVIDENCE, so the card points to EVIDENCE.md rather than
   inventing a link.
5. **No voiceover** (script marks it optional; captions carry the text).
6. The state segment shows today's post-run state (price 1,358.28),
   captioned as "state read live today" — not conflated with run prices.

## Safety compliance

- Read-only throughout: `cast call` and a dry-run agent replay only.
  Zero transactions sent; no gas spent.
- The private-key file in `~/workspace/tools/nilly-wallet/` was never
  opened or needed.
- Every number/hash on screen traces to EVIDENCE.md or to the logged
  live query run — nothing invented.

## Status

**Video file is finished and QA-checked frame-by-frame** (title,
architecture, both terminal segments, both proof cards, state segment,
end card all visually verified). Remaining before it can be used —
outside this task's scope: a hosting decision (per the script: YouTube
likely needs Faris's account, or a public file link attached to the
DoraHacks submission).

Build artifacts: `demo-video-build/` (cast files, GIFs, cards, segment
MP4s, session scripts, caption files, `live-state-2026-11-22.txt`,
`make_cards.py`, `burn_captions.py`).
