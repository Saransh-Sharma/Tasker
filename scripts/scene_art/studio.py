"""Blender 5.3 / Cycles. Run from repository root with blender -b -P ... -- <subjects>."""
from pathlib import Path
import math, random, sys, os, json, hashlib, time
from math import pi, sin, cos
import bpy
from mathutils import Vector
from functools import lru_cache

ROOT=Path.cwd()
OUT=ROOT/'build/ArtProof'
OUT.mkdir(exist_ok=True,parents=True)
S=bpy.context.scene
P=bpy.context.preferences.addons['cycles'].preferences
P.compute_device_type='METAL'
P.get_devices()
cpu = os.getenv("CPU")
for d in P.devices: d.use=d.type=='METAL'
S.render.engine='CYCLES'
S.cycles.device='GPU' if not cpu and any(d.use for d in P.devices) else 'CPU'
S.render.resolution_percentage=100
S.render.film_transparent=True
S.render.image_settings.file_format='PNG'
S.render.image_settings.color_mode='RGBA'
S.view_settings.view_transform='AgX'
S.view_settings.look='AgX - Medium High Contrast'
S.cycles.samples=int(os.getenv("SPP",12))
S.cycles.max_bounces=5
S.cycles.use_denoising=True
S.cycles.seed=45
B=bpy.ops
W=S.world
W.use_nodes=True
tree=W.node_tree
hdri=tree.nodes.new("ShaderNodeTexEnvironment")
def env(name,strength):
    path=Path(bpy.utils.system_resource('DATAFILES'))/'studiolights/world'/(name+'.exr')
    hdri.image=bpy.data.images.load(str(path),check_existing=True)
    tree.links.new(hdri.outputs[0],tree.nodes['Background'].inputs[0])
    tree.nodes['Background'].inputs[1].default_value=strength

def rgb(h):
    return tuple(((int(h[i:i+2],16)/255+.055)/1.055)**2.4 for i in (0,2,4))+(1,)

def start():
    B.object.select_all(action='SELECT')
    B.object.delete(use_global=False)
    mat.cache_clear()
    B.outliner.orphans_purge(do_recursive=True)
    random.seed(32)

@lru_cache(None)
def mat(color,r=.48,metal=0,grain=95,depth=.003):
    m=bpy.data.materials.new('Finish '+color)
    m.use_nodes=True
    t=m.node_tree
    b=t.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=rgb(color)
    b.inputs['Metallic'].default_value=metal
    b.inputs['Roughness'].default_value=r
    m.diffuse_color=rgb(color)
    n=t.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value=grain
    n.inputs['Detail'].default_value=3
    n.location=(-730,180)
    bump=t.nodes.new('ShaderNodeBump')
    bump.inputs['Strength'].default_value=.34
    bump.inputs['Distance'].default_value=depth
    bump.location=(-290,-140)
    ramp=t.nodes.new('ShaderNodeMapRange')
    ramp.location=(-460,250)
    ramp.inputs['To Min'].default_value=max(.01,r-.19)
    ramp.inputs['To Max'].default_value=min(.99,r+.19)
    t.links.new(n.outputs['Fac'],bump.inputs['Height'])
    if getattr(S.render,'film_transparent',False):
        # Wear changes the finish on a different scale from the surface relief.
        wear=t.nodes.new('ShaderNodeTexNoise')
        wear.inputs['Scale'].default_value=max(3,grain*.21)
        wear.inputs['Detail'].default_value=2
        wear.location=(-720,410)
        t.links.new(wear.outputs['Fac'],ramp.inputs['Value'])
        if metal>.65:
            next(v for v in b.inputs if v.name.startswith('Anisotrop') and 'Rotation' not in v.name).default_value=.42
        elif r<.32:
            b.inputs['Coat Weight'].default_value=.38
            b.inputs['Coat Roughness'].default_value=.105
            b.inputs['Coat IOR'].default_value=1.48
        if color in ('23324E','DBAB76'):
            # Cut along the grain of the plinth.
            vector=t.nodes.new('ShaderNodeVectorMath')
            vector.operation='MULTIPLY'
            vector.inputs[1].default_value=(.38,4,5.8)
            t.links.new(t.nodes.new('ShaderNodeTexCoord').outputs['Generated'],vector.inputs[0])
            t.links.new(vector.outputs[0],n.inputs['Vector'])
    else:
        t.links.new(n.outputs['Fac'],ramp.inputs['Value'])
    t.links.new(bump.outputs['Normal'],b.inputs['Normal'])
    t.links.new(ramp.outputs['Result'],b.inputs['Roughness'])
    return m

