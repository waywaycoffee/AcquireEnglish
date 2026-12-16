"""Offline, escaped, read-only projection of actual import receipts."""
from html import escape
import json
import os


def render(base, private, stats):
    count = stats["received"]
    total = stats["total"]
    statuses = {"review":"待人工复核","rewrite":"语义返工","exception":"人工排查"}
    audits = {}
    for f in (private/"独立审核").glob("*.json"):
        card=private/"已收"/f.name
        if card.exists() and f.stat().st_mtime_ns>=card.stat().st_mtime_ns:
            audits[f.stem]=json.loads(f.read_text())
    summary=" · ".join(f"{label} {sum(v['status']==k for v in audits.values())}" for k,label in statuses.items())
    doc = [f"""<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>豆包工作 · 实际收件进度</title>
<style>
:root{{color-scheme:light dark;--ink:#153a35;--bg:#f1f6f4;--card:white;--accent:#087259}}
@media(prefers-color-scheme:dark){{:root{{--ink:#ddf4ec;--bg:#102522;--card:#1c3431;--accent:#7fdec2}}}}
body{{margin:3rem auto;max-width:820px;padding:0 1rem;color:var(--ink);background:var(--bg);font:17px/1.65 system-ui}}
article,header{{margin:1rem 0;padding:1.25rem;border-radius:18px;background:var(--card)}}
progress,input{{accent-color:var(--accent);width:100%;box-sizing:border-box}}input{{padding:12px;border-radius:12px;font:inherit}}
small,summary,h2{{color:var(--accent)}}summary{{cursor:pointer}}details{{margin:.8rem 0}}
</style><small>爱快英语　/　豆包工作　/　内审草稿</small>
<header><h1>已收 {count} / {total} 个义项</h1>
<progress value="{count}" max="{total}"></progress>
<p>{count*8} 条双语例句 · {count*8} 道挖空练习 · {stats['rework']} 张待返工 · {stats['missing']} 张待交</p>
<p>待独立审核 {count-len(audits)} · {summary}</p>
尚未发布。刷新页面查看最新收件。点击题干查看答案。
</header><input type="search" placeholder="查找语块、释义或场景" aria-label="搜索">"""]
    for path in sorted((private/"已收").glob("*.json")):
        c=json.loads(path.read_text())["card"]
        result=audits.get(path.stem)
        stage=statuses[result["status"]] if result else "待独立审核"
        doc.append(f'<article><small>{escape(path.stem)} · {stage}</small><h2>{escape(c["phrase"])}　{escape(c["gloss"])}</h2>')
        if result:
            doc.append("<p>"+escape(" / ".join(result["check"]["issues"]))+"</p>")
        doc.append("<p>"+escape(c["tip"])+"</p>")
        for r in c["examples"]:
            doc.append("<details><summary><small>"+escape(r["scene"]+" "+r["level"])+"</small>　"+
                       escape(r["cloze"])+"</summary>"+escape(r["english"])+"<br>"+escape(r["zh"])+"</details>")
        doc.append("<strong>"+escape(c["question"])+"</strong></article>")
    doc.append("""<script>document.querySelector('input').oninput=e=>{
    for (let a of document.querySelectorAll('article'))
    a.hidden=!a.textContent.toLowerCase().includes(e.target.value.trim().toLowerCase())
    }</script></html>""")
    tmp=base/f"豆包试产进度.{os.getpid()}.part"
    tmp.write_text("".join(doc),encoding="utf8")
    os.replace(tmp,base/"豆包试产进度.html")
