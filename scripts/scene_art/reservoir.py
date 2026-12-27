"""Blender bake of the reservoir slope, capillary roughness and height.
Run in background with factory startup. Blender uses a packed diagnostic
material so artists can inspect the exact same slopes used on the phone.
"""
from pathlib import Path
import bpy
import numpy as np

size = 256
v, u = np.mgrid[:size, :size] * (2 * np.pi / size)
rng = np.random.default_rng(479)
height = np.zeros_like(v)
dx, dy = height.copy(), height.copy()
# Frequencies are integer cycles so the surface repeats in both directions.
for band, count in [(3, 6), (6, 12), (12, 24), (24, 48)]:
    for i in range(count):
        x = int(rng.normal(0, band*.41))
        y = int(rng.integers(band, 2*band))
        phase = x*u + y*v + rng.uniform(0, 2*np.pi)
        gain = (x*x+y*y)**(-.77) / np.sqrt(count)
        height += gain * np.sin(phase)
        slope = gain * np.cos(phase)
        dx += x*slope
        dy += y*slope
nx = -dx / np.sqrt(dx*dx + dy*dy + 1)
ny = -dy / np.sqrt(dx*dx + dy*dy + 1)
rough = np.clip(.128 + .24*(nx*nx+ny*ny) + .035*np.cos(3*u+v), .065, .28)
z = np.clip(.5 + height / (6*height.std()), 0, 1)
maps = np.stack([.5 + nx*.5, .5 + ny*.5, rough, z], axis=-1)
dest = Path('build/Alive/bakes')
dest.mkdir(parents=True, exist_ok=True)
pixels = np.rint(maps*255).astype(np.uint8)
(dest/'Reservoir.bin').write_bytes(pixels.tobytes())

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_grid_add(x_subdivisions=128, y_subdivisions=128, size=2)
obj = bpy.context.object
obj.name = 'Reservoir • wave slope reference'
mat = bpy.data.materials.new('Water • capillary waves')
obj.data.materials.append(mat)
mat.use_nodes = True
nodes = mat.node_tree.nodes
link = mat.node_tree.links.new
bsdf = nodes['Principled BSDF']
bsdf.inputs['Base Color'].default_value = (.037,.18,.20,1)
bsdf.inputs['IOR'].default_value = 1.333
img = bpy.data.images.new('Reservoir RG slopes B roughness A height', size, size, alpha=True)
img.alpha_mode = 'CHANNEL_PACKED'
img.colorspace_settings.name = 'Non-Color'
img.pixels.foreach_set((pixels.astype(np.float32)/255).ravel())
img.pack()
tex = nodes.new('ShaderNodeTexImage')
tex.image = img
tex.location = (-870,0)
ch = nodes.new('ShaderNodeSeparateColor')
ch.location = (-520,80)
bump = nodes.new('ShaderNodeBump')
bump.location = (-370,-220)
bump.inputs['Distance'].default_value=.013
link(tex.outputs['Color'],ch.inputs[0])
link(ch.outputs['Blue'],bsdf.inputs['Roughness'])
link(tex.outputs['Alpha'],bump.inputs['Height'])
link(bump.outputs['Normal'],bsdf.inputs['Normal'])
bpy.ops.object.light_add(type='AREA',location=(0,0,3))
bpy.context.object.data.energy=85
bpy.context.object.data.size=1.6
bpy.ops.object.camera_add(location=(0,0,2))
bpy.context.scene.camera=bpy.context.object
bpy.context.object.data.type='ORTHO'
bpy.context.object.data.ortho_scale=2
bpy.context.scene.render.engine='CYCLES'
bpy.context.preferences.filepaths.save_version=0
path=Path('DesignAssets/Blender/Scenes/Reservoir.blend')
bpy.ops.wm.save_as_mainfile(filepath=str(path.resolve()),compress=True)
print("Reservoir",pixels.shape,pixels.min(axis=(0,1)),pixels.max(axis=(0,1)))
