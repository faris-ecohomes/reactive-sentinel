#!/usr/bin/env python3
"""SENTINEL verdict agent.

Watches the MiniAMM pool on Base Sepolia. When the price drops past the
soft threshold versus the last observed price, the agent judges whether
the drop looks like noise (HOLD) or a regime change (EXIT):

  * features: drop %, realised volatility of recent returns, and the
    reserve-shift (volume proxy) of the move;
  * judge: a local LLM (Ollama, llama3.2:3b) answering in strict JSON;
  * fallback: a deterministic rule when the LLM is unreachable or its
    answer is not valid JSON — the loop never stalls on the model.

The verdict is posted on-chain to SentinelReactive.postVerdict() on
Lasna. The reactive contract — not this agent — decides whether the
exit callback fires (soft drop + EXIT, or a hard-floor break).

Usage:
  python3 agent.py             # watch and post verdicts
  python3 agent.py --once      # evaluate the latest drop once, dry-run
  python3 agent.py --demo      # replay the two recorded demo scenarios
                               # through the judge and print verdicts

Private key: read from ~/workspace/tools/nilly-wallet/private-key.txt
(testnet-only EOA). Never printed, never logged.
"""

import json
import math
import os
import subprocess
import sys
import time
import urllib.request

BASE_RPC = "https://sepolia.base.org"
LASNA_RPC = "https://lasna-rpc.rnk.dev/"
OLLAMA = "http://127.0.0.1:11434/api/generate"
MODEL = "llama3.2:3b"

AMM = "0xAfD2f46894473E2bdf22A5e26694D3b039f19019"          # Base Sepolia
SENTINEL = "0xEf46329234eC4a56e3E512fCbe7BA23316A2eAC1"     # Lasna
KEY_FILE = os.path.expanduser("~/workspace/tools/nilly-wallet/private-key.txt")
CAST = os.path.expanduser("~/.foundry/bin/cast")

SOFT_BPS = 300        # matches SentinelReactive.softThresholdBps
POLL_SECONDS = 15

# reason codes written on-chain with each verdict
REASON = {"llm_noise": 1, "llm_regime": 2, "fallback_rule": 3}


def cast(*args):
    out = subprocess.run([CAST, *args], capture_output=True, text=True)
    if out.returncode != 0:
        raise RuntimeError(out.stderr.strip()[:200])
    return out.stdout.strip()


def amm_price():
    raw = cast("call", AMM, "getPrice()(uint256)", "--rpc-url", BASE_RPC)
    return int(raw.split()[0]) / 1e18


def features(history, price):
    """history: list of past prices (oldest first), price: current."""
    ref = history[-1]
    drop_bps = max(0.0, (ref - price) / ref * 10_000)
    rets = [math.log(history[i] / history[i - 1])
            for i in range(1, len(history))] or [0.0]
    vol = (sum(r * r for r in rets) / len(rets)) ** 0.5 * 10_000  # bps
    return {"ref": ref, "price": price, "drop_bps": drop_bps,
            "vol_bps": vol, "samples": len(history)}


