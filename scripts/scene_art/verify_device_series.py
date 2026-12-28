"""Verify repeated Home/Eva launch pairs offline. Never contact a personal device."""
import argparse
import json
from pathlib import Path

from verify_device import inspect_sample, read_receipt, require


def inspect_launch(folder, scene, asset):
    """Keep only the final result from one uninterrupted, matching launch."""
    started = int((folder / "started").read_text())
    pid = json.loads((folder / "launch.json").read_text())["result"]["process"]["processIdentifier"]
    markers = {}
    identity = None
    for receipt in folder.glob("sample.*/LifeBoard-frames.txt"):
        fields, frame = read_receipt(receipt, started, pid)
        key = frame["launch"], frame["session"], frame["viewport"], frame["scale"], frame["dark"]
        if identity is None:
            identity = key
        require(key == identity and fields[0] == asset and frame["scene"] == scene, "Changed session or scene")
        require(frame["quality"] == "full" and int(frame["changes"]) == 0, "Detail changed")
        require(frame["lowPower"] == "false" and int(frame["thermal"]) in (0, 1), "Constrained run")
        marker = int(frame["marker"])
        require(marker in (0, 12, 21, 65, 90), "Unexpected marker")
        if marker in markers:
            require(markers[marker][0] == fields, "Conflicting samples for marker")
        elif marker:
            markers[marker] = fields, inspect_sample(receipt.parent, scene, asset, started, pid)
    require(90 in markers, "Missing 90-second milestone")
    final = markers[90][1]
    # Complete windows in shorter receipts cannot change retroactively.
    for _, sample in markers.values():
        counts = sample["fiveSecondCounts"]
        require(counts == final["fiveSecondCounts"][:len(counts)], "Inconsistent windows")
    return identity, final


def inspect_series(pairs, asset):
    seen = set()
    setup = None
    results = []
    for pair in pairs:
        require(len(pair) == 2, "Missing Home or Eva launch")
        for scene, folder in zip(("home", "eva"), pair):
            identity, result = inspect_launch(folder, scene, asset)
            launch, _, *display = identity
            require(launch not in seen, "Repeated launch")
            seen.add(launch)
            if setup is None:
                setup = display
            require(display == setup, "Different display or appearance")
            results.append(result)
    require(bool(results), "No trials")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset", required=True)
    parser.add_argument("--pair", required=True, nargs=2, action="append", type=Path, metavar=("HOME", "EVA"))
    args = parser.parse_args()
    try:
        trials = inspect_series(args.pair, args.asset)
    except (KeyError, TypeError, ValueError, OSError, OverflowError) as error:
        # Do not echo file paths, raw fields or process identifiers.
        raise SystemExit(f"Invalid device series ({type(error).__name__}). Check individual receipts locally.") from None
    print(json.dumps(trials, indent=2, allow_nan=False))
    if any(t["failures"] for t in trials):
        raise SystemExit("Presentation gate missed")
