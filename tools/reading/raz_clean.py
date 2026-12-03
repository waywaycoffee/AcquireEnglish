# -*- coding: utf-8 -*-
"""RAZ 清单清洗 v4。

v4 变更（2026-12-04 用户确认）：
- 含「无点读 / 非点读 / 无音频」的文件**仍然入库**，音频走 TTS，标记 audio_source=tts。
- 去重时优先保留点读版（pdf_embedded），其次按体积。
- 标题清洗额外剥离 `_clr_ds`、`清晰`、`清晰版` 等噪声。
"""
from __future__ import annotations

import asyncio
import csv
import json
import re
import sys
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, "/opt/acquireenglish/services/api")

from app.services.openlist_client import OpenListClient

ROOT = "/ae-u44-baidu/分级阅读/RAZ_PDF点读版"
OUT = Path("/tmp/raz_out")

NO_TTS_TOKENS = ("无点读", "非点读", "无音频")
AUX_SUFFIXES = ("_wksh", "_lp", "_lblp", "_ws")
LEVEL_RE = re.compile(r"^([A-Za-z]{1,2})\s*[._]")


def norm_level(name: str) -> str | None:
    m = LEVEL_RE.match(name.strip())
    return m.group(1).upper() if m else None


def clean_title(name: str) -> tuple[str, list[str]]:
    flags: list[str] = []
    t = re.sub(r"\.pdf$", "", name, flags=re.I).strip()
    if "定级" in t:
        flags.append("leveling")
    t = re.sub(r"定级\s*\d+[._]?\s*", "", t)
    t = re.sub(r"^\s*\d{1,4}\s*[\s._、-]*", "", t)
    t = re.sub(r"^[A-Za-z]{1,2}\d{1,3}\s*-\s*", "", t)
    t = re.sub(r"^Level\s+[A-Za-z]{1,2}\s*", "", t, flags=re.I)
    t = re.sub(r"^raz[_-]", "", t, flags=re.I)
    t = re.sub(r"^[a-z]{2,4}\d{1,3}[_]", "", t, flags=re.I)
    t = re.sub(r"(无点读|非点读|无音频)", "", t)
    t = re.sub(r"清晰版?", "", t)
    if re.search(r"_(clr|color)$", t, flags=re.I):
        flags.append("color_edition")
    t = re.sub(r"[_\s]*(clr|color)([_\s]*(ds|dc|f|nf))*$", "", t, flags=re.I)
    t = re.sub(r"[_\s]*(ds|dc|cqld|dcld)$", "", t, flags=re.I)
    t = re.sub(r"_(clr|color|f|nf)$", "", t, flags=re.I)
    t = re.sub(r"[_]+", " ", t)
    t = re.sub(r"\s+", " ", t).strip(" .-_'’")
    return t, flags


def title_readable(t: str) -> tuple[str, list[str]]:
    flags: list[str] = []
    if " " not in t and t.isalpha() and t.islower() and len(t) >= 4:
        flags.append("title_needs_pdf")
        return t[:1].upper() + t[1:], flags
    if t.isupper() or t.islower():
        return " ".join(w[:1].upper() + w[1:] for w in t.split()), flags
    return t, flags


def slugify(title: str) -> str:
    s = re.sub(r"['’]", "", title.lower())
    s = re.sub(r"[^a-z0-9]+", "-", s)
    return s.strip("-")[:60] or "untitled"


def key_of(title: str) -> str:
    return re.sub(r"[^a-z0-9]", "", title.lower())


def near_dup(a: str, b: str) -> bool:
    return bool(a and b) and SequenceMatcher(None, a, b).ratio() >= 0.94


