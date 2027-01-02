import sys,os; A=sys.argv[sys.argv.index('--')+1:]; D,M,PC=A[0],A[1],int(A[2]); sys.path.insert(0,D); os.chdir(D); from lib import *
reset(); STY['toon']=M in('front','bcar','bman')
if M=='front':
    sky='#58c4dd'
    box(0,0,-.1,200,60,.1,mat('#d9d4c7')); box(0,-15.5,0,200,9,.02,mat('#6f7884')); 
    for i in range(-8,9): box(i*4,-15.6,.03,2,.25,.01,mat('#ffffff'))
    box(0,-10.9,0,200,.5,.18,mat('#f4f1e6'))
    # shop
    box(0,10,0,17,8,6.2,mat('#fff6df')); box(0,5.6,5.0,18.6,1.0,3.0,mat('#e3261b')); box(0,5.55,4.6,18.8,1.1,.4,mat('#ffd400')); box(0,5.55,8.0,18.8,1.1,.35,mat('#ffd400'))
    for i in range(6): box(-7+i*2.8,5.95,.5,2.5,.1,3.7,mat('#8ed6e4')); box(-7+i*2.8,5.98,.5,2.6,.1,.1,mat('#1d1a2b'))
    for i in range(7): box(-8.4+i*2.8,5.9,0,.25,.25,4.6,mat('#ffffff'))
    text('みなと自動車',(0,5.03,6.5),2.25,mat('#ffffff'),ext=.03)
    # neighbours, skyline
    for x,w,h,c in((-16,12,12,'#f7b9a1'),(15.5,11,9,'#a7d8c2'),(-27,9,8,'#f6de9b'),(27,11,13,'#b8c8ec')):
        box(x,16,0,w,8,h,mat(c)); box(x,16,h,w+.6,8.6,.5,mat('#ffffff'))
        for i in range(int(w/2.6)):
            for j in range(int(h/3)): box(x-w/2+1.6+i*2.6,11.95,1.6+j*3,1.3,.1,1.5,mat('#4b6f93'))
    for x,w,h in((-15,5,13.5),(-9,6,17),(-3,5,14),(3.5,6,18.5),(9.5,5,15),(15,6,16.5)): box(x,40,0,w,6,h,mat('#c9f0f4'))
    # string flags
    for s in(-1,1):
        cyl((s*9.6,3.0,5.5),.09,11,mat('#ffffff'))
    for i in range(23):
        x=-9.2+i*.84; z=10.9-1.1*(1-(x/9.4)**2); c=['#e3261b','#ffd400','#1b4fa8','#ffffff'][i%4]; mesh([(x-.3,2.9,z),(x+.3,2.9,z),(x,2.9,z-.7)],[(0,1,2)],mat(c))
    row=[('kei','#fff1c4',-3.2,1.4),('suv','#2f8a57',0.0,1.4),('van','#ffffff',3.2,1.4),('compact','#ff7a1a',-3.0,-4.6),('sedan','#1f62c4',0.25,-4.6),('kei','#f59ab5',3.3,-4.6)]
    an={}
    for i,(k,c,x,y) in enumerate(row):
        e=car(k,c); e.location=(x,y,0); e.rotation_euler=(0,0,-math.pi/2+ (.12 if x<-1 else -.12 if x>1 else 0)); an[f'c{i}']=(x,y-1.0,SPEC[k]['cab'][1][1]+.25)
    for x,c in((-5.2,'#e3261b'),(5.3,'#ffd400'),(-5.3,'#ffd400'),(5.2,'#e3261b')):
        y=-8 if abs(x)>5.25 else -1.8; box(x,y,0,.07,.07,4.6,mat('#ffffff')); box(x+.5,y,1.3,.9,.03,3.2,mat(c))
    p=person('#1f62c4','#31304e','#3a2018',style='short'); p.location=(-1.6,-7.3,0); p.rotation_euler=(0,0,.5)
    p=person('#ffffff','#e3261b','#22222a',style='bun'); p.location=(1.95,-7.4,0); p.rotation_euler=(0,0,-.4)
    p=person('#ffd400','#31304e','#22222a',style='long'); p.location=(1.65,-1.6,0)
    an['man']=(-1.6,-7.3,2.1); an['wo']=(1.95,-7.4,2.3); an['sign']=(0,5,6.5)
    light(4,(42,0,-32)); bpy.data.worlds['w'].node_tree.nodes[0].inputs[1].default_value=0
    cam((0,-44,18),(0,0,2.0),106); anchors(an,'r/front.json'); S=32
if M=='bcar':
    K=A[3] if len(A)>3 else 'suv'; e=car(K,{'suv':'#2f8a57','van':'#ffffff','compact':'#ff7a1a','sedan':'#1f62c4'}[K]); e.rotation_euler=(0,0,-math.pi/2+.72)
    light(4,(42,0,-32)); cam((0,-17,4.6),(0,0,.86),98,res=(1206,860))
if M=='bman':
    p=person('#f0a51e','#31304e','#3a2018',style='long'); light(4,(52,0,-42)); cam((-.35,-5,1.5),(0,0,1.27),105,res=(1206,1206))
if M=='face':
    p=person('#2f5d8c','#31304e','#3a2018'); light(3,(52,0,-42)); cam((-.2,-5,1.7),(0,0,1.6),290,res=(300,300))
if M=='photo':
    e=car('suv','#5d7f96'); e.rotation_euler=(0,0,-math.pi/2-.68); box(0,0,-.1,80,80,.1,mat('#a9aba6',.9)); box(0,9,0,80,.5,3.2,mat('#dfe0da')); box(-3,8.7,0,6,.3,2.8,mat('#7f97a3'))
    light(3.6,(50,0,-40)); cam((0,-15,3.2),(0,0,.8),85,res=(1200,800))
