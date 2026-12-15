#!/usr/bin/env python3
"""Prepare private English study materials from a locally synced Baidu folder."""

import argparse
import hashlib
import html
import json
import random
import re
from pathlib import Path

from ielts_reading import split_booklet

IMAGES = {".png", ".jpg", ".jpeg", ".webp"}
EXAM = re.compile(r"试卷|真题|模拟卷|练习卷|\b(?:exam|past paper|test paper)\b", re.I)
COMIC = re.compile(r"漫画|绘本|\b(?:comics?|graphic novels?)\b", re.I)


def write_jsonl(path, rows):
    path.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
        encoding="utf-8",
    )


def question_id(source, number):
    return hashlib.sha256(f"{source}:{number}".encode()).hexdigest()[:16]


def render(title, questions, target, original=None):
    esc = lambda value: html.escape(str(value), quote=True)
    parts = [
        '<!doctype html><html lang="zh-CN"><meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
        f"<title>{esc(title)}</title>",
        '<style>body{font:18px system-ui;max-width:48rem;margin:2rem auto;padding:0 1rem}'
        'fieldset{margin:1.25rem 0}label{display:block;padding:.35rem}'
        'pre{white-space:pre-wrap;font:inherit}textarea{width:95%}'
        'h2.paper{margin-top:2.5rem;padding-top:1rem;border-top:2px solid #ddd}.hint{color:#666}</style>',
        f"<h1>{esc(title)}</h1>",
    ]
    if original:
        parts.append(f'<p><a href="{esc(original)}">打开原卷 PDF</a></p>')
    seen_paper = None
    anchor_no = 0
    for index, question in enumerate(questions):
        paper = question.get("paper") or ""
        if paper != seen_paper:
            if paper:
                count = sum(1 for row in questions if (row.get("paper") or "") == paper)
                anchor_no += 1
                parts.append(
                    f'<h2 class="paper" id="paper-{anchor_no}">{esc(paper)}</h2>'
                    f'<p class="hint">本节 {count} 题</p>'
                )
                reference = next(
                    (row["paper_reference"] for row in questions
                     if (row.get("paper") or "") == paper and row.get("paper_reference")),
                    "",
                )
                if reference:
                    parts.append(
                        '<details class="paper-reference"><summary>本卷参考答案（扫描件识别）</summary>'
                        f'<pre>{esc(reference)}</pre></details>'
                    )
            seen_paper = paper
        options = question.get("options") or []
        answer = question.get("answer")
        keys = {option["key"] for option in options}
        verified = bool(answer in keys and not question.get("needs_review"))
        parts.append(f'<fieldset data-answer="{esc(answer if verified else "")}">')
        parts.append(f'<legend>{esc(question.get("q_no", index + 1))}</legend>')
        if question.get("passage"):
            parts.append(f'<pre>{esc(question["passage"])}</pre>')
        parts.append(f'<pre>{esc(question["stem"])}</pre>')
        if options:
            for option in options:
                parts.append(
                    f'<label><input type="radio" name="q{index}" value="{esc(option["key"])}">'
                    f' {esc(option["key"])}. {esc(option["text"])}</label>'
                )
        else:
            parts.append('<textarea rows="4" aria-label="作答"></textarea>')
        parts.append('<p class="result" aria-live="polite"></p>')
        if verified and question.get("analysis"):
            parts.append(f'<details hidden><summary>查看解析</summary>{esc(question["analysis"])}</details>')
        if question.get("reference"):
            parts.append(
                '<details><summary>参考答案</summary>'
                f'{esc(question["reference"])}</details>'
            )
        parts.append('</fieldset>')
    parts.append("""
<button type="button" id="grade">提交并批改</button>
<p id="score" role="status"></p>
<script>
document.querySelector('#grade').onclick = () => {
  let correct = 0, gradable = 0;
  for (const field of document.querySelectorAll('fieldset')) {
    const result = field.querySelector('.result');
    const answer = field.dataset.answer;
    if (!answer) {
      result.textContent = '需要人工批改';
      continue;
    }
    const selected = field.querySelector('input:checked');
    gradable++;
    if (selected?.value === answer) correct++;
    result.textContent = selected?.value === answer ? '正确' :
      (selected ? '答错。' : '未作答。') + '参考答案：' + answer;
    const explanation = field.querySelector('details');
    if (explanation) explanation.hidden = false;
  }
  document.querySelector('#score').textContent = gradable ?
    '客观题得分：' + correct + ' / ' + gradable : '本卷需要人工批改';
};
</script></html>
""")
    target.write_text("\n".join(parts), encoding="utf-8")


