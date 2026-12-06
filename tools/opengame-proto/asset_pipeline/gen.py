"""按 spec.json 批量出图，落到 staging 目录，尺寸/透明底自动规整。

用法：
    # 先看会发什么（不花钱）
    python gen.py --dry-run

    # 出一张验证链路
    python gen.py --only wg-pet-sparkFrog

    # 全量出到 staging（默认 generated/，不会覆盖正式素材）
    python gen.py --all --workers 2

    # 出到指定目录
    python gen.py --only wg-td-bg,wg-mob-boss --out generated/batch1

    # 只导出提示词，交给别的模型/手工用
    python gen.py --export-prompts prompts.md

密钥读取顺序：环境变量 ARK_API_KEY → ../../services/api/.env 里的 ARK_API_KEY。
模型可用 --model / ARK_IMAGE_MODEL 覆盖。
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import postprocess

ROOT = Path(__file__).resolve().parent
DEFAULT_OUT = ROOT / "generated"
ENV_FILE = ROOT.parents[2] / "services" / "api" / ".env"
DEFAULT_BASE = "https://ark.cn-beijing.volces.com/api/v3"
DEFAULT_MODEL = "doubao-seedream-5-0-flash-260915"


def load_spec() -> dict:
    return json.loads((ROOT / "spec.json").read_text("utf-8"))


def read_key() -> str:
    key = os.environ.get("ARK_API_KEY", "").strip()
    if key:
        return key
    if ENV_FILE.exists():
        for line in ENV_FILE.read_text("utf-8").splitlines():
            if line.startswith("ARK_API_KEY="):
                return line.split("=", 1)[1].strip()
    return ""


def build_prompt(spec: dict, asset: dict) -> str:
    suffix = asset.get("suffix") or (
        spec["sprite_suffix"] if asset["transparent"] else spec["background_suffix"]
    )
    return f"{spec['style_prefix']}{asset['prompt']}{suffix}"


def request_image(base: str, key: str, model: str, prompt: str, size: str,
                  seed: int | None, timeout: float = 180.0) -> bytes:
    body = {
        "model": model,
        "prompt": prompt,
        "size": size,
        "response_format": "url",
        "watermark": False,
    }
    if seed is not None:
        body["seed"] = seed
    req = urllib.request.Request(
        f"{base.rstrip('/')}/images/generations",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {key}"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    data = payload.get("data") or []
    if not data or not data[0].get("url"):
        raise RuntimeError(f"响应里没有图片 url: {json.dumps(payload)[:400]}")
    with urllib.request.urlopen(data[0]["url"], timeout=timeout) as img:
        return img.read()


def generate_one(asset: dict, spec: dict, args, key: str) -> dict:
    name, file = asset["file"], asset["file"]
    out = Path(args.out) / file
    if out.exists() and not args.force:
        return {"file": name, "status": "skipped(exists)"}
    prompt = build_prompt(spec, asset)
    size = args.size or f"{asset['width']}x{asset['height']}"
    started = time.time()
    try:
        raw = None
        for candidate in (size, "2K"):
            try:
                raw = request_image(args.base, key, args.model, prompt, candidate, args.seed)
                size = candidate
                break
            except urllib.error.HTTPError as exc:
                detail = exc.read().decode("utf-8", "ignore")[:200]
                if candidate == "2K":
                    raise RuntimeError(f"HTTP {exc.code}: {detail}") from exc
        postprocess.process(raw, out, asset["width"], asset["height"],
                            asset["transparent"], asset.get("fill", postprocess.SPRITE_FILL))
        return {
            "file": name,
            "status": "ok",
            "size": size,
            "seconds": round(time.time() - started, 1),
            "prompt": prompt,
        }
    except Exception as exc:  # noqa: BLE001 - 单张失败不中断整批
        return {"file": name, "status": "failed", "error": str(exc)[:400]}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", help="逗号分隔的文件名，可省略 .png")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--category", help="按 category 过滤：pet/mob/background/ui/decoration")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--size", help="强制请求尺寸，如 2K 或 1440x2560")
    ap.add_argument("--model", default=os.environ.get("ARK_IMAGE_MODEL", DEFAULT_MODEL))
    ap.add_argument("--base", default=os.environ.get("ARK_BASE_URL", DEFAULT_BASE))
    ap.add_argument("--seed", type=int)
    ap.add_argument("--workers", type=int, default=2)
    ap.add_argument("--force", action="store_true", help="覆盖 staging 里已存在的文件")
    ap.add_argument("--dry-run", action="store_true", help="只打印将执行的请求")
    ap.add_argument("--export-prompts", metavar="FILE", help="导出全部提示词到 Markdown")
    args = ap.parse_args()

    spec = load_spec()
    assets = spec["assets"]

    if args.export_prompts:
        lines = [f"# {spec['project']} 出图提示词", ""]
        lines.append(f"负面提示词（所有条目共用）：{spec['negative']}")
        lines.append("")
        for a in assets:
            lines.append(f"## `{a['file']}` — {a['role']}")
            lines.append(f"- 尺寸 {a['width']}×{a['height']}，"
                         f"{'透明底' if a['transparent'] else '不透明背景'}")
            lines.append(f"- 提示词：`{build_prompt(spec, a)}`")
            lines.append("")
        Path(args.export_prompts).write_text("\n".join(lines), "utf-8")
        print(f"已导出 {args.export_prompts}")
        return 0

    if args.only:
        wanted = {n if n.endswith(".png") else f"{n}.png" for n in args.only.split(",")}
        assets = [a for a in assets if a["file"] in wanted]
        missing = wanted - {a["file"] for a in assets}
        if missing:
            print(f"spec 里没有：{', '.join(sorted(missing))}", file=sys.stderr)
            return 2
    elif args.category:
        assets = [a for a in assets if a["category"] == args.category]
    elif not args.all and not args.dry_run:
        print("要么 --all，要么 --only a,b，要么 --category pet。先 --dry-run 看看。")
        return 2

    if args.dry_run:
        print(f"模型 {args.model} → 输出目录 {args.out}\n")
        for a in assets:
            print(f"- {a['file']:26} {a['width']}×{a['height']:<5} "
                  f"{'透明' if a['transparent'] else '背景'}")
            print(f"  {build_prompt(spec, a)[:140]}…")
        print(f"\n共 {len(assets)} 张。")
        return 0

    key = read_key()
    if not key:
        print("没有 ARK_API_KEY：在环境变量或 services/api/.env 里配一个，"
              "或者用 --export-prompts 导出提示词走别的渠道。", file=sys.stderr)
        return 2

    Path(args.out).mkdir(parents=True, exist_ok=True)
    results: list[dict] = []
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futures = [pool.submit(generate_one, a, spec, args, key) for a in assets]
        for fut in futures:
            r = fut.result()
            results.append(r)
            print(f"[{r['status']:16}] {r['file']} {r.get('seconds', '')} "
                  f"{r.get('error', '')}")

    log = Path(args.out) / "_generation_log.json"
    history = json.loads(log.read_text("utf-8")) if log.exists() else []
    history.append({"at": time.strftime("%Y-%m-%d %H:%M:%S"), "model": args.model,
                    "results": results})
    log.write_text(json.dumps(history, ensure_ascii=False, indent=2), "utf-8")

    failed = [r for r in results if r["status"] == "failed"]
    print(f"\n成功 {len(results) - len(failed)} / 失败 {len(failed)}，日志 {log}")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
