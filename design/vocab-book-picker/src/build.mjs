// Generates HTML mocks → render with headless Chrome (see render.sh)
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const out = path.dirname(fileURLToPath(import.meta.url));

const THEMES = {
  dark: { canvas:'#1A1C20', card:'#22252E', soft:'#2A2E38', border:'#343845', text:'#F3F4F6', sub:'#9AA0AE', accent:'#F26D5B', accentSoft:'#3D2A28', teal:'#40C4AA', tealSoft:'#1E3A33', onAccent:'#fff', shadow:'0 6px 14px rgba(0,0,0,.45)', navbg:'#1A1C20' },
  light:{ canvas:'#F5F7F9', card:'#FFFFFF', soft:'#E8EAED', border:'#D5D8E0', text:'#12141A', sub:'#667085', accent:'#0D9488', accentSoft:'#CCFBF1', teal:'#0F766E', tealSoft:'#DDF7E8', onAccent:'#fff', shadow:'0 6px 14px rgba(20,30,50,.18)', navbg:'#F5F7F9' },
};
const PAL = ['#F26D5B','#40C4AA','#4B8EFF','#CFA03C','#5E2430','#3D2A28','#1F4F55','#55602E'];

const css = (t) => `
*{box-sizing:border-box;margin:0;padding:0}
body{width:390px;height:844px;overflow:hidden;background:${t.canvas};color:${t.text};
 font-family:-apple-system,"PingFang SC","Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased}
.serif{font-family:"Songti SC","Noto Serif SC",serif}
.sb{height:44px;display:flex;justify-content:space-between;align-items:flex-end;padding:0 28px 6px;font-size:15px;font-weight:600}
.hdr{display:flex;align-items:center;padding:6px 12px 0 8px;height:52px}
.hdr .back{width:36px;height:36px;display:grid;place-items:center;color:${t.accent};font-size:22px}
.hdr h1{font-size:26px;font-weight:800;letter-spacing:1px;flex:1;margin-left:2px}
.ic{width:38px;height:38px;border-radius:12px;background:${t.card};border:1px solid ${t.border};display:grid;place-items:center;margin-left:8px;color:${t.text}}
.ic svg{width:19px;height:19px;stroke:currentColor;fill:none;stroke-width:1.9;stroke-linecap:round;stroke-linejoin:round}
.search{margin:10px 16px 0;height:42px;border-radius:14px;background:${t.card};border:1px solid ${t.border};display:flex;align-items:center;padding:0 14px;color:${t.sub};font-size:14px;gap:8px}
.search svg{width:18px;height:18px;stroke:${t.sub};fill:none;stroke-width:2;stroke-linecap:round}
.chips{display:flex;gap:8px;padding:12px 16px 4px;overflow:hidden;white-space:nowrap}
.chip{padding:7px 14px;border-radius:999px;font-size:13px;font-weight:600;background:${t.card};border:1px solid ${t.border};color:${t.sub}}
.chip.on{background:${t.accent};border-color:${t.accent};color:${t.onAccent};font-weight:800}
.cover{position:relative;border-radius:4px 8px 8px 4px;overflow:hidden;box-shadow:${t.shadow};flex:none}
.cover::before{content:"";position:absolute;left:0;top:0;bottom:0;width:7px;background:linear-gradient(90deg,rgba(0,0,0,.28),rgba(255,255,255,.12) 60%,rgba(0,0,0,0));z-index:2}
.cover::after{content:"";position:absolute;inset:0;background:linear-gradient(135deg,rgba(255,255,255,.14),rgba(255,255,255,0) 45%,rgba(0,0,0,.12));pointer-events:none}
.cover .in{position:absolute;inset:0;padding:12% 11% 10% 17%;display:flex;flex-direction:column;color:#fff}
.cover .tag{font-size:9px;font-weight:800;letter-spacing:.6px;opacity:.85}
.cover .ti{flex:1;display:flex;align-items:center;font-family:"Songti SC",serif;font-weight:800;line-height:1.18}
.cover .ln{height:2px;width:28%;background:rgba(255,255,255,.55);border-radius:2px;margin-bottom:6px}
.cover .bar{position:absolute;left:0;right:0;bottom:0;height:4px;background:rgba(0,0,0,.35);z-index:3}
.cover .bar i{display:block;height:100%;background:#fff}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:6px;border-radius:12px;background:${t.accent};color:${t.onAccent};font-weight:800;font-size:14px;padding:0 16px;height:38px}
.btn.ghost{background:${t.accentSoft};color:${t.accent}}
.pill{display:inline-block;padding:2px 8px;border-radius:999px;font-size:10.5px;font-weight:800;background:${t.accentSoft};color:${t.accent}}
.pill.teal{background:${t.tealSoft};color:${t.teal}}
.pill.gray{background:${t.soft};color:${t.sub}}
.prog{height:5px;border-radius:5px;background:${t.soft};overflow:hidden}
.prog i{display:block;height:100%;background:${t.accent};border-radius:5px}
.sub{color:${t.sub}}
.note{position:absolute;left:0;right:0;bottom:10px;text-align:center;font-size:10px;color:${t.sub};opacity:.0}
`;

