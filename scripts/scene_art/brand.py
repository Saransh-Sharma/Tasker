"""Physical identity tile and orthographic Blender curves for the eight PDF symbols."""
import sys, os
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
from studio import *

def symbol(path):
    start()
    name=path.stem
    w,h=(68,72) if name=='excelIcon' else ((120,120) if 'Buttons' in path.parts else (12,12))
    color={'at':'0078D4','success':'009245','people':'8E8E93','excelIcon':'147C55','Menu-btn2':'101626'}.get(name,'FFFFFF')
    def stroke(points,r=.046):
        obj=tube([(x,1-y,0) for x,y in points],r,color,'Glyph')
        for node in obj.data.splines[0].bezier_points:
            node.handle_left_type=node.handle_right_type='VECTOR'
    def arc(x,y,r,a=0,b=2*pi,width=.045):
        stroke([(x+r*cos(a+(b-a)*i/60),y+r*sin(a+(b-a)*i/60)) for i in range(61)],width)
    if name=='Menu-btn2':
        for y in [.27,.5,.73]:stroke([(.18,y),(.82,y)])
    elif name=='search-btn2':
        arc(.435,.435,.255,width=.05);stroke([(.62,.62),(.83,.83)],.055)
    elif name=='notifications-btn':
        stroke([(.18,.71),(.25,.61),(.27,.36),(.30,.28),(.37,.21),(.50,.18),(.63,.21),(.70,.28),(.73,.36),(.75,.61),(.82,.71),(.18,.71)])
        arc(.5,.765,.085,.1,pi-.1);stroke([(.50,.13),(.50,.19)])
    elif name=='settings-btn':
        arc(.5,.5,.13)
        stroke([(.5+r*cos(i*pi/16),.5+r*sin(i*pi/16)) for i,r in
            [(j,.385 if j%4<2 else .298) for j in range(33)]])
    elif name=='people':
        arc(.38,.32,.15);arc(.38,.815,.29,pi,2*pi,.064)
        arc(.69,.34,.115,-pi*.56,pi*.52)
        arc(.67,.8,.24,-pi*.46,0,.053)
    elif name=='success':
        arc(.5,.5,.41,width=.056);stroke([(.27,.51),(.43,.66),(.74,.34)],.06)
    elif name=='at':
        arc(.5,.5,.168);arc(.5,.5,.42,0,2.27*pi,.052);stroke([(.67,.32),(.67,.59),(.74,.65),(.85,.64),(.92,.5)])
    elif name=='excelIcon':
        stroke([(.12,.06),(.69,.06),(.90,.24),(.90,.94),(.12,.94),(.12,.06)])
        stroke([(.29,.31),(.69,.76)],.073);stroke([(.28,.76),(.68,.31)],.073)
    else:raise ValueError(name)
    # Project the editable 3D splines as stroked PDF paths, preserving resolution
    # independence, cap joins, tint and each original media box.
    paint=' '.join(str(int(color[i:i+2],16)/255) for i in [0,2,4])+' RG 1 J 1 j\n'
    for o in S.objects:
        if o.type!='CURVE':continue
        paint+=f'{2*o.data.bevel_depth*w:.4f} w\n'
        for spline in o.data.splines:
            for i,node in enumerate(spline.bezier_points):
                x,y,_=node.co
                paint+=f'{x*w:.4f} {y*h:.4f} '+('m' if i==0 else 'l')+'\n'
            paint+='S\n'
    objs=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Count 1 /Kids [3 0 R] >>',
        f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w} {h}] /Resources << >> /Contents 4 0 R >>',
        f'<< /Length {len(paint)} >>\nstream\n{paint}endstream']
    text='%PDF-1.4\n'
    refs=['0000000000 65535 f ']
    for i,data in enumerate(objs):
        refs.append(f'{len(text):010d} 00000 n ')
        text+=f'{i+1} 0 obj\n{data}\nendobj\n'
    text+='xref\n0 5\n'+'\n'.join(refs)+f'\ntrailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n{len(text)}\n%%EOF\n'
    dest=OUT/'relief'/path
    dest.parent.mkdir(parents=True,exist_ok=True)
    dest.write_text(text)

def brand():
    start()
    S.view_settings.exposure=-.26
    S.render.image_settings.color_mode='RGB'
    S.render.resolution_x=S.render.resolution_y=1024
    env('studio',.38)
    camera((0,0,8),(0,0,0),4)
    light((-2,3,5),(0,0,0),330,4,'FFF1D5')
    light((4,0,2),(0,0,0),135,3,'BDE4FF')
    box(0,0,-.35,4.3,4.3,.24,'11182E')
    for j,row in enumerate(['A7E34D 5BC738 1B9942 11744C','FF511D FF6525 FF942A FFAD38',
        'FFB316 FFC524 FFD83D FFF570','ED679F CA3AB5 A335B9 632588',
        '6DDCFF 2EC6FA 2394F0 1352EB','50C8F5 20A5F8 1565D7 1834BD']):
        for i,fill in enumerate(row.split()):
            box(-.86+.825*i,1.68-.672*j,-.104,.819,.67,.205,mat(fill,.27,.11),.043)
    # The original profile and square eye remain legible even at notification size.
    profile=[(-2.2,-2.2),(-.64,-2.2),(-.64,-.47),(-.18,-.47),(-.67,1.53),(-.74,1.72),(-.9,1.9),(-1.16,2.04),(-2.2,2.2)]
    n=len(profile)
    face=mesh('Profile',[(x,y,z) for z in [.02,.237] for x,y in profile],
        [tuple(range(n))[::-1],tuple(range(n,2*n))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)],mat('0A0F1B',.47,.16))
    bevel=face.modifiers.new('Contour','BEVEL');bevel.width=.045;bevel.segments=5
    face.modifiers.new('Flat face','WEIGHTED_NORMAL')
    box(-1.02,.54,.247,.298,.298,.056,mat('FFFBED',.19),.018)
    render('LifeBoardMark',True)
if __name__=='__main__':
    for path in Path('LifeBoard/Assets.xcassets').rglob('*.pdf'):symbol(path)
    brand()
