import bpy, bmesh, math, random, json, sys
from mathutils import Vector, Matrix
from bpy_extras.object_utils import world_to_camera_view
FONT='/System/Library/Fonts/ヒラギノ角ゴシック W8.ttc'
def lin(h):
    h=h.lstrip('#'); c=[int(h[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in c)+(1,)
STY={'toon':False}
_m={}
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True); _m.clear()
def mat(col,rough=.6,metal=0,emit=0,alpha=1,coat=0,name=None):
    k=(col,rough,metal,emit,alpha,coat,STY['toon'])
    if k in _m: return _m[k]
    m=bpy.data.materials.new(name or col); m.use_nodes=True; nt=m.node_tree; c=lin(col); m.diffuse_color=c
    if STY['toon'] and not emit:
        nt.nodes.clear()
        d=nt.nodes.new('ShaderNodeBsdfDiffuse'); d.inputs[0].default_value=(1,1,1,1)
        s=nt.nodes.new('ShaderNodeShaderToRGB'); r=nt.nodes.new('ShaderNodeValToRGB'); r.color_ramp.interpolation='CONSTANT'
        e=nt.nodes.new('ShaderNodeEmission'); o=nt.nodes.new('ShaderNodeOutputMaterial')
        sh=tuple(x*y for x,y in zip(c[:3],(.50,.50,.66)))+(1,)
        r.color_ramp.elements[0].color=sh; r.color_ramp.elements[1].color=c; r.color_ramp.elements[1].position=.33
        nt.links.new(d.outputs[0],s.inputs[0]); nt.links.new(s.outputs[0],r.inputs[0]); nt.links.new(r.outputs[0],e.inputs[0]); nt.links.new(e.outputs[0],o.inputs[0])
    else:
        b=nt.nodes['Principled BSDF'] if 'Principled BSDF' in nt.nodes else [n for n in nt.nodes if n.type=='BSDF_PRINCIPLED'][0]
        b.inputs['Base Color'].default_value=c; b.inputs['Roughness'].default_value=rough; b.inputs['Metallic'].default_value=metal
        b.inputs['Coat Weight'].default_value=coat; b.inputs['Alpha'].default_value=alpha
        if emit: b.inputs['Emission Color'].default_value=c; b.inputs['Emission Strength'].default_value=emit
    _m[k]=m; return m
def obj(name,me,mt=None,parent=None):
    o=bpy.data.objects.new(name,me); bpy.context.scene.collection.objects.link(o)
    if mt: me.materials.append(mt)
    if parent: o.parent=parent
    return o
def mesh(vs,fs,mt,parent=None,bevel=0,seg=3,smooth=False,name='m'):
    me=bpy.data.meshes.new(name); me.from_pydata(vs,[],fs); me.update()
    bm=bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm,faces=bm.faces); bm.to_mesh(me); bm.free()
    o=obj(name,me,mt,parent)
    if bevel:
        b=o.modifiers.new('b','BEVEL'); b.width=bevel; b.segments=seg; b.limit_method='ANGLE'; b.angle_limit=.4
        smooth=True
    if smooth:
        for p in me.polygons: p.use_smooth=True
        if bevel: w=o.modifiers.new('w','WEIGHTED_NORMAL')
    return o
def box(x,y,z,sx,sy,sz,mt,parent=None,bevel=0,**k):  # center xy, bottom z
    a,b=sx/2,sy/2
    vs=[(x-a,y-b,z),(x+a,y-b,z),(x+a,y+b,z),(x-a,y+b,z),(x-a,y-b,z+sz),(x+a,y-b,z+sz),(x+a,y+b,z+sz),(x-a,y+b,z+sz)]
    return mesh(vs,[(0,1,2,3),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],mt,parent,bevel,**k)
