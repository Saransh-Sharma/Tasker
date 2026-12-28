"""Reduce three alternating offscreen runs from the same host and workload.

Keep the old shader plus its original check_metal.swift together. Point the
old harness at its own shader so the binding layout and history type match.
Save output to previous1.log ... previous3.log, current1.log ... current3.log
and a separate check_metal.swift --interaction run in pulse.log.
"""
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re
from statistics import median
import sys

root=Path(sys.argv[1])
phases=set("Morning Night Dawn Midday GoldenHour Twilight".split())
modes=("spatial","temporal","temporal + scroll shutter")
sizes=("590×1278","393×852")
pattern=re.compile(r'(.+) (\w+) (spatial|temporal|temporal \+ scroll shutter) (\d+×\d+) 60 GPU samples · median ([\d.]+) ms · p95 ([\d.]+) ms')
machines=set()
def read(path):
    values={}
    for line in path.read_text().splitlines():
        match=pattern.fullmatch(line)
        if not match:continue
        machine,phase,mode,size,mid,tail=match.groups()
        machines.add(machine)
        assert phase in phases and mode in modes and size in sizes
        key=(phase,mode,size)
        assert key not in values
        assert 0 < float(mid) <= float(tail)
        values[key]=(float(mid),float(tail))
    assert len(values)==36,path
    return values
samples=defaultdict(list)
for name in ('previous','current'):
    for i in range(1,4):
        for (_,mode,size),values in read(root/f'{name}{i}.log').items():
            samples[(name,mode,size)].append(values)
read(root/'pulse.log')
assert len(machines)==1
rows=[]
for size in sizes:
    for mode in modes:
        row={"pixels":size,"mode":mode}
        for name in ("previous","current"):
            group=samples[(name,mode,size)]
            assert len(group)==18
            mid,tail=[round(median(x),4) for x in zip(*group)]
            row[name]=dict(medianMs=mid,medianOfP95Ms=tail)
        rows.append(row)
        print(size,mode,row["previous"]["medianMs"],"→",row["current"]["medianMs"],"ms")
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
result=dict(gpu=machines.pop(),scope="Offscreen compute only. Median of 18 phase and trial medians and median of their p95s. No SwiftUI, asset loading, compositing, or presentation.",
            samplesPerRun=60,phases=sorted(phases),trials=3,trialOrder=["previous/current","current/previous","previous/current"],
            previousShader=digest(root/"previous.metal"),currentShader=digest(Path("LifeBoard/Foundation/Design/ScenicPass.metal")),
            interactionSmokeCases=36,measurements=rows)
(root/'gpu.json').write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
