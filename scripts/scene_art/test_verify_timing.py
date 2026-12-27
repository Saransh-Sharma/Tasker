"""Synthetic data for the optional Debug timing extension."""

import unittest

from scene_timing import peak_trace


class FrameTimingTests(unittest.TestCase):
    def sample(self, **updates):
        fields = dict(source="completion", idleSeconds="83", maxGapMs="130.0007",
                      peakBeforeUs="-300,0,1000,2000,3000,4000,4000,600",
                      peakAfterUs="10000,11000,132000,132500,133000,134000,134000,100")
        return peak_trace({**fields, **updates})

    def test_relative_times_and_legacy_receipts(self):
        self.assertIsNone(peak_trace({}))
        trace = self.sample()
        self.assertEqual(trace["before"]["offered"], -300)
        self.assertEqual(trace["after"]["acquired"] - trace["after"]["requested"], 121000)

    def test_hardware_presentation_can_precede_main_thread(self):
        trace = self.sample(source="drawable", peakBeforeUs="-300,0,1000,2000,3000,6800,4000,600")
        self.assertEqual(trace["before"]["point"], 4000)

    def test_invalid_path_and_mismatched_gap(self):
        with self.assertRaises(ValueError):
            peak_trace({"peakBeforeUs": "123"})
        for changes in (dict(maxGapMs="105"), dict(maxGapMs="nan"), dict(source="unknown"),
                        dict(peakBeforeUs="0,2000,1000,2000,3000,4000,4000,600"),
                        dict(peakBeforeUs="0,0,1000,2000,3000,5000,4000,600"),
                        dict(peakBeforeUs="0,0,1000,2000,3000,4000,4000,-600"),
                        dict(peakAfterUs="0,1,2")):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.sample(**changes)

    def test_timer_and_main_actor_delivery(self):
        before = "-300,0,1000,2000,3000,4000,4000,600,-250,3100,3200,3300,3400,3500,3900,_,3600,-900,-500,1"
        after = "10000,11000,132000,132500,133000,134000,134000,100,10500,133001,133002,133003,133004,133005,133006,_,_,_,_,0"
        trace = self.sample(peakBeforeUs=before, peakAfterUs=after)
        self.assertEqual(trace["before"]["entered"] - trace["before"]["enqueue"], 400)
        self.assertIsNone(trace["after"]["deadline"])
        for bad in (after.replace("133002", "133000"), after[:-1] + "1", after.replace("10500", "12000"),
                    after.replace("133004", "_"), after.replace("_,_,_,_,0", "135000,_,_,_,0")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.sample(peakBeforeUs=before, peakAfterUs=bad)
