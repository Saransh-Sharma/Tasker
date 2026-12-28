"""Verify the standard iPhone 16 simulator pass without a screen recorder."""
import argparse
import json
import math
from pathlib import Path
from scene_routes import dayparts, duration, expected, standard, sustained, variant

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("root", type=Path, help="Folder containing simulator reports")
parser.add_argument("runs", nargs="+", help="Subfolders of --measure-idle JSON files")
parser.add_argument("--all-routes", action="store_true", help="Require every typed fixture")
parser.add_argument("--target", type=float, default=20, help="Minimum average and five-second rate")
parser.add_argument("--max-gap-ms", type=float, default=100, help="Longest permissible gap including edges")
parser.add_argument("--minimum-marker", type=int, choices=[12,21,65,90],
                    help="Also require this milestone for every included route")
parser.add_argument("--require-route", action="append", choices=sorted(expected), default=[],
                    help="Additional required route, repeatable for nonstandard batches")
parser.add_argument("--scoped", action="store_true", help="Require stable scene-specific measurements")
args = parser.parse_args()
if not (0 < args.target <= 120 and 0 < args.max_gap_ms < float("inf")):
    parser.error("Expected a rate in (0, 120] and a finite positive maximum gap")
required = set(expected) if args.all_routes else standard | sustained
required.update(args.require_route)
target = args.target
data = {}
failed = []

for directory in args.runs:
    for path in sorted((args.root / directory).glob("*-mixed.json")):
        capture = json.loads(path.read_text())
        scene = capture["requested"]
        idle = capture["idle"]
        if scene in data:
            raise ValueError(f"Ambiguous measurements for {scene}")
        asset, size = capture["firstFrame"].split()[:2]
        refreshed = idle.get("refreshedPoses", 0)
        if type(refreshed) is not int or not 0 <= refreshed <= idle["skippedBusy"]:
            failed.append(scene)
        counts = idle["fiveSecondCounts"]
        if not counts or len(counts) != idle["seconds"] // 5:
            raise ValueError(f"Incomplete time windows for {scene}")
        remainder = idle["frames"] - sum(counts)
        if any(type(n) is not int or n < 0 for n in counts) or not 0 <= remainder <= 120 * (idle["seconds"] % 5):
            raise ValueError(f"Implausible five-second counts for {scene}")
        mean = idle["frames"] / idle["seconds"]
        worst = min(counts) / 5
        if round(mean, 2) != idle["fps"] or worst != idle["worstFiveSecondFPS"]:
            raise ValueError(f"Inconsistent frame totals for {scene}")
        minimum = max(duration(scene), args.minimum_marker or 0) - 7
        surface = capture.get('surface', {})
        placement = capture["rendering"].split()[1]
        phase, _, style = dayparts.get(scene, 'morning').partition(':')
        if args.scoped and not (
            asset.lower() == 'celestial' + phase.lower() + 'background'
            and type(surface.get('marker')) is int and surface['marker'] in (12, 21, 65, 90)
            and capture['milestones'][-1]['frames'] >= idle['frames']
            and 0 < mean <= 120 and max(counts) <= 600
            and all(math.isfinite(idle[k]) and idle[k] >= 0
                    for k in ('gpuP95ms', 'maxDrawableMs', 'cpuPercent', 'skippedBusy'))
            and surface.get('dark') == str(style == 'dark').lower()
            and surface.get('marker') == idle['seconds'] + 7
            and surface.get('scene') == placement
            and (placement == capture["root"] if not capture["path"] else placement in {"secondary", "focusedPresentation"})
            and surface.get('viewport') == '393.0x852.0'
            and surface.get('scale') == '3.0'
            and surface.get('quality') == 'full' and surface.get('changes') == 0
            and surface.get('lowPower') is False and surface.get('thermal') in (0,1)
        ):
            failed.append(scene)
        if not (
            (capture["root"], capture["path"]) == expected[scene]
            and capture.get("variant") == variant(scene)
            and (scene not in {"capture", "evaHistory"} or capture.get("panel") == scene)
            and capture["requestedTier"] == "enhanced3D"
            and capture["rendering"].split()[0] == asset
            and capture["milestones"][-1]["seconds"] >= idle["seconds"] + 7
            and capture["rendering"].endswith(" enhanced3D metal")
            and capture["measuredWithoutRecording"]
            and size == "590x1278"
            and all(mark["size"] == size for mark in capture["milestones"])
            and idle["source"] == "completion"
            and idle["seconds"] >= minimum
            and idle["reducedFrames"] == 0
            and 0 < idle["gapP95ms"] <= idle["maxGapMs"] <= args.max_gap_ms
            and min(mean, worst) >= target
        ):
            failed.append(scene)
        data[scene] = dict(asset=asset, size=size, root=capture["root"], path=capture["path"], **idle)
        if surface:
            data[scene]['surface'] = surface
        print(f"{scene}  {mean:.2f} fps  lowest 5 s {worst:.2f}  peak gap {idle['maxGapMs']} ms  GPU p95 {idle['gpuP95ms']} ms")

failed.extend(sorted(required - data.keys()))
report = dict(
    platform="iPhone 16 Simulator",
    method=(
        "Completed Metal command buffers observed on the app main thread from second "
        "6 to one second before the milestone. Consecutive complete five-second intervals. "
        "No recording or screenshots. CPU is a percentage of one simulator host core. "
        "No physical device measurements."
    ),
    targetFPS=target,
    maximumGapMs=args.max_gap_ms,
    routesRequired=sorted(required),
    missingOrFailed=sorted(set(failed)),
    scenes=data,
)
for key in ("baseline", "measured", "after", "preview"):
    manifest = args.root / (key + ".sha")
    if manifest.exists():
        report[key] = {
            Path(name).name: digest
            for digest, name in (line.split(maxsplit=1) for line in manifest.read_text().splitlines() if line.strip())
        }
if "baseline" in report and "measured" in report:
    for resource in ("default.metallib", "Assets.car"):
        if report["baseline"][resource] != report["measured"][resource]:
            raise ValueError(f"Changed rendering resource during pacing verification: {resource}")
if "after" in report and "measured" in report and report["measured"] != report["after"]:
    raise ValueError("Stills and measured scenes came from different builds")
(args.root / "idle-results.json").write_text(json.dumps(report, indent=2) + "\n")
if failed:
    raise SystemExit("Failed checks for " + ", ".join(failed))