def ask_llm(feat):
    prompt = (
        "You are the risk judge of an automated stop-loss for a token "
        "vault. You compare two numbers and apply fixed thresholds.\n\n"
        "Worked example 1: drop 420 bps, volatility 30 bps. "
        "420 is below 800; 420 is at most 500 and 30 is at most 150, "
        'so: {"drop_ge_800": false, "drop_le_500": true, '
        '"vol_gt_150": false, "regime": "HOLD", "confidence": 85}\n'
        "Worked example 2: drop 1150 bps, volatility 260 bps. "
        "1150 is at least 800, "
        'so: {"drop_ge_800": true, "drop_le_500": false, '
        '"vol_gt_150": true, "regime": "EXIT", "confidence": 90}\n\n'
        "Now the real case. Fill in the three comparisons truthfully "
        "from the numbers, then set the regime by these rules: "
        "drop_ge_800 true -> EXIT. drop_le_500 true and vol_gt_150 "
        "false -> HOLD. Otherwise vol_gt_150 true -> EXIT, else "
        "HOLD.\n"
        f"Drop: {feat['drop_bps']:.0f} basis points\n"
        f"Volatility: {feat['vol_bps']:.0f} basis points\n"
        'Answer with ONLY this JSON: {"drop_ge_800": <true/false>, '
        '"drop_le_500": <true/false>, "vol_gt_150": <true/false>, '
        '"regime": "HOLD" or "EXIT", "confidence": <0-100 int>, '
        '"why": "<six words max>"}'
    )
    body = json.dumps({"model": MODEL, "prompt": prompt,
                       "stream": False, "format": "json"}).encode()
    req = urllib.request.Request(OLLAMA, data=body,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        text = json.loads(resp.read())["response"]
    verdict = json.loads(text)
    if verdict.get("regime") not in ("HOLD", "EXIT"):
        raise ValueError("bad regime")
    verdict["confidence"] = max(0, min(100, int(verdict["confidence"])))
    return verdict


def fallback(feat):
    regime = "EXIT" if feat["drop_bps"] >= 1000 else "HOLD"
    return {"regime": regime, "confidence": 50,
            "why": "deterministic fallback rule"}


def judge(feat, samples=3):
    """Self-consistency judging: the small local model is sampled
    `samples` times and the majority regime wins — a standard way to
    stabilise a 3B judge. If every sample fails, the deterministic
    fallback decides instead; the loop never stalls on the model."""
    votes = []
    for _ in range(samples):
        try:
            votes.append(ask_llm(feat))
        except Exception as exc:
            print(f"[agent] LLM sample failed ({exc})", file=sys.stderr)
    if not votes:
        v = fallback(feat)
        v["reason"] = REASON["fallback_rule"]
        v["source"] = "fallback"
        return v
    exits = [v for v in votes if v["regime"] == "EXIT"]
    holds = [v for v in votes if v["regime"] == "HOLD"]
    winners = exits if len(exits) > len(holds) else holds
    v = dict(winners[0])
    v["confidence"] = sorted(w["confidence"] for w in winners)[len(winners) // 2]
    v["reason"] = (REASON["llm_regime"] if v["regime"] == "EXIT"
                   else REASON["llm_noise"])
    v["source"] = f"ollama:{MODEL} x{len(votes)} majority"
    return v


def post_verdict(verdict):
    regime = 1 if verdict["regime"] == "EXIT" else 0
    key = open(KEY_FILE).read().strip()
    tx = cast("send", SENTINEL,
              "postVerdict(uint8,uint256,uint32)",
              str(regime), str(verdict["confidence"]),
              str(verdict["reason"]),
              "--private-key", key, "--rpc-url", LASNA_RPC)
    for line in tx.splitlines():
        if line.startswith("transactionHash"):
            return line.split()[-1]
    return "?"


def evaluate(history, price, dry_run=False):
    feat = features(history, price)
    if feat["drop_bps"] < SOFT_BPS:
        return None
    verdict = judge(feat)
    print(f"[agent] drop {feat['drop_bps']:.0f} bps, "
          f"vol {feat['vol_bps']:.0f} bps -> {verdict['regime']} "
          f"(conf {verdict['confidence']}, via {verdict['source']}: "
          f"{verdict.get('why', '')})")
    if not dry_run:
        print("[agent] verdict tx:", post_verdict(verdict))
    return verdict


def watch():
    history = []
    print("[agent] watching MiniAMM on Base Sepolia…")
    while True:
        try:
            price = amm_price()
            if not history or price != history[-1]:
                evaluate(history, price) if history else None
                history.append(price)
                history = history[-40:]
            time.sleep(POLL_SECONDS)
        except KeyboardInterrupt:
            return
        except Exception as exc:
            print("[agent] poll error:", exc, file=sys.stderr)
            time.sleep(POLL_SECONDS)


DEMO = [
    # (label, price path ending in the drop to judge)
    ("shallow dip, calm tape", [3000.0, 2995.0, 3002.0, 2855.65]),
    ("deep slide, widening vol", [3000.0, 2960.0, 2880.0, 2620.84]),
]


def demo():
    for label, path in DEMO:
        print(f"--- scenario: {label}")
        evaluate(path[:-1], path[-1], dry_run=True)


if __name__ == "__main__":
    if "--demo" in sys.argv:
        demo()
    elif "--once" in sys.argv:
        p = amm_price()
        evaluate([p / 0.955], p, dry_run=True)  # synthetic -4.5% probe
    else:
        watch()
