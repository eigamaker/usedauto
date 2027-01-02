import sys,os; D=sys.argv[sys.argv.index('--')+1]; M=sys.argv[sys.argv.index('--')+2]; sys.path.insert(0,D); os.chdir(D); from lib import *
reset(); random.seed(11); pale=M=='reach'; paper=M=='paper'
class B:  # accumulate boxes per colour
    def __init__(s): s.d={}
    def box(s,x,y,z,a,b,c,col,**k):
        v,f=s.d.setdefault((col,tuple(k.items())),([],[])); n=len(v); a/=2;b/=2
        v+= [(x-a,y-b,z),(x+a,y-b,z),(x+a,y+b,z),(x-a,y+b,z),(x-a,y-b,z+c),(x+a,y-b,z+c),(x+a,y+b,z+c),(x-a,y+b,z+c)]
        f+= [tuple(n+i for i in q) for q in((0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7))]
    def gable(s,x,y,z,a,b,c,col):
        v,f=s.d.setdefault((col,()),([],[])); n=len(v); a/=2;b/=2
        v+= [(x-a,y-b,z),(x+a,y-b,z),(x+a,y+b,z),(x-a,y+b,z),(x-a,y,z+c),(x+a,y,z+c)]
        f+= [tuple(n+i for i in q) for q in((0,1,5,4),(2,3,4,5),(0,4,3),(1,2,5),(0,3,2,1))]
    def flush(s):
        for (col,k),(v,f) in s.d.items():
            me=bpy.data.meshes.new('b'); me.from_pydata(v,[],f); me.update(); obj('b',me,mat(col,**dict(k)))
b=B(); P=50; RW=11; coast=lambda y:118+22*math.sin(y/95+.6)
G=dict(road='#8b949c',walk='#dcdcd4',grass='#8cc168',sand='#f0dca8',sea='#2fa3b8',line='#f7f7f2')
if pale: G=dict(road='#c9ced2',walk='#f4f3ee',grass='#e2eadb',sand='#eee9dc',sea='#b9d6de',line='#f4f3ee')
W=lambda c:('#f3f2ee' if pale else c)
hs=.45 if pale else 1
def ground(f,z,col,rough=.9):
    ys=range(-420,901,12); vs=[];n=len(ys)
    for y in ys: vs+= [(-700,y,z),(f(y),y,z)]
    mesh(vs,[(2*i,2*i+1,2*i+3,2*i+2) for i in range(n-1)],mat(col,rough))
box(0,240,-3,3000,3000,.1,mat(G['sea'],.25 if not pale else .6))
ground(lambda y:coast(y)+20,-1.2,G['sand']); ground(lambda y:coast(y)+8,-.6,'#b9bdb6' if not pale else '#dddddd'); ground(lambda y:coast(y)+4,-.2,G['road'])
tree_me=[]
def tree(x,y,s=1):
    col=W(random.choice(['#4f9a4b','#63ab4f','#3f8a50'])) if not pale else '#cfdcc6'
    if not tree_me:
        o=ball((0,0,0),1,mat('#4f9a4b'),n=10); tree_me.append(o.data); bpy.data.objects.remove(o)
    k=('t',col)
    me=_tm.get(k)
    if not me: me=tree_me[0].copy(); me.materials.clear(); me.materials.append(mat(col,.9)); _tm[k]=me
    b.box(x,y,0,.5*s,.5*s,2*s,'#7d5b43' if not pale else '#cfc8c0')
    for dx,dy,dz,r in((0,0,3.2,1.8),(.7,.4,4.3,1.3)):
        o=bpy.data.objects.new('t',me); bpy.context.scene.collection.objects.link(o); o.location=(x+dx*s,y+dy*s,dz*s); o.scale=(r*s,r*s,r*s*1.05)
_tm={}
def windows(x,y,z0,w,d,fl,fh,col,gap=3.2):
    for i in range(fl):
        z=z0+i*fh+fh*.3
        n=max(1,int((w-1.5)/gap)); 
        for j in range(n):
            xx=x-(n-1)*gap/2+j*gap; b.box(xx,y-d/2,z,gap*.58,.16,fh*.5,col,rough=.2)
        n=max(1,int((d-1.5)/gap))
        for j in range(n):
            yy=y-(n-1)*gap/2+j*gap
            for sx in(-1,1): b.box(x+sx*w/2,yy,z,.16,gap*.58,fh*.5,col,rough=.2)
