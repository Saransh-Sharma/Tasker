"""Decode the two frames bounding a scenic gap. Times are relative to the idle window."""

import math


FIELDS = ("offered", "requested", "acquired", "encoded", "callback", "observed", "point", "gpuDuration")


LANDMARKS = ("priorSleep", "priorWake", "priorBody", "priorLayout", "priorCommit")
DELIVERY = ("worker", "locked", "unlocked", "finish", "released", "enqueue", "entered",
            "sleepAt", "wokeAt", "deadline", "delivered", "events")


def delay_bins(receipt):
    """Counts by completion time, including the trailing partial window."""
    if "delayBins45" not in receipt:
        return None
    stages = ("timer", "drawable", "completion", "actor")
    rows = receipt["delayBins45"].split("/")
    if len(rows) != (int(receipt["idleSeconds"]) + 4) // 5:
        raise ValueError("Incomplete delay windows")
    counts = []
    for row in rows:
        values = [int(v) for v in row.split(",")]
        if len(values) != len(stages) or not all(0 <= v <= 4096 for v in values):
            raise ValueError("Invalid delay counts")
        counts.append(dict(zip(stages, values)))
    return counts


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
            annotated = len(DELIVERY) + len(LANDMARKS)
            if len(extra) not in (len(DELIVERY), annotated, annotated + 1, annotated + 2):
                raise ValueError("Incomplete frame delivery trace")
            values = [None if part == "_" else int(part) for part in extra]
            if any(abs(n) > 120_000_000 for n in values if n is not None):
                raise ValueError("Invalid frame delivery timestamp")
            if len(values) == annotated + 2:
                cpu = values.pop(-2)
                if cpu is not None and (cpu < 0 or values[12] is None or values[10] is None):
                    raise ValueError("Invalid main thread CPU interval")
                fields["awakeCPU"] = cpu
            if len(values) == annotated + 1:
                end = values.pop(-2)
                fields["gpuEnd"] = end
                if end is not None and (end > fields["callback"] or
                                        end - fields["gpuDuration"] < fields["encoded"] - 1):
                    raise ValueError("GPU interval outside submission")
            if len(values) > len(DELIVERY):
                stamps = values[len(DELIVERY)-1:-1]
                if any(t is not None and (values[10] is None or t > values[10]) for t in stamps):
                    raise ValueError("Main loop landmark after timer delivery")
                fields.update(zip(LANDMARKS, stamps))
                values = values[:len(DELIVERY)-1] + values[-1:]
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


def peak_intervals(trace):
    """Intervals for the second endpoint, in microseconds. These can overlap."""
    first, last = trace["before"], trace["after"]
    durations = {"offerGap": last["offered"] - first["offered"],
                 "observationGap": last["observed"] - first["observed"],
                 "eventGap": last["point"] - first["point"]}
    # Compare the same interval on *both* frames. Their signed differences
    # plus the offer gap exactly reconstruct the event gap. A presentation
    # can precede completion, so these offsets do not imply waiting.
    def change(start, end):
        return (last[end] - last[start]) - (first[end] - first[start])

    durations["offerToCallbackDelta"] = change("offered", "callback")
    durations["eventMinusCallbackDelta"] = change("callback", "point")
    for name, start, end in (
        ("timerLateness", "deadline", "delivered"), ("timerToOffer", "delivered", "offered"),
        ("workerWait", "offered", "worker"), ("drawableWait", "requested", "acquired"),
        ("encoding", "acquired", "encoded"), ("completion", "encoded", "callback"),
        ("gpuEndToCallback", "gpuEnd", "callback"),
        ("probeWait", "callback", "locked"), ("probeHold", "locked", "unlocked"),
        ("mailbox", "finish", "released"), ("actorWait", "enqueue", "entered"),
        ("observation", "callback", "observed"), ("eventMinusCallback", "callback", "point"),
    ):
        if last.get(start) is not None and last.get(end) is not None:
            durations[name] = last[end] - last[start]
    if last.get("awakeCPU") is not None:
        durations["wakeToTimer"] = last["delivered"] - last["priorWake"]
        durations["mainCPUFromWake"] = last["awakeCPU"]
    if last.get("gpuEnd") is not None:
        # Duration and offsets round separately to whole microseconds.
        durations["encodedToGpuStart"] = max(0, last["gpuEnd"] - last["gpuDuration"] - last["encoded"])
    return durations


def peak_deltas(trace, source):
    """Partition a peak into signed changes in stage duration, in microseconds.

    Each value compares two frames. Equal delays cancel. For a presentation
    the final offset is relative to GPU end (encoding on older traces).
    Callback delivery and main-actor work need not precede presentation.
    """
    if source not in ("completion", "drawable"):
        raise ValueError("Unknown event source")
    before, after = trace["before"], trace["after"]

    def both(key):
        return before.get(key) is not None and after.get(key) is not None

    stages = {}
    previous = 0

    def advance(name, difference):
        nonlocal previous
        stages[name] = difference - previous
        previous = difference

    def stamp(name, key):
        advance(name, after[key] - before[key])

    if both("deadline") and both("delivered"):
        stamp("deadlineGap", "deadline")
        stamp("timerLateness", "delivered")
        stamp("timerToOffer", "offered")
    else:
        stamp("offerGap", "offered")
    if both("worker"):
        stamp("workerWait", "worker")
    stamp("preparation", "requested")
    stamp("drawableWait", "acquired")
    stamp("encoding", "encoded")
    if both("gpuEnd"):
        end = after["gpuEnd"] - before["gpuEnd"]
        advance("gpuQueue", end - (after["gpuDuration"] - before["gpuDuration"]))
        advance("gpuExecution", end)
    if source == "drawable":
        stamp("gpuEndToPresentation" if both("gpuEnd") else "encodedToPresentation", "point")
    else:
        stamp("gpuEndToCallback" if both("gpuEnd") else "encodedToCallback", "callback")
        if both("entered"):
            for name, key in (("probeWait", "locked"), ("probeHold", "unlocked"),
                              ("beforeFinish", "finish"), ("mailbox", "released"),
                              ("beforeEnqueue", "enqueue"), ("actorWait", "entered")):
                stamp(name, key)
        stamp("observation", "point")
    return stages
