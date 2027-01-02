const {write}=require('./lib');
const sh=(c,k)=>{const n=parseInt(c.slice(1),16);return '#'+[16,8,0].map(b=>Math.max(0,Math.min(255,Math.round(((n>>b)&255)*k))).toString(16).padStart(2,'0')).join('')};
let seed=7;const R=()=>(seed=(seed*16807)%2147483647)/2147483647;
// 等角投影
function iso(U,ox,oy){const P=(x,y,z=0)=>[ox+(x-y)*U*.866,oy+(x+y)*U*.5-z*U];const pt=a=>a.map(p=>P(...p).map(v=>v.toFixed(1)).join(',')).join(' ');
 const poly=(a,f,e='')=>`<polygon points="${pt(a)}" fill="${f}" ${e}/>`;
 const box=(x,y,z,w,d,h,c,o={})=>{let s=poly([[x,y+d,z],[x+w,y+d,z],[x+w,y+d,z+h],[x,y+d,z+h]],o.l||sh(c,.82))+poly([[x+w,y,z],[x+w,y+d,z],[x+w,y+d,z+h],[x+w,y,z+h]],o.r||sh(c,.56))+poly([[x,y,z+h],[x+w,y,z+h],[x+w,y+d,z+h],[x,y+d,z+h]],o.t||sh(c,1.12));return s};
 const win=(x,y,z,w,d,h,col=[3,3,4],p=.6)=>{let s='';const[nx,ny,nz]=col;for(let k=0;k<nz;k++){const z0=z+h*(k+.28)/nz,z1=z+h*(k+.74)/nz;for(let i=0;i<nx;i++){const a=x+w*(i+.2)/nx,b=x+w*(i+.8)/nx;s+=poly([[a,y+d,z0],[b,y+d,z0],[b,y+d,z1],[a,y+d,z1]],R()<p?(R()<.3?'#ffe6a8':'#ffc25c'):'#1f3550')}for(let i=0;i<ny;i++){const a=y+d*(i+.2)/ny,b=y+d*(i+.8)/ny;s+=poly([[x+w,a,z0],[x+w,b,z0],[x+w,b,z1],[x+w,a,z1]],R()<p?(R()<.3?'#ffd98c':'#f0a848'):'#182a42')}}return s};
 const house=(x,y,w,d,h,c,rf)=>{const m=y+d/2,t=h+.55;return box(x,y,0,w,d,h,c)+poly([[x+w,y,h],[x+w,y+d,h],[x+w,m,t]],sh(c,.56))+poly([[x-.08,y+d+.08,h],[x+w+.08,y+d+.08,h],[x+w+.08,m,t],[x-.08,m,t]],rf)+poly([[x+.2*w,y+d,.25*h],[x+.5*w,y+d,.25*h],[x+.5*w,y+d,.75*h],[x+.2*w,y+d,.75*h]],R()<.75?'#ffcf70':'#22364f')+poly([[x+w,y+.3*d,.25*h],[x+w,y+.7*d,.25*h],[x+w,y+.7*d,.75*h],[x+w,y+.3*d,.75*h]],R()<.6?'#f2ab4c':'#1b2c44')};
 const tree=(x,y,s=1)=>{const p=P(x,y);const r=U*.24*s;return `<ellipse cx="${p[0]}" cy="${p[1]}" rx="${r}" ry="${r*.5}" fill="#0a1c26" opacity=".4"/><path d="M${p[0]} ${p[1]}v${-r*1.4}" stroke="#4a3a35" stroke-width="${r*.3}"/><circle cx="${p[0]}" cy="${p[1]-r*1.9}" r="${r}" fill="#2c6b5c"/><circle cx="${p[0]-r*.25}" cy="${p[1]-r*2.15}" r="${r*.62}" fill="#3f8a6e"/>`};
 // 車: dir x または y
 const car=(x,y,c,dir='x',s=1,z=0)=>{const L=1*s,W=.5*s;const b=(a,bb,l,w,h0,hh,cc)=>dir=='x'?box(x+a,y+bb,z+h0,l,w,hh,cc):box(x+bb,y+a,z+h0,w,l,hh,cc);const q=(a0,b0,a1,b1,z0,z1,f)=>dir=='x'?poly([[x+a0,y+b0,z+z0],[x+a1,y+b1,z+z0],[x+a1,y+b1,z+z1],[x+a0,y+b0,z+z1]],f):poly([[x+b0,y+a0,z+z0],[x+b1,y+a1,z+z0],[x+b1,y+a1,z+z1],[x+b0,y+a0,z+z1]],f);
  let r=b(-.02,-.02,L+.04,W+.04,0,.01,'#0b1822')+b(0,0,L,W,.09*s,.2*s,c)+b(.16*L,.05*s,.6*L,W-.1*s,.29*s,.17*s,'#2a4458');
  const top=.46*s;r+=b(.2*L,.07*s,.52*L,W-.14*s,top,.02,c);
  // 側面の車輪
  for(const a of[.2,.78])r+=q(a*L-.1*s,W,a*L+.1*s,W,0,.17*s,'#12181d');
  r+=q(L,.05*s,L,.15*s,.17*s,.25*s,'#fff0bd')+q(L,W-.15*s,L,W-.05*s,.17*s,.25*s,'#fff0bd');return r};
 const man=(x,y,c,h='#2b1f1c',z=0)=>{const p=P(x,y,z),k=U/40;return `<g transform="translate(${p[0]} ${p[1]}) scale(${k})"><ellipse rx="9" ry="4" fill="#000" opacity=".3"/><path d="M-5 0v-13h4v13zM1 0v-13h4v13z" fill="#26323f"/><path d="M-8 -11q-1-18 8-18t8 18z" fill="${c}"/><circle cy="-35" r="7" fill="#f0c39c"/><path d="M-7.3 -34q-1-9 7.3-9t7.3 9q-3-4-7-4t-7.6 4z" fill="${h}"/></g>`};
 return {P,poly,box,win,house,tree,car,man,U}}
