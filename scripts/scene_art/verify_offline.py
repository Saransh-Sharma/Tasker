"""Compare synthetic MLX timing rows. Keep only timing fields from opted-in Debug runs."""
import argparse
import json
import math
from pathlib import Path
from statistics import median


def split(rows):
    if not isinstance(rows, list) or len(rows) < 6 or len(rows) % 2:
        raise ValueError("Need at least three complete first/repeat pairs")
    samples = {"first": [], "repeat": []}
    for index, row in enumerate(rows):
        if not isinstance(row, dict) or not isinstance(row.get("model_name"), str) or not row["model_name"]:
            raise ValueError("Missing model")
        repeat = index % 2 == 1
        if row["model_name"] != rows[0]["model_name"] or row.get("warm_repeat") != str(repeat).lower():
            raise ValueError("Model changed or first/repeat order is invalid")
        preparation = float(row["model_prepare_ms"])
        if not math.isfinite(preparation) or preparation < 0:
            raise ValueError("Invalid model preparation time")
        latency = int(row["first_token_ms"])
        rate = float(row["end_to_end_tokens_per_second"])
        if min(latency, int(row["generation_tokens"])) <= 0 or not math.isfinite(rate) or rate <= 0:
            raise ValueError("Missing or invalid timing")
        samples["repeat" if repeat else "first"].append((latency, rate, preparation))
    return samples


def compare(before, after):
    base, new = split(before), split(after)
    if len(before) != len(after) or before[0]["model_name"] != after[0]["model_name"]:
        raise ValueError("Unmatched models or trial counts")
    result = {}
    for phase in base:
        latency, rate, preparation = map(median, zip(*base[phase]))
        next_latency, next_rate, next_preparation = map(median, zip(*new[phase]))
        result[phase] = dict(pairs=len(base[phase]),
                             modelPrepareMs=[preparation, next_preparation],
                             firstTokenMs=[latency, next_latency],
                             tokensPerSecond=[rate, next_rate],
                             passed=next_latency <= latency * 1.05 and next_rate >= rate * .95)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    args = parser.parse_args()
    try:
        report = compare(json.loads(args.before.read_text()), json.loads(args.after.read_text()))
    except (ValueError, TypeError, KeyError, OverflowError, OSError) as error:
        parser.error(str(error))
    print(json.dumps(report, indent=2))
    raise SystemExit(0 if all(row["passed"] for row in report.values()) else 1)
