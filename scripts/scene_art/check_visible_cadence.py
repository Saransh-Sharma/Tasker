"""Cross-check Home and EVA recordings using open-water pixels.

The simulator video contains repeated images, encoder noise and unrelated UI
updates. This is a visual estimate only. It never substitutes for Metal timing.
"""
import argparse
import json
from pathlib import Path
import subprocess

import numpy as np


def measure(video):
    # Fixed 393 x 852 point portrait camera, mixed layout, normal text.
    top = {"home": 1558, "eva": 2044}[video.name.split("-")[0]]
    width, height, left = 330, 144, 806
    metadata = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "stream=width,height:frame=best_effort_timestamp_time", "-of", "json", str(video)
    ]))
    stream = metadata["streams"][0]
    if (stream["width"], stream["height"]) != (1178, 2556):
        raise ValueError("Expected the original iPhone 16 simulator video")
    stamps = np.array([float(i["best_effort_timestamp_time"]) for i in metadata["frames"]])
    if len(stamps) < 2 or stamps[-1] < 25:
        raise ValueError("Incomplete capture")
    # simctl can supply a few late frames. Do not count a change until
    # consecutive timestamps have both advanced beyond the prior maximum.
    ordered = stamps[1:] > np.maximum.accumulate(stamps[:-1])
    ordered[1:] &= ordered[:-1].copy()
    measured = (stamps[1:] >= 5) & (stamps[1:] < 25)
    excluded = int(np.count_nonzero(measured & ~ordered))
    if excluded > np.count_nonzero(measured) * 0.01:
        raise ValueError("Too many out-of-order frames")
    command = [
        "ffmpeg", "-nostdin", "-v", "error", "-threads", "2", "-i", str(video), "-filter_threads", "1",
        "-vf", f"crop={width}:{height}:{left}:{top},format=gray,setpts=N", "-fps_mode", "passthrough",
        "-enc_time_base", "1:600000", "-f", "rawvideo", "-"
    ]
    delta, previous = [], None
    with subprocess.Popen(command, stdout=subprocess.PIPE) as decoder:
        while raw := decoder.stdout.read(width * height):
            pixels = np.frombuffer(raw, dtype=np.uint8).astype(np.int16)
            if previous is not None:
                delta.append(np.abs(pixels - previous).mean())
            previous = pixels
        if decoder.wait() or len(delta) != len(stamps) - 1:
            raise ValueError("Missing decoded frames")
    # A typical repeated frame differs by under 0.1 of an 8-bit step.
    # Include a sensitivity check to make the cutoff's influence explicit.
    changes = np.array(delta)
    rates = {}
    for threshold in (0.25, 0.5, 0.75):
        bins = np.arange(5, 26, 5)
        times = stamps[1:][ordered & (changes > threshold)]
        counts = np.histogram(times[times < 25], bins=bins)[0]
        rates[str(threshold)] = (counts / 5).tolist()
    return dict(
        camera=video.name, frames=len(stamps), excludedInMeasuredWindow=excluded, crop=[left, top, width, height],
        binStartSeconds=[5, 10, 15, 20], updatesPerSecondByLumaThreshold=rates,
        description="Mean absolute 8-bit luminance change from the previous decoded frame."
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("videos", nargs="+", type=Path)
    args = parser.parse_args()
    print(json.dumps([measure(video) for video in args.videos], indent=2))
