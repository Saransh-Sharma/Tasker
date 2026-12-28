"""Blender Cycles landscape generator. Dawn ... Night share a camera, banks and waterline."""
import sys,os
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
from studio import *
import studio
import numpy as np
# zenith, horizon, mist, forest, lake, key, sun, hdri
phases={
'Dawn':('6E8FAE','FFD3AF','EFA794','4D617F','617D9F','FFAF80','FFF0D3','sunrise'),
'Morning':('68BDDE','FFE7AE','F8B578','2A5E65','4B9691','FFD39A','FFF8C2','sunrise'),
'Midday':('469DD0','FFF4CF','93CEDA','275451','278FAD','FFEFCA','FFF6CA','forest'),
'GoldenHour':('CF8070','FFD06B','EF8541','613148','BD7550','FF9441','FFE09A','sunset'),
'Twilight':('574987','FC9390','D48591','251F4F','5B548B','FF8C6F','FFD5B6','sunset'),
'Night':('0C143B','5469A2','31396D','0A1131','132753','ADD3FF','F3F4FF','night')}
def blend(a,b,t):return tuple(x*(1-t)+y*t for x,y in zip(a,b))
def glow(c,e):
    m=bpy.data.materials.new('Sky light')
    m.use_nodes=True;t=m.node_tree
    n=t.nodes.new('ShaderNodeEmission')
    n.inputs[0].default_value=c
    n.inputs[1].default_value=e
    t.links.new(n.outputs[0],t.nodes['Material Output'].inputs['Surface'])
    return m
