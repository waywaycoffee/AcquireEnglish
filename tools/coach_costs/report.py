"""A standalone, offline view of anonymised coach usage and reconciled bills."""

from __future__ import annotations

import base64
import hashlib
import json
import math
from decimal import Decimal

_DIMENSIONS = ("day", "time", "source", "kind", "provider", "model", "teacher", "session", "unit", "status")
_COUNTERS = (
    "input_tokens", "output_tokens", "input_audio_tokens", "output_audio_tokens",
    "cached_tokens", "units", "price_cny", "first_audio_ms",
)


def _project(row: dict, *, bill: bool = False) -> dict:
    """A positive list keeps prompts, identifiers and future fields out of exports."""
    dimensions = ("day", "provider", "model") if bill else _DIMENSIONS
    result = {k: row[k] for k in dimensions if isinstance(row.get(k), str)}
    for field in (("paid_cny",) if bill else _COUNTERS):
        value = row.get(field)
        if isinstance(value, (int, float, Decimal)) and not isinstance(value, bool) and math.isfinite(value):
            result[field] = float(value) if isinstance(value, Decimal) else value
    if not bill:
        result["cancelled"] = int(row.get("cancelled") == 1)
        if row.get("measured") == 0 and row.get("status") == "priced":
            result["status"] = "estimated_units"
    return result


def render_html(rows: list[dict], bills: list[dict]) -> str:
    """Return a complete UTF-8 document. No runtime dependencies or requests."""
    payload = json.dumps(
        {"rows": [_project(row) for row in rows], "bills": [_project(row, bill=True) for row in bills]},
        ensure_ascii=False, allow_nan=False, separators=(",", ":"),
    )
    # An application/json script is still parsed as raw text by the HTML parser.
    payload = payload.translate({ord(c): "\\u%04x" % ord(c) for c in "<>&\u2028\u2029"})
    digest = base64.b64encode(hashlib.sha256(_SCRIPT.encode()).digest()).decode()
    return (_PAGE.replace("__DIGEST__", digest)
            + '<script type="application/json" id="data">' + payload + "</script>\n"
            + "<script>" + _SCRIPT + "</script>\n</body></html>\n")