def render_index(catalog, target):
    esc = lambda value: html.escape(str(value), quote=True)
    rows = []
    for entry in catalog:
        total = entry.get("question_count", 0)
        review = entry.get("needs_review", 0)
        status = {"ready": "可判分", "partial": "部分题可判分", "needs_review": "待拆题"}.get(entry.get("status", ""), "待处理")
        link = entry.get("worksheet")
        name = esc(entry["source"].split("/")[-1])
        worksheet = f'<a href="{esc(link)}">{name}</a>' if link else name
        rows.append(
            "<tr>"
            f"<td>{worksheet}</td><td>{entry.get('papers', '') or '—'}</td><td>{entry.get('pages', '')}</td>"
            f"<td>{total}</td><td>{total - review}</td><td>{review}</td><td>{status}</td>"
            "</tr>"
        )
    sections_html = []
    for entry in catalog:
        sections = entry.get("sections") or []
        if len(sections) < 2:
            continue
        link = entry.get("worksheet") or ""
        items = "".join(
            f'<li><a href="{esc(link)}#{esc(section["anchor"])}">{esc(section["name"])}</a>'
            f'<span class="hint"> · {section["count"]} 题</span></li>'
            for section in sections
        )
        sections_html.append(f"<h3>{esc(entry['source'].split('/')[-1])}</h3><ul>{items}</ul>")

    parts = [
        '<!doctype html><html lang="zh-CN"><meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
        "<title>试卷库</title>",
        "<style>body{font:16px system-ui;margin:2rem auto;max-width:60rem;padding:0 1rem}"
        "table{border-collapse:collapse;width:100%}th,td{border-bottom:1px solid #ddd;padding:.5rem;text-align:left}"
        "th{background:#f6f6f6}.hint{color:#666}li{margin:.2rem 0}</style>",
        "<h1>试卷库</h1>",
        f'<p class="hint">共 {len(catalog)} 份试卷。可判分题有官方答案；待复核题只能对照参考答案自查。</p>',
        "<table><tr><th>试卷</th><th>卷数</th><th>页数</th><th>题数</th><th>可判分</th><th>待复核</th><th>状态</th></tr>",
        *rows,
        "</table>",
        *( ["<h2>分卷目录</h2>", *sections_html] if sections_html else [] ),
        '<p class="hint"><a href="practice.html">随机抽题练习</a></p>',
        "</html>",
    ]
    target.write_text("\n".join(parts), encoding="utf-8")


def load_questions(sidecar):
    rows = []
    passages = {}
    for line in sidecar.read_text(encoding="utf-8-sig").splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        if not isinstance(row, dict) or not isinstance(row.get("stem"), str):
            raise ValueError("每题必须包含文本题干")
        if not row["stem"].strip():
            raise ValueError("题干不能为空")
        options = row.get("options") or []
        if not isinstance(options, list) or not all(
            isinstance(option, dict)
            and isinstance(option.get("key"), str)
            and isinstance(option.get("text"), str)
            for option in options
        ):
            raise ValueError("选项必须包含 key 和 text")
        if row.get("stem_group") and row.get("passage"):
            passages[row["stem_group"]] = row["passage"]
        rows.append(row)
    for row in rows:
        if not row.get("passage") and row.get("stem_group") in passages:
            row["passage"] = passages[row["stem_group"]]
    return rows