def house(x,y):
    w,d=random.uniform(8,10.5),random.uniform(7.5,9); h=random.choice([5.2,5.6,6])*hs
    b.box(x,y,0,w,d,h,W(random.choice(['#fbf6ea','#f4e6cf','#ffffff','#e9eef0','#f6dcc8'])))
    b.gable(x,y,h,w+1,d+1.2,3.1*hs,W(random.choice(['#c85a41','#a9483a','#4b6f8f','#5c6570','#d98344'])) if not pale else '#e3e0d9')
    if not pale: windows(x,y,0,w,d,2,2.7,'#5b7d92',3)
def block(x,y,t):
    s=P-RW; b.box(x,y,0,s,s,.3,G['walk'])
    if t=='house':
        b.box(x,y,.3,s-4,s-4,.05,G['grass'])
        for i in(-1,0,1):
            for j in(-1,1): house(x+i*12,y+j*9.5+random.uniform(-.6,.6))
        for i in range(6): tree(x+random.uniform(-17,17),y+random.choice([-.5,0,.5]),.65)
    elif t=='apt':
        for i in(-1,1):
            f=random.randint(4,7); h=f*3.1; c=W(random.choice(['#f7f3ea','#e7d3bd','#dfe7ea','#f0c9a9']))
            b.box(x+i*9.5,y,.3,15,26,h*hs,c); b.box(x+i*9.5,y,.3+h*hs,15.8,26.8,.6,W('#cfd3d3')); b.box(x+i*9.5+2,y+5,.9+h*hs,5,6,2.4*hs,W('#b9c0c3'))
            if not pale: windows(x+i*9.5,y,.3,15,26,f,3.1,'#547387')
        for j in(-15,-5,5,15): tree(x,y+j,.7)
    elif t=='office':
        for i,j in((-9.5,-9),(9.5,-9),(-9.5,9.5),(9.5,9.5)):
            f=random.randint(5,13); h=f*3.4; c=W(random.choice(['#e9eef0','#9fb8c6','#cfd9dc','#f4efe3','#6f93a8','#d9a07c']))
            b.box(x+i,y+j,.3,15.5,15,h*hs,c); b.box(x+i,y+j,.3+h*hs,16.1,15.6,.5,W('#dfe3e3')); b.box(x+i-2,y+j+2,.8+h*hs,6,5,2.6*hs,W('#aab3b7'))
            if not pale: windows(x+i,y+j,.3,15.5,15,f,3.4,'#3f6379',2.6)
    elif t=='shop':
        for i,j in((-12,-10),(0,-10),(12,-10),(-9,10),(9,10)):
            w=11 if j<0 else 16; h=random.choice([5,7,8.5])*hs; b.box(x+i,y+j,.3,w,14,h,W(random.choice(['#fff8ea','#f3dcc0','#e8eef0','#f5c9b0'])))
            c=W(random.choice(['#e2472f','#1f8a9c','#f2b632','#3a6ea5','#3f8f5b']))
            b.box(x+i,y+j-7.4,min(3.4,h*.5),w-1,1.6,.5,c); b.box(x+i,y+j-7.1,h-1.6 if not pale else h-.8,w-2,.5,1.5 if not pale else .7,c)
            if not pale: b.box(x+i,y+j-7.05,.5,w-2.4,.2,2.5,'#7fa9bb',rough=.15)
    elif t=='factory':
        for i in(-9,9):
            b.box(x+i,y+2,.3,16,30,8*hs,W(random.choice(['#c9d3d6','#b9c9cf','#e0d8c8'])))
            for j in range(4): b.gable(x+i,y-9+j*7.4,8*hs,16,7.4,2.6*hs,W('#7f97a3'))
        b.box(x-15,y-16,0,3,3,19*hs,W('#e9e4da')); b.box(x-15,y-16,15*hs,3.1,3.1,2,W('#e2472f'))
    elif t=='park':
        b.box(x,y,.3,s-2,s-2,.1,G['grass']); b.box(x,y,.38,s-2,3,.05,'#ead9b5' if not pale else '#eeeeee'); b.box(x,y,.38,3,s-2,.05,'#ead9b5' if not pale else '#eeeeee')
        cyl((x,y,.5),6,.5,mat('#eae6dc' if not pale else '#eeeeee')); cyl((x,y,.6),5.2,.5,mat('#55b9cc' if not pale else '#cfe2e8',.2))
        for i in range(26):
            a=random.uniform(0,6.28); r=random.uniform(9,23); xx,yy=x+r*math.cos(a),y+r*math.sin(a)
            if abs(xx-x)<17.5 and abs(yy-y)<17.5: tree(xx,yy,random.uniform(.8,1.2))