_PAGE = """<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; base-uri 'none'; form-action 'none'; script-src 'sha256-__DIGEST__'; style-src 'unsafe-inline'">
<title>数字人用量账本</title>
<style>
:root{color-scheme:light;--bg:#f3f6f7;--line:#dfe6e9;--ink:#182f3b;--muted:#566c76;--green:#096858;--pale:#e4f5ef;--amber:#91551b}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.55 -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1390px;margin:auto;padding:30px clamp(14px,3.3vw,48px)}
header,.brand,.actions,.row,nav,.pages{display:flex;align-items:center;gap:12px}
header,.row,.pages{justify-content:space-between}
header{flex-wrap:wrap;margin-bottom:24px}
.logo{width:43px;height:43px;background:var(--green);color:white;border-radius:14px;padding:8px}
h1,h2,p{margin:0}
h1{font-size:23px;font-weight:680;letter-spacing:.03em}
h2{font-size:15px}
small,.sub,.note{font-size:12px;color:var(--muted)}
button,select,input{font:inherit;color:inherit;border-radius:8px;min-width:0}
button{cursor:pointer;border:0;background:transparent;padding:8px 12px;font-weight:550;line-height:1.5}
button:hover:not(:disabled){background:#e0eeeb;color:var(--green)}
:focus-visible{outline:3px solid #54b8ab;outline-offset:2px}
button:disabled{cursor:default;opacity:.48}
#download{display:inline-flex;align-items:center;gap:7px;background:var(--green);color:white;padding:10px 15px}
#download:hover{background:#095348}
.panel,.metric{border:1px solid var(--line);border-radius:16px;background:white;box-shadow:0 2px 5px #25394503}
.filters{display:grid;grid-template-columns:repeat(2,minmax(142px,1fr)) .95fr 1fr 1.38fr 1fr auto;gap:12px;padding:16px;align-items:end}
label{min-width:0;font-size:12px;color:var(--muted)}
select,input{display:block;border:1px solid #d7e1e4;background:white;width:100%;height:38px;padding:0 9px;font-size:14px;margin-top:5px;color:var(--ink);text-overflow:ellipsis}
#clear{color:var(--green)}
.metrics{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:14px;margin:16px 0}
.metric{padding:18px 20px;display:flex;flex-direction:column;align-items:flex-start;gap:5px}
.metric span{font-size:13px;color:var(--muted)}
.metric strong{font-size:clamp(20px,2vw,29px);font-weight:620;letter-spacing:-.02em;overflow-wrap:anywhere}
.metric:first-child{color:white;background:linear-gradient(115deg,#143b40,#0c5d56);border-color:#14494b}
.metric:first-child span,.metric:first-child small{color:#c2ebe1}
.trend{padding:16px 20px;margin-bottom:16px}
[hidden]{display:none!important}
#bars{display:flex;gap:6px;overflow-x:auto;padding:10px 0 0}
.bar{display:flex;flex:1 0 54px;max-width:106px;gap:6px;align-items:center;flex-direction:column;border-radius:7px;padding:5px 3px;font-size:12px;font-weight:400;color:var(--muted)}
.bar b{font-weight:550;font-size:11px;color:var(--ink)}
.track{height:62px;border-bottom:1px solid var(--line);width:100%;display:flex;align-items:end;justify-content:center}
.track i{display:block;width:64%;max-width:43px;border-radius:4px 4px 0 0;background:#249482}
.track .unpriced{height:3px;background:#c6ced1}
#bars.short{display:grid;gap:2px}
.short .bar{display:grid;grid-template-columns:82px 1fr 90px;width:100%;max-width:none;gap:9px;padding:4px 0}
.short .bar b{order:3;text-align:right;font-size:12px}
.short .track{order:2;height:9px;background:#f0f4f5;border-radius:5px;justify-content:start;border:0}
.short .track i{max-width:none;height:100%;border-radius:5px}
.short .bar span:last-child{order:1;text-align:left}
.tabs{overflow:hidden}
nav{padding:10px 14px 0;border-bottom:1px solid var(--line);gap:15px;overflow-x:auto}
nav button{flex-shrink:0;border-radius:0;padding:10px 6px 13px;color:var(--muted);border-bottom:3px solid transparent}
nav [aria-pressed="true"]{color:var(--green);border-color:var(--green)}
#context{padding:13px 18px;background:#fafcfc;border-bottom:1px solid var(--line)}
.scroll{overflow:auto}
table{border-collapse:collapse;width:100%;font-size:13px;white-space:nowrap}
th,td{padding:13px 16px;border-bottom:1px solid #edf1f2;text-align:left}
th{color:var(--muted);font-size:12px;font-weight:560}
td.num,th.num{text-align:right}
td.paid{color:var(--green);font-weight:620}
td.partial{color:var(--amber)}
tbody tr:hover{background:#f5faf9}
.pages{padding:10px 16px;color:var(--muted);font-size:12px}
.pages button{border:1px solid var(--line);background:#fff}
#empty{text-align:center;padding:36px 15px}
#empty p{margin-top:5px}
footer{padding:15px 2px 22px}
@media(max-width:1060px){.filters{grid-template-columns:repeat(4,minmax(0,1fr))}.metrics{grid-template-columns:repeat(2,minmax(0,1fr))}}
@media(max-width:650px){
 main{padding:16px 10px}h1{font-size:18px}.logo{width:32px;height:32px;padding:5px;border-radius:10px}
 header{gap:8px;margin-bottom:16px}.brand{gap:7px}#download{padding:8px;font-size:12px}
 .filters{grid-template-columns:repeat(2,minmax(0,1fr));padding:11px;gap:8px}
 #clear{grid-column:1/-1;background:var(--pale)}input,select{padding:0 4px;font-size:13px}
 .metrics{gap:8px;margin:10px 0}.metric{padding:12px;gap:3px}.metric strong{font-size:19px}
 .trend{padding:11px;margin-bottom:10px}nav{gap:8px;padding:4px 8px 0}.pages,.actions{gap:5px}.pages{padding:9px}
 td,th{padding:11px}#context{padding:11px}.pages button{padding:7px}
}
</style>
</head>
<body>
<main>
<header>
 <div class="brand">
  <svg class="logo" viewBox="0 0 28 28" aria-hidden="true"><path d="M3 12v5m5-10v14m6-18v22m6-16v10m5-8v6" stroke="currentColor" stroke-width="2.7" stroke-linecap="round"/></svg>
  <div><h1>数字人用量账本</h1><p class="sub">北京时间 · 离线报告</p></div>
 </div>
 <button type="button" id="download" disabled><svg width="16" height="16" viewBox="0 0 20 20" aria-hidden="true"><path d="M10 2v11m-4-4 4 4 4-4M3 13v4h14v-4" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round"/></svg>导出 CSV</button>
</header>
<section class="filters panel" aria-label="筛选条件">
 <label>开始日期<input id="start" type="date"></label><label>结束日期<input id="end" type="date"></label>
 <label>渠道<select id="source"></select></label><label>老师<select id="teacher"></select></label>
 <label>模型<select id="model"></select></label><label>匿名课次<select id="session"></select></label>
 <button id="clear" type="button">重置筛选</button>
</section>
<section class="metrics" aria-label="用量概览">
 <div class="metric"><span>目录价估算</span><strong id="estimate">—</strong><small id="priced"></small></div>
 <div class="metric"><span>Token 总量</span><strong id="tokens">—</strong><small id="split"></small></div>
 <div class="metric"><span>调用次数</span><strong id="calls">—</strong><small id="coverage"></small></div>
 <div class="metric"><span>匿名课次</span><strong id="sessions">—</strong><small id="latency"></small></div>
</section>
<section class="panel trend" id="trend" hidden>
 <div class="row"><h2>每日目录价估算</h2><small>点选日期查看当天</small></div>
 <div id="bars"></div>
</section>
<section class="panel tabs">
 <nav aria-label="账本视图">
  <button data-mode="match">账单核对</button><button data-mode="day">按日</button><button data-mode="model">按模型</button><button data-mode="session">按课次</button><button data-mode="events">调用明细</button>
 </nav>
 <p id="context" class="note" role="status"></p>
 <div class="scroll" tabindex="0" role="region" aria-label="账本记录"><table><thead id="columns"></thead><tbody id="records"></tbody></table></div>
 <div id="empty" hidden><h2>暂无记录</h2><p class="sub" id="reason"></p></div>
 <div class="pages" id="pages" hidden><span id="count"></span><div class="actions"><button id="prev">上一页</button><span id="page"></span><button id="next">下一页</button></div></div>
</section>
<footer class="note">仅已计价的调用纳入目录价估算。缓存与音频 Token 已包含在输入或输出中。语音时长和字符单独统计。CSV 导出当前视图的全部筛选结果。</footer>
<noscript>请启用浏览器的 JavaScript 以查看本地账本。</noscript>
</main>
"""

