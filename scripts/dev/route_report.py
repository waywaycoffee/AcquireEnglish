"""Build an offline per-route report from the instrumented Android app."""
import json
import sys
from pathlib import Path
from html import escape


def assessment(row):
    if row["status"] != "opened" or not row.get("frames"):
        return "miss"
    if row["frames"] < 30:
        return "short"
    if row["p95Us"] > row["budgetUs"] or row["slow"] * 100 > row["frames"]:
        return "over"
    return "within"


def build(path):
    header, *samples = map(json.loads, path.read_text().splitlines())
    by_route = {row["path"]: row for row in samples if "path" in row}
    labels = {"redirect": "重定向", "failed": "采样失败", "error": "页面异常",
              "obscured": "被遮挡", "missing": "未访问", "empty": "无帧数据", "opened": "有样本"}
    data = []
    for name in header["inventory"]:
        row = by_route.get(name, {"status": "missing", "path": name})
        if row["status"] == "opened" and not row.get("frames"):
            row["status"] = "empty"
        data.append(row)
    valid = [r for r in data if r["status"] == "opened"]
    total = sum(r["frames"] for r in valid)
    slow = sum(r["slow"] for r in valid)
    ratio = f"{slow/total:.2%}" if total else "—"
    counts = {group: sum(assessment(r) == group for r in data)
              for group in ("within", "over", "short", "miss")}
    result = [f"""<!doctype html><html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>页面流畅度抽测</title>
<style>body{{max-width:1080px;margin:auto;padding:24px;color:#153345;font:16px/1.6 system-ui}}
strong{{color:#006b62}}table{{width:100%;border-collapse:collapse}}th,td{{text-align:left;padding:8px;border-bottom:1px solid #dde5ed}}
thead{{background:#e6f6f5;position:sticky;top:0}}.warn{{color:#a73918}}input,select{{font-size:16px;padding:8px;margin-bottom:12px}}</style>
<h1>Android 页面流畅度抽测</h1><p>{escape(path.stem)} · {'采样结束' if samples and samples[-1].get('finished') else '未完成'}</p>
<p><strong>{len(valid)} / {len(data)} 个入口有帧样本</strong>　尝试 {len(by_route)} 条　往返滚动 {sum(bool(r.get('scroll')) for r in valid)} 条</p>
<p>暂定渲染标准为每页至少 30 帧，P95 不超过设备单帧预算，超预算帧占比不高于 1%。</p>
<p><strong>预算内 {counts['within']}　超标 {counts['over']}　短样本 {counts['short']}　无有效样本 {counts['miss']}</strong></p>
<p>共 {total:,} 帧，构建或光栅化超过设备单帧预算的有 {slow:,} 帧，占 {ratio}。按超预算比例排序。</p>
<p>耗时 P95 取构建和光栅化中较慢的一项。活动帧率按 Flutter 帧间隔估算，不含超过 100 ms 的间隔，长间隔单列，可能包括静止或卡顿。小于 30 帧的样本标为短样本。结果未与 DejaChunk 对照，也不代表每条交互路径均已通过。</p>
<input id="query" placeholder="搜索路由"><select id="mode"><option value="">全部</option><option value="over">超标</option><option value="within">预算内</option><option value="risk">有超预算帧</option><option value="short">短样本</option><option value="miss">无有效样本</option></select>
<div style="overflow:auto"><table><thead><tr><th>路由</th><th>状态</th><th>次数</th><th>帧数</th><th>超预算</th><th>耗时 P95</th><th>帧间隔 P95</th><th>估算活动帧率</th><th>长间隔</th></tr></thead><tbody>"""]
    for r in sorted(data, key=lambda x: -x["slow"]/x["frames"] if x["status"] == "opened" else 1):
        ok = r["status"] == "opened"
        label = labels[r["status"]]
        tags = [assessment(r)]
        values = ["—"] * 7
        if ok:
            if r["frames"] < 30:

                label = "短样本"
            else:
                label = "超标" if assessment(r) == "over" else "预算内"
            if r["slow"]:
                tags.append("risk")
            if r.get("scroll"):
                label += " · 滚动"
            values = [r.get("passes", 1), r["frames"], f'{r["slow"]/r["frames"]:.1%}', f'{r["p95Us"]/1000:.1f} ms',
                      f'{r["interval95Us"]/1000:.1f} ms',
                      f'{r["activeFps"]:.1f}' if r["activeFps"] else "—", r["longGaps"]]

        result.append(f"""<tr data-tags="{' '.join(tags)}"><td>{escape(r['path'])}</td><td>{label}</td>""" +
                      "".join(f"<td>{v}</td>" for v in values) + "</tr>")
    result.append("""</tbody></table></div><script>
function filterRows(){for (const row of document.querySelectorAll('tbody tr')){
row.hidden=!row.cells[0].textContent.includes(document.querySelector('#query').value)||
!row.dataset.tags.includes(document.querySelector('#mode').value)}}
document.querySelector('#query').oninput=filterRows
document.querySelector('#mode').onchange=filterRows
</script></html>""")
    path.with_suffix(".html").write_text("".join(result))


if __name__ == "__main__":
    build(Path(sys.argv[1]))
