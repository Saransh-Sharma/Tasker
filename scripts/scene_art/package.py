"""Stage the Blender exports. Run from the project root with Pillow installed."""
import argparse, hashlib, json, re, shutil, subprocess
from pathlib import Path
from PIL import Image, ImageFilter

BASE='27fd56813c8afd3f6fad3ed91b3eed738b0c4908'
ART=Path('build/ArtProof')
STAGE=ART/'stage'
MASTERS=Path('DesignAssets/Blender')
MANIFEST=Path('docs/design/blender/runtime.json')
MOVIE=Path('HeroWelcomeHighCompressMb.mp4')
FILES=[Path(x) for x in subprocess.check_output(['git','ls-files','LifeBoard'],text=True).splitlines()
       if x.lower().endswith(('.png','.jpg','.webp','.pdf')) or Path(x).name in
       {'EvaLottie00-lite.json','lb_confetti.json','loading-animation.json'}]+[MOVIE]

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def stage(path):
    dest=STAGE/path
    dest.parent.mkdir(exist_ok=True,parents=True)
    art=ART/'relief'/path
    if path==MOVIE or path.suffix=='.jpg':
        art=ART/path.name
    if art.is_file():
        shutil.copyfile(art,dest)
        return
    x=re.search(r'@(\d)x',path.name)
    scale=int(x[1]) if x else 1
    resample=Image.Resampling.LANCZOS
    if 'HomeCardScenes' in path.parts or 'AmbientSurfaces' in path.parts:
        header='AmbientSurfaces' in path.parts
        kind=path.parent.stem.split('_')[1].removesuffix('Header')
        if kind=='body':kind='bodyMetric'
        style=path.name.split('@')[0]
        layout='header' if header else 'card'
        master=ART/f'{kind}-{style}-{layout}.png'
        if not master.exists():master=MASTERS/master.name
        image=Image.open(master)
        size=(512*scale,171*scale) if header else (256*scale,256*scale)
        image=image.resize(size,resample)
    elif 'CelestialAtmospheres' in path.parts:
        key=path.parent.stem.removeprefix('Celestial')
        if key.endswith(('Background','Bed')):
            master=ART/(key.removesuffix('Bed').removesuffix('Background')+'.png')
            image=Image.open(master).convert('RGB')
            if key.endswith('Bed'):
                image=image.resize((320,646),resample).filter(ImageFilter.GaussianBlur(15))
        else:
            master=ART/f'disc{key}.png'
            image=Image.open(master).resize((256*scale,)*2,resample)
            assert image.mode=='RGBA' and image.getpixel((0,0))[3]==0
    else:
        assert path.parent.stem in {'AppIcon','AppIcon_WHITE','LifeBoardLogo','LifeBoardSplashIcon'},path
        master=ART/'LifeBoardMark.png'
        image=Image.open(master).convert('RGB').resize(Image.open(path).size,resample)
    if image.mode=='RGBA' and image.getextrema()[3]==(255,255):
        image=image.convert('RGB')
    image.save(dest,compress_level=5)
    return master.name

def record(root,path):
    file=root/path
    assert file.stat().st_size>0,path
    row=dict(path=str(path),sha256=digest(file))
    if path.suffix in {'.png','.jpg','.webp'}:
        with Image.open(file) as image:
            image.load()
            assert image.getbbox() and any(a!=b for a,b in image.getextrema()),path
            row['pixels']=list(image.size)
    return row

def refresh(records):
    for f in ['home-cards/image-generation-manifest.json','ambient-surfaces/manifest.json']:
        path=Path('docs/design')/f
        data=json.loads(path.read_text())
        for entry in data['entries']:
            for asset in entry.get('runtime_assets',[]):
                row=records[asset['path']]
                asset.update(sha256=row['sha256'],pixels=row['pixels'])
                if 'crop_policy' in asset:asset['crop_policy']='Blender orthographic square, full canvas'
                asset['blender_master']=row['master']
        path.write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--install',action='store_true')
    parser.add_argument('--verify',action='store_true')
    parser.add_argument('--catalog',choices=['HomeCardScenes','AmbientSurfaces','CelestialAtmospheres'])
    args=parser.parse_args()
    if args.verify:
        records=json.loads(MANIFEST.read_text())['assets']
        assert set(records)==set(map(str,FILES))
        for path in FILES:
            for k,v in record(Path('.'),path).items():assert records[str(path)][k]==v,path
        for r in records.values():
            if 'master' in r:assert digest(MASTERS/r['master'])==r['master_sha256'],r['master']
        print('Verified',len(FILES),'runtime assets')
        return
    records=json.loads(MANIFEST.read_text())['assets'] if args.catalog else {}
    selected=[p for p in FILES if not args.catalog or args.catalog in p.parts]
    for path in selected:
        master=stage(path)
        row=record(STAGE,path)
        if master:
            row['master']=master
            source=ART/master if (ART/master).exists() else MASTERS/master
            row['master_sha256']=digest(source)
        records[str(path)]=row
    if args.install:
        MASTERS.mkdir(exist_ok=True,parents=True)
        for name in {r['master'] for r in records.values() if 'master' in r}:
            if (ART/name).exists() and any(records[str(p)].get('master')==name for p in selected):
                shutil.copyfile(ART/name,MASTERS/name)
        for path in selected:shutil.copyfile(STAGE/path,path)
        MANIFEST.parent.mkdir(exist_ok=True,parents=True)
        MANIFEST.write_text(json.dumps(dict(source_revision=BASE,assets=records),indent=2)+'\n')
        refresh(records)
    print('Installed' if args.install else 'Staged',len(selected),'assets')
if __name__=='__main__':main()
