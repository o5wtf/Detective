#!/usr/bin/env python3
"""Run the fixed DeepSeek scenarios with a mock transport and isolated saves."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

if len(sys.argv) != 2:
    raise SystemExit("Usage: python3 tools/deepseek_stage_probe.py OUTPUT.json")
output = Path(sys.argv[1]).resolve()
repo = Path(__file__).resolve().parents[1]
scenarios = (
    "no_candidates", "judge_rejects_match", "judge_invalid", "judge_layer",
    "judge_show", "verbatim", "long_memory", "voice_final",
)
rows = []
for fixture in ("cold", "warm"):
    for scenario in scenarios:
        with tempfile.TemporaryDirectory(prefix="detective-deepseek-probe-", dir="/tmp") as profile:
            blocked = {"DEEPSEEK_API_KEY", "GEMINI_API_KEY", "INWORLD_US_API_KEY", "INWORLD_API_KEY", "INWORLD_STT_API_KEY"}
            env = {key: value for key, value in os.environ.items() if key not in blocked}
            env.update({f"XDG_{kind}_HOME": profile for kind in ("DATA", "CONFIG", "CACHE")})
            report = Path(profile) / "result.json"
            subprocess.run(
                ["godot", "--headless", "--path", str(repo), "-s",
                 "res://tests/manual/deepseek_stage_probe.gd", "--", str(report), scenario, fixture],
                env=env, check=True, timeout=20,
            )
            rows.append(json.loads(report.read_text()))
output.write_text(json.dumps(rows, ensure_ascii=False, indent=2))
