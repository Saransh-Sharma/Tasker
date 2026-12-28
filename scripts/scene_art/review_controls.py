"""Verify the mixed-build experiment and show all four unmodified phone screens."""
from pathlib import Path
import sys
from PIL import Image
import numpy as np

root=Path(sys.argv[1])
def signature(variant):
    return {line.split()[1]:line.split()[0] for line in (root/(variant+'.sha256')).read_text().splitlines()}

variants=['before','artwork','visibility','after']
original,art,style,combined=map(signature,variants)
for key in ['Assets.car','LifeBoard.debug.dylib']:
    assert original[key]!=combined[key]
    assert art[key]==(combined if key=='Assets.car' else original)[key]
    assert style[key]==(original if key=='Assets.car' else combined)[key]

body="""<!doctype html><html lang="en"><meta name="viewport" content="width=device-width, initial-scale=1"><meta charset="utf-8">
<title>LifeBoard · Catalog and presentation</title>
<style>
body{font:16px system-ui;background:#15232d;color:#fff2db;padding:12px;max-width:1370px;margin:auto}
h1{font:32px Georgia}p{max-width:780px;line-height:1.6}
section{display:grid;gap:14px;grid-template-columns:repeat(auto-fit,minmax(min(280px,100%),1fr))}
a{color:inherit}img{width:100%;border-radius:20px;margin-top:10px}
</style><h1>Lighting and presentation</h1><p>Original code with each asset catalog, followed by the revised code with each catalog. All four captures use the same iPhone simulator, route, type size, appearance and daypart. The diagnostic builds exchange only the main Assets.car. The executable and catalog hashes have been verified. Runtime task state may differ between launches.</p>"""
for scene in ['insights','home','sleep']:
    phase='goldenHour' if scene=='insights' else 'morning'
    body+='<h2>'+scene.capitalize()+'</h2><section>'
    images=[]
    for label,variant in zip(['Original','New catalog only','New presentation only','Combined'],variants):
        path=f'{variant}/{scene}-{phase}-light-mixed.png'
        with Image.open(root/path) as im:
            images.append(np.array(im.convert('RGB').resize((320,694)),dtype=float))
        body+=f'<a href="{path}">{label}<img src="{path}" alt="{scene} · {label}"></a>'
    print(scene,'area changed by catalog under revised presentation',round((abs(images[3]-images[2]).mean(axis=2)>=20).mean()*100,1),'%')
    body+='</section>'
(root/'controls.html').write_text(body+'</html>')
