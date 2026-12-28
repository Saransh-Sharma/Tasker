"""Synthetic fixtures for the offline scoped simulator checks."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from scene_routes import dayparts, expected, standard, sustained, variant


def sample(scene):
    root, path = expected[scene]
    phase, _, style = dayparts.get(scene, "morning").partition(":")
    asset = f"Celestial{phase[0].upper()}{phase[1:]}Background"
    placement = "secondary" if path else root
    return dict(
        requested=scene, root=root, path=path, variant=variant(scene), requestedTier="enhanced3D",
        firstFrame=f"{asset} 590x1278", rendering=f"{asset} {placement} enhanced3D metal",
        measuredWithoutRecording=True, milestones=[dict(seconds=90, frames=1800, size="590x1278")],
        surface=dict(scene=placement, viewport="393.0x852.0", scale="3.0", dark=str(style == "dark").lower(),
                     marker=90, quality="full", changes=0, thermal=0, lowPower=False),
        idle=dict(source="completion", frames=1660, seconds=83, fps=20, worstFiveSecondFPS=20,
                  fiveSecondCounts=[100] * 16, reducedFrames=0, gapP95ms=50, maxGapMs=100,
                  gpuP95ms=1, maxDrawableMs=8, skippedBusy=0, cpuPercent=4),
    )


class ScopedCadenceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "synthetic").mkdir()
        for scene in sustained | standard:
            self.save(sample(scene))

    def save(self, data):
        (self.root / "synthetic" / (data["requested"] + "-mixed.json")).write_text(json.dumps(data))

    def verify(self, *failures):
        result = subprocess.run([sys.executable, str(Path(__file__).with_name("verify_cadence.py")),
                                 str(self.root), "synthetic", "--scoped", "--minimum-marker", "90"],
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, int(bool(failures)), result.stderr)
        report = json.loads((self.root / "idle-results.json").read_text())
        self.assertEqual(report["missingOrFailed"], sorted(failures))

    def test_boundary_qualifies(self):
        self.verify()

    def test_reject_unaccounted_refreshes(self):
        capture = sample("home")
        capture["idle"].update(refreshedPoses=2, skippedBusy=1)
        self.save(capture)
        self.verify("home")
        capture["idle"]["skippedBusy"] = 2
        self.save(capture)
        self.verify()

    def test_reject_inset_or_changed_quality(self):
        for change in (dict(scene="focusedPresentation"), dict(viewport="321.0x184.0"),
                       dict(quality="reduced"), dict(changes=2), dict(lowPower=True),
                       dict(thermal=2), dict(marker=65), dict(dark="true")):
            with self.subTest(change=change):
                data = sample("settings-eva")
                data["surface"].update(change)
                self.save(data)
                self.verify("settings-eva")

    def test_reject_outlier_stale_frames_and_one_slow_window(self):
        for field, value in (("maxGapMs", 100.0004), ("maxGapMs", 100.001), ("reducedFrames", 1), ("source", "drawable"),
                             ("maxDrawableMs", -1)):
            with self.subTest(field=field):
                data = sample("eva")
                data["idle"][field] = value
                self.save(data)
                self.verify("eva")
        data = sample("eva")
        data["idle"].update(fiveSecondCounts=[99, 101] + [100] * 14, worstFiveSecondFPS=19.8)
        self.save(data)
        home = sample("home")
        home["milestones"][0]["frames"] = 1659
        self.save(home)
        self.verify("home", "eva")


if __name__ == "__main__":
    unittest.main()
