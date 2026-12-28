"""Cycles lighting plates for the six LifeBoard phases. Run from the repo root."""
import os, sys, json
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from valley import landscape, phases
from studio import S, B, ROOT, hdri, bpy, mat, start, studio
import numpy as np

OUT = ROOT/'build/Alive/bakes'
OUT.mkdir(exist_ok=True, parents=True)
WIDTH = int(os.getenv('WIDTH', '768'))
os.environ['WIDTH'] = str(WIDTH)
SPP = int(os.getenv('SPP', '8'))

def read(path):
    image = bpy.data.images.load(str(path), check_existing=False)
    image.colorspace_settings.name = 'Non-Color'
    array = np.empty(image.size[0]*image.size[1]*4, np.float32)
    image.pixels.foreach_get(array)
    array = array.reshape(image.size[1], image.size[0], 4)
    bpy.data.images.remove(image)
    return array

def bake(key, samples, still=False):
    S.cycles.samples = samples
    S.cycles.use_denoising = samples > 1
    S.render.image_settings.file_format = 'OPEN_EXR'
    S.render.image_settings.color_depth = '16'
    S.render.image_settings.color_mode = 'RGBA'
    path = OUT/(key+'.exr')
    S.render.filepath = str(path)
    B.render.render(write_still=True)
    if still:
        S.render.image_settings.file_format = 'PNG'
        S.render.image_settings.color_depth = '8'
        bpy.data.images['Render Result'].save_render(str(OUT/(key+'.png')), scene=S)
    return read(path)[::-1]

def pack(key, array):
    np.clip(np.rint(array*255),0,255).astype(np.uint8).tofile(OUT/(key+'.bin'))

def chart():
    # Sample the very same OCIO transform as the Blender camera in log radiance.
    old = S.view_settings.exposure
    S.view_settings.exposure=0
    b,g,r=np.indices((32,32,32),dtype=np.float32)
    linear = (np.exp2(np.stack([r,g,b],axis=-1)*10/31)-1)/64
    image=bpy.data.images.new('AgX chart',width=1024,height=32,float_buffer=True)
    image.pixels.foreach_set(np.concatenate([linear,np.ones((32,32,32,1),np.float32)],axis=3).ravel())
    S.render.image_settings.file_format='PNG'
    S.render.image_settings.color_depth='8'
    S.render.dither_intensity=0
    image.save_render(str(OUT/'chart.png'),scene=S)
    pack('Film',read(OUT/'chart.png'))
    bpy.data.images.remove(image)
    S.view_settings.exposure=old
    S.render.dither_intensity=1

def geometry():
    # Render the actual waterline and sky coverage. All phases share the mesh.
    for obj in S.objects:
        if obj.type!='MESH': continue
        m=bpy.data.materials.new('Coverage')
        m.use_nodes=True
        n=m.node_tree.nodes
        connect=m.node_tree.links.new
        vector=n.new('ShaderNodeCombineXYZ')
        vector.inputs[0].default_value=float(obj.name=='Reservoir')
        vector.inputs[1].default_value=float(obj.name=='Firmament')
        depth=n.new('ShaderNodeMapRange')
        depth.inputs['From Min'].default_value=33
        depth.inputs['From Max'].default_value=60
        connect(n.new('ShaderNodeCameraData').outputs['View Z Depth'],depth.inputs[0])
        connect(depth.outputs[0],vector.inputs[2])
        emission=n.new('ShaderNodeEmission')
        connect(vector.outputs[0],emission.inputs[0])
        connect(emission.outputs[0],n['Material Output'].inputs[0])
        for slot in obj.material_slots: slot.material=m
    geo=bake('Geometry',1)
    # Erode shoreline coverage. Do not let a ripple sample a tree or a bank.
    field=geo[:,:,0]
    geo[:,:,3]=0
    for i in range(9):
        field=np.minimum.reduce([field]+[np.roll(field,s,axis=a) for s in [-1,1] for a in [0,1]])
        geo[:,:,3]+=field/9
    pack('Geometry',geo)

def plate(phase):
    landscape(phase,live=True)
    # Keep reflected terrain and HDRI. The mobile disc supplies the moving
    # specular lobe, so a stationary studio light must not reflect as a second sun.
    for obj in S.objects:
        if obj.type=='LIGHT':
            obj.visible_glossy=False
            obj.data.specular_factor=0
    gain=2**S.view_settings.exposure
    if phase=='Morning':
        hdri.image.pack()
        S.render.filepath='//renders/Daylight.png'
        B.wm.save_as_mainfile(filepath=str(OUT/'Daylight.blend'),compress=True,copy=True)
        chart()
    sun=bake(phase,SPP,True)
    for obj in S.objects:
        if obj.type=='LIGHT': obj.data.energy=0
    shade=bake(phase+'Shade',max(2,SPP//2))
    # HDR clear radiance and fraction of local radiance due to the key.
    L=np.array([.2126,.7152,.0722],np.float32)
    sun[:,:,3]=1-(shade[:,:,:3]@L)/np.maximum(.001,sun[:,:,:3]@L)
    sun[:,:,:3]=np.log2(1+64*gain*np.maximum(0,sun[:,:,:3]))/10
    pack(phase,sun)
    if phase=='Morning': geometry()
    print('BAKED',phase,sun.shape,flush=True)

for key in sys.argv[sys.argv.index('--')+1:]:
    plate(key)
