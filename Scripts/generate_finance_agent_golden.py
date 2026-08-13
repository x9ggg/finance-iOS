#!/usr/bin/env python3
"""Generate Finance Agent golden samples from the authoritative Python reference.

The reference is loaded from source instead of copied into this repository.  The
only compatibility adjustment is the documented pullback-pivot behavior needed
to match the mechanically ported FA_desktop Swift implementation.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import types
from pathlib import Path


DEFAULT_REFERENCE = Path(
    "/Users/nineofour/FA_Skill/.claude/skills/"
    "kline-two-stage-analysis/scripts/features.py"
)

PULLBACK_REFERENCE = '''    use_high = bool(highs) and (not lows or highs[0]["seq"] <= lows[0]["seq"])
    if use_high:
        depth = max(0.0, highs[0]["price"] - close)
        pivot_seq = highs[0]["seq"]
    else:
        depth = max(0.0, close - lows[0]["price"])
        pivot_seq = lows[0]["seq"]
'''

PULLBACK_SWIFT_COMPATIBLE = '''    use_high = bool(highs) and (not lows or highs[-1]["seq"] >= lows[-1]["seq"])
    if use_high:
        depth = max(0.0, highs[-1]["price"] - close)
        pivot_seq = highs[-1]["seq"]
    else:
        depth = max(0.0, close - lows[-1]["price"])
        pivot_seq = lows[-1]["seq"]
'''


def load_reference(path: Path) -> tuple[types.ModuleType, str]:
    source = path.read_text(encoding="utf-8")
    if source.count(PULLBACK_REFERENCE) != 1:
        raise RuntimeError(
            "authoritative pullback implementation changed; review compatibility patch"
        )
    compatible_source = source.replace(
        PULLBACK_REFERENCE, PULLBACK_SWIFT_COMPATIBLE, 1
    )
    module = types.ModuleType("finance_agent_authoritative_features")
    module.__file__ = str(path)
    exec(compile(compatible_source, str(path), "exec"), module.__dict__)
    return module, hashlib.sha256(source.encode("utf-8")).hexdigest()


def row(index: int, values: tuple[float, float, float, float], volume: float) -> dict:
    open_price, high, low, close = values
    return {
        "ts_open": 1_700_000_000_000 + index * 86_400_000,
        "open": open_price,
        "high": high,
        "low": low,
        "close": close,
        "volume": volume,
    }


def geometry_boundaries() -> list[dict]:
    bars = []
    for index in range(44):
        close = 80.0 + index * 0.25 + math.sin(index * 0.7) * 1.4
        open_price = close + (0.55 if index % 2 == 0 else -0.45)
        high = max(open_price, close) + 0.8 + (index % 3) * 0.1
        low = min(open_price, close) - 0.7 - (index % 4) * 0.08
        bars.append(row(index, (open_price, high, low, close), 1_000 + index * 13))

    boundary_values = [
        (102.0, 110.0, 100.0, 108.0),
        (102.0, 109.0, 101.0, 108.0),
        (103.0, 108.0, 102.0, 107.0),
        (110.0, 111.0, 99.0, 100.0),
        (101.0, 110.0, 100.0, 109.0),
        (100.0, 110.5, 99.5, 110.0),
        (101.0, 109.5, 100.5, 109.0),
        (112.0, 112.0, 112.0, 112.0),
    ]
    offset = len(bars)
    bars.extend(
        row(offset + index, values, 2_000 + index * 17)
        for index, values in enumerate(boundary_values)
    )
    return bars


def net_two_bull() -> list[dict]:
    bars = []
    for index in range(48):
        close = 80.0 + index * 0.14 + math.sin(index * 0.7) * 1.2
        open_price = close + (0.45 if index % 2 == 0 else -0.35)
        high = max(open_price, close) + 0.65 + (index % 3) * 0.08
        low = min(open_price, close) - 0.62 - (index % 4) * 0.07
        bars.append(row(index, (open_price, high, low, close), 900 + index * 11))
    return bars


def net_one_neutral(*, bullish: bool) -> list[dict]:
    bars = [row(index, (100.0, 101.0, 99.0, 100.0), 1_000 + index) for index in range(24)]
    directional = (
        (99.2, 101.2, 98.8, 100.8)
        if bullish
        else (100.8, 101.2, 98.8, 99.2)
    )
    for index in (18, 23):
        bars[index] = row(index, directional, 1_000 + index)
    return bars


def neutral_flat() -> list[dict]:
    return [row(index, (100.0, 100.0, 100.0, 100.0), 0.0) for index in range(24)]


def json_safe(value):
    if isinstance(value, float) and (math.isnan(value) or math.isinf(value)):
        return None
    if isinstance(value, dict):
        return {key: json_safe(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [json_safe(item) for item in value]
    return value


def generate(reference_path: Path) -> dict:
    reference, source_hash = load_reference(reference_path)
    cases = []
    for name, bars in (
        ("geometry_boundaries", geometry_boundaries()),
        ("net_two_bull", net_two_bull()),
        ("net_one_bull_neutral", net_one_neutral(bullish=True)),
        ("net_one_bear_neutral", net_one_neutral(bullish=False)),
        ("neutral_flat", neutral_flat()),
    ):
        result = reference.analyze_bars(bars)
        cases.append(
            {
                "name": name,
                "bars": result["bars"],
                "expected": {
                    "indicators": result["indicators"],
                    "geometry": result["geometry"],
                    "market_features": result["market_features"],
                    "gate_nodes": result["gate_nodes"],
                    "program_direction": result["program_direction"],
                    "program_features": result["program_features"],
                },
            }
        )
    return json_safe(
        {
            "schema_version": 1,
            "reference": {
                "path": str(reference_path),
                "sha256": source_hash,
                "pullback_compatibility": (
                    "Authoritative reference defaults to the newest pivot ([0], <=). "
                    "Golden generation uses the documented FA_desktop Swift behavior: "
                    "oldest pivot ([-1], >=); Core logic remains unchanged."
                ),
            },
            "cases": cases,
        }
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference-script", type=Path, default=DEFAULT_REFERENCE)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    payload = generate(args.reference_script.resolve())
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