def store(x,y):
    s=P-RW; b.box(x,y,0,s,s,.35,'#eef0ee'); 
    b.box(x+4,y+11,.35,27,14,8.2,'#ffffff'); b.box(x+4,y+11,8.4,28.4,15.4,1,'#e2472f'); b.box(x+4,y+3.7,5.6,26,.9,2.9,'#e2472f')
    b.box(x+4,y+3.95,.6,24.5,.3,4.6,'#86b7c9',rough=.1)
    for i in range(7): b.box(x-8+i*4,y+3.75,.6,.35,.3,4.6,'#ffffff')
    text('みなと自動車',(x+4,y+3.15,7.0),2.5,mat('#ffffff',.5),ext=.05)
    cyl((x-15,y-2,7),.45,14,mat('#f2f2ee')); cyl((x-15,y-2,14.6),3.6,.6,mat('#f8c537')); c=car('compact','#e2472f'); c.location=(x-15,y-2,15); c.scale=(1.5,)*3; c.rotation_euler=(0,0,-.9)
    cols=[('suv','#3f6b52'),('sedan','#2f5d8c'),('kei','#f3e0b8'),('van','#f4f6f7'),('compact','#f2b632'),('sedan','#9aa4ab')]
    for i,(k,c) in enumerate(cols):
        xx=x-11+i*5.3; e=car(k,c,detail=True); e.location=(xx,y-11.5,.4); e.rotation_euler=(0,0,-math.pi/2-.42); e.scale=(1.25,)*3
        for l in(-1,1): b.box(xx+l*2.6,y-11.5,.36,.14,8,.03,G['line'])
    for i in range(9): b.box(x-17+i*4.3,y-18.7,.3,.12,.12,5,'#f7f7f2'); b.box(x-17+i*4.3+.75,y-18.7,1.7,1.3,.06,3.2,['#f8c537','#e2472f','#1f8a9c'][i%3])
    for dx,dy,c in((-3,-5,0),(-1.6,-5.4,1),(9,-5,2),(17,-16,3)):
        p=person(['#f2b632','#2f5d8c','#ffffff','#d1495b'][c],'#31405e',['#3a2a22','#22222a'][c%2],style=['long','short','short','bun'][c],face=M=='lot'); p.location=(x+dx,y+dy,.36); p.scale=(1.35,)*3
SX,SY=0,0
L={}
for i in range(-7,5):
    for j in range(-5,14):
        x,y=i*P,j*P
        if x+P/2>coast(y)-4:
            if x-P/2<coast(y)-14 and not pale:
                for _ in range(7): tree(random.uniform(x-16,coast(y)-7),y+random.uniform(-18,18),.9)
            continue
        if (i,j)==(0,0): t='store'
        elif j>=10: t='hill'
        elif (i,j) in((-1,2),(1,-1),(-3,0)): t='park'
        elif abs(i)+abs(j-4)<=2: t='office'
        elif i<=-3 and j>=2: t='factory' if (i+j)%2 else 'apt'
        else: t=random.choice(['house','house','shop','apt']) if abs(j)<3 else random.choice(['house','house','apt'])
        if (i,j)==(1,0): t='shop'
        if (i,j)==(-1,0): t='shop'
        if t=='store': store(x,y)
        elif t!='hill': block(x,y,t)
for j in range(-5,10):   # road markings
    for k in range(-50,25):
        x=k*7
        if x<coast(j*P+P/2)-4 and abs((x+P/2)%P-0)>7 and abs((x+P/2)%P-P)>7: b.box(x,j*P+P/2,-.18,3,.28,.03,G['line'])
for i in range(-7,3):
    for k in range(-40,70):
        y=k*7; x=i*P+P/2
        if x<coast(y)-6 and abs((y+P/2)%P)>7 and abs((y+P/2)%P-P)>7: b.box(x,y,-.18,.28,3,.03,G['line'])
if not pale:  # zebra
    for i in range(-6,3):
        for j in range(-4,9):
            x,y=i*P+P/2,j*P+P/2
            if x<coast(y)-10:
                for q in range(-3,4): b.box(x+q*1.3,y-7.2,-.17,.7,2.6,.03,G['line']); b.box(x-7.2,y+q*1.3,-.17,2.6,.7,.03,G['line'])
# hills
if not pale or 1:
    for k in range(34):
        x=-640+k*25; ball((x+random.uniform(-9,9),560+random.uniform(-10,70),-8),(random.uniform(50,85),60,random.uniform(28,70)*(.5 if pale else 1)),mat('#dfe7d8' if pale else random.choice(['#6fae5e','#5a9c58','#7ab866']),.95),n=32) if x<coast(560)+30 else None
