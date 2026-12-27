"""Compare actual simctl captures without retouching them."""
from pathlib import Path
import sys,json,hashlib
from PIL import Image
import numpy as np
root=Path(sys.argv[1])
pairs=[]
for file in sorted((root/'before').glob('*.png')):
    other=root/'after'/file.name
    if not other.is_file():continue
    route,phase,style,layout=file.stem.rsplit('-',3)
    with Image.open(file) as a,Image.open(other) as b:
        assert a.size==b.size
        def sample(frame):
            return np.asarray(frame.convert('RGB').resize((320,round(320*a.height/a.width)),Image.Resampling.LANCZOS),dtype=float)
        diff=np.abs(sample(a)-sample(b))
        clip=root/'motion'/file.with_suffix('.mp4').name
        pairs.append(dict(file=file.name,route=route,phase=phase,appearance=style,layout=layout,
            motion=('motion/'+clip.name) if clip.is_file() else '',
            size=a.size,before=hashlib.sha256(file.read_bytes()).hexdigest(),after=hashlib.sha256(other.read_bytes()).hexdigest(),
            changedPercent=round(float((diff.mean(axis=-1)>=20).mean())*100,1)))
pairs.sort(key=lambda x:(x['route']!='home',x['route']!='eva',x['phase']!='morning',x['appearance']!='light',x['route']))
assert pairs
for pair in pairs:
    receipt=(root/'after'/pair['file']).with_suffix('.json')
    if receipt.exists():
        pair['observed']=json.loads(receipt.read_text())
    for run in ('before','after'):
        manifest = root/('baseline.sha' if run=='before' else 'after.sha')
        # A layout-only follow-up can replace an individual matched screen.
        override = (root / run / pair['file']).with_suffix('.sha')
        if override.is_file():
            manifest = override
        if manifest.exists():
            pair[run+'Build'] = {Path(line.split(maxsplit=1)[1]).name:line.split()[0]
                for line in manifest.read_text().splitlines() if line.strip()}
(root/'pairs.json').write_text(json.dumps(pairs,indent=2)+'\n')
(root/'index.html').write_text("""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>LifeBoard • Artwork comparison</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#151b23;color:#f7eedf;font:15px system-ui,sans-serif}
main{max-width:860px;margin:auto;padding:18px}h1{font:normal 32px Georgia;margin:6px 0 12px}
p{color:#bdc6ce;line-height:1.45}nav{display:flex;flex-wrap:wrap;gap:10px;margin:16px 0}
button,select{background:#243344;color:inherit;border:1px solid #506072;border-radius:12px;padding:10px;font:inherit}
button{cursor:pointer}button[aria-pressed=true]{color:#101a20;background:#ffca85}
.pair{display:flex;gap:14px;justify-content:center}figure{margin:0;max-width:393px;flex:1;min-width:0}
img,video{border-radius:18px;width:100%;display:block}
video{max-width:393px;margin:auto}details{margin-top:14px}summary{cursor:pointer;color:#ffca85;margin-bottom:12px}
details[hidden]{display:none}figcaption{margin-bottom:7px;color:#f7ce93}
body[data-view=before] .after,body[data-view=after] .before{display:none}
@media(max-width:620px){main{padding:10px}.pair{gap:6px}img{border-radius:10px}h1{font-size:26px}}
</style><main><h1>LifeBoard in changing light</h1>
<p>iPhone 16 Simulator · 393 × 852 pt · Light and dark appearances</p>
<nav><select aria-label="Screen" id="routes"></select><button data-mode="before">Before</button><button data-mode="both">Both</button><button data-mode="after">After</button></nav>
<div class="pair"><figure class="before"><figcaption>Before</figcaption><a><img alt="Original screen"></a></figure>
<figure class="after"><figcaption>Adaptive Depth</figcaption><a><img alt="Upgraded screen"></a></figure></div>
<details id="clip" hidden><summary>Watch the recorded motion</summary><video controls muted playsinline preload="metadata"></video></details>
<p>Choose a screen and switch between versions at full phone width. Tap either image to open the unmodified capture.</p>
<p id="resources"></p>
<p>Both runs used the same simulated device, scene settings and seeded workspace. Plan uses the running clock. Home and Capture can show a different task or start time as the workspace loads. The system keyboard can change how far Capture scrolls to keep the title field visible. Still captures hold the sky at a fixed time. These images show composition and readability. They do not measure frame rate.</p></main>
<script>
const pairs="""+json.dumps(pairs)+""";
const list=document.querySelector('select');
const resources=""" + json.dumps([dict(href=href,name=label) for href,label in [
            ('LifeBoard-phone.html','Offline viewer'),('extra-final/index.html','More screens'),
            ('overall/index.html','Full upgrade'),('art/index.html','Blender artwork'),('pairs.json','Capture details')] if (root/href).is_file()]) + """;
for (const {href,name} of resources){
 let a=document.createElement('a'); a.textContent=name; a.href=href;
 a.style.cssText='color:#ffca85;display:inline-block;margin:0 16px 6px 0';document.querySelector('#resources').append(a);
}
for(const pair of pairs)list.add(new Option([pair.route,pair.phase,pair.appearance,pair.layout].join(' · '),pair.file));
function paint(){
    let viewer=document.querySelector("video"), section=document.querySelector("#clip");
    viewer.pause();viewer.removeAttribute("src");section.open=false;
    let movie=pairs[list.selectedIndex].motion;
    section.hidden=!movie;
    if(movie) viewer.src=movie;
    for (const key of ['before','after']){let link=document.querySelector('.'+key+' a');link.href=key+'/'+list.value;link.firstChild.src=link.href;}}
function display(mode){document.body.dataset.view=mode;for(let b of document.querySelectorAll('button'))b.setAttribute('aria-pressed',String(b.dataset.mode===mode));}
list.onchange=paint;for(let b of document.querySelectorAll('button'))b.onclick=()=>display(b.dataset.mode);
display(innerWidth<620?'after':'both');paint()
</script></html>""")
print([(p['file'],p['changedPercent']) for p in pairs])