// 奥から手前へ
function draw(items){return items.sort((a,b)=>a[0]-b[0]).map(i=>i[1]).join('')}
function city(U,ox,oy,N,o={}){seed=11;const I=iso(U,ox,oy);let g=I.poly([[0,0],[N,0],[N,N],[0,N]],'#33566a')+I.poly([[0,N,0],[N,N,0],[N,N,-.7],[0,N,-.7]],'#1d3549')+I.poly([[N,0,0],[N,N,0],[N,N,-.7],[N,0,-.7]],'#142739');
 const roads=[3,7,11].filter(r=>r<N-1);
 // 川
 g+=I.poly([[0,9.2],[5,8.9],[9,9.5],[N,9.1],[N,10.3],[9,10.6],[5,10],[0,10.3]].map(p=>[p[0],p[1]]),'#27758a')+I.poly([[0,9.5],[5,9.2],[9,9.8],[N,9.4],[N,9.55],[9,9.95],[5,9.35],[0,9.65]],'#f2a45c','opacity=".45"');
 for(const r of roads){g+=I.poly([[r,0],[r+.9,0],[r+.9,N],[r,N]],'#22394c')+I.poly([[0,r],[N,r],[N,r+.9],[0,r+.9]],'#22394c')}
 for(const r of roads)for(let i=.2;i<N;i+=.9){if(roads.some(q=>i>q-.5&&i<q+.95))continue;g+=I.poly([[r+.42,i],[r+.48,i],[r+.48,i+.4],[r+.42,i+.4]],'#f6d48a','opacity=".7"')+I.poly([[i,r+.42],[i+.4,r+.42],[i+.4,r+.48],[i,r+.48]],'#f6d48a','opacity=".7"')}
 g+=(o.ground?o.ground(I):'');const it=[];const put=(x,y,s)=>it.push([x+y,s]);
 const sx=8.1,sy=4.2;
 for(let x=0;x<N;x++)for(let y=0;y<N;y++){if(roads.some(r=>x==r||y==r)||y==9||y==10)continue;if(x>=8&&x<=10&&y>=4&&y<=6)continue;
  const d=Math.hypot(x-4.9,y-5);const q=R();if(o.lot&&o.lot.some(l=>l[0]==x&&l[1]==y)){put(x+.5,y+.5,I.poly([[x+.05,y+.05],[x+.95,y+.05],[x+.95,y+.95],[x+.05,y+.95]],'#a9805a'));continue}
  if(x>=4&&x<=6&&y>=4&&y<=6){const h=1.5+R()*2.5;const c=['#8fa7b4','#c9a78d','#7d93b0','#b88a80'][q*4|0];put(x+.5,y+.5,I.box(x+.1,y+.1,0,.8,.8,h,c)+I.win(x+.1,y+.1,0,.8,.8,h,[3,3,Math.round(h*2.3)],.62)+I.box(x+.3,y+.3,h,.3,.3,.16,'#6c7f8c'))}
  else if(q<.16)put(x+.5,y+.5,I.tree(x+.3,y+.35)+I.tree(x+.7,y+.65,1.15));
  else if(q<.3){const h=.8+R()*.8;const c='#a9b6b2';put(x+.5,y+.5,I.box(x+.08,y+.14,0,.84,.72,h,c)+I.win(x+.08,y+.14,0,.84,.72,h,[3,2,Math.round(h*2.4)],.6))}
  else {const c=['#e6d6c0','#d9c2b0','#cfd6d2'][R()*3|0],rf=['#b5533f','#416a8a','#8a5a48','#55707a'][R()*4|0];put(x+.5,y+.5,I.house(x+.14,y+.18,.7,.62,.5+R()*.12,c,rf))}}
 // 自分の店
 put(9.9,5.2,(()=>{let s=I.poly([[8,4],[11,4],[11,7],[8,7]],'#e8a65a')+I.poly([[8,4],[11,4],[11,7],[8,7]],'#ffd88a','opacity=".45"');s+=I.box(8.15,4.15,0,2.6,1.1,.95,'#fff0d6')+I.poly([[8.25,5.25,.1],[10.6,5.25,.1],[10.6,5.25,.62],[8.25,5.25,.62]],'#ffe08c')+I.poly([[8.15,5.25,.7],[10.75,5.25,.7],[10.75,5.25,.95],[8.15,5.25,.95]],'#e04f3a')+I.poly([[10.75,4.15,.7],[10.75,5.25,.7],[10.75,5.25,.95],[10.75,4.15,.95]],'#a83426');
  const C=['#f2efe6','#3d8fc4','#e8c33f','#c8443a','#3f9a72','#dfe6ea'];C.forEach((c,i)=>s+=I.car(8.2+(i%3)*.95,i<3?5.55:6.3,c,'y',.62));return s})());
 // 走る車
 [[3.5,1.5,'y','#e9e4d6'],[7.5,2.3,'y','#d0523f'],[1.3,3.5,'x','#5aa0c8'],[9.2,7.5,'x','#f0d060'],[5.2,7.5,'x','#e9e4d6'],[7.5,8.1,'y','#72b08c'],[3.5,8,'y','#e08a4a']].forEach(c=>{if(c[0]<N&&c[1]<N){const p=c[2]=='y'?[c[0]-.1,c[1]]:[c[0],c[1]-.1];put(c[0]+c[1]+(c[2]=='y'?-.6:-.6),I.car(p[0],p[1],c[3],c[2],.5))}});
 const over=o.items?o.items(I):[];over.forEach(i=>it.push(i));
 return {svg:g+draw(it),I}}
