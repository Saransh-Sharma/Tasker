"""Sample the two light-appearance titles and adjacent sky in recorded screens.

sRGB luminance estimates for these fixed simulator screenshots only. Report
rather than gate on percentile estimates of ink and sky. This is not a test
of all labels, accessibility modes, color profiles or keyboard appearance.
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

root = Path(sys.argv[1])
titles = {"home-morning-light-mixed": (20,72,165,93),
          "eva-dawn-light-mixed": (20,75,56,91)}
samples = [0,5,15,19,21,25,45,62,64,65,90]
report = {}
for screen, rect in titles.items():
    x1,y1,x2,y2 = [v*3 for v in rect]
    rows = []
    for second in samples:
        path = root / (screen + (f'-{second}s' if second else '') + '.png')
        with Image.open(path) as frame:
            assert frame.size == (1179,2556)
            data = np.asarray(frame)[y1-18:y2,x1:x2,:3] / 255
        linear = np.where(data <= .04045, data/12.92, ((data+.055)/1.055)**2.4)
        y = .2126*linear[:,:,0] + .7152*linear[:,:,1] + .0722*linear[:,:,2]
        assert np.isfinite(y).all() and 0 <= y.min() <= y.max() <= 1
        # Estimate solid type using the darkest 5th percentile. Sample a
        # 4pt strip 2pt above the title, away from the antialiased outline.
        ink = np.quantile(y[18:], .05)
        sky = np.quantile(y[:12], .10)
        rows.append({"time":second, "ink":round(float(ink),4), "sky":round(float(sky),4),
                     "estimatedRatio":round(float((sky+.05)/(ink+.05)),2)})
    report[screen] = {"titleInPoints": rect, "samples": rows}
    ratios = [row["estimatedRatio"] for row in rows]
    print(screen, min(ratios), "to", max(ratios))
(root / "headers.json").write_text(json.dumps(report,indent=2)+"\n")
