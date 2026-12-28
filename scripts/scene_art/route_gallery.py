"""Index single-state captures separately from matched comparisons."""
import hashlib
import html
import json
import re
import sys
from pathlib import Path

folder = Path(sys.argv[1])
manifest = folder.with_suffix('.sha')
build = {}
if manifest.is_file():
    for line in manifest.read_text().splitlines():
        digest, filename = line.split(maxsplit=1)
        build[Path(filename).name] = digest

rows, cards = [], []
for path in sorted(folder.glob("*-mixed.png")):
    route, phase, appearance, layout = path.stem.rsplit('-', 3)
    receipt = json.loads(path.with_suffix(".json").read_text())
    assert receipt['requested'] == route
    assert receipt['firstFrame'].lower().startswith(f"celestial{phase.lower()}background ")
    installed=build
    override=path.with_suffix(".sha")
    if override.is_file():
        installed={Path(line.split(maxsplit=1)[1]).name:line.split()[0]
                   for line in override.read_text().splitlines() if line.strip()}
        assert set(installed)==set(build)
    rows.append(dict(file=path.name, screenshot=hashlib.sha256(path.read_bytes()).hexdigest(),
                     observed=receipt, phase=phase, appearance=appearance, build=installed))
    label = re.sub("([a-z])([A-Z])", r"\1 \2", route.replace("settings-", ""))
    label = {"task": "Task editor", "focus": "Focus · no active session",
             "insight Evidence": "Insights · no evidence yet", "reflection": "Journal · weekly reflection",
             "week": "Plan · week", "body": "Body mass", "journal": "Journal library", "eva History": "EVA history",
             "llm": "EVA preferences", "chats": "Chat behavior", "eva": "EVA"}.get(label, label[0].upper()+label[1:])
    if route.startswith("settings-"): label = "Settings · " + label
    filename = html.escape(path.name, quote=True)
    cards.append(f'<figure><figcaption>{html.escape(label)}<span>{phase} · {appearance}</span></figcaption>'
                 f'<a href="{filename}"><img loading="lazy" alt="{html.escape(route)}" src="{filename}" '
                 f'width="1179" height="2556"></a></figure>')

assert rows
(folder / 'observations.json').write_text(json.dumps(rows, indent=2) + '\n')
(folder / 'index.html').write_text("""<!doctype html><html lang="en">
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>LifeBoard · Screen review</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#102028;color:#f7eedf;font:16px system-ui,sans-serif}
main{max-width:1220px;margin:auto;padding:20px}h1{font:normal 34px Georgia;margin:6px 0}
p,span{color:#b5cbd0;line-height:1.45}span{font-size:13px;display:block;margin-top:2px}
section{display:grid;gap:25px;grid-template-columns:repeat(auto-fit,minmax(min(280px,100%),1fr))}
figure{margin:0}figcaption,a{margin-bottom:10px;color:#ffd8a1}
img{width:100%;height:auto;display:block;border-radius:18px}
</style><main><h1>LifeBoard screens</h1>
<p>iPhone 16 Simulator · Tap a screen to open its full capture. The screens marked “Missing” show how a route opens when the original record is absent. The system can display a fallback.</p>
<p><a href="../index.html">Before and after</a> · <a href="observations.json">Capture details</a></p>
<section>""" + '\n'.join(cards) + '</section></main></html>\n')
print(len(rows), "captures indexed")