const ICON = {
  search:'<svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>',
  cloud:'<svg viewBox="0 0 24 24"><path d="M7 18a4.5 4.5 0 01-.5-9A6 6 0 0118 9.5 4 4 0 0117.5 18H7z"/><path d="M12 11v6m0 0l-2.5-2.5M12 17l2.5-2.5"/></svg>',
  plus:'<svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg>',
  down:'<svg viewBox="0 0 24 24"><path d="M12 4v11m0 0l-4-4m4 4l4-4M5 20h14"/></svg>',
  check:'<svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>',
  filter:'<svg viewBox="0 0 24 24"><path d="M4 6h16M7 12h10M10 18h4"/></svg>',
  chev:'<svg viewBox="0 0 24 24"><path d="M9 6l6 6-6 6"/></svg>',
};
const status = '<div class="sb"><span>9:41</span><span>● ▮▮▮ ▭</span></div>';
const header = (title, right = ['cloud','plus']) => `
<div class="hdr"><div class="back">‹</div><h1 class="serif">${title}</h1>
${right.map(r=>`<div class="ic">${ICON[r]}</div>`).join('')}</div>`;

const cover = (b, w, h, o={}) => {
  const c = PAL[b.c % PAL.length];
  const fs = Math.round(w*0.16);
  return `<div class="cover" style="width:${w}px;height:${h}px;background:linear-gradient(135deg,${c},color-mix(in srgb,${c} 62%,#000))">
  <div class="in"><div class="tag">${b.tag}</div><div class="ti" style="font-size:${fs}px"><span><div class="ln"></div>${b.t}</span></div></div>
  ${o.p!=null?`<div class="bar"><i style="width:${o.p}%"></i></div>`:''}${o.extra||''}</div>`;
};

const B = {
  cet4:{t:'四级核心词汇',tag:'CET-4',c:1,n:'4,500',own:true,p:38,l:1710},
  cet6:{t:'六级高频词汇',tag:'CET-6',c:2,n:'5,200',own:false},
  ky:{t:'考研英语5500',tag:'考研',c:4,n:'5,500',own:false},
  gk:{t:'高考3500',tag:'高考',c:0,n:'3,500',own:true,p:12,l:420},
  zk:{t:'中考必背1600',tag:'中考',c:3,n:'1,600',own:false},
  ielts:{t:'雅思核心词汇',tag:'IELTS',c:6,n:'4,800',own:false},
  toefl:{t:'托福 TOEFL 词汇',tag:'TOEFL',c:5,n:'5,600',own:false},
  sat:{t:'SAT 高频词',tag:'SAT',c:7,n:'3,200',own:false},
  scene:{t:'情景记忆',tag:'收藏',c:0,n:'86',own:true,p:0},
  pep7:{t:'人教版 七年级上',tag:'PEP',c:2,n:'720',own:true,p:64},
  ket:{t:'剑桥 KET 词汇',tag:'KET',c:3,n:'1,500',own:false},
  pet:{t:'剑桥 PET 词汇',tag:'PET',c:1,n:'2,800',own:false},
  gre:{t:'GRE 红宝书',tag:'GRE',c:4,n:'7,500',own:false},
  think:{t:'Think 1 原版教材',tag:'Think',c:6,n:'1,100',own:false},
  bec:{t:'商务英语 BEC',tag:'BEC',c:5,n:'3,300',own:false},
};

