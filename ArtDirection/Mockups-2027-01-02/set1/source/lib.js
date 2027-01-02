// 正面の車
const fs=require('fs');
function front(t,c,o={}){ // width 160 box, ground y=0 bottom at 130
 const P={kei:{w:104,top:84,roof:14,ws:62,hood:78,r:9},compact:{w:118,top:82,roof:36,ws:74,hood:88,r:16},sedan:{w:128,top:82,roof:44,ws:80,hood:92,r:18},minivan:{w:128,top:106,roof:8,ws:66,hood:80,r:13},suv:{w:132,top:96,roof:22,ws:66,hood:76,r:12}}[t];
 const x=80,w=P.w/2,tw=P.top/2,d=o.dark||'rgba(0,0,0,.22)';
 const id='g'+Math.random().toString(36).slice(2,8);
 return `<svg viewBox="0 0 160 136" ${o.attr||''} style="overflow:visible"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".42"/><stop offset=".45" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".26"/></linearGradient>
 <linearGradient id="${id}w" x1="0" y1="0" x2=".6" y2="1"><stop offset="0" stop-color="#3b5560"/><stop offset=".5" stop-color="#1d2f38"/><stop offset="1" stop-color="#2c444e"/></linearGradient></defs>
 <ellipse cx="80" cy="129" rx="${w+9}" ry="6" fill="#000" opacity=".28"/>
 <rect x="${x-w+3}" y="104" width="19" height="25" rx="5" fill="#1a1a1c"/><rect x="${x+w-22}" y="104" width="19" height="25" rx="5" fill="#1a1a1c"/>
 <path d="M${x-w-9} ${P.ws} q-1 -9 7 -9 h6 v13 h-8 q-4 0 -5 -4z M${x+w+9} ${P.ws} q1 -9 -7 -9 h-6 v13 h8 q4 0 5 -4z" fill="${c}"/><path d="M${x-w-9} ${P.ws} q-1 -9 7 -9 h6 v13 h-8 q-4 0 -5 -4z M${x+w+9} ${P.ws} q1 -9 -7 -9 h-6 v13 h8 q4 0 5 -4z" fill="${d}"/>
 <path id="b" d="M${x-tw+P.r} ${P.roof} Q${x} ${P.roof-4} ${x+tw-P.r} ${P.roof} Q${x+tw-1} ${P.roof+1} ${x+tw+2} ${P.roof+P.r} L${x+w-4} ${P.ws+6} Q${x+w} ${P.ws+14} ${x+w} ${P.hood+14} V108 Q${x+w} 117 ${x+w-9} 118 H${x-w+9} Q${x-w} 117 ${x-w} 108 V${P.hood+14} Q${x-w} ${P.ws+14} ${x-w+4} ${P.ws+6} L${x-tw-2} ${P.roof+P.r} Q${x-tw+1} ${P.roof+1} ${x-tw+P.r} ${P.roof}Z" fill="${c}"/>
 <path d="M${x-tw+P.r} ${P.roof} Q${x} ${P.roof-4} ${x+tw-P.r} ${P.roof} Q${x+tw-1} ${P.roof+1} ${x+tw+2} ${P.roof+P.r} L${x+w-4} ${P.ws+6} Q${x+w} ${P.ws+14} ${x+w} ${P.hood+14} V108 Q${x+w} 117 ${x+w-9} 118 H${x-w+9} Q${x-w} 117 ${x-w} 108 V${P.hood+14} Q${x-w} ${P.ws+14} ${x-w+4} ${P.ws+6} L${x-tw-2} ${P.roof+P.r} Q${x-tw+1} ${P.roof+1} ${x-tw+P.r} ${P.roof}Z" fill="url(#${id})"/>
 <path d="M${x-tw+7} ${P.roof+8} Q${x} ${P.roof+4} ${x+tw-7} ${P.roof+8} L${x+w-11} ${P.ws+4} Q${x} ${P.ws+9} ${x-w+11} ${P.ws+4}Z" fill="url(#${id}w)"/>
 <path d="M${x-tw+14} ${P.roof+10} L${x-tw+30} ${P.roof+9} L${x-w+34} ${P.ws+4} L${x-w+17} ${P.ws+4}Z" fill="#fff" opacity=".13"/>
 <path d="M${x-w+12} ${P.hood-1} Q${x} ${P.hood+5} ${x+w-12} ${P.hood-1}" stroke="#000" stroke-opacity=".22" fill="none" stroke-width="1.4"/>
 <path d="M${x-w+4} ${P.hood+5} q12 -4 24 3 q1 9 -3 11 q-12 1 -20 -3z M${x+w-4} ${P.hood+5} q-12 -4 -24 3 q-1 9 3 11 q12 1 20 -3z" fill="#f4f8f6" stroke="#223" stroke-width="1.2"/><circle cx="${x-w+16}" cy="${P.hood+12}" r="4" fill="#fff" stroke="#9ab" stroke-width="1"/><circle cx="${x+w-16}" cy="${P.hood+12}" r="4" fill="#fff" stroke="#9ab" stroke-width="1"/>
 <rect x="${x-w+32}" y="${P.hood+8}" width="${2*w-64}" height="8" rx="3" fill="#15181b"/><rect x="${x-5}" y="${P.hood+8.5}" width="10" height="7" rx="3" fill="#dfe5e6"/>
 <path d="M${x-w+6} 107 H${x+w-6} V110 Q${x+w-6} 114 ${x+w-12} 114 H${x-w+12} Q${x-w+6} 114 ${x-w+6} 110Z" fill="#15181b" opacity=".8"/>
 <rect x="${x-15}" y="99" width="30" height="13" rx="1.5" fill="${t=='kei'?'#f6cf3b':'#fbfbf6'}" stroke="#333" stroke-width=".8"/><text x="${x}" y="109" font-size="8.5" font-weight="700" text-anchor="middle" fill="${t=='kei'?'#111':'#1d6b43'}" font-family="Barlow Condensed">${o.plate||'12-48'}</text>
 ${o.over||''}</svg>`;}