const defs=`<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1e2f55"/><stop offset=".3" stop-color="#6a5577"/><stop offset=".5" stop-color="#d98a62"/><stop offset=".72" stop-color="#3a5a72"/><stop offset="1" stop-color="#14283c"/></linearGradient><radialGradient id="warm"><stop offset="0" stop-color="#ffc766" stop-opacity=".75"/><stop offset="1" stop-color="#ffb04a" stop-opacity="0"/></radialGradient><linearGradient id="sun" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff9a5a" stop-opacity=".28"/><stop offset=".55" stop-color="#ff9a5a" stop-opacity="0"/></linearGradient></defs><rect width="390" height="844" fill="url(#sky)"/>`;
const svg=(b)=>`<svg class="abs" style="inset:0" width="390" height="844" viewBox="0 0 390 844">${defs}${b}</svg>`;
const pin=(x,y,t,n,c)=>`<div class="abs pin" style="left:${x}px;top:${y}px;--c:${c}"><b>${n}</b><span>${t}</span></div>`;
const top=(l,r)=>`<div class="abs top"><span>${l}</span><span class="m">${r}</span></div>`;
// C1
const c1=city(28,192,222,14,{ground:I=>{const p=I.P(9.5,5.5);return `<ellipse cx="${p[0]}" cy="${p[1]}" rx="130" ry="76" fill="url(#warm)"/>`}});
const s1=svg(c1.svg+'<rect width="390" height="844" fill="url(#sun)" style="pointer-events:none"/>')+top('3月 第2週','<i>現金</i>3,240万円')+
 `<div class="abs news">燃料が上がり、軽を探す人が増えています</div>`+pin(262,290,'翠浜オート','商談 3組','#ffcf5a')+pin(66,328,'駅前の業者市','今週 42台','#9fe0d0')+pin(36,470,'競合の店','軽を値下げ','#ffa48c')+pin(214,514,'売り地','4,800万円','#e9dcc4')+
 `<div class="abs dock"><div class="st"><div><i>今月の営業利益</i><b>63<u>万円</u></b></div><div><i>在庫</i><b>14<u>台</u></b></div><div><i>社員の提案</i><b>2<u>件</u></b></div></div><div class="bt"><button class="o">会社の数字</button><button>1週間 進める</button></div></div>`;