const grid = (t, books) => `<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:18px 14px;padding:14px 16px 0">${books.map(b=>`
<div><div style="position:relative">${cover(b,106,148,{p:b.own?b.p:undefined})}
  <div style="position:absolute;right:6px;bottom:${b.own?10:6}px;z-index:4;width:26px;height:26px;border-radius:50%;display:grid;place-items:center;background:${b.own?t.teal:'rgba(0,0,0,.55)'};color:#fff">
   <span style="width:14px;height:14px;display:block">${(b.own?ICON.check:ICON.down).replace('<svg','<svg style="width:14px;height:14px;stroke:#fff;fill:none;stroke-width:2.4;stroke-linecap:round;stroke-linejoin:round"')}</span></div></div>
 <div style="margin-top:9px;font-size:13px;font-weight:800;line-height:1.25;height:32px;overflow:hidden">${b.t}</div>
 <div class="sub" style="font-size:11px;margin-top:3px">${b.n} 词${b.own?` · <span style="color:${t.teal};font-weight:700">已在书架</span>`:''}</div></div>`).join('')}</div>`;

/* ---------- Option A: Hero + 我的书架/书库 分段 + 封面网格 ---------- */
const optA = (t) => `${status}${header('词书')}
<div style="margin:8px 16px 0;padding:14px;border-radius:20px;background:${t.card};border:1px solid ${t.border};display:flex;gap:14px;align-items:center">
 ${cover(B.cet4,64,90,{})}
 <div style="flex:1;min-width:0">
  <div style="display:flex;align-items:center;gap:6px"><span class="pill">正在背</span><span class="pill gray">CET-4</span></div>
  <div class="serif" style="font-size:18px;font-weight:800;margin-top:6px">四级核心词汇</div>
  <div class="sub" style="font-size:12px;margin-top:2px">已学 1,710 / 4,500 · 38%</div>
  <div class="prog" style="margin-top:9px"><i style="width:38%"></i></div>
 </div>
 <div class="btn" style="height:40px;padding:0 14px">继续背</div>
</div>
<div style="margin:16px 16px 0;padding:4px;border-radius:14px;background:${t.card};border:1px solid ${t.border};display:flex">
 <div style="flex:1;text-align:center;padding:9px 0;border-radius:11px;font-size:14px;font-weight:700;color:${t.sub}">我的书架 <span style="opacity:.7">5</span></div>
 <div style="flex:1;text-align:center;padding:9px 0;border-radius:11px;font-size:14px;font-weight:800;background:${t.accent};color:${t.onAccent}">书库 <span style="opacity:.85">96</span></div>
</div>
<div class="search"><span style="width:18px;height:18px">${ICON.search}</span>搜索词书，如 四级 / 人教版 七年级</div>
<div class="chips">${['大学','高中','初中','小学','国际测评','出国','职业','原版','拼读','句型'].map((c,i)=>`<span class="chip ${i==0?'on':''}">${c}</span>`).join('')}</div>
${grid(t,[B.cet4,B.cet6,B.ky,B.ielts,B.toefl,B.sat])}
<div style="position:absolute;left:0;right:0;bottom:0;height:90px;background:linear-gradient(transparent,${t.canvas} 80%)"></div>`;

