#!/usr/bin/env python3
"""Prepare a blind Russian TTS-2 A/B pilot. Synthesis is explicitly opt-in."""

import argparse
import base64
import csv
import json
import os
from pathlib import Path
import random
import subprocess
import tempfile
import time
import urllib.request
import wave


ROOT = Path(__file__).resolve().parents[1]
URL = "https://api.inworld.ai/tts/v1/voice:stream"
STRESS = "\u0301"
PILOT_PAIRS = (
    ("Nikolai-lock", "Nikolai", "homographs"),
    ("Nikolai-castle", "Nikolai", "homographs"),
    ("Nikolai-control_1", "Nikolai", "control"),
    ("Svetlana-control_2", "Svetlana", "control"),
)
MAX_REQUESTS = 8


def load_plan():
    with tempfile.TemporaryDirectory(prefix="detective-pronunciation-") as temp:
        env = {k: v for k, v in os.environ.items()
               if k not in {"DEEPSEEK_API_KEY", "INWORLD_US_API_KEY", "INWORLD_STT_API_KEY",
                            "INWORLD_API_KEY", "DETECTIVE_PRONUNCIATION_TEST_KEY"}}
        env.update({f"XDG_{kind}_HOME": temp for kind in ("DATA", "CONFIG", "CACHE")})
        output = Path(temp) / "plan.json"
        subprocess.run(
            ["godot", "--headless", "--path", str(ROOT), "-s",
             "res://tests/manual/pronunciation_probe.gd", "--", str(output)],
            env=env, check=True,
        )
        return json.loads(output.read_text())


def validate(plan):
    trials = plan["trials"]
    if plan["url"] != URL or len(trials) != 40:
        raise ValueError("Unexpected endpoint or trial count")
    voices = {"Nikolai", "Svetlana", "Arkady", "Tamara"}
    for trial in trials:
        plain, acute = trial["plain"], trial["acute"]
        if (plain["text"] == acute["text"] or STRESS in plain["text"]
                or acute["text"].replace(STRESS, "") != plain["text"]
                or trial["target"].replace(STRESS, "") != trial["plain_text"]):
            raise ValueError("Variants must differ only by combining acute accents")
        if ({k: v for k, v in plain.items() if k != "text"}
                != {k: v for k, v in acute.items() if k != "text"}):
            raise ValueError("Variants have different synthesis settings")
        if (plain["modelId"] != "inworld-tts-2" or plain["language"] != "ru"
                or plain["applyTextNormalization"] != "ON" or "synthesisContext" in plain
                or plain["voiceId"] not in voices or plain["audioConfig"]["audioEncoding"] != "PCM"
                or plain["audioConfig"]["sampleRateHertz"] != 24000):
            raise ValueError("Settings differ from the pilot contract")
    if any(sum(t["plain"]["voiceId"] == voice for t in trials) != 10 for voice in voices):
        raise ValueError("Each voice needs ten trials")


def select_pilot(plan):
    validate(plan)
    indexed = {trial["id"]: trial for trial in plan["trials"]}
    if len(indexed) != len(plan["trials"]):
        raise ValueError("Duplicate trial ID in manifest")
    trials = []
    for trial_id, voice, group in PILOT_PAIRS:
        trial = indexed.get(trial_id)
        if trial is None or trial["plain"]["voiceId"] != voice or trial["group"] != group:
            raise ValueError(f"Missing or mismatched pilot trial: {trial_id}")
        trials.append(trial)
    if len(trials) * 2 != MAX_REQUESTS:
        raise ValueError("Pilot must contain exactly eight requests")
    return {"url": plan["url"], "trials": trials}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def synthesize(payload, key, path):
    request = urllib.request.Request(
        URL, data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Authorization": f"Basic {key}", "Content-Type": "application/json"},
    )
    started = time.monotonic()
    pcm, first = bytearray(), None
    with urllib.request.build_opener(NoRedirect()).open(request, timeout=20) as response:
        for line in response:
            if not line.strip():
                continue
            frame = json.loads(line)
            if "error" in frame:
                raise ValueError("TTS returned an error frame")
            chunk = base64.b64decode(frame.get("result", {}).get("audioContent", ""), validate=True)
            if chunk and first is None:
                if chunk.startswith(b"RIFF"):
                    chunk = chunk[44:]
                if chunk:
                    first = (time.monotonic() - started) * 1000
            pcm.extend(chunk)
    if not pcm or len(pcm) % 2:
        raise ValueError("TTS returned invalid PCM")
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, 24000, 0, "NONE", "not compressed"))
        out.writeframes(pcm)
    return round(first, 1)


def prepare(output, live):
    key = os.environ.get("DETECTIVE_PRONUNCIATION_TEST_KEY", "").strip() if live else ""
    if live and not key:
        raise SystemExit("Set DETECTIVE_PRONUNCIATION_TEST_KEY to an authorized test credential.")
    plan = select_pilot(load_plan())
    output.mkdir(parents=True)
    blind = output / "listen"
    blind.mkdir()
    private = output / "operator"
    private.mkdir(mode=0o700)
    trials = plan["trials"]
    reference = {}
    rng = random.SystemRandom()
    rng.shuffle(trials)
    with (blind / "scores.csv").open("w", newline="", encoding="utf-8") as sheet:
        writer = csv.writer(sheet)
        writer.writerow(["pair", "phrase", "target", "A_stress_errors", "B_stress_errors",
                         "A_artifacts_or_prosody_regressions", "B_artifacts_or_prosody_regressions", "notes"])
        for index, trial in enumerate(trials, 1):
            pair = f"{index:02}"
            writer.writerow([pair, trial["plain_text"], trial["target"], "", "", "", "", ""])
            order = ["plain", "acute"]
            rng.shuffle(order)
            reference[pair] = {"id": trial["id"], "group": trial["group"], "A": order[0], "B": order[1]}
    (private / "plan.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
    (private / "mapping.json").write_text(json.dumps(reference, indent=2), encoding="utf-8")
    print("Prepared four allowlisted pairs. Share listen/ only.")
    if not live:
        print("Offline preparation: no synthesis requested.")
        return
    indexed = {t["id"]: t for t in trials}
    with (private / "timings.csv").open("w", newline="", encoding="utf-8") as stats:
        writer = csv.writer(stats)
        writer.writerow(["pair", "clip", "first_pcm_ms", "status"])
        for pair, trial in reference.items():
            for clip in ("A", "B"):
                try:
                    latency = synthesize(indexed[trial["id"]][trial[clip]], key, blind / f"{pair}-{clip}.wav")
                except (OSError, ValueError) as error:
                    writer.writerow([pair, clip, "", type(error).__name__])
                    raise SystemExit(f"Probe stopped on {pair}-{clip}: {type(error).__name__}.") from None
                writer.writerow([pair, clip, latency, "ok"])
    print("Rendered eight clips. Unblind only after scoring.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New output directory")
    parser.add_argument("--synthesize", action="store_true", help="Run the four allowlisted pairs with an authorized test key (max eight requests)")
    args = parser.parse_args()
    prepare(args.output.resolve(), args.synthesize)