// C2
const ring=(I,r,f,s,o)=>{const a=[...Array(72)].map((_,i)=>{const t=i*Math.PI/36;return[9.5+r*Math.cos(t),5.5+r*Math.sin(t)]}).map(p=>[Math.max(0,Math.min(14,p[0])),Math.max(0,Math.min(14,p[1]))]);return I.poly(a,f,`stroke="${s}" ${o}`)};
const folk=[[2.6,4.6,0],[6.9,1.6,1],[6.8,8.3,1],[11,8.6,1],[12.3,2.7,1],[6.9,4.4,2],[9.4,7.35,2],[10.6,3.4,2],[2.5,8.6,0]];
const c2=city(27,192,150,14,{ground:I=>ring(I,5.3,'#ffb648','#ffd78a','fill-opacity=".34" stroke-width="2.5"')+ring(I,2.9,'#ffdf8a','#fff0c0','fill-opacity=".5" stroke-width="2.5" stroke-dasharray="6 5"')});
const dots=folk.map(f=>{const p=c2.I.P(f[0],f[1],1.1);return f[2]?`<g transform="translate(${p[0]} ${p[1]})"><path d="M0 12l-5 -8h10z" fill="#fff"/><circle r="9" fill="#fff"/><circle cy="-2.5" r="3" fill="#c4582c"/><path d="M-5 5q0-6 5-6t5 6z" fill="#c4582c"/></g>`:''}).join('');
const rl=c2.I.P(9.5,10.8),rs=c2.I.P(9.5,5.5);
const s2=svg(c2.svg+'<rect width="390" height="844" fill="url(#sun)"/>'+dots)+top('広告の届く範囲','<i>翠浜オート</i>')+
 `<div class="abs lg"><span><em class="d"></em>今　月20万円</span><span><em></em>案　月60万円</span></div>`+
 `<div class="abs dock tall"><div class="am"><span>広告費</span><b>60<u>万円／月</u></b></div><div class="sl"><div class="fi" style="width:50%"></div><div class="nw" style="left:16.6%"></div><div class="kn" style="left:50%"></div></div><div class="tk"><i>0</i><i>40</i><i>80</i><i>120</i></div>
 <div class="cmp"><div><i>来店／週</i><s>10.7</s><b>11.5組</b></div><div><i>費用／月</i><s>20</s><b>60万円</b></div><div><i>粗利／月</i><s>258</s><b>277万円</b></div></div><div class="bt"><button class="o">やめる</button><button>この金額にする</button></div></div>`;
