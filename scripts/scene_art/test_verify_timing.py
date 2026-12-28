"""Synthetic data for the optional Debug timing extension."""

import unittest

from scene_timing import delay_bins, peak_deltas, peak_intervals, peak_trace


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

    def test_completion_delays_keep_partial_window_separate(self):
        self.assertIsNone(delay_bins({}))
        two = "0,1,0,0/2,1,0,0"
        bins = delay_bins(dict(idleSeconds=14, delayBins45=two + "/0,0,2,1"))
        self.assertEqual(bins[0]["drawable"], 1)
        self.assertEqual(bins[1]["timer"], 2)
        self.assertEqual(bins[2]["actor"], 1)
        for bad in (two, two + "/1,2,3", two + "/0,-1,2,3", two + "/0,4097,0,0"):
            with self.assertRaises(ValueError):
                delay_bins(dict(idleSeconds=14, delayBins45=bad))

    def test_breakdown_reconstructs_the_gap_without_double_counting(self):
        trace = self.sample()
        changes = peak_deltas(trace, "completion")
        self.assertEqual(changes["drawableWait"], 120000)
        self.assertEqual(changes["encoding"], -500)
        self.assertEqual(changes["observation"], 0)
        self.assertEqual(sum(changes.values()), 130000)
        trace["before"]["gpuEnd"] = 2800
        trace["after"]["gpuEnd"] = 132820
        changes = peak_deltas(trace, "completion")
        self.assertEqual(changes["gpuExecution"], -500)
        self.assertEqual(changes["gpuEndToCallback"], -20)
        self.assertEqual(sum(changes.values()), 130000)

    def test_presentation_breakdown_excludes_late_callback_and_actor(self):
        trace = self.sample(source="drawable", peakAfterUs="10000,11000,132000,132500,160000,189000,134000,100")
        changes = peak_deltas(trace, "drawable")
        self.assertNotIn("observation", changes)
        self.assertNotIn("encodedToCallback", changes)
        self.assertEqual(changes["encodedToPresentation"], -500)
        self.assertEqual(sum(changes.values()), 130000)
        with self.assertRaises(ValueError):
            peak_deltas(trace, "other")

    def test_timer_and_main_actor_delivery(self):
        before = "-300,0,1000,2000,3000,4000,4000,600,-250,3100,3200,3300,3400,3500,3900,_,3600,-900,-500,1"
        after = "10000,11000,132000,132500,133000,134000,134000,100,10500,133001,133002,133003,133004,133005,133006,_,_,_,_,0"
        trace = self.sample(peakBeforeUs=before, peakAfterUs=after)
        self.assertEqual(trace["before"]["entered"] - trace["before"]["enqueue"], 400)
        self.assertIsNone(trace["after"]["deadline"])
        intervals = peak_intervals(trace)
        self.assertEqual(intervals["offerGap"], 10300)
        self.assertEqual(intervals["actorWait"], 1)
        self.assertEqual(intervals["mailbox"], 1)
        self.assertNotIn("timerLateness", intervals)
        annotated = before[:-1] + "-3000,-510,-4600,-5000,-6000,1"
        inactive = after[:-1] + "_,_,_,_,_,0"
        newer = self.sample(peakBeforeUs=annotated, peakAfterUs=inactive)
        self.assertEqual(newer["before"]["priorWake"], -510)
        older = annotated[:-1] + "_,1"
        split = self.sample(peakBeforeUs=older, peakAfterUs=inactive[:-1] + "132820,0")
        self.assertIsNone(split["before"]["gpuEnd"])
        self.assertEqual(peak_intervals(split)["gpuEndToCallback"], 180)
        self.assertEqual(peak_intervals(split)["encodedToGpuStart"], 220)
        cpu_before = older[:-1] + "8,1"
        cpu_after = after[:-1].replace("_,_,_,_,", "_,_,5000,9000,") + "_,6000,_,_,_,132820,450,1"
        measured = peak_intervals(self.sample(peakBeforeUs=cpu_before, peakAfterUs=cpu_after))
        changes = peak_deltas(self.sample(peakBeforeUs=cpu_before, peakAfterUs=cpu_after), "completion")
        self.assertEqual(changes["timerLateness"], 3600)
        self.assertEqual(changes["actorWait"], -399)
        self.assertEqual(sum(changes.values()), 130000)
        self.assertEqual(measured["wakeToTimer"], 3000)
        self.assertEqual(measured["mainCPUFromWake"], 450)
        for invalid in (cpu_after.replace("450,1", "-1,1"), cpu_after.replace("6000,", "_,"),
                        inactive[:-1] + "132820,1,0"):
            with self.assertRaises(ValueError):
                self.sample(peakBeforeUs=cpu_before, peakAfterUs=invalid)
        for end in (132598, 133001):
            with self.assertRaises(ValueError):
                self.sample(peakBeforeUs=older, peakAfterUs=inactive[:-1] + f"{end},0")
        with self.assertRaises(ValueError):
            self.sample(peakBeforeUs=annotated.replace("-510", "-400"), peakAfterUs=inactive)
        for bad in (after.replace("133002", "133000"), after[:-1] + "1", after.replace("10500", "12000"),
                    after.replace("133004", "_"), after.replace("_,_,_,_,0", "135000,_,_,_,0")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.sample(peakBeforeUs=before, peakAfterUs=bad)

    def test_drawable_timing_is_independent_of_observation(self):
        trace = self.sample(source="drawable", peakAfterUs="10000,11000,132000,132500,135000,139000,134000,100")
        times = peak_intervals(trace)
        self.assertEqual(times["eventMinusCallback"], -1000)
        self.assertEqual(times["eventGap"], 130000)
        self.assertEqual(times["eventMinusCallbackDelta"], -2000)
        self.assertEqual(times["offerGap"] + times["offerToCallbackDelta"]
                         + times["eventMinusCallbackDelta"], times["eventGap"])
        self.assertEqual(times["observationGap"], 135000)
        self.assertNotIn("actorWait", times)

    def test_equal_post_callback_offsets_do_not_extend_gap(self):
        times = peak_intervals(self.sample())
        self.assertEqual(times["eventMinusCallback"], 1000)
        self.assertEqual(times["eventMinusCallbackDelta"], 0)
        self.assertEqual(times["offerGap"] + times["offerToCallbackDelta"], times["eventGap"])
