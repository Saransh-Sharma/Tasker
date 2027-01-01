#!/usr/bin/env python3
"""Compare an App Store Connect daily export to local LifeBoard Organizer samples."""

import argparse
import csv
import json
import re
import sys
from collections import Counter
from datetime import date, datetime, timezone
from pathlib import Path


BUNDLE = "com.saransh1337.To-Do-List"
DEFAULT_REPORTS = Path.home() / "Library/Developer/Xcode/Products" / BUNDLE / "Crashes"


def export_days(path, start, end):
    """Require a complete Date,Crashes export. Missing days must never imply zero."""
    counts = {}
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.reader(stream, strict=True)
        for row in reader:
            if row == ["Date", "Crashes"]:
                break
            if row and row[0] == "Name" and (len(row) != 2 or not row[1].startswith("LifeBoard")):
                raise ValueError
        for row in reader:
            if not row:
                continue
            day, raw = row
            if not re.fullmatch(r"[0-9]+(?:\.0+)?", raw):
                raise ValueError
            parsed = (date.fromisoformat(day) if "-" in day else
                      datetime.strptime(day, "%m/%d/%Y" if len(day.split("/")[-1]) == 4
                                        else "%m/%d/%y").date())
            if start <= parsed <= end:
                if parsed in counts:
                    raise ValueError
                counts[parsed] = int(raw.split(".")[0])
    if start > end or len(counts) != (end - start).days + 1:
        raise ValueError
    return counts


def is_refresh_trap(report):
    """Only classify the known, symbolicated stack on the faulting thread."""
    if not re.search(r"^Exception Type:[ \t]+EXC_BREAKPOINT \(SIGTRAP\)", report, re.M):
        return False
    fault = re.search(r"^(?:Triggered by Thread|Crashed Thread):[ \t]+([0-9]+)", report, re.M)
    if not fault:
        return False
    stack = re.search(r"^Thread " + fault[1] + r" Crashed:[^\n]*\n((?:[0-9]+[^\n]*\n?)+)",
                      report, re.M)
    if not stack:
        return False
    return bool(re.search(
        r"_dispatch_assert_queue_fail.*?_swift_task_checkIsolatedSwift.*?"
        r"\bLifeBoard\s+\S+\s+closure #1 in AppDelegate\.registerBackgroundTasks\(\) \+ 100\b"
        r".*?\[BGTaskScheduler _runTask:registration:\]", stack[1], re.S))


def samples(root, version, build, days):
    """Keep IDs in memory only. No names, device details or stack text leave this function."""
    if not root.is_dir():
        raise ValueError
    seen = {}
    for path in root.rglob("*.crash"):
        if path.is_symlink():
            continue
        report = path.read_text(encoding="utf-8")
        header = dict(re.findall(
            r"^(Identifier|Distributor ID|Version|Date/Time|Incident Identifier):[ \t]*(.+)$",
            report, re.M))
        if (header.get("Identifier") != BUNDLE or
                header.get("Distributor ID") != "com.apple.AppStore" or
                header.get("Version") != f"{version} ({build})"):
            continue
        raw_date = header["Date/Time"].strip()
        fmt = "%Y-%m-%d %H:%M:%S.%f %z" if "." in raw_date else "%Y-%m-%d %H:%M:%S %z"
        stamp = datetime.strptime(raw_date, fmt)
        day = stamp.astimezone(timezone.utc).date()
        if day not in days:
            continue
        incident = header["Incident Identifier"].strip().lower()
        evidence = (day, is_refresh_trap(report))
        if not incident or seen.setdefault(incident, evidence) != evidence:
            raise ValueError
    return Counter(seen.values())


def reconcile(export, reports, version, build, start, end):
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", version) or not re.fullmatch(r"[0-9]+", build):
        raise ValueError
    counts = export_days(export, start, end)
    unique = samples(reports, version, build, counts)
    rows = []
    for day, expected in sorted(counts.items()):
        traps, other = unique[day, True], unique[day, False]
        if expected or traps or other:
            rows.append(dict(utc_day=day.isoformat(), exported=expected,
                             organizer=traps + other, refresh_trap=traps, unclassified=other))
    return dict(version=version, build=build, start=start.isoformat(), end=end.isoformat(),
                exported=sum(counts.values()), organizer=sum(unique.values()),
                refresh_trap=sum(r["refresh_trap"] for r in rows),
                daily_counts_match=all(r["exported"] == r["organizer"] for r in rows), days=rows)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", required=True, type=Path, help="Daily Date,Crashes CSV")
    parser.add_argument("--reports", type=Path, default=DEFAULT_REPORTS)
    for name in ("version", "build", "start", "end"):
        parser.add_argument("--" + name, required=True)
    args = parser.parse_args(argv)
    try:
        result = reconcile(args.export, args.reports, args.version, args.build,
                           date.fromisoformat(args.start), date.fromisoformat(args.end))
    except (OSError, ValueError, KeyError, csv.Error, OverflowError):
        print("Cannot reconcile. Check the date range, complete daily CSV and Organizer samples.",
              file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2))
    return 0 if result["daily_counts_match"] else 1


if __name__ == "__main__":
    sys.exit(main())