/* ---------- Option B: 左分类栏 + 详细列表 ---------- */
const railCats = ['句型','拼读','小学','初中','高中','原版教材','国际测评','大学','出国','职业'];
const rowB = (t,b,btn) => `
<div style="display:flex;gap:12px;padding:12px;border-radius:16px;background:${t.card};border:1px solid ${t.border}">
 ${cover(b,54,76,{p:b.own?b.p:undefined})}
 <div style="flex:1;min-width:0;display:flex;flex-direction:column;justify-content:center">
  <div class="serif" style="font-size:15px;font-weight:800;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${b.t}</div>
  <div style="margin-top:5px;display:flex;gap:5px"><span class="pill teal">${b.tag}</span><span class="pill gray">${b.n} 词</span></div>
  <div class="sub" style="font-size:11px;margin-top:6px">${b.own?`已学 ${b.l||0} · ${b.p}%`:'约 40 天学完 · 云端'}</div>
 </div>
 ${btn}
</div>`;
const optB = (t) => `${status}${header('词书',['plus'])}
<div style="margin:8px 16px 0;padding:8px 12px 8px 8px;border-radius:14px;background:${t.accentSoft};display:flex;align-items:center;gap:10px">
 <div style="width:26px;height:36px;border-radius:3px 5px 5px 3px;background:linear-gradient(135deg,#40C4AA,#1f7a68);box-shadow:inset 4px 0 0 rgba(0,0,0,.25)"></div>
 <div style="flex:1;font-size:12.5px"><span style="color:${t.accent};font-weight:800">正在背</span> · <b>四级核心词汇</b><div class="sub" style="font-size:11px">38% · 1,710 / 4,500</div></div>
 <div style="color:${t.accent};font-size:13px;font-weight:800">继续 ›</div>
</div>
<div class="search"><span style="width:18px;height:18px">${ICON.search}</span>搜索词书</div>
<div style="display:flex;margin-top:12px;height:640px">
 <div style="width:84px;padding:0 0 0 8px;overflow:hidden">
  ${railCats.map(c=>{const on=c==='大学';return `<div style="position:relative;padding:15px 0 15px 12px;font-size:14px;font-weight:${on?800:600};color:${on?t.accent:t.sub};${on?`background:${t.card};border-radius:12px 0 0 12px`:''}">${on?`<i style="position:absolute;left:0;top:14px;bottom:14px;width:3px;border-radius:3px;background:${t.accent}"></i>`:''}${c}</div>`}).join('')}
 </div>
 <div style="flex:1;padding:0 16px 0 10px;overflow:hidden;background:linear-gradient(90deg,${t.card},transparent 0);">
  <div style="display:flex;align-items:center;justify-content:space-between;padding:2px 2px 10px">
   <div style="font-size:15px;font-weight:800">大学 <span class="sub" style="font-weight:600;font-size:12px">· 12 本</span></div>
   <div class="sub" style="font-size:12px;display:flex;align-items:center;gap:4px"><span style="width:14px;height:14px;display:inline-block">${ICON.filter.replace('<svg','<svg style="width:14px;height:14px;stroke:currentColor;fill:none;stroke-width:2;stroke-linecap:round"')}</span>常用优先</div>
  </div>
  <div style="display:flex;flex-direction:column;gap:10px">
   ${rowB(t,B.cet4,`<div class="btn" style="height:32px;padding:0 12px;font-size:12px">在背</div>`.replace('class="btn"',`class="btn ghost"`))}
   ${rowB(t,B.cet6,`<div class="btn" style="height:32px;padding:0 12px;font-size:12px">选这本</div>`)}
   ${rowB(t,B.ky,`<div class="btn" style="height:32px;padding:0 12px;font-size:12px">选这本</div>`)}
   ${rowB(t,B.gre,`<div class="btn" style="height:32px;padding:0 12px;font-size:12px">选这本</div>`)}
   ${rowB(t,B.bec,`<div class="btn" style="height:32px;padding:0 12px;font-size:12px">选这本</div>`)}
  </div>
 </div>
</div>`;

