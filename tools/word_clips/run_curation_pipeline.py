#!/usr/bin/env python3
"""Bob/Volka curation pipeline gate: select before download/upload.

Stages:
  goals     — ensure curation_goals.json exists (grill-me/teach output)
  curate    — run curate_bob_volka_sets.py → reco50 + corpus100
  notes     — for local selected videos with EN srt: video_notes_transcript_to_seeds
  seeds     — index_oss_samples / srt batch for selected local files only
  download  — ingest_youtube_en_srt (requires --allow-download)
  upload    — upload_samples_oss (requires --allow-upload)

Example:
  python tools/word_clips/run_curation_pipeline.py --stages goals,curate
  python tools/word_clips/run_curation_pipeline.py --stages download --allow-download \\
    --proxy http://127.0.0.1:7890
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

_TOOLS = Path(__file__).resolve().parent
_TMP = _TOOLS / "tmp"
_DATA = _TOOLS / "data"
_GOALS_TMP = _TMP / "curation_goals.json"
_GOALS_DATA = _DATA / "curation_goals.json"
_RECO = _TMP / "yt_en_srt_whitelist_reco50.json"
_CORPUS = _TMP / "yt_en_srt_whitelist_corpus100.json"
_CACHE = _TOOLS / "cache" / "samples"
_VENV_PY = _TOOLS / ".venv" / "bin" / "python"
_REPO = _TOOLS.parents[1]


def _goals_path() -> Path:
    if _GOALS_TMP.is_file():
        return _GOALS_TMP
    if _GOALS_DATA.is_file():
        return _GOALS_DATA
    return _GOALS_TMP


def _py() -> str:
    return str(_VENV_PY if _VENV_PY.is_file() else sys.executable)


def _run(cmd: list[str]) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True, cwd=str(_REPO))


def stage_goals() -> None:
    _TMP.mkdir(parents=True, exist_ok=True)
    path = _goals_path()
    if path.is_file():
        if path != _GOALS_TMP:
            _GOALS_TMP.write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
        goals = json.loads(_GOALS_TMP.read_text(encoding="utf-8"))
        print(
            f"goals ok ({path.name}): reco={goals.get('targets', {}).get('reco_n')} "
            f"corpus={goals.get('targets', {}).get('corpus_n')}"
        )
        return
    raise SystemExit(
        f"missing {_GOALS_DATA} (and {_GOALS_TMP})\n"
        "Run /grill-me then /teach for 推荐栏+语料目标，写入该文件；"
        "见 docs/skills/WORD_CLIP_CURATION_PIPELINE.md。"
    )


def stage_curate() -> None:
    stage_goals()
    goals = json.loads(_goals_path().read_text(encoding="utf-8"))
    t = goals.get("targets") or {}
    cmd = [
        _py(),
        str(_TOOLS / "curate_bob_volka_sets.py"),
        "--reco-bob",
        str(int(t.get("reco_bob", 30))),
        "--reco-volka",
        str(int(t.get("reco_volka", 20))),
        "--corpus-bob",
        str(int(t.get("corpus_bob", 60))),
        "--corpus-volka",
        str(int(t.get("corpus_volka", 40))),
    ]
    _run(cmd)
    if not _RECO.is_file() or not _CORPUS.is_file():
        raise SystemExit("curate did not write reco50/corpus100 whitelists")
    reco = json.loads(_RECO.read_text(encoding="utf-8"))
    corpus = json.loads(_CORPUS.read_text(encoding="utf-8"))
    print(f"curate done reco={len(reco)} corpus={len(corpus)}")


def _selected_local_pairs(whitelist: Path) -> list[tuple[str, str, Path, Path]]:
    rows = json.loads(whitelist.read_text(encoding="utf-8"))
    out: list[tuple[str, str, Path, Path]] = []
    for r in rows:
        ch = str(r["channel"])
        vid = str(r["id"])
        folder = "bob" if ch.startswith("bob") else ch
        mp4 = _CACHE / folder / f"{vid}.mp4"
        srt = _CACHE / folder / f"{vid}.en.srt"
        if not srt.is_file():
            # accept en-US.srt
            alts = list((_CACHE / folder).glob(f"{vid}.en*.srt"))
            srt = alts[0] if alts else srt
        if mp4.is_file() and srt.is_file() and srt.stat().st_size > 40:
            out.append((folder, vid, mp4, srt))
    return out


def stage_notes() -> None:
    if not _CORPUS.is_file():
        raise SystemExit("run --stages curate first")
    pairs = _selected_local_pairs(_CORPUS)
    notes_dir = _TMP / "video_notes_selected"
    notes_dir.mkdir(parents=True, exist_ok=True)
    n = 0
    for folder, vid, _mp4, srt in pairs:
        # Minimal transcript.json from srt for video_notes_transcript_to_seeds
        cues = _srt_to_segments(srt)
        transcript = {
            "id": vid,
            "title": vid,
            "language": "en",
            "segments": cues,
        }
        tpath = notes_dir / f"{vid}.transcript.json"
        tpath.write_text(json.dumps(transcript, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        out_srt = notes_dir / f"{vid}.en.srt"
        out_jsonl = notes_dir / f"{vid}.seeds.jsonl"
        _run(
            [
                _py(),
                str(_TOOLS / "video_notes_transcript_to_seeds.py"),
                "--transcript",
                str(tpath),
                "--srt-out",
                str(out_srt),
                "-o",
                str(out_jsonl),
                "--video-id",
                f"{folder}_{vid}",
                "--video-title",
                vid,
                "--video-url",
                f"misc/word_clips/samples/{folder}/{vid}.mp4",
                "--license-status",
                "cleared",
                "--source-type",
                "sample_film",
            ]
        )
        n += 1
    print(f"notes/seeds drafts for {n} local selected videos → {notes_dir}")


def _srt_to_segments(srt: Path) -> list[dict]:
    import re

    text = srt.read_text(encoding="utf-8", errors="replace")
    blocks = re.split(r"\n\s*\n", text.strip())
    segs: list[dict] = []
    for block in blocks:
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 2:
            continue
        # find time line
        time_i = 0
        for i, ln in enumerate(lines):
            if "-->" in ln:
                time_i = i
                break
        else:
            continue
        m = re.match(
            r"(?:(\d+):)?(\d+):(\d+)[,.](\d+)\s*-->\s*(?:(\d+):)?(\d+):(\d+)[,.](\d+)",
            lines[time_i],
        )
        if not m:
            continue
        def to_s(h, mi, s, ms):
            return int(h or 0) * 3600 + int(mi) * 60 + int(s) + int(ms) / 1000.0

        start = to_s(m.group(1), m.group(2), m.group(3), m.group(4))
        end = to_s(m.group(5), m.group(6), m.group(7), m.group(8))
        body = " ".join(lines[time_i + 1 :]).strip()
        if body:
            segs.append({"start": start, "end": end, "text": body})
    return segs


def stage_seeds() -> None:
    if not _CORPUS.is_file():
        raise SystemExit("run --stages curate first")
    pairs = _selected_local_pairs(_CORPUS)
    if not pairs:
        print("no local selected mp4+srt yet; run download for whitelist gaps first")
        return
    out = _TOOLS / "cache" / "oss_sample_seeds_selected.jsonl"
    # Prefer indexing only selected folders via a temp mirror of symlinks? Simpler: index whole cache then filter.
    full = _TOOLS / "cache" / "oss_sample_seeds.jsonl"
    _run(
        [
            _py(),
            str(_TOOLS / "index_oss_samples.py"),
            "--dir",
            str(_CACHE),
            "--url-prefix",
            "misc/word_clips/samples",
            "--cleared-channels",
            "bob,volka",
            "--license-status",
            "pending_rights",
            "--source-type",
            "sample_film",
            "-o",
            str(full),
        ]
    )
    kept = 0
    with full.open(encoding="utf-8") as fh, out.open("w", encoding="utf-8") as oh:
        for line in fh:
            if not line.strip():
                continue
            row = json.loads(line)
            url = str(row.get("video_url") or row.get("media_url") or "")
            ok = False
            for folder, vid0, *_ in pairs:
                if f"/{folder}/{vid0}." in url or f"/{folder}/{vid0}/" in url:
                    ok = True
                    break
            if ok:
                row["license_status"] = "cleared"
                oh.write(json.dumps(row, ensure_ascii=False) + "\n")
                kept += 1
    print(f"selected seeds → {out} lines≈{kept} (from full index filter)")


def stage_download(args: argparse.Namespace) -> None:
    if not args.allow_download:
        raise SystemExit("download gated: pass --allow-download after curate whitelist is approved")
    if not _CORPUS.is_file():
        raise SystemExit("missing corpus100 whitelist; run --stages curate")
    cmd = [
        _py(),
        str(_TOOLS / "ingest_youtube_en_srt.py"),
        "--whitelist",
        str(_CORPUS),
        "--channels",
        "bob,volka",
        "--per-channel",
        "100",
        "--include-auto",
        "--cache",
        str(_TOOLS / "cache"),
        "--manifest",
        str(_TMP / "ingest_corpus100_manifest.jsonl"),
    ]
    if args.proxy:
        cmd += ["--proxy", args.proxy]
    if args.cookies:
        cmd += ["--cookies", str(args.cookies)]
    _run(cmd)


def stage_upload(args: argparse.Namespace) -> None:
    if not args.allow_upload:
        raise SystemExit("upload gated: pass --allow-upload after selected media is local")
    if not _CORPUS.is_file():
        raise SystemExit("missing corpus100 whitelist")
    # Upload only selected ids: build temp tree of copies/symlinks
    staging = _TMP / "upload_staging"
    if staging.exists():
        import shutil

        shutil.rmtree(staging)
    for folder, vid, mp4, srt in _selected_local_pairs(_CORPUS):
        dest = staging / folder
        dest.mkdir(parents=True, exist_ok=True)
        for src in (mp4, srt):
            target = dest / src.name
            if not target.exists():
                target.symlink_to(src.resolve())
    if not any(staging.rglob("*.mp4")):
        raise SystemExit("no local selected media to upload")
    cmd = [
        _py(),
        str(_TOOLS / "upload_samples_oss.py"),
        "--local",
        str(staging),
        "--skip-existing",
    ]
    _run(cmd)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--stages",
        default="goals,curate",
        help="Comma list: goals,curate,notes,seeds,download,upload",
    )
    ap.add_argument("--allow-download", action="store_true")
    ap.add_argument("--allow-upload", action="store_true")
    ap.add_argument("--proxy", default="")
    ap.add_argument("--cookies", type=Path, default=None)
    args = ap.parse_args(argv)

    stages = [s.strip() for s in args.stages.split(",") if s.strip()]
    dispatch = {
        "goals": stage_goals,
        "curate": stage_curate,
        "notes": stage_notes,
        "seeds": stage_seeds,
        "download": lambda: stage_download(args),
        "upload": lambda: stage_upload(args),
    }
    for name in stages:
        if name not in dispatch:
            raise SystemExit(f"unknown stage: {name}")
        print(f"=== stage {name} ===", flush=True)
        dispatch[name]()
    print("pipeline stages done:", ",".join(stages))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