function customer(o){ // 胸から上の人物
 return `<svg viewBox="0 0 200 260" ${o.attr||''} style="overflow:visible"><path d="M20 260 Q18 178 62 166 L100 158 L138 166 Q182 178 180 260Z" fill="${o.coat}"/><path d="M76 160 L100 200 L124 160 L118 140 H82Z" fill="${o.shirt||'#fff'}"/><path d="M62 166 L84 156 L100 204 L82 260 H64 Z M138 166 L116 156 L100 204 L118 260 H136Z" fill="#000" opacity=".12"/>
 <path d="M84 128 h32 v28 q-16 16 -32 0z" fill="${o.skin}"/><path d="M84 138 q16 14 32 0 v8 q-16 12 -32 0z" fill="#000" opacity=".12"/>
 <path d="M58 82 Q56 138 100 142 Q144 138 142 82 Q142 42 100 42 Q58 42 58 82Z" fill="${o.skin}"/><ellipse cx="57" cy="94" rx="8" ry="12" fill="${o.skin}"/><ellipse cx="143" cy="94" rx="8" ry="12" fill="${o.skin}"/>
 ${o.hair}<ellipse cx="82" cy="94" rx="4.4" ry="5.6" fill="#2b211c"/><ellipse cx="118" cy="94" rx="4.4" ry="5.6" fill="#2b211c"/><path d="M73 ${o.brow||82} q9 -5 17 0 M110 ${o.brow||82} q9 -5 17 0" stroke="${o.hc}" stroke-width="3.6" fill="none" stroke-linecap="round"/>
 <path d="M100 98 q-4 10 1 11" stroke="#a8694a" stroke-width="2.4" fill="none" stroke-linecap="round"/><path d="${o.mouth||'M88 121 q12 9 24 0'}" stroke="#9c4437" stroke-width="3.2" fill="none" stroke-linecap="round"/>${o.extra||''}</svg>`;}
const hairM=c=>`<path d="M54 90 Q44 30 98 26 Q156 24 147 88 Q142 74 134 64 Q108 70 78 56 Q64 66 62 82 Z" fill="${c}"/>`;
const hairF=c=>`<path d="M50 138 Q36 30 100 26 Q164 30 150 138 Q140 142 136 130 Q144 96 132 68 Q104 74 86 54 Q72 66 66 78 Q58 104 64 132 Q58 144 50 138Z" fill="${c}"/>`;
const F=['dela-gothic-one/400','zen-kaku-gothic-new/500','zen-kaku-gothic-new/700','zen-kaku-gothic-new/900','shippori-mincho-b1/500','shippori-mincho-b1/700','shippori-mincho-b1/800','biz-udgothic/400','biz-udgothic/700','yomogi/400','m-plus-1p/500','m-plus-1p/700','m-plus-1p/800','barlow-condensed/600','barlow-condensed/700'].map(f=>`<link rel="stylesheet" href="node_modules/@fontsource/${f}.css">`).join('');
function write(name,css,screens){fs.writeFileSync(name+'.html',`<!doctype html><meta charset="utf-8">${F}<style>*{box-sizing:border-box;margin:0;padding:0}body{background:#888;display:flex;gap:40px;padding:0}.p{width:390px;height:844px;position:relative;overflow:hidden;flex:none}.abs{position:absolute}${css}</style>${screens.map((s,i)=>`<div class="p" id="s${i+1}">${s}</div>`).join('')}`);}
module.exports={front,customer,hairM,hairF,write};
