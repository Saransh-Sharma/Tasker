"""Read anonymous Debug preview receipts copied locally. Never contacts a device."""
import argparse
import json
import math
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_receipt(path, started, pid):
    fields = path.read_text().split()
    require(len(fields) >= 4 and math.isfinite(float(fields[-1])) and float(fields[-1]) >= started,
            f"Stale or missing {path.name}")
    info = dict(part.split("=", 1) for part in fields if "=" in part)
    require(info.get("pid") == str(pid) and info.get("launch"), f"Wrong launch in {path.name}")
    return fields, info


def full_size(viewport, scale):
    w, h = map(float, viewport.split("x"))
    require(w > 1 and h > 1 and scale > 0, "Invalid viewport")
    factor = min(scale / 2, math.sqrt(800_000 / (w * h)))
    width, height = (math.floor(n * factor + .5) for n in (w, h))
    if width * height > 800_000:
        width, height = (math.floor(n * factor) for n in (w, h))
    return f"{width}x{height}"


def validate(folder, scene, asset, started, pid):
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
    require(frame.get("marker") == "90" and 90 <= elapsed <= float(fields[-1]) - started + 1,
            "Missing or implausible 90-second milestone")
    require(frame["dark"] in ("true", "false"), "Invalid appearance")
    require(frame.get("source") == "drawable", "Only hardware presentation timestamps qualify")
    require(fields[0] == asset and fields[1] == full_size(frame["viewport"], float(frame["scale"])),
            "Wrong asset or drawable dimensions")
    require(frame["quality"] == "full" and int(frame["changes"]) == 0 and int(frame["reducedFrames"]) == 0,
            "Detail changed during the run")
    require(frame["lowPower"] == "false" and int(frame["thermal"]) in (0, 1), "Constrained run")
    count = int(frame["idleFrames"])
    bins = [int(n) for n in frame["fiveSecondCounts"].split(",")]
    require(int(frame["idleSeconds"]) == 83 and len(bins) == 16 and 0 <= count - sum(bins) <= 360,
            "Incomplete five-second windows")
    require(min(bins) >= 100 and max(bins) <= 600 and 20 <= count / 83 <= 120, "Cadence missed")
    require(int(frame["frames"]) >= count, "More presentations than completed frames")
    require(0 < float(frame["gapP95ms"]) <= float(frame["maxGapMs"]) <= 100, "Presentation gap missed")
    result = dict(source="drawable", scene=scene, asset=asset, size=fields[1], viewport=frame["viewport"],
                  dark=frame["dark"] == "true", seconds=83, frames=count, fps=round(count / 83, 2),
                  fiveSecondCounts=bins, worstFiveSecondFPS=min(bins) / 5)
    for key in ("gpuP95ms", "cpuPercent", "maxDrawableMs", "gapP95ms", "maxGapMs"):
        value = float(frame[key])
        require(math.isfinite(value) and value >= 0, f"Invalid {key}")
        result[key] = round(value, 3)
    for key in ("skippedBusy", "reducedFrames", "thermal"):
        result[key] = int(frame[key])
        require(result[key] >= 0, f"Invalid {key}")
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--scene", choices=["home", "eva"], required=True)
    parser.add_argument("--asset", required=True)
    parser.add_argument("--started", type=float, required=True, help="Unix time just before the observed launch")
    parser.add_argument("--pid", type=int, required=True, help="Current app process identifier")
    args = parser.parse_args()
    print(json.dumps(validate(args.folder, args.scene, args.asset, args.started, args.pid), indent=2))