// C3 店の中
const I=iso(30,208,262);const U=30;let g='';const N=[7.6,9];
g+=I.poly([[-.6,-.6],[9.4,-.6],[9.4,10.4],[-.6,10.4]],'#22394c');
g+=I.poly([[0,0],[8,0],[8,4.2],[0,4.2]],'#d8a878')+[...Array(16)].map((_,i)=>I.poly([[i*.5,0],[i*.5+.03,0],[i*.5+.03,4.2],[i*.5,4.2]],'#b98757')).join('');
g+=I.poly([[0,4.3],[8,4.3],[8,10],[0,10]],'#5d7180');
g+=[0,1,2,3,4].map(i=>I.poly([[.5+i*1.5,4.9],[.55+i*1.5,4.9],[.55+i*1.5,7],[.5+i*1.5,7]],'#dfe8ea')+I.poly([[.5+i*1.5,7.8],[.55+i*1.5,7.8],[.55+i*1.5,9.9],[.5+i*1.5,9.9]],'#dfe8ea')).join('');
// 壁
g+=I.poly([[0,0,0],[8,0,0],[8,0,2.5],[0,0,2.5]],'#f3dcb8')+I.poly([[0,0,0],[0,4.2,0],[0,4.2,2.5],[0,0,2.5]],'#d9b88f')+I.poly([[0,0,2.5],[8,0,2.5],[8,-.14,2.5],[-.14,-.14,2.5],[-.14,4.2,2.5],[0,4.2,2.5]],'#fff1d8');
g+=[.5,1.9].map(x=>I.poly([[x,0,1],[x+1.1,0,1],[x+1.1,0,2],[x,0,2]],'#2d4a68')+I.poly([[x+.06,0,1.06],[x+1.04,0,1.06],[x+1.04,0,1.94],[x+.06,0,1.94]],'#e39a6c')).join('')+I.poly([[3.4,0,.9],[4.7,0,.9],[4.7,0,2.1],[3.4,0,2.1]],'#fffdf4')+[0,1,2,3].map(i=>I.poly([[3.55+i*.28,0,1],[3.72+i*.28,0,1],[3.72+i*.28,0,1.3+[.2,.35,.15,.55][i]],[3.55+i*.28,0,1.3+[.2,.35,.15,.55][i]]],['#4a9c86','#4a9c86','#4a9c86','#e04f3a'][i])).join('');
g+=I.box(5,0,0,.14,4.2,1.1,'#c9d2d2')+I.poly([[5.15,0],[8,0],[8,4.2],[5.15,4.2]],'#8c9a9f');
const it=[];const put=(x,y,s)=>it.push([x+y,s]);
const desk=(x,y)=>I.box(x,y,0,1.1,.6,.55,'#a86c42')+I.box(x+.3,y+.1,.55,.4,.08,.3,'#27384a')+I.box(x+.8,y+.25,.55,.2,.26,.05,'#ffffff');
put(1.4,1,I.man(1.25,.6,'#39586f'));put(1.9,1.5,desk(.8,1));put(3.9,1,I.man(3.75,.6,'#8b4b5e','#3a241c'));put(4.2,1.4,desk(3.2,1));
put(3,3.1,I.box(1.4,2.7,0,1.3,.75,.45,'#fff3dd'));put(1.9,2.5,I.man(1.7,2.5,'#2f7a68'));put(3.6,3.4,I.man(3.1,3.2,'#d9822b','#4a3024')+I.man(3.1,3.75,'#6b7fb0'));
put(.4,3.7,I.tree(.45,3.6,1.5));
put(6.6,2.3,I.box(5.7,.9,0,.12,.12,1.1,'#e8b33f')+I.box(7.2,.9,0,.12,.12,1.1,'#e8b33f')+I.car(6,.75,'#4b87b8','y',1.5,.45));put(7.6,3.6,I.man(6.3,3.75,'#e08a2e','#26323f'));
g+=`<g>${draw(it)}</g>`;const it2=[];
['#f2efe6','#c8443a','#e8c33f','#3f9a72'].forEach((c,i)=>{it2.push([8+i*1.5,I.car(.85+i*1.5,5.1,c,'y',1.6)]);});['#3d8fc4','#dfe6ea','#8a6fa8'].forEach((c,i)=>it2.push([12+i*1.5,I.car(.85+i*1.5,8,c,'y',1.6)]));
it2.push([6.95+7.4,I.man(7.2,6.6,'#c9607a','#3a241c')]);
it2.push([30,I.man(5.7,9,'#577d9c')]);
g+=draw(it2);
const gl=I.P(2.6,2.2);g+=`<ellipse cx="${gl[0]}" cy="${gl[1]}" rx="150" ry="100" fill="url(#warm)" opacity=".4"/>`;
const at=(x,y,z)=>I.P(x,y,z);const tag=(x,y,z,h)=>{const p=at(x,y,z);return `<div class="abs tg" style="left:${p[0]}px;top:${p[1]}px">${h}</div>`};
const s3=svg(g)+top('翠浜オート','<i>現金</i>3,240万円')+tag(1.7,2.5,1.35,'鈴木<b>商談中</b>')+tag(6.3,3.75,1.3,'佐野<b>整備 1日</b>')+tag(1.4,5.4,1.25,'<b>148万円</b>')+tag(4.4,5.4,1.25,'<b>98万円</b>')+tag(2.9,8.4,1.25,'<b>168万円</b>')+tag(7.2,6.6,1.35,'<b class="q">見ています</b>')+
`<div class="abs dock"><div class="st"><div><i>来店</i><b>3<u>組</u></b></div><div><i>置ける台数</i><b>14<u>／16台</u></b></div><div><i>整備中</i><b>1<u>台</u></b></div></div><div class="bt"><button class="o">街へ出る</button><button>お客様と話す</button></div></div>`;
write('c',`.p{font-family:"M PLUS 1p";color:#fff;background:#14283c;font-weight:700}i,em,u,s{font-style:normal;text-decoration:none}button{border:0;font-family:inherit}
.top{left:16px;right:16px;top:54px;display:flex;justify-content:space-between;align-items:center;font-size:20px;font-weight:800;text-shadow:0 1px 6px #0e1a30aa}.top i{font-size:12px;margin-right:6px;opacity:.9}
.news{left:16px;top:92px;font-size:13px;background:#14243fcc;padding:6px 12px;border-radius:16px}
.pin{background:#14283cf2;border-radius:10px;padding:5px 11px 6px;line-height:1.25;border:2px solid var(--c);transform:translate(-20%,-100%)}.pin:after{content:"";position:absolute;left:20%;bottom:-10px;border:5px solid transparent;border-top:6px solid var(--c);margin-left:-1px}.pin span{font-size:11px;display:block;opacity:.9}.pin b{font-size:16px;font-weight:800;color:var(--c);white-space:nowrap}
.dock{left:0;right:0;bottom:0;background:#10202f;padding:16px 16px 30px;border-radius:22px 22px 0 0}.st{display:flex}.st div{flex:1;padding-left:12px;border-left:2px solid #34506a}.st div:first-child{border:0;padding-left:2px;flex:1.3}.st i,.cmp i{display:block;font-size:12px;color:#a9c0cf}.st b{font-size:27px;font-weight:800;line-height:1.2}.st u{font-size:12px;margin-left:2px}
.bt{display:flex;gap:10px;margin-top:14px}.bt button{flex:1.5;height:54px;border-radius:14px;background:#ffb648;color:#2a1605;font-weight:800;font-size:19px}.bt .o{flex:1;background:#2a4359;color:#fff;font-size:16px}
.lg{left:16px;top:92px;display:flex;gap:10px;font-size:13px}.lg span{background:#14243fcc;border-radius:16px;padding:6px 12px;display:flex;align-items:center;gap:7px}.lg em{width:18px;height:10px;border-radius:50%;background:#ffb64877;border:2px solid #ffd78a}.lg .d{background:#ffdf8a99;border-style:dashed;border-color:#fff0c0}
.am{display:flex;justify-content:space-between;align-items:baseline;font-size:16px}.am b{font-size:38px;font-weight:800;color:#ffcf7a;line-height:1.1}.am u{font-size:14px;margin-left:4px}.sl{height:12px;border-radius:6px;background:#2a4359;position:relative;margin:12px 6px 6px}.fi{height:100%;border-radius:6px;background:#ffb648}.kn{position:absolute;width:34px;height:34px;border-radius:50%;background:#fff;top:-11px;margin-left:-17px;box-shadow:0 2px 6px #0008}.nw{position:absolute;width:4px;height:20px;top:-4px;background:#fff;margin-left:-2px}.tk{display:flex;justify-content:space-between;font-size:12px;color:#a9c0cf;margin-top:10px}
.cmp{display:flex;gap:8px;margin-top:10px}.cmp div{flex:1;background:#1c3347;border-radius:10px;padding:7px 10px;white-space:nowrap}.cmp s{font-size:13px;color:#a9c0cf;display:block}.cmp s:before{content:"今 "}.cmp b{font-size:20px;font-weight:800;line-height:1.25}
.tg{transform:translate(-50%,-100%);background:#fffaf0;color:#22313f;border-radius:8px;font-size:11px;padding:3px 9px;white-space:nowrap;line-height:1.25;text-align:center}.tg b{display:block;font-size:14px;font-weight:800}.tg:after{content:"";position:absolute;left:50%;bottom:-9px;margin-left:-5px;border:5px solid transparent;border-top-color:#fffaf0}.q{color:#b8442f}
`,[s1,s2,s3]);
