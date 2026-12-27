"""Measure rendered title and date bands in the 393 pt Home Morning fixture.

Use the same unscaled portrait capture, normal Dynamic Type and light or dark
appearance on both revisions. This is a local regression signal. It cannot
establish the contrast of individual glyphs over a moving backdrop.
"""
import argparse
from io import BytesIO
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms


BANDS = {"title": (20, 69, 162, 95), "date": (20, 108, 195, 128)}


def measure(path):
    if path.name not in {"home-morning-light-mixed.png", "home-morning-dark-mixed.png"}:
        raise ValueError("Expected the full-size Home Morning mixed capture")
    dark = "-dark-" in path.name
    with Image.open(path) as image:
        if image.size != (1179, 2556):
            raise ValueError("Expected 393 x 852 points at 3x")
        profile = image.info.get("icc_profile")
        rgb = image.convert("RGB")
        if profile:
            rgb = ImageCms.profileToProfile(rgb, ImageCms.getOpenProfile(BytesIO(profile)), "sRGB")
        result = {}
        for name, rect in BANDS.items():
            band = np.asarray(rgb.crop(tuple(3 * v for v in rect)), dtype=float) / 255
            linear = np.where(band <= .04045, band / 12.92, ((band + .055) / 1.055) ** 2.4)
            luminance = (linear * [.2126, .7152, .0722]).sum(axis=-1)
            # The median represents the surrounding sky. Use the brightest
            # or darkest 1% for solid strokes, excluding isolated pixel noise.
            ink, sky = np.percentile(luminance, [99 if dark else 1, 50])
            result[name] = round(float((max(ink, sky) + .05) / (min(ink, sky) + .05)), 2)
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", type=Path)
    args = parser.parse_args()
    print(json.dumps([dict(image=p.name, ratios=measure(p)) for p in args.paths], indent=2))
