"""Validate the app's numeric maps, dayparts and illustrated surface pairs.
Run after package.py --verify from the project root. Never rewrites assets.
"""
from pathlib import Path
from PIL import Image
import hashlib
import json
import numpy as np

catalog = Path("LifeBoard/Assets.xcassets")
lighting = catalog / "SceneLighting"
manifest = json.loads(Path("docs/design/blender/lighting.json").read_text())
phases = "Dawn Morning Midday GoldenHour Twilight Night".split()
landscapes = {
    "HomeCardScene_" + k for k in ("goals", "lifeSnapshot", "progressReflection", "compactTimeline", "movement")
} | {"AmbientSurface_" + k + "Header" for k in ("goals", "insights", "movement", "routines")}
expected = {"Sky" + k for k in phases + ["Film", "Cloud", "Geometry", "Reservoir"]}
pairs = 0
transparent = 0

def payload(key):
    root = lighting / (key + ".dataset")
    record = json.loads((root / "Contents.json").read_text())["data"]
    assert len(record) == 1 and record[0]["idiom"] == "universal", key
    src = root / record[0]["filename"]
    data = src.read_bytes()
    assert len(data) == manifest[key]["bytes"], key
    assert hashlib.sha256(data).hexdigest() == manifest[key]["sha256"], key
    return src

for group in ["HomeCardScenes", "AmbientSurfaces"]:
    for images in sorted((catalog / group).glob("*.imageset")):
        for scheme in ["light", "dark"]:
            key = f"Shade_{images.stem}_{scheme}"
            expected.add(key)
            with Image.open(images / f"{scheme}@3x.png") as art, Image.open(payload(key)) as shade:
                assert abs(art.width / art.height - shade.width / shade.height) < 0.025, key
                a = np.asarray(art.resize(shade.size).convert("RGBA"), dtype=float)
                b = np.asarray(shade.convert("RGBA"), dtype=float)
                if images.stem not in landscapes:
                    # A previous mixed batch inherited the landscape's opaque
                    # world. A black rectangle behind a card is a release blocker.
                    assert a[0, 0, 3] < 1 and b[0, 0, 3] < 1, key
                    assert abs(a[..., 3] - b[..., 3]).mean() < 6, key
                    transparent += 1
                visible = b[..., 3] > 230
                assert visible.any() and np.abs(a[visible, :3] - b[visible, :3]).mean() > 0.25, key
                pairs += 1

assert expected == set(manifest) == {p.stem for p in lighting.glob("*.dataset")}
assert (pairs, transparent) == (78, 60)
print(f"{pairs} aligned light/shade pairs including {transparent} transparent studio pairs")

def read(key, shape):
    return np.fromfile(payload("Sky" + key), dtype=np.uint8).reshape(shape) / 255

shape = (1551, 768, 4)
geometry = read("Geometry", shape)
assert all(plane.max() > plane.min() for plane in geometry.transpose(2, 0, 1))
assert (geometry[..., 3] <= geometry[..., 0] + .01).all()
assert (geometry[..., 1] * geometry[..., 3]).max() < .01
cloud = read("Cloud", (256, 768))
assert abs(cloud[:, 0] - cloud[:, -1]).mean() < .05
water = read("Reservoir", (256,256,4))
assert np.max(np.sum((water[:,:,:2]*2-1)**2, axis=-1)) < 1
assert water[:,:,2].min() >= .06 and water[:,:,2].max() <= .29
assert np.ptp(water[:,:,3]) > .5
for dim in [0,1]:
    edge = np.abs(water.take(0,dim)-water.take(-1,dim)).mean()
    assert edge < 1.5*np.abs(np.diff(water,axis=dim)).mean()
lut = read("Film", (32, 32, 32, 4))
diagonal = np.arange(32)
neutral = lut[diagonal, diagonal, diagonal, :3].mean(axis=1)
assert neutral[0] < .1 and neutral[-1] > .9 and (np.diff(neutral) >= 0).all()
for phase in phases:
    plate = read(phase, shape)
    assert np.ptp(plate[..., 3]) > .10, phase
    assert np.ptp(plate[..., :3]) > .05, phase
print(f"Verified {len(expected)} data assets, LUT ordering, tile seam, shore masks and all six light fields")
