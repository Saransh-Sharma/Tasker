"""Run with Blender. Preserve Lottie timing and geometry, including embedded WebP masks."""
from pathlib import Path
import sys, json, base64, subprocess, os, tempfile
sys.path.insert(0,str(Path(__file__).parent))
from relief import STAGE,ROOT,rgba,emboss,bpy

def palette(image):
    for node in walk(image):
        if node.get('ty')=='gf' and node['g']['k']['k']==[0,1,1,1,1,0,0,0]:
            node['g']['k']['k']=[0,1,.94,.80,1,.085,.18,.29]
        if node.get('ty') in ('fl','st') and not node['c']['a']:
            color=node['c']['k']
            m=bpy.data.materials.new('Enamel')
            m.diffuse_color=[v**2.2 for v in color[:3]]+[1]
            color[:3]=[round((v*.85+bias)**(1/2.2),5) for v,bias in zip(m.diffuse_color,[.082,.043,.028])]
def walk(tree):
    if isinstance(tree,dict):
        yield tree
        for val in tree.values(): yield from walk(val)
    elif isinstance(tree,list):
        for val in tree: yield from walk(val)

for path in map(Path,['LifeBoard/LifeBoardDesign/Animations/lb_confetti.json','LifeBoard/Features/Eva/loading-animation.json','LifeBoard/Features/Eva/EvaLottie00-lite.json']):
    movie=json.loads((Path(os.getenv('INPUT','.'))/path).read_bytes())
    if 'EvaLottie' in path.name:
        with tempfile.TemporaryDirectory() as tmp:
            file=Path(tmp)/'frame.webp'
            # Use Pillow solely as a codec. Blender computes lighting per frame.
            codec="""from PIL import Image
import sys,io,base64
while True:
    data=sys.stdin.buffer.read(720*405*4)
    if not data:break
    out=io.BytesIO()
    Image.frombytes('RGBA',(720,405),data).save(out,format='WEBP',quality=91,method=3)
    print(base64.b64encode(out.getvalue()).decode(),flush=True)"""
            with subprocess.Popen([str(ROOT/'.venv/bin/python'),'-c',codec],stdin=subprocess.PIPE,stdout=subprocess.PIPE) as process:
                for frame in movie['assets']:
                    prefix,src=frame['p'].split(',')
                    assert (frame['w'],frame['h'])==(720,405)
                    file.write_bytes(base64.b64decode(src))
                    pixels=emboss(rgba(file))
                    process.stdin.write((pixels*255+.5).clip(0,255).astype('uint8').tobytes())
                    process.stdin.flush()
                    data=process.stdout.readline().strip()
                    assert data
                    frame['p']=prefix+','+data.decode()
                process.stdin.close()
    else:
        palette(movie)
    target=STAGE/path
    target.parent.mkdir(exist_ok=True,parents=True)
    target.write_text(json.dumps(movie,separators=(',',':')))
    print('EXPORTED',target,flush=True)