async def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    client = OpenListClient()
    top = await client.fs_list_all(ROOT)
    level_dirs = [(norm_level(str(r.get("name"))), str(r.get("name")))
                  for r in top if r.get("is_dir") and norm_level(str(r.get("name")))]

    inventory: list[dict] = []
    candidates: list[dict] = []
    aux: list[dict] = []

    for lv, dirname in sorted(level_dirs, key=lambda x: (len(x[0]), x[0])):
        for r in await client.fs_list_all(f"{ROOT}/{dirname}"):
            name = str(r.get("name") or "")
            if r.get("is_dir"):
                aux.append({"level": lv, "kind": "dir", "filename": name, "rel": f"{dirname}/{name}"})
                continue
            lower = name.lower()
            rec = {"level": lv, "filename": name, "rel": f"{dirname}/{name}",
                   "size": int(r.get("size") or 0)}
            if not lower.endswith(".pdf"):
                rec["decision"] = "skip_non_pdf"
                inventory.append(rec)
                continue
            if any(s in lower.rsplit(".", 1)[0] for s in AUX_SUFFIXES):
                rec["decision"] = "aux_file"
                aux.append({**rec, "kind": "file"})
                inventory.append(rec)
                continue
            audio_source = "tts" if any(tok in name for tok in NO_TTS_TOKENS) else "pdf_embedded"
            title, flags = clean_title(name)
            if not title:
                rec["decision"] = "skip_empty_title"
                inventory.append(rec)
                continue
            title, more = title_readable(title)
            extra = ["no_tts_source"] if audio_source == "tts" else []
            rec.update({"title": title, "audio_source": audio_source,
                        "flags": flags + more + extra, "decision": "candidate",
                        "key": key_of(title)})
            candidates.append(rec)
            inventory.append(rec)

    by_level: dict[str, list[dict]] = defaultdict(list)
    for c in candidates:
        by_level[c["level"]].append(c)

    kept: list[dict] = []
    dups: list[dict] = []
    for lv, rows in by_level.items():
        rows.sort(key=lambda x: (x["audio_source"] != "pdf_embedded", -x["size"], x["filename"]))
        chosen: list[dict] = []
        for row in rows:
            match = None
            for k in chosen:
                if k["key"] == row["key"] or near_dup(k["key"], row["key"]):
                    match = k
                    break
            if match:
                match.setdefault("merged", []).append(row["filename"])
                row["decision"] = "skip_dup"
                dups.append(row)
            else:
                chosen.append(row)
        kept.extend(chosen)

    cross: dict[str, set[str]] = defaultdict(set)
    for k in kept:
        cross[k["key"]].add(k["level"])

    counter: Counter = Counter()
    final: list[dict] = []
    for k in kept:
        base = f"raz-{k['level'].lower()}-{slugify(k['title'])}"
        counter[base] += 1
        book_id = base if counter[base] == 1 else f"{base}-{counter[base]}"
        flags = list(k["flags"])
        if len(cross[k["key"]]) > 1:
            flags.append("cross_level_dup")
        if k.get("merged"):
            flags.append("merged_similar")
        final.append({
            "book_id": book_id, "level": k["level"], "title": k["title"],
            "slug": slugify(k["title"]), "audio_source": k["audio_source"],
            "source_rel": k["rel"], "source_path": f"{ROOT}/{k['rel']}",
            "size_kb": round(k["size"] / 1024),
            "flags": ",".join(sorted(set(flags))),
            "merged_from": ";".join(k.get("merged", [])),
        })

    final.sort(key=lambda x: (len(x["level"]), x["level"], x["title"].lower()))

    with (OUT / "raz_manifest.csv").open("w", newline="", encoding="utf-8-sig") as fh:
        DictWriter = csv.DictWriter(fh, fieldnames=list(final[0].keys()))
        DictWriter.writeheader()
        DictWriter.writerows(final)
    (OUT / "raz_manifest.json").write_text(json.dumps(final, ensure_ascii=False, indent=1), encoding="utf-8")
    (OUT / "raz_inventory.json").write_text(json.dumps(inventory, ensure_ascii=False, indent=1), encoding="utf-8")
    (OUT / "raz_aux.json").write_text(json.dumps(aux, ensure_ascii=False, indent=1), encoding="utf-8")

    per_level = Counter(x["level"] for x in final)
    per_level_tts = Counter(x["level"] for x in final if x["audio_source"] == "tts")
    summary = {
        "books": len(final),
        "audio_embedded": sum(1 for x in final if x["audio_source"] == "pdf_embedded"),
        "audio_tts": sum(1 for x in final if x["audio_source"] == "tts"),
        "dup_removed": len(dups),
        "aux": len(aux),
        "cross_level_dup": sum(1 for x in final if "cross_level_dup" in x["flags"]),
        "needs_pdf_title": sum(1 for x in final if "title_needs_pdf" in x["flags"]),
        "per_level": dict(sorted(per_level.items(), key=lambda kv: (len(kv[0]), kv[0]))),
        "per_level_tts": dict(sorted(per_level_tts.items(), key=lambda kv: (len(kv[0]), kv[0]))),
        "total_size_mb": round(sum(x["size_kb"] for x in final) / 1024, 1),
    }
    (OUT / "raz_summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    asyncio.run(main())
