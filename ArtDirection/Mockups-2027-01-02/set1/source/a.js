const {front,customer,hairM,hairF,write}=require('./lib');
const price=(n,sub,cls='')=>`<div class="pc ${cls}"><i>${sub}</i><b>${n.split('.')[0]}<s>.${n.split('.')[1]}</s><u>万円</u></b></div>`;
const noboris=(x,y,c,t,n,h=150)=>`<div class="nb" style="left:${x}px;top:${y}px;--c:${c};height:${h}px"><span>${t}</span>${n?`<em>${n}</em>`:''}</div>`;
const car=(x,y,w,t,c,n,sub,cls,o={})=>`<div class="abs" style="left:${x}px;top:${y}px;width:${w}px">${front(t,c,o)}<div class="abs wc" style="${o.pos||'top:16%'}">${price(n,sub,cls)}</div></div>`;
const s1=`
<div class="abs sky"></div>
<svg class="abs" style="left:0;top:70px" width="390" height="330" viewBox="0 0 390 330">
 <path d="M0 150 L40 120 L90 138 L150 96 L215 130 L270 104 L330 128 L390 108 V200 H0Z" fill="#9cc7b4"/><path d="M0 172 h48 v-34 h34 v34 h40 v-52 h44 v52 h60 v-30 h52 v30 h34 v-46 h40 v46 h38 v40 H0Z" fill="#b9d6d6"/>
 <rect x="36" y="128" width="318" height="152" fill="#f7f3e6"/><rect x="26" y="88" width="338" height="62" fill="#d8232a"/><rect x="26" y="144" width="338" height="8" fill="#f6c915"/>
 <text x="195" y="135" font-family="Dela Gothic One" font-size="46" fill="#fff" text-anchor="middle" letter-spacing="3">翠浜オート</text>
 <rect x="52" y="168" width="140" height="92" fill="#25485a"/><rect x="58" y="174" width="61" height="82" fill="#ffe9ae"/><rect x="125" y="174" width="61" height="82" fill="#ffe3a0"/><rect x="66" y="214" width="46" height="5" fill="#9b6b3c"/><path d="M70 219v34M108 219v34" stroke="#9b6b3c" stroke-width="3"/><circle cx="88" cy="196" r="9" fill="#3b2a23"/><path d="M74 214q0-12 14-12t14 12z" fill="#1f6fb2"/>
 <rect x="206" y="160" width="134" height="100" fill="#8fa3a6"/>${[0,1,2,3,4].map(i=>`<path d="M206 ${168+i*9}h134" stroke="#75898c" stroke-width="2"/>`).join('')}<rect x="214" y="206" width="118" height="54" fill="#39454a"/><g transform="translate(226 200) scale(.6)">${front('suv','#5d6b70',{attr:'width="160" height="136"'})}</g><text x="273" y="200" font-family="Zen Kaku Gothic New" font-weight="900" font-size="12" fill="#fff" text-anchor="middle">整備</text>
 <rect x="0" y="262" width="390" height="80" fill="#c9c4b7"/><path d="M0 262h390" stroke="#a9a394" stroke-width="3"/></svg>
<div class="abs lot"></div>
<svg class="abs" style="left:0;top:66px" width="390" height="40" viewBox="0 0 390 40"><path d="M0 4 Q98 38 195 10 Q292 38 390 4" fill="none" stroke="#555" stroke-width="1.5"/>${[...Array(15)].map((_,i)=>{const x=12+i*26,t=x<195?x/195:(x-195)/195,y=4+ (x<195?6*t:6*(1-t)) +4*14*t*(1-t)*1.15;return `<path d="M${x-9} ${y}h18l-9 17z" fill="${['#d8232a','#f6c915','#1f6fb2','#fff','#1f9a5a'][i%5]}"/>`}).join('')}</svg>
<div class="abs hud"><div><i>3月 第2週</i></div><div class="cash"><i>現金</i><b>3,240</b><u>万円</u></div></div>
${car(8,344,122,'kei','#f2b8c0','89.8','支払総額','')}
${car(134,344,122,'compact','#2f8fc4','120.0','支払総額','',{pos:'top:30%'})}
${car(262,344,122,'sedan','#e9ecec','168.0','支払総額','',{pos:'top:35%'})}
${car(-4,458,196,'minivan','#f4f1e8','148.0','支払総額','big',{pos:'top:11%',plate:'30-21'})}
${car(196,458,196,'suv','#2e7a53','205.0','支払総額','big',{pos:'top:20%',plate:'77-05'})}
<div class="abs star" style="left:156px;top:440px"><svg viewBox="-50 -50 100 100"><polygon points="${[...Array(28)].map((_,i)=>{const r=i%2?38:49,a=i*Math.PI/14;return (r*Math.cos(a)).toFixed(1)+','+(r*Math.sin(a)).toFixed(1)}).join(' ')}" fill="#f6c915" stroke="#d8232a" stroke-width="2"/></svg><span>売れずに<br><b>8週目</b></span></div>
${noboris(6,604,'#d8232a','商談','3組')}${noboris(102,604,'#1f6fb2','買取','1件')}${noboris(198,604,'#1f9a5a','仕入れ','今週')}${noboris(294,604,'#e8862a','提案','2件')}
<div class="abs bar"><div class="sm">街へ</div><div class="sm">帳簿</div><div class="go">1週間 進める</div></div>`;
const s2=`
<div class="abs" style="inset:0;background:#bfe3ee"></div><div class="abs" style="left:0;right:0;top:250px;height:160px;background:#c9c4b7"></div>
<svg class="abs" style="left:0;top:96px" width="390" height="200" viewBox="0 0 390 200"><rect x="0" y="30" width="390" height="134" fill="#f7f3e6"/><rect x="0" y="0" width="390" height="40" fill="#d8232a"/><rect x="0" y="38" width="390" height="7" fill="#f6c915"/><text x="18" y="30" font-family="Dela Gothic One" font-size="19" fill="#fff">翠浜オート</text>${[20,112,204,296].map(x=>`<rect x="${x}" y="60" width="78" height="96" fill="#ffe9ae" stroke="#25485a" stroke-width="5"/>`).join('')}</svg>
<div class="abs hud"><div><i>商談 1 / 3組</i></div><div class="cash"><i>予算</i><b>150</b><u>万円</u></div></div>
<div class="abs" style="left:148px;top:172px;width:262px">${front('minivan','#f4f1e8',{plate:'30-21'})}</div>
<div class="abs" style="left:-6px;top:172px;width:190px">${customer({coat:'#d9822b',shirt:'#fdf6e4',skin:'#f3c9a5',hc:'#3a2a22',hair:hairF('#3a2a22')})}</div>
<div class="abs bub"><b>送り迎えに使うので、<br>広い車がいいんです。</b></div>
<div class="abs board"><div class="bh"><span>ノアール X</span><em>2020年　4.1万km　車検2年付き</em></div>
<div class="bp"><div class="lb">支払<br>総額</div><div class="num"><kbd>1</kbd><kbd>4</kbd><kbd>8</kbd><s>.0</s><u>万円</u></div></div>
<div class="step"><span>−5</span><span>−3</span><span>−1</span><span class="off">＋1</span><span class="off">＋3</span></div>
<div class="split"><div style="flex:108"><i>仕入</i><b>108</b></div><div style="flex:22;background:#1f6fb2"><i>整備</i><b>9</b></div><div style="flex:40;background:#1f9a5a"><i>粗利</i><b>31</b></div></div>
<div class="chance"><span>買ってくれそう</span><div><i style="width:62%"></i></div><b>62%</b></div></div>
<div class="abs bar"><div class="sm w">ほかの車</div><div class="go">この値段で出す</div></div>`;
const wf=(l,v,x,w,c,s='')=>`<div class="wf ${s}"><span>${l}</span><div><i style="left:${x}%;width:${w}%;background:${c}"></i></div><b>${v}</b></div>`;
const s3=`
<div class="abs" style="inset:0;background:#f6c915"></div><div class="abs rays"></div>
<div class="abs hud"><div><i>3月 第2週の結果</i></div><div class="cash"><i>現金</i><b>3,395</b><u>万円</u></div></div>
<div class="abs res"><div class="rh">今週の営業利益</div><div class="rn"><s>＋</s>27<u>万円</u></div><div class="rs">3台売れました。先週は ＋9万円</div></div>
<div class="abs" style="left:0;top:322px;width:390px;display:flex;justify-content:center;gap:2px">${[['minivan','#f4f1e8','148','31'],['sedan','#e9ecec','168','38'],['compact','#2f8fc4','120','25']].map(c=>`<div style="width:122px;position:relative">${front(c[0],c[1])}<div class="sold">売約済</div><div class="sp"><b>${c[2]}</b>万円<br><em>粗利 ${c[3]}</em></div></div>`).join('')}</div>
<div class="abs paper">${wf('売上','436',0,100,'#d8232a')}${wf('車の原価','−342',21.6,78.4,'#8b8577')}${wf('粗利','94',0,21.6,'#1f9a5a','t')}${wf('歩合','−9',19.5,2.1,'#8b8577')}${wf('固定費','−58',6.2,13.3,'#8b8577')}${wf('営業利益','27',0,6.2,'#d8232a','t')}</div>
<div class="abs bar"><div class="sm w">くわしく</div><div class="go">次の週へ</div></div>`;
write('a',`
.p{font-family:"Zen Kaku Gothic New";color:#1c1a17}
i,em,s,u,kbd{font-style:normal;text-decoration:none}
.sky{inset:0;background:linear-gradient(#8fd0e6,#dff2ee 42%)}
.lot{left:0;right:0;top:344px;bottom:0;background:linear-gradient(#b4b0a5,#8f8c84);}
.hud{left:14px;right:14px;top:52px;display:flex;justify-content:space-between;align-items:center;z-index:5}.hud>div{background:#fff;border:2.5px solid #1c1a17;padding:3px 11px;font-weight:900;font-size:15px;height:34px;display:flex;align-items:center;gap:5px}.hud .cash{background:#1c1a17;color:#fff}.cash i{font-size:11px;color:#f6c915}.cash b{font:400 20px "Dela Gothic One"}.cash u{font-size:11px}
.wc{left:0;right:0;display:flex;justify-content:center}.pc{background:#fff;border:2px solid #d8232a;text-align:center;line-height:1}.pc i{display:block;background:#d8232a;color:#fff;font-weight:900;font-size:7px;padding:1.5px 0;letter-spacing:.2em}.pc b{display:block;font:400 17px "Dela Gothic One";color:#d8232a;padding:2px 4px 3px;white-space:nowrap}.pc s{font-size:.62em}.pc u{font-size:7px;color:#1c1a17}.big.pc b{font-size:25px}.big.pc i{font-size:9px}
.star{width:86px;height:86px;z-index:3;transform:rotate(-9deg)}.star span{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;font-size:11px;font-weight:900;line-height:1.15;text-align:center}.star b{font:400 15px "Dela Gothic One";color:#d8232a}
.nb{position:absolute;width:90px;background:var(--c);color:#fff;z-index:4;border:2px solid #fff;box-shadow:0 3px 0 #0003;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px}.nb:before{content:"";position:absolute;left:-7px;top:-12px;bottom:-14px;width:4px;background:#eee;border-right:1px solid #777}.nb:after{content:"";position:absolute;left:-7px;right:4px;top:-7px;height:3px;background:#ddd}.nb span{font:400 27px "Dela Gothic One";writing-mode:vertical-rl;letter-spacing:.06em;height:88px;text-align:center}.nb em{background:#fff;color:var(--c);font-weight:900;font-size:16px;padding:1px 10px}
.bar{left:0;right:0;bottom:0;height:82px;background:#1c1a17;display:flex;gap:8px;padding:10px 12px 20px;z-index:6}.bar div{display:flex;align-items:center;justify-content:center;font-weight:900}.sm{background:#fff;width:66px;font-size:16px}.sm.w{width:108px}.go{flex:1;background:#f6c915;font:400 21px "Dela Gothic One"!important}
.bub{left:128px;top:108px;background:#fff;border:2.5px solid #1c1a17;padding:10px 14px;font-size:16px;line-height:1.45;z-index:4;border-radius:4px}.bub:after{content:"";position:absolute;left:14px;bottom:-13px;width:20px;height:20px;background:#fff;border:solid #1c1a17;border-width:0 2.5px 2.5px 0;transform:skewX(30deg) rotate(45deg)}
.board{left:12px;right:12px;top:404px;height:350px;background:#fff;border:4px solid #d8232a;z-index:3}.bh{background:#d8232a;color:#fff;padding:5px 12px 7px;display:flex;justify-content:space-between;align-items:baseline}.bh span{font:400 21px "Dela Gothic One"}.bh em{font-size:12px;font-weight:700}
.bp{display:flex;align-items:center;justify-content:center;gap:10px;padding:10px 6px 6px}.lb{background:#1c1a17;color:#fff;font-weight:900;font-size:16px;line-height:1.2;padding:8px 7px}.num{display:flex;align-items:baseline;color:#d8232a}.num kbd{font:400 68px/1 "Dela Gothic One";background:linear-gradient(#fff3c4 49.5%,#e9cf6b 49.5%,#e9cf6b 51%,#ffeeb0 51%);padding:3px 4px 7px;margin-right:4px;border:1.5px solid #d9bf58}.num s{font:400 34px "Dela Gothic One"}.num u{font-size:16px;font-weight:900;color:#1c1a17}
.step{display:flex;gap:6px;padding:4px 12px}.step span{flex:1;height:46px;display:flex;align-items:center;justify-content:center;border:2.5px solid #d8232a;color:#d8232a;font:400 18px "Dela Gothic One"}.step .off{border-color:#1c1a17;color:#1c1a17}
.split{display:flex;margin:14px 12px 0;height:66px;color:#fff;gap:2px}.split div{background:#8b8577;display:flex;flex-direction:column;align-items:center;justify-content:center;line-height:1.1}.split i{font-size:11px;font-weight:700}.split b{font:400 23px "Dela Gothic One"}
.chance{display:flex;align-items:center;gap:9px;margin:18px 12px 0;font-weight:900;font-size:15px}.chance div{flex:1;height:14px;background:#e9e4d6}.chance div i{display:block;height:100%;background:#1f9a5a}.chance b{font:400 20px "Dela Gothic One";color:#1f9a5a}
.rays{inset:0;background:repeating-conic-gradient(from 0deg at 50% 200px,#ffdc46 0 7.5deg,transparent 7.5deg 15deg)}
.res{left:22px;right:22px;top:106px;background:#fff;border:5px solid #d8232a;text-align:center;transform:rotate(-1.6deg);padding-bottom:10px}.rh{background:#d8232a;color:#fff;font-weight:900;font-size:19px;padding:5px;letter-spacing:.14em}.rn{font:400 104px/1.06 "Dela Gothic One";color:#d8232a}.rn s{font-size:60px}.rn u{font:900 22px "Zen Kaku Gothic New";color:#1c1a17}.rs{font-weight:900;font-size:15px}
.sold{position:absolute;left:18px;top:36px;transform:rotate(-12deg);background:#d8232a;color:#fff;font:400 19px "Dela Gothic One";padding:3px 11px;border:2px solid #fff}.sp{text-align:center;font-size:12px;font-weight:900;line-height:1.35}.sp b{font:400 20px "Dela Gothic One"}.sp em{color:#0e6d3b}
.paper{left:14px;right:14px;top:502px;background:#fffdf4;padding:12px 14px;box-shadow:0 4px 0 #0002}.wf{display:flex;align-items:center;height:37px;border-bottom:1.5px dashed #cfc8b4;font-weight:900;font-size:15px}.wf:last-child{border:0}.wf span{width:76px}.wf div{flex:1;height:16px;position:relative}.wf i{position:absolute;top:0;bottom:0}.wf b{width:72px;text-align:right;font:400 20px "Dela Gothic One"}.wf.t span,.wf.t b{color:#0e6d3b}.wf.t:last-child span,.wf.t:last-child b{color:#d8232a}
`,[s1,s2,s3]);