def prism(poly,y0,y1,mt,parent=None,bevel=0,taper=None,**k): # poly (x,z); taper(z)->scale of y
    n=len(poly); t=taper or (lambda z:1)
    vs=[(x,y0*t(z),z) for x,z in poly]+[(x,y1*t(z),z) for x,z in poly]
    fs=[tuple(range(n)),tuple(range(n,2*n))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
    return mesh(vs,fs,mt,parent,bevel,**k)
def cyl(loc,r,h,mt,parent=None,axis='z',n=32,r2=None,bevel=0):
    bm=bmesh.new(); bmesh.ops.create_cone(bm,cap_ends=True,segments=n,radius1=r,radius2=r if r2 is None else r2,depth=h)
    me=bpy.data.meshes.new('c'); bm.to_mesh(me); bm.free()
    o=obj('c',me,mt,parent); o.location=loc
    if axis=='y': o.rotation_euler=(math.pi/2,0,0)
    if axis=='x': o.rotation_euler=(0,math.pi/2,0)
    for p in me.polygons: p.use_smooth=len(p.vertices)==4
    if bevel: b=o.modifiers.new('b','BEVEL'); b.width=bevel; b.segments=3; b.limit_method='ANGLE'
    return o
def ball(loc,s,mt,parent=None,n=24):
    bm=bmesh.new(); bmesh.ops.create_uvsphere(bm,u_segments=n,v_segments=n//2,radius=1)
    me=bpy.data.meshes.new('s'); bm.to_mesh(me); bm.free()
    o=obj('s',me,mt,parent); o.location=loc; o.scale=s if hasattr(s,'__len__') else (s,s,s)
    for p in me.polygons: p.use_smooth=True
    return o
def empty(loc=(0,0,0),rot=0,sc=1,parent=None):
    o=bpy.data.objects.new('e',None); bpy.context.scene.collection.objects.link(o); o.location=loc; o.rotation_euler=(0,0,rot); o.scale=(sc,)*3
    if parent: o.parent=parent
    return o
def text(s,loc,size,mt,parent=None,rot=(math.pi/2,0,0),ext=.02):
    c=bpy.data.curves.new('t','FONT'); c.body=s; c.size=size; c.align_x='CENTER'; c.align_y='CENTER'; c.extrude=ext
    f=bpy.data.fonts.get('jp') 
    if not f: f=bpy.data.fonts.load(FONT); f.name='jp'
    c.font=f; c.materials.append(mt)
    o=bpy.data.objects.new('t',c); bpy.context.scene.collection.objects.link(o); o.location=loc; o.rotation_euler=rot
    if parent: o.parent=parent
    return o

# ---- cars. +x is the nose. body: lower profile, cabin: side profile
SPEC={
 'sedan':dict(L=4.6,W=1.8,wb=(-1.38,1.42),r=.34,body=[(-2.28,.28),(-2.3,.62),(-2.22,.92),(-1.5,.98),(1.0,.93),(1.95,.78),(2.25,.62),(2.3,.28)],
   cab=[(-1.75,.95),(-1.02,1.42),(.18,1.45),(1.05,.92)],bp=-.28),
 'compact':dict(L=3.9,W=1.7,wb=(-1.2,1.2),r=.32,body=[(-1.9,.28),(-1.95,.62),(-1.9,.95),(-1.4,1.0),(.95,.96),(1.65,.8),(1.9,.62),(1.93,.28)],
   cab=[(-1.86,.96),(-1.6,1.44),(-1.2,1.54),(.15,1.54),(1.1,.95)],bp=-.3),
 'kei':dict(L=3.4,W=1.5,wb=(-1.15,1.18),r=.29,body=[(-1.68,.26),(-1.7,.6),(-1.68,1.0),(-1.4,1.02),(1.1,1.0),(1.55,.9),(1.68,.66),(1.7,.26)],
   cab=[(-1.66,1.0),(-1.56,1.72),(-1.3,1.8),(.55,1.8),(1.22,.99)],bp=-.15),
 'suv':dict(L=4.5,W=1.86,wb=(-1.35,1.38),r=.4,body=[(-2.2,.38),(-2.24,.72),(-2.18,1.1),(-1.6,1.14),(1.0,1.12),(1.95,1.02),(2.2,.82),(2.24,.38)],
   cab=[(-2.1,1.1),(-1.85,1.66),(-1.5,1.74),(.1,1.74),(.98,1.1)],bp=-.35),
 'van':dict(L=4.7,W=1.8,wb=(-1.45,1.5),r=.34,body=[(-2.32,.3),(-2.35,.7),(-2.32,1.05),(-1.8,1.08),(1.35,1.05),(2.05,.9),(2.3,.68),(2.33,.3)],
   cab=[(-2.3,1.05),(-2.16,1.82),(-1.85,1.9),(.75,1.9),(1.7,1.03)],bp=-.3),
}
def car(kind,col,parent=None,detail=True,trim='#22262b'):
    s=SPEC[kind]; e=empty(parent=parent); W=s['W']; h=W/2; r=s['r']
    paint=mat(col,.28,0,coat=.6); glass=mat('#26343f',.08,0,coat=.5); dark=mat(trim,.6); tyre=mat('#1b1c1f',.8); rim=mat('#c9ced3',.3,.6 if not STY['toon'] else 0)
    b=prism(s['body'],-h,h,paint,e,bevel=.10 if detail else .05,seg=4 if detail else 2)
    if detail:
        for wx in s['wb']:
            c=cyl((wx,0,r),r+.075,W+1,dark,e,'y',40); c.hide_render=True; c.hide_viewport=True; c.display_type='WIRE'
            m=b.modifiers.new('k','BOOLEAN'); m.object=c; m.operation='DIFFERENCE'; m.solver='EXACT'
            b.modifiers.move(len(b.modifiers)-1,0)
            cyl((wx,0,r),r+.07,W-.34,mat('#111214',.9),e,'y',24)
    zb=s['cab'][0][1]; zt=max(z for _,z in s['cab']); k=.80
    tp=lambda z:1-(1-k)*max(0,min(1,(z-zb)/(zt-zb)))
    hh=h-.05
    prism(s['cab'],-hh,hh,paint,e,bevel=.07 if detail else .03,taper=tp,seg=3)
    # windows: inset of the cabin profile
    cab=s['cab']; cx=sum(p[0] for p in cab)/len(cab); cz=(zb+zt)/2
    def inset(poly,d):
        n=len(poly); out=[]
        for i in range(n):
            p0,p1,p2=Vector(poly[i-1]),Vector(poly[i]),Vector(poly[(i+1)%n])
            a=(p1-p0).normalized(); c=(p2-p1).normalized(); na=Vector((a.y,-a.x)); nc=Vector((c.y,-c.x))
            if na.dot(Vector((cx,cz))-p1)<0: na=-na
            if nc.dot(Vector((cx,cz))-p1)<0: nc=-nc
            m=(na+nc).normalized(); out.append(tuple(p1+m*(d/max(.45,m.dot(na)))))
        return out
    w=inset(cab,.10); bp=s['bp']
    def clip(poly,xc,keep):
        o=[]; n=len(poly)
        for i in range(n):
            p,q=poly[i],poly[(i+1)%n]; ip=(p[0]-xc)*keep>0; iq=(q[0]-xc)*keep>0
            if ip:o.append(p)
            if ip!=iq: t=(xc-p[0])/(q[0]-p[0]); o.append((xc,p[1]+t*(q[1]-p[1])))
        return o
    for sd in(-1,1):
        for poly in (clip(w,bp-.045,-1),clip(w,bp+.045,1)):
            vs=[(x,sd*(hh*tp(z)+.012),z) for x,z in poly]
            mesh(vs,[tuple(range(len(vs)))],glass,e)
    def screen(p,q,d):  # glass on the slope p(bottom)->q(top)
        p,q=Vector(p),Vector(q); u=q-p; n=Vector((u.y,-u.x)).normalized()
        if n.x*d<0:n=-n
        a=p+u*.10+n*.014; c=p+u*.90+n*.014
        ya,yc=hh*tp(a.y)-.10,hh*tp(c.y)-.09
        mesh([(a.x,-ya,a.y),(a.x,ya,a.y),(c.x,yc,c.y),(c.x,-yc,c.y)],[(0,1,2,3)],glass,e)
    screen(cab[-1],cab[-2],1); screen(cab[0],cab[1],-1)
    for wx in s['wb']:
        for sd in(-1,1):
            cyl((wx,sd*(h-.13),r),r,.24,tyre,e,'y',36 if detail else 16,bevel=.03 if detail else 0)
            cyl((wx,sd*(h-.02),r),r*.66,.05,rim,e,'y',28 if detail else 12)
            if detail:
                cyl((wx,sd*(h+.0),r),r*.56,.05,mat('#3a3f45',.5),e,'y',28)
                for a in range(5):
                    q=box(0,0,0,r*.16,.03,r*.56,rim,e); q.location=(wx,sd*(h+.03),r); q.rotation_euler=(0,a*math.tau/5,0)
                cyl((wx,sd*(h+.03),r),r*.14,.04,rim,e,'y',16)
    f=s['body'][-1][0]; bk=s['body'][0][0]; zf=s['body'][-2][1]; zr=s['body'][2][1]
    lamp=mat('#f6f8f4',.15); red=mat('#c8202a',.25)
    for sd in(-1,1):
        box(f-.10,sd*(h-.27),zf-.11,.2,.36,.14,lamp,e,bevel=.035)
        box(bk+.05,sd*(h-.18),zr-.26,.16,.24,.2,red,e,bevel=.03)
        if detail:
            box(cab[-1][0]-.12,sd*(h+.03),zb+.0,.13,.24,.14,paint,e,bevel=.04)
            for dx in (bp-.72,bp+.2): box(dx,sd*(h+.005),zb-.2,.2,.03,.035,rim,e,bevel=.01)
            for dx in (bp, cab[-1][0]-.12, cab[0][0]+.42 if kind!='sedan' else bp-1.0):
                box(dx,sd*(h+.0005),s['body'][0][1]+.12,.014,.004,zb-s['body'][0][1]-.2,dark,e)
    box(f-.02,0,zf-.14,.06,W*.42,.09,dark,e,bevel=.02)
    box(f-.0,0,s['body'][0][1]+.02,.06,W*.72,.10,dark,e,bevel=.02)
    box(bk+.0,0,s['body'][0][1]+.02,.06,W*.72,.10,dark,e,bevel=.02)
    for x in(f+.02,bk-.02): box(x,0,s['body'][0][1]+.13,.02,.34,.17,mat('#fdfdf8',.5),e)
    box((f+bk)/2,0,s['body'][0][1]-.06,(f-bk)*.9,W-.2,.12,dark,e)
    return e
def person(top,bottom,hair,parent=None,skin='#f1c9a5',style='short',face=True):
    e=empty(parent=parent); sk=mat(skin,.7); t=mat(top,.8); b=mat(bottom,.8); hr=mat(hair,.6); sh=mat('#2b2b30',.6)
    for sd in(-1,1):
        cyl((sd*.1,0,.4),.085,.72,b,e,n=20); ball((sd*.1,-.05,.05),(.09,.15,.06),sh,e)
        a=cyl((sd*.275,0,1.02),.06,.5,t,e,n=16); a.rotation_euler=(0,-sd*.16,0); ball((sd*.315,-.0,.75),.065,sk,e,16)
    cyl((0,0,1.03),.20,.62,t,e,n=28,r2=.17,bevel=.05); cyl((0,0,1.38),.07,.12,sk,e)
    ball((0,0,1.62),(.215,.2,.225),sk,e,32)
    if style=='short': ball((0,.035,1.68),(.235,.215,.2),hr,e,32)
    if style=='long': ball((0,.045,1.665),(.24,.215,.225),hr,e,32); ball((0,.1,1.45),(.21,.12,.26),hr,e,24)
    if style=='bun': ball((0,.04,1.68),(.235,.21,.2),hr,e,32); ball((0,.12,1.93),.1,hr,e,20)
    if face:
        k=mat('#2a2022',.5)
        ball((0,-.06,1.60),(.17,.155,.17),sk,e,32)
        for sd in(-1,1): ball((sd*.075,-.205,1.625),(.017,.012,.024),k,e,12); ball((sd*.115,-.187,1.56),(.03,.012,.018),mat('#ee9c86',.8),e,12)
        for i in range(-3,4): ball((i*.012,-.212+abs(i)*.0006,1.545+.0022*i*i),(.008,.006,.006),k,e,8)
    return e
def cam(loc,tgt,lens=50,ortho=None,res=(1206,2622)):
    sc=bpy.context.scene; c=bpy.data.cameras.new('c'); o=bpy.data.objects.new('c',c); sc.collection.objects.link(o); o.location=loc
    d=Vector(tgt)-Vector(loc); o.rotation_euler=d.to_track_quat('-Z','Y').to_euler(); c.lens=lens; c.clip_end=5000; c.sensor_fit='HORIZONTAL'
    if ortho: c.type='ORTHO'; c.ortho_scale=ortho; c.sensor_fit='HORIZONTAL'
    sc.camera=o; sc.render.resolution_x,sc.render.resolution_y=res; return o
def light(sun=4,ang=(50,0,35),col='#fff1dc',sky='#bcd8f0',ss=.9,soft=3):
    sc=bpy.context.scene; l=bpy.data.lights.new('s','SUN'); l.energy=sun; l.color=lin(col)[:3]; l.angle=math.radians(soft)
    o=bpy.data.objects.new('s',l); sc.collection.objects.link(o); o.rotation_euler=[math.radians(a) for a in ang]
    w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; bg=[n for n in w.node_tree.nodes if n.type=='BACKGROUND'][0]; bg.inputs[0].default_value=lin(sky); bg.inputs[1].default_value=ss
def render(out,samples=64,transparent=False,engine='CYCLES',freestyle=0,view='Standard',pct=100,exposure=0):
    sc=bpy.context.scene; r=sc.render; r.filepath=out; r.film_transparent=transparent; r.image_settings.file_format='PNG'; r.image_settings.color_mode='RGBA' if transparent else 'RGB'; r.resolution_percentage=pct
    sc.view_settings.view_transform=view; sc.view_settings.exposure=exposure
    if engine=='CYCLES':
        r.engine='CYCLES'; sc.cycles.samples=samples; sc.cycles.use_denoising=True; sc.cycles.max_bounces=5
        try:
            p=bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type='METAL'; p.get_devices()
            for d in p.devices: d.use=d.type!='CPU'
            sc.cycles.device='GPU'
        except Exception as x: print('gpu',x)
    else:
        r.engine='BLENDER_EEVEE'; sc.eevee.taa_render_samples=32
    if freestyle:
        r.use_freestyle=True; r.line_thickness_mode='ABSOLUTE'; r.line_thickness=freestyle
        fs=bpy.context.view_layer.freestyle_settings; 
        ls=fs.linesets[0] if fs.linesets else fs.linesets.new('l')
        ls.select_silhouette=ls.select_border=ls.select_crease=True; fs.crease_angle=math.radians(125)
        if ls.linestyle: ls.linestyle.color=lin('#1d1a2b')[:3]
    bpy.context.view_layer.update(); bpy.ops.render.render(write_still=True)
def anchors(d,out):
    sc=bpy.context.scene; bpy.context.view_layer.update(); R={}
    for k,v in d.items():
        p=world_to_camera_view(sc,sc.camera,Vector(v)); R[k]=(round(p.x*402,1),round((1-p.y)*874,1))
    json.dump(R,open(out,'w')); print(R)
