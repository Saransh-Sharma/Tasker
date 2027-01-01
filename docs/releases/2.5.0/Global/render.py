"""Render the localized HTML campaign from unmodified simulator captures."""
import argparse
import json
from pathlib import Path
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parent
art = root / "art"
app = root.parents[3] / 'LifeBoard'
features = json.loads((root.parent / 'screenshots.json').read_text())
script = (art / 'layout.js').read_text().replace('/*POSE*/', (art / 'compose.js').read_text())
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('locales', nargs='*')
parser.add_argument('--skip-existing', action='store_true')
parser.add_argument('--proof', type=Path, help='Also capture unsplit reference PNGs here')
args = parser.parse_args()
codes = args.locales or sorted(p.stem for p in (root/'listings').glob('*.json'))
listings = {c: json.loads((root/'listings'/(c+'.json')).read_text()) for c in codes}
landscape = (app / 'Assets.xcassets/FolioRidge.imageset/ridge.png').as_uri()
errors = []
with sync_playwright() as pw:
    browser = pw.chromium.launch()
    for device, w, h, cut in [('iPhone',1320,2868,744), ('iPad',2064,2752,664)]:
        page = browser.new_page(viewport={'width':w,'height':h}, device_scale_factor=1)
        page.goto((art / 'store.html').as_uri())
        page.evaluate("""async url=>{
          const im=new Image(); im.src=url; await im.decode()
          document.body.style.setProperty("--image","url("+url+")")
        }""",landscape)
        page.add_script_tag(path=str(app/'Resources/Botijo/botijo.js'))
        for i, row in enumerate(features, 1):
            name = f"{i:02d}-{row['id']}.png"
            url = (root.parent / 'Sources' / device / name).as_uri()
            body = art/'bodies'/device/name
            pose, count, sizes = None, 0, []
            for code in codes:
                header = art/'headers'/code/device/name
                if args.skip_existing and body.exists() and header.exists():
                    continue
                try:
                    metrics = page.evaluate(script, dict(row=row, code=code, copy=listings[code]['screens'][i-1],
                                                         url=url, pad=device=='iPad', pose=pose))
                    if not pose:
                        pose = metrics['pose']
                        if not body.exists() or not args.skip_existing:
                            page.screenshot(path=body,clip=dict(x=0,y=cut,width=w,height=h-cut))
                    page.screenshot(path=header,clip=dict(x=0,y=0,width=w,height=cut))
                    if args.proof:
                        page.screenshot(path=args.proof/code/device/name)
                    sizes.append((metrics['headline'], metrics['bubble']))
                    count += 1
                except Exception as exc:
                    errors.append((code,device,name,str(exc).splitlines()[0]))
                    print(errors[-1],flush=True)
            if sizes:
                print(device,name,count,'min sizes',*[min(a) for a in zip(*sizes)],flush=True)
        page.close()
    browser.close()
if errors:
    raise SystemExit(f'{len(errors)} failed layouts')
