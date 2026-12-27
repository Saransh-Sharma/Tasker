"""Decode the two frames bounding a scenic gap. Times are relative to the idle window."""

import math


FIELDS = ("offered", "requested", "acquired", "encoded", "callback", "observed", "point", "gpuDuration")


DELIVERY = ("worker", "locked", "unlocked", "finish", "released", "enqueue", "entered",
            "sleepAt", "wokeAt", "deadline", "delivered", "events")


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
        raw = receipt[key].split(",")
        numbers = [int(part) for part in raw[:len(FIELDS)]]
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
        extra = raw[len(FIELDS):]
        if extra:
            if len(extra) != len(DELIVERY):
                raise ValueError("Incomplete frame delivery trace")
            values = [None if part == "_" else int(part) for part in extra]
            if any(abs(n) > 120_000_000 for n in values if n is not None):
                raise ValueError("Invalid frame delivery timestamp")
            worker, *steps = values[:7]
            if worker is None or not fields["offered"] <= worker <= fields["requested"]:
                raise ValueError("Worker outside submission")
            path = [fields["callback"], *steps, fields["observed"]]
            if None in path or sorted(path) != path:
                raise ValueError("Nonmonotonic frame delivery")
            sleep, wake, deadline, delivered, events = values[7:]
            if any(t is not None and t > steps[-1] for t in (sleep, wake)):
                raise ValueError("Run loop observation after actor entry")
            if events is None or events < 0 or (events == 0) != (deadline is None and delivered is None):
                raise ValueError("Invalid timer context")
            if events and (deadline is None or delivered is None or delivered > fields["offered"]):
                raise ValueError("Invalid timer delivery")
            fields.update(zip(DELIVERY, values))
        return fields

    before, after = map(endpoint, keys)
    if before.keys() != after.keys():
        raise ValueError("Mixed trace versions")
    gap = float(receipt["maxGapMs"])
    delta = after["point"] - before["point"]
    # Two separately rounded microsecond offsets can differ by one microsecond.
    if delta <= 0 or not math.isfinite(gap) or abs(delta - gap * 1000) > 1.001:
        raise ValueError("Timing pair does not match the peak gap")
    return {"before": before, "after": after}
