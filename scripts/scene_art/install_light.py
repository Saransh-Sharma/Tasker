"""Install only validated Blender outputs. Keep generated textures outside the image color pipeline."""
from pathlib import Path
import numpy as np
import hashlib, json, shutil, sys, io
from PIL import Image
from package import ART, MASTERS, digest
output=Path('build/Alive')
plates=output/'bakes'
root=Path('LifeBoard/Assets.xcassets/SceneLighting')
root.mkdir(parents=True,exist_ok=True)
index=Path('docs/design/blender/lighting.json')
manifest=json.loads(index.read_text()) if index.exists() else {}
info={'author':'xcode','version':1}
(root/'Contents.json').write_text(json.dumps(dict(info=info))+'\n')

def data(name,blob):
    dest=root/(name+'.dataset')
    dest.mkdir(exist_ok=True)
    (dest/'Contents.json').write_text(json.dumps(dict(info=info,data=[dict(filename='payload.bin',idiom='universal')]))+'\n')
    (dest/'payload.bin').write_bytes(blob)
    manifest[name]=dict(bytes=len(blob),sha256=hashlib.sha256(blob).hexdigest())

def sky():
    # Periodic anisotropic fractal density in sky coordinates. Store a single
    # byte per texel for the CPU alpha mask and the Metal reflection sampler.
    y,x=np.mgrid[0:256,0:768]
    rng=np.random.default_rng(1901)
    field=0
    for octave in range(7):
        k=2**octave
        u,v=x/768*5*k,y/256*8*k
        i,j=u.astype(int),v.astype(int)
        a,b=u-i,v-j
        a=a*a*(3-2*a);b=b*b*(3-2*b)
        grid=rng.normal(size=(8*k+1,5*k))
        sample=lambda dx,dy:grid[j+dy,(i+dx)%(5*k)]
        field+=((sample(0,0)*(1-a)+sample(1,0)*a)*(1-b)+(sample(0,1)*(1-a)+sample(1,1)*a)*b)*k**-.63
    cloud=np.clip((field+.12)*.58,0,1)
    mask=(255*cloud*cloud*(3-2*cloud)).astype('uint8')
    (plates/'Cloud.bin').write_bytes(mask.tobytes())
    for key in ['Morning','Dawn','Midday','GoldenHour','Twilight','Night','Film','Geometry','Cloud']:
        src=plates/(key+'.bin')
        assert src.stat().st_size==dict(Film=32**3*4,Cloud=768*256).get(key,768*1551*4)
        data('Sky'+key,src.read_bytes())
        if key not in ('Cloud','Geometry','Film'):
            shutil.copyfile(plates/(key+'.png'),ART/(key+'.png'))
    shutil.copyfile(plates/'Daylight.blend',MASTERS/'Scenes/Daylight.blend')

def delivery(source, layout):
    # The studio camera includes headroom for the square crop. Use exactly
    # the same centre and aspect for radiance and cloud response.
    with Image.open(source) as image:
        if layout == 'header' or image.width == image.height:
            return source.read_bytes()
        if image.height < image.width:
            raise ValueError(f'Unexpected crop in {source}')
        top=(image.height-image.width)//2
        out=io.BytesIO()
        image.crop((0,top,image.width,top+image.width)).save(out,format='PNG',compress_level=4)
        return out.getvalue()

def props():
    for source in sorted(output.glob('props/*-shade.png')):
        k,mode,layout,_=source.stem.split('-')
        name='AmbientSurface_'+('body' if k=='bodyMetric' else k)+'Header' if layout=='header' else 'HomeCardScene_'+k
        with Image.open(source) as im: im.verify()
        if k not in ('goals','lifeSnapshot','progressReflection','compactTimeline','movement','insights') and not (k=='routines' and layout=='header'):
            for file in [source, source.with_name(source.name.replace('-shade',''))]:
                with Image.open(file) as image:
                    assert image.mode == 'RGBA' and image.getpixel((0,0))[3] == 0, f'Opaque studio film in {file}'
        data('Shade_'+name+'_'+mode,delivery(source,layout))
        original=source.name.replace('-shade','')
        (ART/original).write_bytes(delivery(source.with_name(original),layout))
        blend=source.with_name(original).with_suffix('.blend')
        if blend.exists():shutil.copyfile(blend,MASTERS/'Scenes'/blend.name)

if __name__=='__main__':
    if 'sky' in sys.argv or 'water' in sys.argv:
        water=(plates/'Reservoir.bin').read_bytes()
        assert len(water)==256*256*4
        data('SkyReservoir',water)
    if 'sky' in sys.argv: sky()
    if 'props' in sys.argv: props()
    index.write_text(json.dumps(manifest,indent=2,sort_keys=True)+'\n')
    for name,m in manifest.items():
        assert digest(root/(name+'.dataset')/'payload.bin')==m['sha256']
    print(len(manifest),'lighting datasets verified')
