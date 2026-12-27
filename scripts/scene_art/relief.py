"""Bake shallow bas-reliefs inside Blender from the original silhouette and pigment.
The Blender image API supplies the original masks and the studio HDR environment.
The CPU baker shares no state between cells, so an atlas cannot bleed across poses.
"""
from pathlib import Path
import bpy, numpy as np, struct, zlib, subprocess, sys, hashlib, json, os, math

ROOT=Path.cwd()
STAGE=ROOT/'build/ArtProof/relief'
STAGE.mkdir(parents=True,exist_ok=True)
def rgba(path,linear=False):
    image=bpy.data.images.load(str(path),check_existing=False)
    if not linear:
        image.alpha_mode='CHANNEL_PACKED'
        image.colorspace_settings.name='Non-Color'
    w,h=image.size
    data=np.empty(w*h*4,dtype=np.float32)
    image.pixels.foreach_get(data)
    bpy.data.images.remove(image)
    return data.reshape(h,w,4)[::-1].copy()
def png(name,im):
    def block(kind,b):
        return struct.pack('>I',len(b))+kind+b+struct.pack('>I',zlib.crc32(kind+b))
    h,w,c=im.shape
    body=np.zeros((h,1+w*c),dtype=np.uint8)
    body[:,1:]=(im.reshape(h,-1)*255+.5).clip(0,255).astype('uint8')
    data=b'\x89PNG\r\n\x1a\n'+block(b'IHDR',struct.pack('>2I5B',w,h,8,6 if c==4 else 2,0,0,0))
    name.parent.mkdir(parents=True,exist_ok=True)
    name.write_bytes(data+block(b'sRGB',b'\0')+block(b'IDAT',zlib.compress(body.tobytes(),4))+block(b'IEND',b''))
def smooth(v,r):
    for axis in [0,1,0,1]:
        p=[(0,0),(0,0)]
        p[axis]=(r+1,r)
        a=np.cumsum(np.pad(v,p,mode='edge'),axis=axis)
        v=(a[2*r+1:]-a[:-2*r-1] if axis==0 else a[:,2*r+1:]-a[:,:-2*r-1])/(2*r+1)
    return v
world=rgba(Path(bpy.utils.system_resource('DATAFILES'))/'studiolights/world/studio.exr',True)[:,:,:3]
def emboss(im,template=False):
    h,w,_=im.shape
    side=min(h,w)
    pigment=im[:,:,:3]
    alpha=im[:,:,3]
    value=pigment[:,:,0]*.2126+pigment[:,:,1]*.7152+pigment[:,:,2]*.0722
    # Rounded bevel plus a much subtler height change at ink boundaries.
    radius=max(1,int(side*.032))
    surface=smooth(alpha,radius)*.75+smooth(value*alpha,max(1,radius//3))*.12
    dy,dx=np.gradient(surface)
    x=-dx*radius*3.6
    y=-dy*radius*3.6
    z=1/np.sqrt(1+x*x+y*y);x*=z;y*=z
    u=np.arctan2(2*x*z,2*z*z-1)/(2*np.pi)+.5
    v=np.arccos(np.clip(-2*y*z,-1,1))/np.pi
    gloss=world[(v*(world.shape[0]-1)).astype('int32'),(u*(world.shape[1]-1)).astype('int32')]
    gloss=gloss/(1+gloss)
    lit=np.clip(-.42*x-.59*y+.69*z,0,1)
    rim=(1-z)**2
    ao=np.clip(smooth(surface,radius)-surface,0,.22)
    if template:
        # Preserve tint and stroke coverage at small sizes.
        im[:,:,:3]=pigment*(.94+.06*lit[:,:,None])
    else:
        base=np.power(pigment,2.2)
        shade=(.56+.68*lit-.8*ao)[:,:,None]
        fill=np.array([.76,.85,1.09],dtype='float32')*(1-lit[:,:,None])*.08
        key=np.array([1,.81,.53],dtype='float32')
        spec=(np.maximum(0,-.32*x-.31*y+.895*z)**24)[:,:,None]*key
        result=base*(shade+fill)+.12*spec+gloss*(.022+.29*rim[:,:,None])
        result+=key*rim[:,:,None]*.12
        im[:,:,:3]=np.power(result.clip(0,1),1/2.2)
    im[alpha==0,:3]=0
    return im

def generate():
    records=[]
    seen={}
    roots=[Path('LifeBoard/Assets.xcassets'),Path('LifeBoard/Features')]
    for root in roots:
        for path in sorted(root.rglob('*')):
            if path.suffix.lower() not in {'.png','.webp'}:continue
            if any(part in path.parts for part in ['AmbientSurfaces','HomeCardScenes','CelestialAtmospheres','AppIcon.appiconset','AppIcon_WHITE.appiconset','LifeBoardLogo.imageset','LifeBoardSplashIcon.imageset']):continue
            out=STAGE/path
            out.parent.mkdir(parents=True,exist_ok=True)
            source=Path(os.getenv('INPUT','.'))/path
            key=hashlib.sha256(source.read_bytes()).hexdigest()
            if key in seen:out.write_bytes(seen[key].read_bytes())
            else:
                im=rgba(source)
                if path.suffix=='.webp':
                    assert im.shape[:2]==(1872,1536)
                    for row in range(9):
                        for col in range(8):
                            emboss(im[208*row:208*(row+1),192*col:192*(col+1)])
                    # Lossless WebP keeps coverage and the empty cells intact.
                    subprocess.run([str(ROOT/'.venv/bin/python'),'-c',
                        'import sys; from PIL import Image; Image.frombytes("RGBA",(1536,1872),sys.stdin.buffer.read()).save(sys.argv[1],lossless=True,method=2)',str(out)],input=(im*255+.5).clip(0,255).astype('uint8').tobytes(),check=True)
                else:
                    png(out,emboss(im,'Material_Icons' in path.parts))
                seen[key]=out
            records.append({'file':str(path),'source':key,'export':hashlib.sha256(out.read_bytes()).hexdigest()})
            print('BAKED',path,flush=True)
    (STAGE/'bakes.json').write_text(json.dumps(records,indent=2))
if __name__=='__main__':generate()