/* ---------- Option C: 目标分组 · 横滑书架（与视频/阅读 hub 一致） ---------- */
const rail = (t,title,more,books) => `
<div style="margin-top:18px"><div style="display:flex;justify-content:space-between;align-items:baseline;padding:0 16px"><div style="font-size:17px;font-weight:800">${title}</div><div class="sub" style="font-size:12.5px">${more} ›</div></div>
<div style="display:flex;gap:14px;padding:11px 16px 0;overflow:hidden">${books.map(b=>`<div style="width:94px;flex:none">${cover(b,94,128,{p:b.own?b.p:undefined})}<div style="font-size:12.5px;font-weight:800;margin-top:8px;line-height:1.25;height:31px;overflow:hidden">${b.t}</div><div class="sub" style="font-size:10.5px;margin-top:2px">${b.n} 词</div></div>`).join('')}</div></div>`;
const optC = (t) => `${status}${header('词书',['search','cloud'])}
<div style="margin:6px 16px 0;padding:16px;border-radius:22px;position:relative;overflow:hidden;background:linear-gradient(135deg,${t.accent},color-mix(in srgb,${t.accent} 55%,#000));color:#fff;display:flex;gap:14px;align-items:center;box-shadow:${t.shadow}">
 ${cover(B.cet4,70,98,{})}
 <div style="flex:1">
  <div style="font-size:11px;font-weight:800;letter-spacing:1px;opacity:.85">你的目标 · 大学四级</div>
  <div class="serif" style="font-size:20px;font-weight:800;margin-top:3px">四级核心词汇</div>
  <div style="font-size:12px;opacity:.9;margin-top:2px">已学 38% · 今日 30 新词 / 80 复习</div>
  <div style="margin-top:10px;display:inline-flex;height:34px;padding:0 16px;border-radius:11px;background:#fff;color:#1A1C20;font-weight:800;font-size:13px;align-items:center">继续背词</div>
 </div>
</div>
<div class="chips" style="padding-top:14px">${['为你推荐','大学','高中','初中','小学','国际测评','出国','职业'].map((c,i)=>`<span class="chip ${i==0?'on':''}">${c}</span>`).join('')}</div>
${rail(t,'适合你 · 四六级 / 考研','全部 12 本',[B.cet6,B.ky,B.cet4,B.gre])}
${rail(t,'国际语言测评','全部 9 本',[B.ielts,B.toefl,B.ket,B.pet])}
${rail(t,'高中 · 初中','全部 18 本',[B.gk,B.zk,B.pep7,B.sat])}
<div style="position:absolute;left:0;right:0;bottom:0;height:60px;background:linear-gradient(transparent,${t.canvas} 85%)"></div>`;

/* ---------- Option C2: C 目标大卡 + 分组横滑书架 + B 式左侧分类栏（用户确认） ---------- */
const railC = ['我的','句型','拼读','小学','初中','高中','原版','国际测评','大学','出国','职业'];
const shelfL = (t,title,more,books) => `
<div style="margin-top:14px"><div style="display:flex;justify-content:space-between;align-items:baseline;padding:0 12px 0 0"><div style="font-size:15px;font-weight:800">${title}</div><div class="sub" style="font-size:11.5px">${more} ›</div></div>
<div style="display:flex;gap:12px;padding:9px 0 0;overflow:hidden">${books.map(b=>`<div style="width:80px;flex:none"><div style="position:relative">${cover(b,80,110,{p:b.own?b.p:undefined})}
 <div style="position:absolute;right:4px;bottom:${b.own?9:5}px;z-index:4;width:22px;height:22px;border-radius:50%;display:grid;place-items:center;background:${b.own?t.teal:'rgba(0,0,0,.55)'}">${(b.own?ICON.check:ICON.down).replace('<svg','<svg style="width:12px;height:12px;stroke:#fff;fill:none;stroke-width:2.4;stroke-linecap:round;stroke-linejoin:round"')}</div></div>
 <div style="font-size:12px;font-weight:800;margin-top:7px;line-height:1.25;height:30px;overflow:hidden">${b.t}</div><div class="sub" style="font-size:10px;margin-top:2px">${b.n} 词</div></div>`).join('')}</div></div>`;