def finish(o,m,name):
    o.name=name
    o.data.materials.append(mat(m) if isinstance(m,str) else m)
    return o

def mesh(name,v,f,m,loc=(0,0,0),smooth=False):
    data=bpy.data.meshes.new(name)
    data.from_pydata(v,[],f)
    o=bpy.data.objects.new(name,data)
    S.collection.objects.link(o)
    o.location=loc
    if smooth:
        for p in data.polygons: p.use_smooth=True
    return finish(o,m,name)

def box(x,y,z,a,b,c,m,bevel=.035,rot=0):
    B.mesh.primitive_cube_add(size=1,location=(x,y,z))
    o=bpy.context.object
    for v in o.data.vertices:
        v.co.x*=a;v.co.y*=b;v.co.z*=c
    o.rotation_euler.z=rot
    if bevel:
        mod=o.modifiers.new("Soft edges",'BEVEL')
        mod.width=min(bevel,min(a,b,c)*.44);mod.segments=4
        o.modifiers.new('Face normals','WEIGHTED_NORMAL')
    return finish(o,m,'Block')

def ball(x,y,z,a,b,c,m,rot=(0,0,0)):
    B.mesh.primitive_uv_sphere_add(segments=24,ring_count=14,location=(x,y,z))
    o=bpy.context.object;o.scale=(a,b,c);o.rotation_euler=rot
    for p in o.data.polygons:p.use_smooth=True
    return finish(o,m,'Form')

def tube(pts,r,m,name='Stem'):
    c=bpy.data.curves.new(name,'CURVE');c.dimensions='3D';c.bevel_depth=r;c.bevel_resolution=3
    sp=c.splines.new('BEZIER');sp.bezier_points.add(len(pts)-1)
    for p,co in zip(sp.bezier_points,pts):
        p.co=co;p.handle_left_type=p.handle_right_type='AUTO'
    o=bpy.data.objects.new(name,c);S.collection.objects.link(o)
    return finish(o,m,name)

