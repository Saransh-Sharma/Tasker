"""Validate identity-sensitive coverage and timing against the pinned app."""
import base64, io, json, subprocess
from pathlib import Path
from PIL import Image
from package import BASE, MANIFEST

def original(path):
    return subprocess.check_output(['git','show',f'{BASE}:{path}'])

def alpha(image):
    return image.convert('RGBA').getchannel('A').tobytes()

count=frames=0
records=json.loads(MANIFEST.read_text())['assets']
for name,row in records.items():
    path=Path(name)
    if 'master' in row:continue
    src=original(path)
    assert src!=path.read_bytes(),name
    if path.suffix in ('.png','.webp'):
        with Image.open(io.BytesIO(src)) as a,Image.open(path) as b:
            assert a.size==b.size and alpha(a)==alpha(b),name
        count+=1
    if path.suffix=='.json':
        a,b=json.loads(src),json.loads(path.read_bytes())
        for key in ['w','h','ip','op','fr']:
            assert a.get(key)==b.get(key),name
        if 'EvaLottie' in name:
            assert a['layers']==b['layers']
            assert len(a['assets'])==len(b['assets'])==214
            for x,y in zip(a['assets'],b['assets']):
                def decode(d):
                    return Image.open(io.BytesIO(base64.b64decode(d.pop('p').split(',')[1])))
                with decode(x) as left,decode(y) as right:
                    assert left.size==right.size and alpha(left)==alpha(right),frames
                assert x==y
                frames+=1
assert (count,frames)==(125,214)
print('Identical dimensions and alpha for',count,'images and',frames,'Lottie frames. Timeline checks passed.')