def prepare(source, output, count, seed):
    import pymupdf

    manifest, corpus, bank, paper_catalog = [], [], [], []
    output.mkdir(parents=True, exist_ok=True)
    papers = output / "papers"
    papers.mkdir(exist_ok=True)
    for path in sorted(source.rglob("*")):
        if path.name.startswith(".") or path.is_symlink() or not path.is_file():
            continue
        suffix = path.suffix.lower()
        if suffix not in IMAGES | {".pdf"}:
            continue
        relative = path.relative_to(source).as_posix()
        sidecar = path.with_suffix(".questions.jsonl")
        kind = ("exam" if suffix == ".pdf" and (EXAM.search(relative) or sidecar.is_file()
                                          or relative.startswith("IELTS/"))
                else "comic" if suffix in IMAGES or COMIC.search(relative) else "reading")
        entry = {"source": relative, "kind": kind, "issues": []}
        manifest.append(entry)
        try:
            if kind == "exam":
                questions = load_questions(sidecar) if sidecar.is_file() else []
                if not questions:
                    with pymupdf.open(path) as document:
                        questions, issues = split_booklet(document)
                        entry["issues"].extend(issues)
                        entry["pages"] = len(document)
                        if not questions and sum(len(page.get_text().strip()) for page in document) < 30 * len(document):
                            entry["issues"].append("疑似扫描件，待 OCR 后拆卷")
                else:
                    with pymupdf.open(path) as document:
                        entry["pages"] = len(document)
                entry["question_count"] = len(questions)
                entry["needs_review"] = sum(1 for row in questions if row.get("needs_review"))
                entry["papers"] = len({row.get("paper") or "" for row in questions}) if questions else 0
                sections, seen_paper = [], None
                for row in questions:
                    name = row.get("paper") or ""
                    if not name or name == seen_paper:
                        continue
                    sections.append({
                        "name": name,
                        "count": sum(1 for item in questions if (item.get("paper") or "") == name),
                        "anchor": f"paper-{len(sections) + 1}",
                    })
                    seen_paper = name
                entry["sections"] = sections
                if not questions:
                    entry["issues"].append("待拆卷和核对答案")
                entry["status"] = "partial" if questions and (entry["issues"] or entry["needs_review"]) else (
                    "ready" if questions else "needs_review"
                )
                paper_catalog.append(entry)
                if not questions:
                    continue
                for index, row in enumerate(questions, 1):
                    row.update(source=relative, id=question_id(relative, index))
                safe = re.sub(r"[^\w\u4e00-\u9fff]+", "-", path.stem).strip("-")[:48] or "paper"
                name = f"{safe}-{question_id(relative, 0)[:6]}.html"
                render(path.stem, questions, papers / name, path.as_uri())
                bank.extend(questions)
                entry["worksheet"] = f"papers/{name}"
            elif suffix == ".pdf":
                with pymupdf.open(path) as document:
                    for index, page in enumerate(document, 1):
                        text = page.get_text(sort=True).strip()
                        if re.search(r"[A-Za-z]{2,}", text):
                            corpus.append({"source": relative, "page": index, "kind": kind, "text": text})
                        else:
                            entry["issues"].append(f"第 {index} 页待 OCR 或文本核对")
            else:
                entry["issues"].append("图片已登记，待识别对白")
        except (OSError, ValueError, RuntimeError, TypeError) as exc:
            entry["issues"].append(str(exc))
    render_index(paper_catalog, output / "试卷库.html")
    eligible = [
        row for row in bank if not row.get("needs_review")
        and any(option["key"] == row.get("answer") for option in row.get("options") or [])
    ]
    practice = random.Random(seed).sample(eligible, min(count, len(eligible)))
    render("题库抽题练习", [
        dict(row, q_no=index) for index, row in enumerate(practice, 1)
    ], output / "practice.html")
    write_jsonl(output / "manifest.jsonl", manifest)
    write_jsonl(output / "corpus.jsonl", corpus)
    write_jsonl(output / "questions.jsonl", bank)
    write_jsonl(output / "papers.jsonl", paper_catalog)
    print(f"资料 {len(manifest)} 份，语料 {len(corpus)} 页，题库 {len(bank)} 题，练习 {len(practice)} 题")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="百度网盘本地同步或下载目录")
    parser.add_argument("output", type=Path, help="独立的私有输出目录")
    parser.add_argument("--count", type=int, default=10, help="随机抽题数")
    parser.add_argument("--seed", type=int, help="复现抽题结果")
    args = parser.parse_args()
    source, output = args.source.resolve(), args.output.resolve()
    if not source.is_dir() or source == output or source in output.parents or output in source.parents:
        parser.error("源目录须存在，且源目录和输出目录不得互相包含")
    if args.count < 1:
        parser.error("--count 须大于 0")
    prepare(source, output, args.count, args.seed)


if __name__ == "__main__":
    main()
