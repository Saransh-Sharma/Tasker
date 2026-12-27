"""Build an offline, phone-width viewer for simctl comparison pairs."""
import base64
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(sys.argv[1])
pairs = json.loads((root / "pairs.json").read_text())
items = []
with tempfile.TemporaryDirectory() as tmp:
    for pair in pairs:
        route = pair["route"]
        title = {"eva": "EVA", "journal": "Journal search", "evaHistory": "EVA history", "settings-chats": "Chat settings",
                 "settings-eva": "EVA settings", "settings-models": "Model settings",
                 "dayClose": "Day close", "body": "Body metrics"}.get(route, route.capitalize())
        item = dict(name=title, phase=pair["phase"].replace("goldenHour", "golden hour"),
                    style=pair["appearance"])
        for side in ("before", "after"):
            original = root / side / pair["file"]
            assert hashlib.sha256(original.read_bytes()).hexdigest() == pair[side]
            preview = Path(tmp) / "preview.jpg"
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "88",
                            "-Z", "1704", str(original), "--out", str(preview)],
                           stdout=subprocess.DEVNULL, check=True)
            item[side] = "data:image/jpeg;base64," + base64.b64encode(preview.read_bytes()).decode()
        items.append(item)
# Alternate screens before looking at all twelve versions of the same header.
priority = ["home morning light", "eva dawn light", "home night dark", "track twilight light",
            "plan morning light", "insights golden hour light", "goals morning light",
            "movement morning light", "eva night dark"]
def key(item):
    name = f"{item['name'].lower()} {item['phase']} {item['style']}"
    return priority.index(name) if name in priority else len(priority)

items.sort(key=key)
template = """<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>LifeBoard · Before and after</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#101e24;color:#fff8e7;font:15px system-ui,sans-serif}
main{margin:auto;max-width:600px;height:100vh;height:100dvh;display:flex;flex-direction:column;
padding:max(env(safe-area-inset-top),8px) 10px max(env(safe-area-inset-bottom),10px);gap:9px}
header,footer,nav{display:flex;justify-content:space-between;align-items:center;gap:8px}
header{font-size:13px;letter-spacing:.03em;padding:0 4px;color:#bbcfd0}
strong{font:normal 22px Georgia,serif;letter-spacing:0;color:#fce6c2}
button,select{appearance:none;border:0;cursor:pointer;border-radius:14px;background:#24383e;color:inherit;
font:inherit;min-width:44px;height:44px;touch-action:manipulation}
select{flex:1;text-align:center;padding:0 6px}nav button{font-size:23px}
figure{margin:0;flex:1;min-height:0;position:relative;touch-action:pan-y pinch-zoom}
img{height:100%;width:100%;position:absolute;inset:0;object-fit:contain}
footer button{flex:1;font-weight:500}button[aria-pressed=true]{background:#ffdaa1;color:#152626}
small{display:block;text-align:center;font-size:12px;color:#b6cece}
@media(max-height:610px){header,small{display:none}}
</style></head><body><main>
<header><strong>LifeBoard</strong><span id="position"></span></header>
<nav><button aria-label="Previous comparison" id="prev">‹</button>
<select aria-label="Screen and light" id="screen"></select>
<button aria-label="Next comparison" id="next">›</button></nav>
<figure><img id="before" alt="Before"><img id="after" alt="Adaptive Depth"></figure>
<footer><button data-mode="before">Before</button><button data-mode="after">Adaptive Depth</button></footer>
<small>Tap the screen to switch · Swipe to browse · iPhone 16 Simulator</small>
</main><script>
const rows=DATA;
const select=document.getElementById("screen"), frame=document.querySelector('figure');
const buttons=document.querySelectorAll("footer button");
for (let row of rows) select.add(new Option([row.name,row.phase,row.style].join(" · ")));
let mode="after", startX;
function show(value){
  mode=value;
  for(let btn of buttons)btn.setAttribute('aria-pressed',String(btn.dataset.mode===mode));
  for(let side of ['before','after']) document.getElementById(side).hidden=(mode!==side);
}
function render(i){
  select.selectedIndex=(i+rows.length)%rows.length;
  const row=rows[select.selectedIndex];
  document.getElementById("position").textContent=(select.selectedIndex+1)+" / "+rows.length;
  for(let side of ['before','after']) {
    const img=document.getElementById(side);
    img.src=row[side]; img.alt=[row.name,row.phase,row.style,side].join(" ");
  }
  show(mode);
}
function toggle(){show(mode==='after'?'before':'after')}
select.onchange=()=>render(select.selectedIndex);
document.getElementById('prev').onclick=()=>render(select.selectedIndex-1);
document.getElementById('next').onclick=()=>render(select.selectedIndex+1);
for(let btn of buttons)btn.onclick=()=>show(btn.dataset.mode);
frame.onpointerdown=e=>{startX=e.clientX;frame.setPointerCapture(e.pointerId)};
frame.onpointercancel=()=>startX=undefined;
frame.onpointerup=e=>{
  if(startX===undefined)return;
  const dx=e.clientX-startX;startX=undefined;
  if(Math.abs(dx)>46)render(select.selectedIndex+(dx>0?-1:1));
  else toggle();
};
document.onkeydown=e=>{
  if(e.target===select)return;
  if(e.key==='ArrowRight')render(select.selectedIndex+1);
  if(e.key==='ArrowLeft')render(select.selectedIndex-1);
  if(e.key===' '&&e.target===document.body){e.preventDefault();toggle()}
};
render(0);
</script></body></html>
"""
(root / "LifeBoard-phone.html").write_text(template.replace("DATA", json.dumps(items, separators=(",", ":"))))