def terrain(d,y,zbase,sc,colors,smooth_ridges=False):
    nx=282;ny=46
    rng=np.random.default_rng(104+d)
    xx=np.linspace(-9,9,nx)
    yy=np.linspace(-1,1,ny)[:,None]
    z=0
    for step in [5,10,20,40,80,160,320]:
        a=rng.uniform(-1,1,(step//4+2,step))
        vals=np.array([np.interp(xx,np.linspace(-9,9,step),r) for r in a])
        z=z+np.array([np.interp(yy[:,0],np.linspace(-1,1,len(a)),v) for v in vals.T]).T*(5/step)**.87
    peak=1.1-abs(yy)*1.4
    h=(sc*(z*.77+peak)+zbase+np.abs(xx-.85)*.23 + .44*np.sin(xx*.72+d*2)-abs(yy)*.71)
    if d>2: h-=np.maximum(0,3.7-abs(xx-1.2))*1.2
    h[[0,-1],:]=-2
    verts=[(x,y+yy[j,0]*2.8,h[j,i]) for j in range(ny) for i,x in enumerate(xx)]
    faces=[(i,i+1,i+1+nx,i+nx) for i in range(nx*(ny-1)) if i%nx!=nx-1]
    c=blend(rgb(colors[3]),rgb(colors[2]),[.56,.29,.125,.051,.02][d])
    m=mat('1F3340',.76,0,25+d,.06)
    b=m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=c
    b.inputs['Emission Color'].default_value=blend(rgb(colors[2]),rgb(colors[1]),.16)
    b.inputs['Emission Strength'].default_value=[.48,.24,.11,.049,.009][d]
    mountain=mesh('Ridge %d'%d,verts,faces,m)
    if smooth_ridges and d>=2:
        for face in mountain.data.polygons:face.use_smooth=True
    if d<2:
        snow=mat('FAE6D5',.68)
        mountain.data.materials.append(snow)
        for f in mountain.data.polygons:
            if f.center.z>zbase+sc*1.36 and f.normal.z>.48:f.material_index=1
    if d>=2:
        vs=[];fs=[]
        for i in range(9,nx-10):
            j=int(np.argmax(h[:,i]))
            if h[j,i]<.01:continue
            scale=random.uniform(.11,.41)*(d-1)*.7
            for level in range(4):
                offset=len(vs)
                for k in range(7):
                    angle=2*pi*k/7
                    r=(.19-.028*level)*scale*random.uniform(.64,1.29)
                    vs.append((xx[i]+r*cos(angle),y+yy[j,0]*2.8+r*sin(angle),h[j,i]+scale*(level*.18-.06)))
                    fs.append((offset+k,offset+(k+1)%7,offset+7))
                vs.append((xx[i],y+yy[j,0]*2.8,h[j,i]+scale*(.56+.18*level)))
        mesh("Pines",vs,fs,m)
def landscape(phase,dark=False,layout="sky",seed=0,live=False):
    c=phases[phase]
    night=phase=='Night'
    start()
    S.render.film_transparent=False
    S.view_settings.exposure=(-.95 if dark else .02) + (-.46 if night else .21)
    env(c[7], .065 if dark or night else .41)
    # The camera sees the horizon above the lake, leaving the lower half quiet for the UI.
    if layout=='sky':
        camera((0,-44,12.22),(0,0,-.10),19.4)
        S.render.resolution_x=int(os.getenv('WIDTH',972));S.render.resolution_y=round(S.render.resolution_x*2.02)
    else:
        cx=sin(seed*7)*1.36
        camera((cx,-24,7.2),(cx,0,1.84),11.2 if layout=='header' else 8.1)
        S.render.resolution_x=1536 if layout=='header' else 1024
        S.render.resolution_y=512 if layout=='header' else 1024
    sky=glow(rgb(c[1]),1.45 if not night else .83)
    t=sky.node_tree
    tex=t.nodes.new('ShaderNodeTexCoord')
    sep=t.nodes.new('ShaderNodeSeparateXYZ')
    ramp=t.nodes.new('ShaderNodeValToRGB')
    t.links.new(tex.outputs['Generated'],sep.inputs[0])
    t.links.new(sep.outputs[2],ramp.inputs[0])
    t.links.new(ramp.outputs[0],t.nodes['Emission'].inputs[0])
    ramp.color_ramp.elements[0].color=rgb(c[1])
    ramp.color_ramp.elements[0].position=.052
    ramp.color_ramp.elements[1].color=rgb(c[0])
    ramp.color_ramp.elements[1].position=.25
    middle=ramp.color_ramp.elements.new(.18)
    middle.color=blend(rgb(c[1]),rgb(c[0]),.43)
    ramp.color_ramp.interpolation='EASE'
    if layout=='sky' and not live:
        # Stretched noise in sky-plane coordinates. The distant bank breaks
        # up toward the zenith and contributes to the physical lake reflection.
        scale=t.nodes.new('ShaderNodeVectorMath')
        scale.operation='MULTIPLY'
        scale.inputs[1].default_value=(13,0,42)
        noise=t.nodes.new('ShaderNodeTexNoise')
        noise.inputs['Scale'].default_value=1.8
        noise.inputs['Detail'].default_value=5
        noise.inputs['Distortion'].default_value=.32
        field=t.nodes.new('ShaderNodeMapRange')
        field.inputs['From Min'].default_value=.469
        field.inputs['From Max'].default_value=.66
        field.inputs['To Max'].default_value=.16 if night else .67
        mix=t.nodes.new('ShaderNodeMixRGB')
        mix.inputs[2].default_value=blend(rgb(c[1]),rgb(c[6]),.46)
        t.links.new(tex.outputs['Generated'],scale.inputs[0])
        t.links.new(scale.outputs[0],noise.inputs['Vector'])
        t.links.new(noise.outputs['Fac'],field.inputs[0])
        t.links.new(field.outputs[0],mix.inputs[0])
        t.links.new(ramp.outputs[0],mix.inputs[1])
        t.links.new(mix.outputs[0],t.nodes['Emission'].inputs[0])
    box(0,14.9,12,52,.04,28,sky,0).name = 'Firmament'
    light((5,6,6),(0,0,1),2300 if not night else 320,4,c[5])
    B.object.light_add(type='SUN',location=(6,4,5))
    o=bpy.context.object;o.rotation_euler=aim((6,2,3),(0,0,0));o.data.angle=.14
    o.data.energy=.34 if night else 2.78;o.data.color=rgb(c[5])[:3]
    for d,(y,z,sc) in enumerate([(11,.86,1.1),(8,.48,1.11),(5,.39,.75),(1,.28,.66),(-3,.11,.68)]):
        terrain(d,y,z+(.46 if layout=='sky' and d<2 else 0),sc,c,layout=='sky')
    lake=mat(c[4],.165,0 if live else .64,48,.004)
    if live:
        water=lake.node_tree.nodes['Principled BSDF']
        water.inputs['IOR'].default_value=1.333
        water.inputs['Coat Weight'].default_value=.48
        water.inputs['Coat Roughness'].default_value=.085
    n=lake.node_tree.nodes['Noise Texture']
    xyz=lake.node_tree.nodes.new('ShaderNodeTexCoord')
    scale=lake.node_tree.nodes.new('ShaderNodeVectorMath');scale.operation='MULTIPLY'
    scale.inputs[1].default_value=(.66,12,1)
    lake.node_tree.links.new(xyz.outputs['Generated'],scale.inputs[0])
    lake.node_tree.links.new(scale.outputs[0],n.inputs['Vector'])
    n.inputs['Scale'].default_value=28
    box(0,-20,-.12,48,69,.24,lake,0).name = 'Reservoir'
    if live:
        return
    # Real specular streaks on the water. The moving sun itself is a separate image layer.
    glint=glow(rgb(c[6]),5.3)
    glint_obj=ball(3,12,6,.89,.49,.91,glint)
    glint_obj.visible_camera=layout!='sky'
    for j in range(6):
        x=-2.1+.23*j
        z=(5.4 if layout=='sky' else 4.16)+.18*math.sin(j*1.4)+.075*j
        s=.072+.045*random.random()
        tube([(x-s,3,z+.03),(x-s*.5,3,z+.033),(x,3,z),(x+s*.5,3,z+.053),(x+s,3,z+.077)],.008,c[3],'Swallow')
def disc(phase):
    start()
    c=phases[phase]
    S.render.film_transparent=True
    S.render.resolution_x=S.render.resolution_y=820
    S.view_settings.exposure=.25
    camera((0,-6,0),(0,0,0),3.2)
    env(c[7],.15)
    lunar=phase in ['Night','Twilight']
    m=mat('D1CDC3' if lunar else 'FFA61C',.64,0,7 if lunar else 62,.071 if lunar else .007)
    bs=m.node_tree.nodes['Principled BSDF']
    nodes=m.node_tree.nodes
    link=m.node_tree.links.new
    ramp=nodes.new('ShaderNodeValToRGB')
    ramp.location=(-510,640)
    stops=ramp.color_ramp.elements
    ramp.color_ramp.interpolation='EASE'
    if lunar:
        # Broad maria and fine regolith relief replace the metal ring craters.
        n=nodes.new('ShaderNodeTexNoise')
        n.location=(-840,650)
        n.inputs['Scale'].default_value=4.7
        n.inputs['Detail'].default_value=5.0
        n.inputs['Roughness'].default_value=.67
        stops[0].position=.33
        stops[0].color=rgb('777998')
        stops[1].position=.59
        stops[1].color=rgb('FFF2D6')
        link(n.outputs['Fac'],ramp.inputs[0])
        link(ramp.outputs['Color'],bs.inputs['Base Color'])
        link(ramp.outputs['Color'],bs.inputs['Emission Color'])
        bs.inputs['Emission Strength'].default_value=.22 if phase=='Night' else .16
        light((2.6,-2.35,1.8),(0,0,0),540 if phase=='Night' else 490,2,c[6])
        light((-2,1,1),(0,0,0),165,1.7,'939DFC')
    else:
        # Emit from the surface itself. A reddened, attenuated lower limb sits
        # in the dense atmosphere, with the hottest region above centre.
        edge,core,power={
            'Morning':('FF7A12','FFF1A2',5.9),
            'Dawn':('F1441C','FFCE84',4.6),
            'Midday':('FFB83E','FFF9D0',8.0),
            'GoldenHour':('FB4007','FFC447',5.0)
        }[phase]
        tc=nodes.new('ShaderNodeTexCoord')
        tc.location=(-1300,900)
        split=nodes.new('ShaderNodeSeparateXYZ')
        split.location=(-1100,840)
        link(tc.outputs['Generated'],split.inputs[0])
        angle=nodes.new('ShaderNodeLayerWeight')
        angle.location=(-1110,640)
        blend=nodes.new('ShaderNodeMath')
        blend.location=(-880,810)
        blend.operation='MULTIPLY_ADD'
        link(angle.outputs['Facing'],blend.inputs[0])
        blend.inputs[1].default_value=-.37
        link(split.outputs['Z'],blend.inputs[2])
        stops[0].color=rgb(edge)
        stops[1].position=.63
        stops[1].color=rgb(core)
        link(blend.outputs[0],ramp.inputs[0])
        em=nodes.new('ShaderNodeEmission')
        em.location=(0,530)
        link(ramp.outputs['Color'],em.inputs['Color'])
        em.inputs['Strength'].default_value=power
        link(em.outputs[0],nodes['Material Output'].inputs['Surface'])
    ball(0,0,0,.86,.86,.86,m)
    bpy.context.object.modifiers.new('Polish','SUBSURF').levels=2
if __name__=='__main__':
    for key in sys.argv[sys.argv.index('--')+1:]:
        if key.startswith('disc'):disc(key[4:])
        elif '-' in key:
            name,mode,layout=key.split('-')
            phase={'goals':'GoldenHour','lifeSnapshot':'Morning','progressReflection':'Twilight','compactTimeline':'Dawn','movement':'Midday','insights':'Dawn','routines':'Morning'}[name]
            landscape(phase,mode=='dark',layout,len(name))
        else:landscape(key)
        render(os.getenv('PREFIX','')+key,os.getenv('SAVE')=='1')