def lathe(x,y,z,profile,m,name='Pottery',n=72):
    return mesh(name,[(r*cos(i*2*pi/n),r*sin(i*2*pi/n),h) for r,h in profile for i in range(n)],
        [(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for j in range(len(profile)-1) for i in range(n)],m,(x,y,z),True)

def ring(x,y,z,r,d,m):
    B.mesh.primitive_torus_add(major_radius=r,minor_radius=d,major_segments=64,minor_segments=10,location=(x,y,z))
    return finish(bpy.context.object,m,'Rim')

def cylinder(x,y,z,r,h,m):
    return lathe(x,y,z,[(0,0),(r*.93,0),(r,.01),(r,h-.01),(r*.97,h),(0,h)],m)

def branch(x,y,z,h,lean,flowers=False):
    def stem(t):return Vector((x+lean*(t*.63+.37*t*t),y+.17*sin(t*4),z+h*t))
    tube([stem(t/5) for t in range(6)],.013,'605332')
    for i in range(9):
        t=.23+.09*i
        a=stem(t)
        d=(1 if i%2 else -1)
        u=Vector((.39*d,random.uniform(-.32,.32),.24))
        b=a+u*.7
        tube([a,b],.007,'766741')
        mid=b+u*.19
        leaf=ball(*mid,.105,.034,.266,random.choice(['587250','8F9E5F','436C56','B2AE65']),(random.uniform(-1,.6),d*.95,random.uniform(-.7,.7)))
        if flowers and i>4:
            for j in range(6):
                ang=j*pi/3
                ball(b.x+.087*cos(ang),b.y-.06,b.z+.087*sin(ang),.059,.05,.1,'FFE4C5',(0,pi/2-ang,0))
            ball(b.x,b.y-.109,b.z,.058,.041,.058,'D38C2E')

def pot(x,y,z,h,r,m,plant=True,flowers=False):
    profile=[(.02,0),(.63,0),(.7,.025),(.73,.06),(.87,.18),(.97,.3),(1,.45),(.97,.57),(.9,.66),(.7,.75),(.45,.8),(.38,.84),(.38,.97),(.41,.99),(.4,1),(.33,1),(.32,.98),(.32,.84),(.68,.72),(.82,.64),(.86,.35),(.55,.08),(0,.08)]
    lathe(x,y,z,[(r*a,h*b) for a,b in profile],m)
    ring(x,y,z+h*.96,.39*r,.012,brass)
    if plant:
        for d in [-.65,.16,1]:
            branch(x,y,z+h*.96,1.07-.20*d,d,flowers)

def bowl(x,y,z,r,h,m):
    lathe(x,y,z,[(r*a,h*b) for a,b in [(0,0),(.44,0),(.45,.1),(.6,.2),(.73,.34),(.86,.55),(.96,.81),(1,1),(.945,1),(.90,.81),(.81,.58),(.69,.4),(.53,.28),(.3,.21),(0,.21)]],m)
    ring(x,y,z+h,.973*r,.015,brass)

def cup(x,y,z,m):
    cylinder(x,y,z,.53,.052,ivory)
    lathe(x,y,z+.052,[(0,0),(.22,0),(.24,.03),(.3,.13),(.34,.42),(.35,.56),(.346,.58),(.312,.58),(.3,.55),(.27,.2),(0,.09)],m)
    ring(x,y,z+.63,.33,.012,brass)
    cylinder(x,y,z+.55,.309,.025,mat('431D10',.11))
    tube([(x+.335,y,z+.53),(x+.565,y,z+.48),(x+.54,y,z+.29),(x+.30,y,z+.18)],.048,m,'Handle')

def aim(loc,target):
    return (Vector(target)-Vector(loc)).to_track_quat('-Z','Y').to_euler()

def camera(loc,target,width):
    B.object.camera_add(location=loc)
    cam=bpy.context.object;cam.rotation_euler=aim(loc,target);cam.data.type='ORTHO';cam.data.ortho_scale=width
    S.camera=cam

def light(loc,target,power,size,color):
    B.object.light_add(type='AREA',location=loc)
    o=bpy.context.object;o.data.energy=power;o.data.shape='DISK';o.data.size=size
    o.data.color=rgb(color)[:3];o.rotation_euler=aim(loc,target)

def studio(kind,dark,header):
    # A landscape may precede this item in a batch. Never inherit its opaque film.
    S.render.film_transparent=True
    global ivory,brass,sage,clay,blue
    ivory=mat('FAE3B6',.26);brass=mat('E6A04A',.23,.88);sage=mat('428B83',.21);clay=mat('C76337',.65,0,110,.009);blue=mat('224866',.19)
    S.view_settings.exposure=-.8 if dark else -.28
    env('studio' if dark else 'sunrise',.14 if dark else .42)
    light((4,1,5),(0,0,1),980 if dark else 840,2.1,'FFBC74' if dark else 'FFDA93')
    light((-3,-4,4),(0,0,1),310 if dark else 435,4,'9EBFFF' if dark else 'FFEACA')
    light((-2,3,3),(0,0,1),430,2,'BA90FF' if dark else 'FFFADB')
    floor=mat('23324E' if dark else 'DBAB76',.44,0,16,.009)
    box(0,.35,-.165,5.7,3.8,.33,floor,.14)
    box(0,.35,-.3,5.68,3.8,.051,brass)
    camera((-1.55 if header else .06,-10,4.2),(-1.55 if header else .06,0,1.18),10.2 if header else 5.05)
    if kind=='fasting':
        pot(1, .59, 0,1.63,.5,ivory)
        cup(.12,-.7,0,sage)
        bowl(-.72,.36,0,.72,.65,blue)
        tube([(-1.28,-.8,.046),(-.5,-.85,.046)],.037,brass)
        ball(-1.36,-.8,.06,.19,.12,.046,brass)
    elif kind in ['track','bodyMetric']:
        pot(.38,.61,0,1.65,.61,sage if kind=='track' else clay)
        pot(-.75,.32,0,1.04,.56,ivory,False)
        bowl(1.15,-.46,0,.65,.62,clay if kind=='track' else sage)
        cup(-.23,-.86,0,blue)
        for i in range(3):ball(-1.34+.13*i,-.61,.119+.17*i,.368-.044*i,.29,.115,['916445','C69062','F9D8A2'][i])
    else: props(kind)
def render(key,save=False):
    path=OUT/(key+'.png')
    if os.getenv('SCENE_ONLY'):
        directory=ROOT/'DesignAssets/Blender/Scenes'
        directory.mkdir(parents=True,exist_ok=True)
        S.render.filepath='//renders/'+key+'.png'
        if hdri.image and hdri.image.packed_file is None:hdri.image.pack()
        B.wm.save_as_mainfile(filepath=str(directory/(key+'.blend')),compress=True,copy=True)
        return
    if save:
        if hdri.image and hdri.image.packed_file is None:hdri.image.pack()
        S.render.filepath='//renders/'+key+'.png'
        B.wm.save_as_mainfile(filepath=str(OUT/(key+'.blend')),compress=True)
    S.render.filepath=str(path)
    B.render.render(write_still=True)
    print('COMPLETE',key,flush=True)

def main():
    for name in sys.argv[sys.argv.index('--')+1:]:
        kind,mode,layout=name.split('-')
        header=layout=='header'
        start()
        studio(kind,mode=='dark',header)
        S.render.resolution_x=int(os.getenv('PX',1536 if header else 1024))
        S.render.resolution_y=S.render.resolution_x//3 if header else S.render.resolution_x
        render(name,os.getenv('SAVE')=='1')

def book(x,y,z,w,h,c,ang):
    for dz in [.022,h-.022]:
        box(x,y,z+dz,w,1.09,.044,c,.018,ang)
    box(x,y,z+h/2,w-.065,1.03,h-.055,'FFF0C9',.024,ang)
    for a in [-.35,-.29,.25]:
        box(x+a*cos(ang)+.53*sin(ang),y+a*sin(ang)-.53*cos(ang),z+h/2,.026,.035,h-.035,brass,.008,ang)
    box(x+.525*sin(ang),y-.525*cos(ang),z+h/2,w,.065,h,c,.032,ang)

def orange(x,y,z,r,color):
    ball(x,y,z+r,r,r,r*.95,mat(color,.4,0,55,.009))
    ball(x+.09,y,z+1.94*r,.15,.067,.029,'647736',(0,-.34,.4))

def arch(x,y,h,r,c):
    top=h-r
    v=[]
    for i in range(33):
        for radius in [r,r-.23]:
            a=i*pi/32
            v.append((x+radius*cos(a),y,top+radius*sin(a)))
    o=mesh('Arch',v,[(2*i,2*i+1,2*i+3,2*i+2) for i in range(32)],c)
    o.modifiers.new('Thickness','SOLIDIFY').thickness=.32
    for d in [-1,1]:box(x+d*(r-.115),y-.16,top/2,.23,.32,top,c,.014)
def pencil(x,y,z):
    a=Vector((x,y,z));d=Vector((.82,.59,0))
    for start,end,r,m in [(0,1.37,.058,'D07C19'),(1.36,1.48,.062,brass),(1.48,1.57,.055,'CE5848')]:
        tube([a+d*start,a+d*end],r,m,'Pencil')
    tube([a-d*.17,a],.026,ivory)
    tube([a-d*.22,a-d*.17],.016,'352126')

def props(k):
    if k in ['tasks','quickCapture','plan','capture','journal','focusNow','eva','evaConversation','moment','lifeMoment']:
        cloth={'journal':'B15F62','eva':'694F99','evaConversation':'794493','tasks':'34756E','plan':'B0532F','moment':'AA343F','lifeMoment':'CE6954'}.get(k,'2E5D7C')
        book(.43,.19,0,1.86,.29,cloth,.08)
        book(.44,.12,.29,1.75,.21,'BF744C',-.085)
        if k in ('eva','evaConversation','focusNow'):
            book(.54,.13,.5,1.64,.34,cloth,.05)
            cup(.64,.16,.84,ivory)
            arch(.45,1.91,2.62,1.65,cloth)
        elif k in ('moment','lifeMoment'):
            box(.48,.1,.91,1.1,1,.82,cloth)
            box(.48,.1,1.38,1.19,1.05,.16,ivory)
            box(.48,.1,.99,.125,1.08,.97,brass)
            for d in [-1,1]:tube([(.48,0,1.48),(.48+d*.43,0,1.68),(.48+d*.29,0,1.86),(.48,0,1.48)],.049,brass)
        else:
            pencil(-.18,-.31,.565)
            cup(1.64,.15,0,ivory)
            if k in ('plan','capture','quickCapture'):
                cylinder(1.45,.79,0,.29,.81,blue)
                for i in range(5):tube([(1.45,.8,.65),(1.45+.17*(i-2),.8+sin(i)*.08,1.79+.23*sin(i))],.044,['DA7920','BA452E','EEB84D','28484A','FFEACD'][i])
        pot(-1.02,.64,0,1.22,.418,mat(cloth,.23),True,k in ('journal','moment','lifeMoment'))
        book(.14,-.91,0,1.62,.136,ivory,-.14)
        pencil(-.48,-1.21,.202)
    elif k in ['nutrition','nutritionSummary','recentMeal','logMeal']:
        pot(1.31,.76,0,1.35,.43,sage,True)
        bowl(.25,-.23,0,.9,.74,blue if k=='recentMeal' else ivory)
        for i in range(6):
            orange(.25+cos(i*pi/3)*.51,-.23+sin(i*pi/3)*.51,.43,.28,['DB602A','E49D26','B33029'][i%3])
        orange(.24,-.21,.69,.39,'E98719')
        orange(1.35,-.78,0,.31,'B13427')
        if k=='logMeal':book(-1,.51,0,1.32,.24,clay,.13);pencil(-1.4,.13,.31)
        else:cup(-1.23,.34,0,clay if k!='nutritionSummary' else sage)
    elif k in ['care','routines','home','setupChecklist','scheduleCapacity']:
        arch(.46,1.21,2.67,1.31,ivory if k!='home' else clay)
        for i in range(4):
            box(.49,-.64+i*.51,.06+i*.105,1.83,.54,.15,mat(['E1AD76','CC8754','B8603B','D27948'][i]))
        pot(-.95,.19,0,1.5,.51,{'home':blue,'setupChecklist':clay}.get(k,sage),True,k=='care')
        pot(1.73,-.09,0,.93,.41,clay,True)
        if k=='routines':
            for j in range(3):ball(.22+j*.12,-1.05,.13+.19*j,.36-.055*j,.29,.13,[ivory,clay,blue][j])
        if k=='care':pot(.5,.41,.365,1.05,.38,ivory,True,True)
        if k=='scheduleCapacity':ring(.48,.31,1.59,.42,.048,brass).rotation_euler.x=pi/2
    elif k in ['workout','movement']:
        cylinder(.88,.37,0,.36,1.56,sage)
        cylinder(.88,.37,1.56,.26,.29,brass)
        for i in range(2):
            y=-.69+i*.98
            x=.44-i*1.29
            tube([(x-.68,y,.377),(x+.68,y,.377)],.112,brass)
            for d in [-1,1]:
                o=cylinder(x+d*.57-.19,y,.38,.381,.38,blue if i else clay)
                o.rotation_euler.y=pi/2
        pot(-1.55,1.47,0,.99,.364,ivory)
    elif k=='sleep':
        arch(.25,1.45,2.7,1.64,blue)
        for i in range(3):box(.49,-.19,.19+i*.36,2.62-i*.2,1.22,.38,['6C6081','ADA5BB','EBC7AE'][i],.18,.11*i-.12)
        ball(.62,-.07,1.28,1.04,.58,.34,'FFF0CE',(0,.13,0))
        pot(-1.24,.76,0,.97,.34,blue,True)
        cylinder(1.88,-.19,0,.22,.59,ivory)
        ball(1.88,-.19,.72,.042,.045,.112,'FFA701')
    else:
        raise ValueError(k)
if __name__=='__main__': main()
