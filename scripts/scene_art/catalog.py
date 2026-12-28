"""Build a local, side-by-side review of every bundled still image family."""
from pathlib import Path
import sys,subprocess,html,json,shutil
from package import BASE,MANIFEST
root=Path(sys.argv[1])
rows=[]
seen=set()
data=json.loads(MANIFEST.read_text())['assets']
for key,row in data.items():
    path=Path(key)
    if path.suffix not in {'.png','.jpg','.webp'}:continue
    if any(x in path.name for x in ('@1x','@2x')):continue
    if 'appiconset' in key and row['pixels'][0]!=1024:continue
    if 'LifeBoardSplashIcon' in key and '@3x' not in key:continue
    if 'master' in row and row['master'] in seen:continue
    if 'master' in row:seen.add(row['master'])
    first=path.parent.stem
    title=first.replace('HomeCardScene_','Card · ').replace('AmbientSurface_','Header · ')
    if 'Header ·' in title or 'Card ·' in title:title+=' · '+path.name.split('@')[0]
    if 'imageset' not in key:title+=' · '+path.name
    if 'Celestial' in key and 'Bed' in key: title+=' · wide underlay'
    name=f'{len(rows):03d}'+path.suffix
    before=root/'old'/name
    after=root/'new'/name
    for d in [before,after]:d.parent.mkdir(exist_ok=True,parents=True)
    before.write_bytes(subprocess.check_output(['git','show',f'{BASE}:{key}']))
    shutil.copyfile(path,after)
    rows.append(f'<article><h2>{html.escape(title)}</h2><div><a href="old/{name}"><img loading="lazy" alt="Original" src="old/{name}"></a><a href="new/{name}"><img loading="lazy" alt="Blender" src="new/{name}"></a></div><small>{html.escape(key)}</small></article>')
(root/'index.html').write_text('''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>LifeBoard · Art library</title><style>
body{margin:auto;background:#1e2932;color:#f9f2e2;font:16px system-ui;padding:12px;max-width:1080px}
h1{font:32px Georgia}header{background:#1e2932;position:sticky;top:0;padding:12px 0}input{background:#354550;color:white;border:0;border-radius:8px;padding:12px;width:180px}
h2{font-size:16px}article{border-top:1px solid #547070;margin:24px 0}
div{display:flex;gap:12px}a{width:50%;background:#f0e5d6;border-radius:12px}img{display:block;width:100%;height:min(46vw,460px);object-fit:contain}
small{color:#b4c7cf;overflow-wrap:anywhere}</style><h1>LifeBoard art library</h1><header><input type="search" aria-label="Filter images" placeholder="Filter images"> Original on the left · Blender on the right</header>''' +'\n'.join(sorted(rows))+'''
<script>document.querySelector('input').oninput=e=>{for(let a of document.querySelectorAll('article'))a.hidden=!a.innerText.toLowerCase().includes(e.target.value.toLowerCase())}</script></html>''')
print(len(rows),'comparisons')
