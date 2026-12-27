"""Bake aligned beauty and cloud-shadow lighting states for each illustration."""
from pathlib import Path
import sys, os
sys.path.insert(0,str(Path(__file__).parent))
import studio as rig
from valley import landscape
from studio import S, B, start, ROOT
out=ROOT/'build/Alive/props'
out.mkdir(parents=True,exist_ok=True)
rig.OUT=out
kinds={'goals':'GoldenHour','lifeSnapshot':'Morning','progressReflection':'Twilight','compactTimeline':'Dawn','movement':'Midday','insights':'Dawn','routines':'Morning'}
for name in sys.argv[sys.argv.index('--')+1:]:
    if (out/(name+'-shade.png')).exists() and not os.getenv('REBAKE'): continue
    k,mode,layout=name.split('-')
    header=layout=='header'
    if k in kinds and (k!='routines' or header):
        landscape(kinds[k],mode=='dark',layout,len(k))
    else:
        start()
        rig.studio(k,mode=='dark',header)
    # Studio compositions retain 64 pixels of vertical overscan at each
    # edge. Landscape vignettes already have their final horizon framing.
    S.render.resolution_x=1536 if header else (896 if k in kinds and k!='routines' else 768)
    S.render.resolution_y=512 if header else 896
    S.cycles.samples=8
    rig.render(name, name in ('journal-light-card','bodyMetric-light-card','track-dark-header'))
    for obj in S.objects:
        if obj.type=='LIGHT' and (obj.location.x>0 or obj.data.type=='SUN'):
            obj.data.energy*=.14
    S.render.resolution_percentage=42
    S.cycles.samples=5
    rig.render(name+'-shade')
    S.render.resolution_percentage=100
