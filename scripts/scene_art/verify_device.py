"""Read anonymous Debug preview receipts copied locally. Never contacts a device."""
import argparse
import json
import math
from pathlib import Path

from scene_timing import delay_bins, peak_deltas, peak_intervals, peak_trace


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_receipt(path, started, pid):
    fields = path.read_text().split()
    require(len(fields) >= 4 and math.isfinite(float(fields[-1])) and float(fields[-1]) >= started,
            f"Stale or missing {path.name}")
    pairs = [part.split("=", 1) for part in fields if "=" in part]
    info = dict(pairs)
    require(len(info) == len(pairs) and "interrupted" not in info, f"Ambiguous or interrupted {path.name}")
    require(info.get("pid") == str(pid) and info.get("launch"), f"Wrong launch in {path.name}")
    return fields, info


def full_size(viewport, scale):
    w, h = map(float, viewport.split("x"))
    require(all(math.isfinite(n) for n in (w, h, scale)) and w > 1 and h > 1 and scale > 0, "Invalid viewport")
    factor = min(scale / 2, math.sqrt(800_000 / (w * h)))
    width, height = (math.floor(n * factor + .5) for n in (w, h))
    if width * height > 800_000:
        width, height = (math.floor(n * factor) for n in (w, h))
    return f"{width}x{height}"


def inspect_sample(folder, scene, asset, started, pid):
    """Summarize matched receipts, retaining failed gates without exporting identifiers."""
    require(math.isfinite(started) and started > 0 and pid > 0, "Invalid launch")
    require(scene in {"home", "eva"} and asset in {
        f"Celestial{phase}Background" for phase in ("Dawn", "Morning", "Midday", "GoldenHour", "Twilight", "Night")
    }, "Unknown target")

    def read(kind):
        return read_receipt(folder / f"LifeBoard-{kind}.txt", started, pid)

    fields, frame = read("frames")
    path, rendering = read("rendering")
    glass_fields, glass = read("glass")
    require(frame["launch"] == rendering["launch"] == glass["launch"], "Mixed launches")
    require(frame.get("session") and frame.get("scene") == scene, "Wrong scenic surface")
    require(path[:4] == [asset, scene, "enhanced3D", "metal"], "Wrong active rendering path")
    require(glass_fields[:2] == ["Liquid", "Glass"] and glass.get("scene") == scene, "Missing target glass")
    elapsed = float(frame["elapsed"])
    marker = int(frame.get("marker", 0))
    require(marker in (12, 21, 65, 90) and marker <= elapsed <= float(fields[-1]) - started + 1,
            "Missing or implausible milestone")
    seconds = marker - 7
    require(frame["dark"] in ("true", "false"), "Invalid appearance")
    require(frame.get("source") == "drawable", "Only hardware presentation timestamps qualify")
    require(fields[0] == asset and fields[1] == full_size(frame["viewport"], float(frame["scale"])),
            "Wrong asset or drawable dimensions")
    require(frame["quality"] == "full" and int(frame["changes"]) == 0 and int(frame["reducedFrames"]) == 0,
            "Detail changed during the run")
    require(frame["lowPower"] == "false" and int(frame["thermal"]) in (0, 1), "Constrained run")
    count = int(frame["idleFrames"])
    bins = [int(n) for n in frame["fiveSecondCounts"].split(",")]
    require(int(frame["idleSeconds"]) == seconds and len(bins) == seconds // 5
            and 0 <= count - sum(bins) <= 120 * (seconds % 5), "Incomplete five-second windows")
    require(0 <= min(bins) and max(bins) <= 600, "Invalid presentation counts")
    require(int(frame["frames"]) >= count, "More presentations than completed frames")
    require(0 < float(frame["gapP95ms"]) <= float(frame["maxGapMs"]), "Invalid presentation gaps")
    failures = []
    if marker != 90:
        failures.append("Missing 90-second milestone")
    if min(bins) < 100 or count < seconds * 20:
        failures.append("Cadence missed")
    if float(frame["maxGapMs"]) > 100:
        failures.append("Presentation gap missed")
    result = dict(source="drawable", scene=scene, asset=asset, size=fields[1], viewport=frame["viewport"],
                  dark=frame["dark"] == "true", marker=marker, seconds=seconds, frames=count,
                  fps=round(count / seconds, 2), fiveSecondCounts=bins, worstFiveSecondFPS=min(bins) / 5,
                  failures=failures)
    if "refreshedPoses" in frame:
        result["refreshedPoses"] = int(frame["refreshedPoses"])
        require(0 <= result["refreshedPoses"] <= int(frame["skippedBusy"]), "Invalid pose count")
    if delays := delay_bins(frame):
        result["completionDelaysOver45ms"] = delays
    if trace := peak_trace(frame):
        result["peakUs"] = trace
        result["peakIntervalsUs"] = peak_intervals(trace)
        result["peakDeltasUs"] = peak_deltas(trace, frame["source"])
    for key in ("gpuP95ms", "cpuPercent", "maxDrawableMs", "gapP95ms", "maxGapMs"):
        value = float(frame[key])
        require(math.isfinite(value) and value >= 0, f"Invalid {key}")
        result[key] = value
    for key in ("skippedBusy", "reducedFrames", "thermal"):
        result[key] = int(frame[key])
        require(result[key] >= 0, f"Invalid {key}")
    return result


def validate(folder, scene, asset, started, pid):
    result = inspect_sample(folder, scene, asset, started, pid)
    require(not result["failures"], ", ".join(result["failures"]))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--scene", choices=["home", "eva"], required=True)
    parser.add_argument("--asset", required=True)
    parser.add_argument("--started", type=float, required=True, help="Unix time just before the observed launch")
    parser.add_argument("--pid", type=int, required=True, help="Current app process identifier")
    args = parser.parse_args()
    try:
        result = inspect_sample(args.folder, args.scene, args.asset, args.started, args.pid)
    except (OSError, KeyError, ValueError, OverflowError) as error:
        raise SystemExit(f"Invalid device receipts ({error})") from None
    print(json.dumps(result, indent=2))
    if result["failures"]:
        raise SystemExit(", ".join(result["failures"]))
