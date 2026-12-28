"""Validate the matched LifeBoard simulator review before publishing its summary.

Run gallery.py, check_motion.py, phone_gallery.py and route_gallery.py first.
"""
import hashlib
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
read = lambda filename: json.loads((root / filename).read_text())
pairs = read("pairs.json")
extras = read("extra-final/observations.json")
expected = {"home", "eva", "plan", "track", "insights", "care", "goals", "fasting",
            "routines", "body", "movement", "workout", "nutrition", "moment", "sleep",
            "journal", "capture"}

extended = "--all-routes" in sys.argv[2:]
if extended:
    expected = {"home","eva","plan","track","insights","capture","settings-chats","evaHistory"}
    assert len(pairs)==13 and {p["route"] for p in pairs}==expected
    assert {p["phase"] for p in pairs if p["route"]=="home"}=={
        "dawn", "morning", "midday", "goldenHour", "twilight", "night"
    }
    assert {p["appearance"] for p in pairs} == {"light", "dark"}
else:
    assert len(pairs) == 32 and {p["route"] for p in pairs} == expected
    for style in ["light", "dark"]:
        group = [p for p in pairs if p["appearance"] == style]
        assert {"home", "eva", "plan", "track", "insights"}.issubset(p["route"] for p in group)
        assert {p["phase"] for p in group if p["route"] == "home"} == {
            "dawn", "morning", "midday", "goldenHour", "twilight", "night"
        }
for p in pairs:
    assert p["size"] == [1179, 2556]
    receipt = p["observed"]
    assert receipt["requested"] == p["route"]
    assert receipt["requestedTier"] == "enhanced3D"
    assert receipt["firstFrame"].lower().startswith("celestial" + p["phase"].lower() + "background ")
    for side in ("before", "after"):
        assert p[side+"Build"] == pairs[0][side+"Build"]
        assert p[side] == hashlib.sha256((root / side / p["file"]).read_bytes()).hexdigest()
        assert len(p[side+"Build"]) >= 3

settings = []
for extra in extras:
    for name in ["Assets.car", "default.metallib"]:
        assert extra["build"][name] == pairs[0]["afterBuild"][name]
    route = extra["observed"]["requested"]
    if route.startswith("settings-"):
        assert extra["observed"]["path"] == "settingsDetail"
        settings.append(route[len("settings-"):])

coverage={}
if extended:
    inventory=json.loads(Path("docs/design/blender/surfaces.json").read_text())
    receipts=[p["observed"] for p in pairs]+[e["observed"] for e in extras]
    for e in extras:
        if e["build"]!=pairs[0]["afterBuild"]:
            # Settings status rows received a SwiftUI-only layout correction.
            # Require the independent per-screen build record and the same
            # asset catalog and Metal library, verified above for every row.
            assert e["observed"]["requested"] in {"settings","settings-eva","settings-models","settings-llm"}
            metadata=(root/"extra-final"/e["file"]).with_suffix(".sha")
            installed={Path(line.split(maxsplit=1)[1]).name:line.split()[0]
                       for line in metadata.read_text().splitlines() if line.strip()}
            assert installed==e["build"]
        f=root/"extra-final"/e["file"]
        assert e["screenshot"]==hashlib.sha256(f.read_bytes()).hexdigest()
    assert len({r["requested"] for r in receipts})==len(receipts)-5
    for r in receipts:
        assert r["requestedTier"]=="enhanced3D"
        assert r["rendering"].endswith("enhanced3D metal")
        assert r["firstFrame"].split()[0]==r["rendering"].split()[0]
        if r["requested"].startswith("settings-"):
            assert r["variant"]==r["requested"][9:]
            settings.append(r["variant"])
        if r["requested"].startswith("missing"):
            assert r["variant"]=="missing"
        if r["requested"] in ["evaHistory","capture"]:
            assert r["panel"]==r["requested"]
    coverage=dict(roots=sorted({r["root"] for r in receipts if r["path"]==""}),
                  paths=sorted({r["path"] for r in receipts if r["path"]}),
                  missingRecord=sorted({r["path"] for r in receipts if r["variant"]=="missing"}),
                  panels=sorted({r["panel"] for r in receipts if "panel" in r}))
    assert set(coverage["roots"])==set(inventory["roots"])
    assert set(coverage["paths"])==set(inventory["routes"]), set(inventory["routes"])-set(coverage["paths"])
    assert set(settings)==set(inventory["settings"])
    assert set(coverage["panels"])=={"evaHistory","capture"}
    assert len(coverage["missingRecord"])==7
movies = {}
for p in pairs:
    if not p["motion"]:
        continue
    movie = root / p["motion"]
    report = json.loads(movie.with_suffix(".motion.json").read_text())
    assert movie.stat().st_size > 100_000 and report["sampleTimes"][-1] == 90
    match = re.search(r"frames=(\d+) elapsed=([\d.]+)", report["receipt"])
    frames, elapsed = int(match.group(1)), float(match.group(2))
    assert elapsed >= 90
    movies[p["route"]] = dict(frames=frames, seconds=round(elapsed, 3),
        presentationsPerSecond=round((frames-1)/elapsed, 2),
        videoSHA256=hashlib.sha256(movie.read_bytes()).hexdigest(),
        glass=movie.with_suffix(".glass.txt").read_text().startswith("Liquid Glass"),
        titleInkRetention=[r["titleInkRetention"] for r in report["comparisonToPrevious"]],
        movingRegionsAt21Seconds=next(
            {k: v["over8"] for k,v in item["regions"].items() if k in ["flock", "disc", "lake"]}
            for item in report["comparisonToPrevious"] if item["end"]==21))
assert set(movies) == {"home", "eva"}
summary = dict(scope="iPhone 16 Simulator with seeded data. These measurements do not describe physical phone performance.",
               before=pairs[0]["beforeBuild"], after=pairs[0]["afterBuild"],
               routes=sorted(expected), pairs=len(pairs), dark=sum(p["appearance"]=="dark" for p in pairs),
               supplementaryBuild=extras[0]["build"], additionalCaptures=len(extras),
               settings=sorted(set(settings)), motion=movies)
if extended:
    summary.update(coverage=coverage, settingsRechecks={
        e["observed"]["requested"]:e["build"] for e in extras if e["build"]!=pairs[0]["afterBuild"]})
    assert all(m["glass"] for m in movies.values())
(root / "review.json").write_text(json.dumps(summary, indent=2)+"\n")
print(len(pairs), "pairs and", len(extras), "supplemental captures including", len(set(settings)), "settings")
for name, stats in movies.items():
    print(name, stats["frames"], "frames through", stats["seconds"], "seconds")
