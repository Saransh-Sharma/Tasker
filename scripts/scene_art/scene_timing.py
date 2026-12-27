"""Decode the two frames bounding a scenic gap. Times are relative to the idle window."""

import math


FIELDS = ("offered", "requested", "acquired", "encoded", "callback", "observed", "point", "gpuDuration")


def peak_trace(receipt):
    """Return only numeric timing data. Older markers and edge gaps have no endpoint pair."""
    keys = ("peakBeforeUs", "peakAfterUs")
    if not any(key in receipt for key in keys):
        return None
    if not all(key in receipt for key in keys):
        raise ValueError("Incomplete frame timing pair")
    seconds = int(receipt["idleSeconds"])
    source = receipt["source"]
    if source not in ("completion", "drawable") or seconds not in (5, 14, 58, 83):
        raise ValueError("Unknown frame timing context")

    def endpoint(key):
        numbers = [int(part) for part in receipt[key].split(",")]
        if len(numbers) != len(FIELDS):
            raise ValueError("Invalid frame timing field count")
        if numbers[:6] != sorted(numbers[:6]):
            raise ValueError("Nonmonotonic frame path")
        if any(abs(n) > 120_000_000 for n in numbers) or numbers[-1] < 0:
            raise ValueError("Invalid relative timing")
        fields = dict(zip(FIELDS, numbers))
        # A drawable can be presented before UIKit observes GPU completion.
        if not 0 <= fields["point"] <= seconds * 1_000_000 or fields["point"] < fields["encoded"]:
            raise ValueError("Invalid frame event")
        if source == "completion" and fields["point"] != fields["observed"]:
            raise ValueError("Completion timestamp mismatch")
        return fields

    before, after = map(endpoint, keys)
    gap = float(receipt["maxGapMs"])
    delta = after["point"] - before["point"]
    # Two separately rounded microsecond offsets can differ by one microsecond.
    if delta <= 0 or not math.isfinite(gap) or abs(delta - gap * 1000) > 1.001:
        raise ValueError("Timing pair does not match the peak gap")
    return {"before": before, "after": after}
