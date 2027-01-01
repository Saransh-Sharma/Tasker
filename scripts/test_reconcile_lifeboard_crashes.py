"""Synthetic local-only regression fixtures for crash reconciliation."""

import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest

from reconcile_lifeboard_crashes import main


# Synthetic data, deliberately crossing a UTC year boundary.
SAMPLE = """Incident Identifier: synthetic-record
Distributor ID: com.apple.AppStore
Identifier: com.saransh1337.To-Do-List
Version: 2.2.2 (7)
Date/Time: 2025-01-01 01:23:00.0000 +0300
Exception Type: EXC_BREAKPOINT (SIGTRAP)
Triggered by Thread: 2
Hardware Model: never-log-this
Thread 2 Crashed:
0 libdispatch.dylib 0x0 _dispatch_assert_queue_fail
1 libswift_Concurrency 0x0 _swift_task_checkIsolatedSwift
2 LifeBoard 0x0 closure #1 in AppDelegate.registerBackgroundTasks() + 100
3 BackgroundTasks 0x0 __41-[BGTaskScheduler _runTask:registration:]_block

Thread 3:
0 LifeBoard 0x0 unrelated-secret
"""


class CrashReview(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.csv = self.root / "private-export.csv"
        self.csv.write_text('Name,"LifeBoard: test"\n\nDate,Crashes\n12/31/24,1.0\n1/1/25,0.0')
        self.sample = self.root / "private-sample.crash"
        self.sample.write_text(SAMPLE)

    def run_cli(self, code):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            result = main(["--export", str(self.csv), "--reports", str(self.root),
                           "--version", "2.2.2", "--build", "7",
                           "--start", "2024-12-31", "--end", "2025-01-01"])
        self.assertEqual(result, code)
        for forbidden in ("synthetic-record", "never-log-this", "01:23", "unrelated-secret",
                          "LifeBoard", "private-", str(self.root)):
            self.assertNotIn(forbidden, out.getvalue() + err.getvalue())
        if code == 2:
            self.assertEqual(out.getvalue(), "")
            self.assertTrue(err.getvalue())
            return
        return json.loads(out.getvalue())

    def test_recovers_utc_and_deduplicates_across_groups(self):
        group = self.root / "other.xccrashpoint"
        group.mkdir()
        (group / "copy.crash").write_text(SAMPLE)
        result = self.run_cli(0)
        self.assertEqual(result["days"], [dict(utc_day="2024-12-31", exported=1,
                                              organizer=1, refresh_trap=1, unclassified=0)])

    def test_ignores_other_builds_versions_products_distributors_and_out_of_range(self):
        for index, (needle, other) in enumerate([
                ("(7)", "(8)"), ("2.2.2", "2.2.3"), ("To-Do-List", "To-Do-List.Widget"),
                ("com.apple.AppStore", "test"), ("2025-01-01", "2025-01-03")]):
            (self.root / f"{index}.crash").write_text(
                SAMPLE.replace("synthetic-record", str(index)).replace(needle, other))
        self.assertEqual(self.run_cli(0)["organizer"], 1)

    def test_distinct_unknown_stack_counted_even_if_signature_elsewhere(self):
        for needle, other in [("Thread 2 Crashed", "Thread 3 Crashed"),
                              ("SIGTRAP", "SIGSEGV"), ("+ 100", "+ 1000"),
                              ("_dispatch_assert_queue_fail", "other"),
                              ("BGTaskScheduler", "different")]:
            self.sample.write_text(SAMPLE.replace(needle, other))
            result = self.run_cli(0)
            self.assertEqual(result["refresh_trap"], 0)
            self.assertEqual(result["days"][0]["unclassified"], 1)

    def test_missing_or_excess_reports_do_not_reconcile(self):
        self.sample.unlink()
        self.assertEqual(self.run_cli(1)["organizer"], 0)
        self.sample.write_text(SAMPLE)
        (self.root / "second.crash").write_text(SAMPLE.replace("synthetic-record", "second"))
        self.assertEqual(self.run_cli(1)["organizer"], 2)

    def test_equal_totals_on_different_days_do_not_match(self):
        self.sample.write_text(SAMPLE.replace("+0300", "-0300"))
        self.assertFalse(self.run_cli(1)["daily_counts_match"])

    def test_bad_or_conflicting_records_fail_and_never_echo_paths(self):
        for bad in ("", "01:23"):
            self.sample.write_text(SAMPLE.replace("01:23:00.0000 +0300", bad))
            self.run_cli(2)
        self.sample.write_text(SAMPLE)
        (self.root / "bad.crash").write_text(SAMPLE.replace("+0300", "-0300"))
        self.run_cli(2)
        self.csv.unlink()
        self.run_cli(2)

    def test_rejects_wrong_metric_missing_duplicate_and_invalid_days(self):
        original = self.csv.read_text()
        for bad in (original.replace("Crashes", "Updates"), original.replace("1.0", "-1"),
                    original.replace("1.0", "1.5"), original.split("1/1/25")[0],
                    original + "\n1/1/25,0.0", original.replace("LifeBoard", "Other")):
            self.csv.write_text(bad)
            self.run_cli(2)


if __name__ == "__main__":
    unittest.main()
