#!/usr/bin/env python3
"""Offline, optimized Swift 6 check of the background refresh callback boundary.

From the repo root on macOS with Xcode 26:
    python3 -B scripts/growth/check_background_refresh.py

Optional failure control (deliberately traps an isolated child process):
    python3 -B scripts/growth/check_background_refresh.py --reproduce-original

No system background tasks, app launches, simulator, live stores or network.
The temporary executable uses the actual adapter and XCTest request probe.
See README.md for interpretation and the separate device qualification step.
"""

import argparse
import resource
import signal
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def extract_adapter():
    """Reuse the production Swift types. Fail visibly if their layout changes."""
    source = (ROOT / "LifeBoard/AppDelegateBackgroundRefresh.swift").read_text()
    tests = (ROOT / "LifeBoardTests/BackgroundRefreshIsolationTests.swift").read_text()
    request = source[source.index("protocol BackgroundRefreshRequest:"):
                     source.index("extension BGTask: BackgroundRefreshRequest")]
    execution = source[source.index("final class BackgroundRefreshExecution:"):
                       source.index("extension AppDelegate {")]
    probe = tests[tests.index("private final class RefreshRequestProbe:"):]
    return "\n".join(("import Foundation", "import Synchronization", request, execution, probe,
                      (HERE / "RefreshQueueFixture.swift").read_text()))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--reproduce-original", action="store_true",
                        help="also run the old callback, expecting a SIGTRAP in a throwaway child")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="lifeboard-refresh-") as tmp:
        work = Path(tmp)
        (work / "Fixture.swift").write_text(extract_adapter())
        options = ["-D", "REPRODUCE_ORIGINAL"] if args.reproduce_original else []
        subprocess.run([
            "xcrun", "swiftc", "-swift-version", "6", "-strict-concurrency=complete",
            "-O", "-parse-as-library", *options, "-import-objc-header", str(HERE / "LegacyScheduler.h"),
            "Fixture.swift", "-o", "RefreshQueueFixture",
        ], cwd=work, check=True, timeout=120)
        for case in ("off-main", "main", "expire", "race"):
            subprocess.run(["./RefreshQueueFixture", case], cwd=work, check=True, timeout=10)
        if args.reproduce_original:
            print("Testing the original callback in an isolated child. Expecting SIGTRAP.", flush=True)
            # The setting lasts only until this helper and its child exit.
            resource.setrlimit(resource.RLIMIT_CORE, (0, resource.getrlimit(resource.RLIMIT_CORE)[1]))
            result = subprocess.run(["./RefreshQueueFixture", "original"], cwd=work, timeout=10)
            if result.returncode != -signal.SIGTRAP:
                raise SystemExit(f"Expected SIGTRAP on the original path. Exit code {result.returncode}.")
            print("Original callback reproduced SIGTRAP.")


if __name__ == "__main__":
    main()
