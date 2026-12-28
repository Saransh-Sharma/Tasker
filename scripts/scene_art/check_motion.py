"""Compare untouched captures from capture.py --motion --duration 93.
Measure fixed areas in a 393 x 852 point iPhone 16 portrait composition.
"""
from pathlib import Path
import argparse, json, re
import numpy as np
from PIL import Image
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("captures", type=Path, nargs="+")
parser.add_argument("--short", action="store_true", help="Check the 25 second sample set from a 26 second video")
args = parser.parse_args()
samples = [0, 5, 15, 19, 21, 25]
if not args.short:
    samples.extend([45, 62, 64, 65, 90])
default_regions = {
    "sky": (78, 39, 236, 66),
    "flock": (92, 130, 174, 165),
    "disc": (249, 69, 321, 168),
    "lake": (214, 491, 383, 538),
    "title": (19, 68, 168, 92),
    "menu": (337, 91, 362, 112)
}
def area(array, rect):
    x,y,w,h=rect
    return array[y*3:h*3,x*3:w*3]

def run(src):
    regions = default_regions.copy()
    if src.name.startswith("eva-"):
        # The cloud permission prompt occupies the middle of EVA. Sample
        # open water between its composer and the bottom navigation.
        regions["lake"] = (269, 682, 378, 730)
    def frame(t):
        path=src if not t else src.with_name(f'{src.stem}-{t}s.png')
        with Image.open(path) as image:
            assert image.size==(1179,2556)
            rgb=np.asarray(image.convert("RGB"))
            return {name:area(rgb,rect).astype("int16") for name,rect in regions.items()}
    prev=frame(0)
    rows=[]
    for t in samples[1:]:
        now=frame(t)
        stats={}
        for key,arr in now.items():
            change=np.abs(arr-prev[key]).mean(axis=-1)
            stats[key]=dict(mean=round(float(change.mean()),3),over8=int((change>8).sum()))
        # Solid dark glyphs should not move with the sky. Separate the
        # antialiased outline from the interior before measuring registration.
        core=prev['title'].max(axis=-1)<60
        same=now['title'].max(axis=-1)<85
        stable=round(float(same[core].mean()),4) if core.any() else None
        rows.append(dict(end=t,regions=stats,titleInkRetention=stable))
        prev=now
    receipt=src.with_suffix('.frames.txt').read_text()
    match=re.search(r'frames=(\d+) elapsed=([0-9.]+)',receipt)
    if not match:raise ValueError(receipt)
    count=int(match[1])
    elapsed=float(match[2])
    assert elapsed >= (21 if args.short else 90), receipt
    assert all(max(r["regions"][k]["over8"] for k in ("flock","disc","sky"))>30 for r in rows if r["end"]>=21)
    report=dict(sampleTimes=samples,regions=regions,comparisonToPrevious=rows,receipt=receipt)
    src.with_suffix('.motion.json').write_text(json.dumps(report,indent=2)+'\n')
    print(src.stem,count,"frames",round(elapsed,2),"seconds",round((count-1)/elapsed,2),"GPU completions/s")
    for row in rows:
        print(row['end'], {k:r['over8'] for k,r in row['regions'].items()},row['titleInkRetention'])

for arg in args.captures:run(arg)