if M in('dside','dtop','dfront','drear'):
    STY['toon']=False; _e=car('suv','#ffffff',trim='#ffffff')
    for m in bpy.data.materials:
        for n in m.node_tree.nodes:
            if n.type=='BSDF_PRINCIPLED': n.inputs['Base Color'].default_value=(0,0,0,1); n.inputs['Emission Color'].default_value=(1,1,1,1); n.inputs['Emission Strength'].default_value=1; n.inputs['Specular IOR Level'].default_value=0; n.inputs['Coat Weight'].default_value=0
    light(0); v={'dside':((0,-20,.9),(0,0,.9),(1200,520),5.0),'dtop':((0,0,20),(0,0.001,0),(1200,560),5.0),'dfront':((20,0,.9),(0,0,.9),(560,520),2.333),'drear':((-20,0,.9),(0,0,.9),(560,520),2.333)}[M]; cam(v[0],v[1],ortho=v[3],res=v[2])
if M=='props':   # desk things, seen from above; 1 unit = 1cm, frame 40.2 x 87.4
    sh=mesh([(-60,-60,0),(60,-60,0),(60,60,0),(-60,60,0)],[(0,1,2,3)],mat('#ffffff')); sh.is_shadow_catcher=True
    def mug(x,y):
        o=cyl((x,y,4),4.3,8,mat('#1f3f66',.25,coat=.5),n=64,bevel=.25); cyl((x,y,8.0),3.8,.2,mat('#3a2012',.1),n=64); bpy.ops.mesh.primitive_torus_add(major_radius=2.2,minor_radius=.55,location=(x+5.3,y-1.6,4.5),rotation=(math.pi/2,0,-.3)); bpy.context.object.data.materials.append(mat('#1f3f66',.25,coat=.5))
    def pen(x,y,a,c='#16202c',l=14):
        e=empty((x,y,.55),a); o=cyl((0,0,0),.5,l,mat(c,.2,coat=.6),e,'x',bevel=.1); cyl((l*.32,0,0),.53,.35,mat('#d4af55',.25,1),e,'x'); cyl((l/2+.7,0,0),.42,1.5,mat('#c9ced3',.25,1),e,'x',r2=.08); box(-l*.3,0,.45,4.4,.28,.16,mat('#d4af55',.25,1),e)
    def hanko(x,y,a): e=empty((x,y,.75),a); cyl((0,0,0),.72,6.4,mat('#a8231d',.25,coat=.6),e,'x',bevel=.2); cyl((3.3,0,0),.62,.3,mat('#e8452c'),e,'x')
    def ink(x,y): cyl((x,y,.5),2.3,1,mat('#22262b',.3),n=48,bevel=.15); cyl((x,y,1.0),1.9,.1,mat('#c22a20',.9),n=48)
    def keys(x,y,a):
        e=empty((x,y,.3),a); g=mat('#c9ced3',.25,1)
        bpy.ops.mesh.primitive_torus_add(major_radius=1.5,minor_radius=.13,location=(0,0,0)); t=bpy.context.object; t.parent=e; t.data.materials.append(g)
        for an,c in((-.5,0),(.35,1)):
            k=empty((1.2,0,.1+.25*c),an,parent=e); cyl((1.9,0,0),1.35,.35,mat(['#22262b','#a8231d'][c],.4),k,bevel=.1); box(4.9,0,-.1,4,.7,.2,g,k); 
            for i in range(3): box(5.1+i*.6,-.45,-.1,.32,.4,.2,g,k)
        box(-4.2,0,-.15,4.6,2.5,.3,mat('#e9b72f',.6),e,bevel=.12)
    if PC==101: mug(14.6,-34.5); keys(-12.2,-30.4,.35); pen(17.0,9.0,1.5,'#c22a20',12)
    if PC==102: pen(14.3,-36.9,.25)
    if PC==103: hanko(-13.4,-37.6,.5); ink(-5.5,-38.5)
    light(3.4,(48,0,-50),'#ffe7c4','#cfd8e2',.8,soft=5); cam((0,0,300),(0,.001,0),ortho=40.2)
    render(f'r/props{PC}.png',48,True); sys.exit()
if M=='desk':
    bm=mat('#1e4a40',.95); box(0,0,-1,200,200,1,bm)
    w=[mat(c,.45,coat=.2) for c in('#7a4a2b','#70432a','#835231')]
    light(3.4,(48,0,-50),'#ffe7c4','#cfd8e2',.8); cam((0,0,300),(0,.001,0),ortho=40.2)
    nt=bm.node_tree; n=nt.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value=420; bp=nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value=.35; tc=nt.nodes.new('ShaderNodeTexCoord'); nt.links.new(tc.outputs['Generated'],n.inputs['Vector']); nt.links.new(n.outputs[0],bp.inputs['Height']); nt.links.new(bp.outputs[0],[x for x in nt.nodes if x.type=='BSDF_PRINCIPLED'][0].inputs['Normal'])
    for i in range(3): box(0,43.2+i*3-3.2,-.9,90,2.9,1.6,w[i],bevel=.06)
if M in('front','bcar','bman'): render(f'r/{M}{A[3] if len(A)>3 else str()}.png',32,True,engine='EEVEE',freestyle=0,pct=PC)
elif M[0]=='d' and M!='desk': render(f'r/{M}.png',4,True,engine='EEVEE',freestyle=2.6,pct=PC)
else: render(f'r/{M}.png',48,pct=PC)
