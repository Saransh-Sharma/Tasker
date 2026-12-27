"""Offline contract tests. All values here are synthetic, never device evidence."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from verify_device import full_size, inspect_sample, validate


class PreviewReceiptTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.asset = "CelestialMorningBackground"
        self.fields = {
            "launch": "sample", "pid": "41", "scene": "eva", "session": "scene-a",
            "viewport": "430.0x932.0", "scale": "3", "dark": "false",
            "thermal": "0", "lowPower": "false", "marker": "90", "elapsed": "90.02",
            "quality": "full", "changes": "0", "source": "drawable", "idleFrames": "1660", "frames": "1830",
            "idleSeconds": "83", "fiveSecondCounts": ",".join(["100"] * 16),
            "gapP95ms": "50", "maxGapMs": "100", "gpuP95ms": "4",
            "cpuPercent": "6", "maxDrawableMs": "12", "skippedBusy": "0", "reducedFrames": "0",
        }
        self.write("rendering", f"{self.asset} eva enhanced3D metal launch=sample pid=41 1000")
        self.write("glass", "Liquid Glass widget scene=eva launch=sample pid=41 1001")

    def write(self, kind, text):
        (self.folder / f"LifeBoard-{kind}.txt").write_text(text)

    def verify(self, size="607x1316", **overrides):
        details = " ".join(f"{k}={v}" for k, v in {**self.fields, **overrides}.items())
        self.write("frames", f"{self.asset} {size} {details} 1091")
        return validate(self.folder, "eva", self.asset, 999, 41)

    def test_full_size_and_boundary(self):
        self.assertEqual(full_size("393x852", 3), "590x1278")
        self.assertEqual(full_size("430x932", 3), "607x1316")
        result = self.verify()
        self.assertEqual(result["fps"], 20)
        self.assertNotIn("pid", result)
        self.assertNotIn("launch", result)

    def test_incomplete_or_wrong_session(self):
        for change in (dict(launch="earlier"), dict(elapsed=100), dict(frames=100), dict(pid=42), dict(scene="home"), dict(marker=65),
                       dict(source="completion"), dict(elapsed=89), dict(lowPower="true"),
                       dict(thermal=2), dict(quality="reduced"), dict(changes=2), dict(reducedFrames=1),
                       dict(size="430x932"), dict(size="590x1278"), dict(maxGapMs=100.01),
                       dict(idleFrames=1659), dict(fiveSecondCounts="100"),
                       dict(fiveSecondCounts="99," + ",".join(["100"] * 15))):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.verify(**change)

    def test_short_sample_is_reportable_but_never_passes(self):
        for marker in (12, 21, 65):
            seconds = marker - 7
            with self.subTest(marker=marker), self.assertRaisesRegex(ValueError, "Missing 90-second"):
                self.verify(marker=marker, elapsed=marker + .01, idleSeconds=seconds,
                            idleFrames=seconds * 20, fiveSecondCounts=",".join(["100"] * (seconds // 5)))
            result = inspect_sample(self.folder, "eva", self.asset, 999, 41)
            self.assertEqual(result["fps"], 20)
            self.assertEqual(result["failures"], ["Missing 90-second milestone"])
            self.assertTrue({"pid", "session", "launch"}.isdisjoint(result))

    def test_short_sample_command_reports_and_exits_unsuccessfully(self):
        with self.assertRaises(ValueError):
            self.verify(marker=12, elapsed=12.1, idleSeconds=5, idleFrames=129, fiveSecondCounts="129")
        attempt = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("verify_device.py")), str(self.folder),
             "--scene", "eva", "--asset", self.asset, "--started", "999", "--pid", "41"],
            text=True, capture_output=True,
        )
        self.assertEqual(attempt.returncode, 1)
        self.assertEqual(json.loads(attempt.stdout)["fps"], 25.8)
        self.assertIn("Missing 90-second milestone", attempt.stderr)

    def test_failures_use_unrounded_measurements(self):
        with self.assertRaisesRegex(ValueError, "Cadence missed, Presentation gap missed"):
            self.verify(idleFrames=1659, maxGapMs="100.0001")

    def test_reject_duplicate_fields_and_interruptions(self):
        for extras in ("pid=41", "interrupted=inactive"):
            with self.assertRaises(ValueError):
                self.verify(session=f"scene-a {extras}")

    def test_reject_earlier_screen_or_stale_glass(self):
        self.write("glass", "Liquid Glass widget scene=home launch=sample pid=41 1001")
        with self.assertRaises(ValueError):
            self.verify()
        self.write("glass", "Liquid Glass widget scene=eva launch=sample pid=41 998")
        with self.assertRaises(ValueError):
            self.verify()


if __name__ == "__main__":
    unittest.main()