# port, boats, wheel
fx,fy=coast(215)-2,215
if not paper:
    wm=mat('#f4f4f0' if not pale else '#eeeeee'); bpy.ops.mesh.primitive_torus_add(major_radius=17,minor_radius=.5,location=(fx,fy,21),rotation=(math.pi/2,0,.5),major_segments=60); bpy.context.object.data.materials.append(wm)
    for a in range(12):
        an=a*math.tau/12; o=cyl((fx,fy,21),.18,34,wm,n=8) if a<6 else None
        if o: o.rotation_euler=(0,an,.5)
        r=17; ball((fx+r*math.cos(an)*math.cos(.5),fy+r*math.cos(an)*math.sin(.5),21+r*math.sin(an)-1),1.5,mat(W(['#e2472f','#f2b632','#1f8a9c'][a%3])),n=14)
    for s in(-1,1): o=cyl((fx+s*5,fy,10),.5,22,wm,n=12); o.rotation_euler=(0,-s*.45,0)
for x,y,s in((175,40,1),(205,150,1.5),(190,-60,.9),(165,300,1.3),(240,260,1)):
    e=empty((x,y,-2.9),random.uniform(.9,1.9),s); prism([(-9,0),(-9.5,2.6),(10,3),(7,0)],-2.6,2.6,mat('#ffffff'),e,bevel=.3); box(-3,0,2.6,8,3.6,2.6,mat(W('#2f5d8c')),e); box(-4,0,5.2,4,3,1.8,mat('#ffffff'),e); box(-5,0,7,1.2,1.2,2,mat(W('#e2472f')),e)
    if not pale: box(-16,0,.02,12,1.6,.05,mat('#8fd3dc'),e); box(-25,0,.02,8,3.0,.05,mat('#74c5d1'),e)
# rival + auction
if not pale:
    X,Y=-100,100; 
    # traffic
    for _ in range(95):
        k=random.choice(list(SPEC)); c=random.choice(['#ffffff','#e2472f','#2f5d8c','#f2b632','#9aa4ab','#2c3137','#ffffff'])
        if random.random()<.5:
            x=random.uniform(-230,100); j=random.randint(-3,7); d=random.choice([-1,1]); y=j*P+P/2-d*2.6; r=0 if d>0 else math.pi
        else:
            y=random.uniform(-120,400); i=random.randint(-4,1); d=random.choice([-1,1]); x=i*P+P/2+d*2.6; r=d*math.pi/2
        if x<coast(y)-8: e=car(k,c,detail=False); e.location=(x,y,-.15); e.rotation_euler=(0,0,r); e.scale=(1.25,)*3
if pale:
    def ring(r,z,col,a,r0=0):
        n=128; vs=[]
        for i in range(n): t=i*math.tau/n; vs+=[(r0*math.cos(t),r0*math.sin(t),z),(r*math.cos(t),r*math.sin(t),z)]
        o=mesh(vs,[(2*i,2*i+1,(2*i+3)%(2*n),(2*i+2)%(2*n)) for i in range(n)],mat(col,1,alpha=a)); o.visible_shadow=False
    ring(150,.45,'#ffb000',.62,78); ring(78,.45,'#e2331f',.78); ring(151.5,.5,'#ffffff',1,149.5); ring(79.2,.5,'#ffffff',1,77.4)
b.flush()
PC=int(sys.argv[sys.argv.index('--')+3])
if M=='home':
    light(4.2,(48,0,-38),'#ffe9c6','#a9d4f2',.85); cam((-62,-235,205),(8,40,0),72)
    anchors(dict(store=(0,11,11),auction=(-50,150,30),rival=(-50,50,14),cust=(50,-25,2),wheel=(fx,fy,40),office=(0,200,40),house=(-50,-50,6)),'r/home.json'); render('r/home.png',48,pct=PC)
if M=='lot':
    light(4.0,(50,0,-42),'#ffe9c6','#a9d4f2',.85); cam((-20,-62,33),(1.0,-9.5,0),50)
    anchors({**{f'c{i}':(-11+i*5.3,-11.5,3) for i in range(6)},'sign':(4,4,9),'p0':(-3,-5,3),'p1':(9,-5,3)},'r/lot.json'); render('r/lot.png',64,pct=PC)
if M=='reach':
    light(3.0,(48,0,-38),'#fff4e2','#dbe9f2',.75); cam((-20,-270,330),(2,-28,0),50)
    anchors(dict(store=(0,11,11),r1=(0,78,0),r2=(0,150,0),r2b=(0,-150,0),h=(-100,50,4),o=(0,200,0)),'r/reach.json'); render('r/reach.png',48,pct=PC)
if M=='paper':
    light(3.0,(40,0,-38),'#fff4e2','#dbe9f2',.9); cam((-30,60,900),(-30,60.01,0),ortho=420,res=(1600,1600)); render('r/paper.png',32,pct=PC)