const optC2 = (t) => `${status}${header('词书',['cloud','plus'])}
<div style="margin:6px 16px 0;padding:14px;border-radius:22px;position:relative;overflow:hidden;background:linear-gradient(135deg,${t.accent},color-mix(in srgb,${t.accent} 55%,#000));color:#fff;display:flex;gap:14px;align-items:center;box-shadow:${t.shadow}">
 ${cover(B.cet4,64,90,{})}
 <div style="flex:1">
  <div style="font-size:11px;font-weight:800;letter-spacing:1px;opacity:.85">正在背 · 大学四级</div>
  <div class="serif" style="font-size:19px;font-weight:800;margin-top:3px">四级核心词汇</div>
  <div style="font-size:12px;opacity:.9;margin-top:2px">已学 1,710 / 4,500 · 38%</div>
  <div style="margin-top:9px;display:inline-flex;height:32px;padding:0 16px;border-radius:11px;background:#fff;color:${t.accent};font-weight:800;font-size:13px;align-items:center">继续背词</div>
 </div>
</div>
<div style="display:flex;margin-top:14px;height:600px">
 <div style="width:68px;flex:none;padding:0 0 0 8px;display:flex;flex-direction:column;gap:4px">
  ${railC.map((c,i)=>`<div style="position:relative;text-align:center;padding:11px 0;border-radius:12px;font-size:13px;font-weight:${i==8?800:600};background:${i==8?t.accentSoft:'transparent'};color:${i==8?t.accent:t.sub}">${i==8?`<i style="position:absolute;left:0;top:10px;bottom:10px;width:3px;border-radius:3px;background:${t.accent}"></i>`:''}${c}${i==0?`<span style="display:block;font-size:10px;font-weight:700;margin-top:1px;opacity:.8">5</span>`:''}</div>`).join('')}
 </div>
 <div style="flex:1;min-width:0;padding-left:10px;overflow:hidden">
  <div class="search" style="margin:0 12px 0 0;height:38px"><span style="width:18px;height:18px">${ICON.search}</span>搜索词书，如 四级 / 人教版</div>
  ${shelfL(t,'CET-4 / CET-6','全部 12 本',[B.cet4,B.cet6,B.ket,B.pet])}
  ${shelfL(t,'考研 · 研究生','全部 7 本',[B.ky,B.gre,B.sat,B.bec])}
  ${shelfL(t,'开源书架','全部 9 本',[B.think,B.ielts,B.toefl,B.zk])}
 </div>
</div>
<div style="position:absolute;left:0;right:0;bottom:0;height:50px;background:linear-gradient(transparent,${t.canvas} 85%)"></div>`;

const page = (name, mode, body) => {
  const t = THEMES[mode];
  const f = path.join(out, `${name}-${mode}.html`);
  fs.writeFileSync(f, `<!doctype html><html><head><meta charset="utf-8"><style>${css(t)}</style></head><body><div style="position:relative;width:390px;height:844px;overflow:hidden">${body(t)}</div></body></html>`);
};
page('A-hero-grid','dark',optA); page('A-hero-grid','light',optA);
page('B-rail-list','dark',optB); page('B-rail-list','light',optB);
page('C-goal-shelves','dark',optC); page('C-goal-shelves','light',optC);

page('C-left-rail','dark',optC2); page('C-left-rail','light',optC2);