_SCRIPT = r"""
'use strict';
const {rows, bills} = JSON.parse(document.getElementById('data').textContent);
const $ = id => document.getElementById(id);
const labels = {
  source:{oral:'口语陪练', reading:'伴读', realtime:'实时对话'},
  kind:{chat:'对话',tts:'语音合成',asr:'语音识别',realtime:'实时对话'},
  status:{priced:'已计价',estimated_units:'按本地用量估算',missing_usage:'缺少用量',incomplete:'用量不全',unknown_model:'无匹配价格'}
};
const label = (field, value) => Object.hasOwn(labels[field] || {}, value)
  ? labels[field][value] : (value || '未标注');
const number = new Intl.NumberFormat('zh-CN',{maximumFractionDigits:3});
const money = new Intl.NumberFormat('zh-CN',{minimumFractionDigits:2,maximumFractionDigits:6});
const fmt = value => value == null ? '—' : number.format(value);
const cny = value => value == null ? '—' :
  value > 0 && value < .000001 ? '< ¥0.000001' : '¥' + money.format(value);
const show = (id, text) => { $(id).textContent = text; };
function el(tag, text, cls) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
}
const selectors = ['source','teacher','model','session'];
const fields = ['start','end', ...selectors];
const buttons = Array.from(document.querySelectorAll('button[data-mode]'));
const pageSize = 20;
let mode = bills.length ? 'match' : 'day';
let page = 0, columns = [], records = [];
for (const key of selectors) {
  const options = new Set(rows.map(r => r[key] || ''));
  if (key === 'model') bills.forEach(b => options.add(b.model || ''));
  $(key).add(new Option('全部',''));
  for (const value of Array.from(options).sort()) {
    $(key).add(new Option(label(key, value), value ? value : '\u0001'));
  }
}
const daysRecorded = new Set();
for (const list of [rows,bills]) for (const r of list) {
  if (/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(r.day)) daysRecorded.add(r.day);
}
function reset() {
  selectors.forEach(id => { $(id).value = ''; });
  const dates = Array.from(daysRecorded).sort();
  $('start').value = dates[0] || '';
  $('end').value = dates[dates.length-1] || '';
  render();
}
function inScope(r, active) {
  const day = r.day || '';
  return (!$('start').value || day >= $('start').value) &&
         (!$('end').value || day <= $('end').value) &&
         active.every(k => ($(k).value === '\u0001' ? !r[k] : r[k] === $(k).value));
}
function createTotals() {
  return {calls:0, priced:0, estimate:null, paid:null, cancelled:0, chars:null, seconds:null,
    input:null, output:null, audioIn:null, audioOut:null, cached:null};
}
const counters = {
  input:'input_tokens',output:'output_tokens',audioIn:'input_audio_tokens',
  audioOut:'output_audio_tokens',cached:'cached_tokens'
};
function add(a,r) {
  a.calls++;
  if (r.cancelled) a.cancelled++;
  if (Number.isFinite(r.price_cny)) {
    a.priced++;
    a.estimate = (a.estimate ?? 0) + r.price_cny;
  }
  for (const [column, key] of Object.entries(counters)) {
    if (r[key] > 0 || (r[key] === 0 && r.status !== 'missing_usage' &&
                       ['chat','realtime'].includes(r.kind))) {
      a[column] = (a[column] ?? 0) + r[key];
    }
  }
  if (r.unit === 'characters' && Number.isFinite(r.units)) a.chars = (a.chars ?? 0) + r.units;
  if (r.unit === 'seconds' && Number.isFinite(r.units)) a.seconds = (a.seconds ?? 0) + r.units;
  return a;
}
function group(events, keys, actuals = []) {
  const map = new Map();
  function item(r) {
    const values = keys.map(k => r[k] || '');
    const key = JSON.stringify(values);
    if (!map.has(key)) {
      const a = createTotals();
      keys.forEach((name,i) => { a[name] = values[i]; });
      map.set(key,a);
    }
    return map.get(key);
  }
  events.forEach(r => add(item(r), r));
  for (const b of actuals) {
    if (!Number.isFinite(b.paid_cny)) continue;
    const a = item(b);
    a.paid = (a.paid ?? 0) + b.paid_cny;
  }
  return Array.from(map.values()).sort((a,b) =>
    (b.day || '').localeCompare(a.day || '') ||
    (b.estimate ?? -1) - (a.estimate ?? -1) ||
    (a.model || '').localeCompare(b.model || ''));
}
function summary(events) {
  const all = events.reduce(add, createTotals());
  show('estimate', cny(all.estimate));
  const gap = all.calls - all.priced;
  show('priced', !all.calls ? '暂无用量记录' : gap
    ? '已计价 ' + fmt(all.priced) + ' 次 · 待计价 ' + fmt(gap) + ' 次' : '全部调用已计价');
  show('tokens', all.input == null && all.output == null ? '—' : fmt((all.input||0)+(all.output||0)));
  show('split', '输入 ' + fmt(all.input) + ' · 输出 ' + fmt(all.output));
  show('calls',fmt(all.calls));
  show('coverage','其中取消 ' + fmt(all.cancelled) + ' 次');
  const count = new Set(events.map(r => r.session).filter(Boolean)).size;
  show('sessions',count ? fmt(count) : '—');
  const latencies = events.map(r => r.first_audio_ms).filter(Number.isFinite).sort((a,b) => a-b);
  const mid = latencies.length >> 1;
  const median = latencies.length ? (latencies[mid] + latencies[(latencies.length-1)>>1]) / 2 : null;
  show('latency',median == null ? '暂无首音延迟记录' : '首音延迟中位数 ' + fmt(median) + ' ms');
}
function chart(byDay) {
  const days = byDay.filter(a => a.day).reverse();
  $('bars').replaceChildren();
  $('trend').hidden = days.length < 2 || !days.some(a => a.estimate != null);
  if ($('trend').hidden) return;
  const short = days.length <= 5;
  $('bars').classList.toggle('short', short);
  const max = days.reduce((v,a) => Math.max(v,a.estimate || 0),0);
  for (const a of days) {
    const button = el('button', null, 'bar');
    const track = el('span', null, 'track');
    const fill = el('i', null, a.estimate == null ? 'unpriced' : '');
    fill.style[short ? 'width' : 'height'] =
      (a.estimate > 0 ? Math.max(2,100*a.estimate/max) : a.estimate == null ? 3 : 0) + '%';
    track.append(fill);
    button.title = a.day + ' · ' + cny(a.estimate);
    button.setAttribute('aria-label',button.title);
    button.append(el('b',cny(a.estimate)),track,el('span',short ? a.day : a.day.slice(5)));
    button.onclick = () => { $('start').value = $('end').value = a.day; render(); };
    $('bars').append(button);
  }
}
const titles = {
  day:'日期',time:'时间',source:'渠道',teacher:'老师',session:'匿名课次',provider:'供应商',
  model:'模型',kind:'用途',status:'计价状态',calls:'调用',priced:'已计价',cancelled:'已取消',
  input:'输入 Token', output:'输出 Token', audioIn:'音频输入', audioOut:'音频输出',
  cached:'缓存命中',chars:'合成字符',seconds:'识别秒数',first_audio_ms:'判停至服务端首音 (ms)',
  estimate:'目录价估算 (元)',paid:'实扣 (元)'
};
const dimensions = {
  match:['day','provider','model'],day:['day'],model:['provider','model'],session:['session']
};
const detailKeys = ['day','time','teacher','source','provider','model','kind','status','estimate',
                    'session','first_audio_ms','cancelled'];
const volumeKeys = ['input','output','cached','audioIn','audioOut','chars','seconds'];
const textColumns = new Set(['day','time','teacher','source','provider','model','session','kind','status']);
function cell(row, key, csv=false) {
  const value = row[key];
  if (textColumns.has(key)) return label(key,value);
  if (value == null || (!row.calls && ['calls','priced','cancelled'].includes(key))) return csv ? '' : '—';
  if (key === 'estimate' || key === 'paid') {
    if (csv) return Number(value.toPrecision(12)).toString();
    return cny(value) + (key === 'estimate' && row.priced < row.calls ? ' *' : '');
  }
  return csv ? String(value) : fmt(value);
}
function drawPage() {
  $('records').replaceChildren();
  for (const row of records.slice(page*pageSize,(page+1)*pageSize)) {
    const tr = el('tr');
    for (const key of columns) {
      const td = el('td', cell(row,key), textColumns.has(key) ? '' : 'num');
      if (key === 'paid' && row.paid != null) td.classList.add('paid');
      if (key === 'estimate' && row.priced < row.calls) td.classList.add('partial');
      tr.append(td);
    }
    $('records').append(tr);
  }
  const pages = Math.ceil(records.length / pageSize);
  $('pages').hidden = records.length === 0;
  show('count','共 ' + fmt(records.length) + ' 条');
  show('page',(page+1) + ' / ' + pages);
  $('prev').disabled = !page;
  $('next').disabled = page+1 >= pages;
}
function render() {
  const active = selectors.filter(k => $(k).value);
  const events = rows.filter(r => inScope(r,active));
  const allowPaid = mode === 'match' && !active.some(k => k !== 'model');
  const actuals = allowPaid ? bills.filter(b => inScope(b,active)) : [];
  const byDay = group(events,['day']);
  summary(events);
  chart(byDay);
  buttons.forEach(b => b.setAttribute('aria-pressed', String(b.dataset.mode === mode)));
  if (mode === 'events') {
    records = events.map(r => Object.assign(add(createTotals(),r),r))
      .sort((a,b) => ((b.day||'')+(b.time||'')).localeCompare((a.day||'')+(a.time||'')));
    columns = detailKeys.concat(volumeKeys);
  } else {
    records = mode === 'day' ? byDay : group(events,dimensions[mode],actuals);
    columns = [...dimensions[mode],'calls','priced','estimate'];
    if (allowPaid && bills.length) columns.push('paid');
    for (const k of volumeKeys) if (records.some(r => r[k] != null)) columns.push(k);
    if (records.some(r => r.cancelled)) columns.push('cancelled');
  }
  let note = '';
  if (mode === 'match') {
    note = !allowPaid ? '已按渠道、老师或课次筛选，隐藏整日实扣。' :
      bills.length ? '实扣按北京日期、供应商和模型核对。破折号表示没有对应记录。' :
      '未导入实扣账单，当前仅显示用量与目录价估算。';
  } else if (mode === 'session') {
    note = '未标注课次的记录合并显示，不计入课次数。';
  }
  if (mode !== 'events' && records.some(r => r.priced && r.priced < r.calls))
    note += ' * 仅含已计价部分。';
  if (!note) note = mode === 'events' ? '已取消的调用也可能产生费用。' : '查看日级实扣请切换至账单核对。';
  show('context',note);
  const headers = el('tr');
  for (const name of columns) {
    const th = el('th',titles[name],textColumns.has(name) ? '' : 'num');
    th.scope = 'col';
    headers.append(th);
  }
  $('columns').replaceChildren(headers);
  $('columns').closest('table').hidden = !records.length;
  $('empty').hidden = records.length > 0;
  $('download').disabled = !records.length;
  const reversed = $('start').value && $('end').value && $('start').value > $('end').value;
  show('reason', reversed ? '开始日期应早于或等于结束日期。' :
    rows.length || bills.length ? '请调整筛选条件或重置筛选。' : '请导入用量记录或核对账单后重新生成报告。');
  page = 0;
  drawPage();
}
function quote(value) {
  let text = String(value);
  // Protect spreadsheet users against data interpreted as a formula.
  if (/^[\s\u0000-\u001f]*[=+\-@＝＋－＠]/u.test(text) || /^[\t\r\n]/.test(text)) text = "'" + text;
  return '"' + text.replace(/"/g,'""') + '"';
}
function download() {
  if (!records.length) return;
  const lines = [columns.map(k => quote(titles[k])).join(',')];
  for (const row of records) lines.push(columns.map(k => quote(cell(row,k,true))).join(','));
  const url = URL.createObjectURL(new Blob(['\ufeff',lines.join('\r\n')],{type:'text/csv;charset=utf-8'}));
  const link = el('a');
  link.href = url;
  link.download = '数字人用量-' + buttons.find(b => b.dataset.mode === mode).textContent + '.csv';
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}
for (const id of fields) $(id).addEventListener('change',render);
for (const button of buttons) button.onclick = () => { mode = button.dataset.mode; render(); };
$('clear').onclick = reset;
$('prev').onclick = () => { page--; drawPage(); };
$('next').onclick = () => { page++; drawPage(); };
$('download').onclick = download;
reset();
"""
