"""校验某目录下的素材是否符合 spec.json 的文件名 / 尺寸 / 透明底契约。

    python validate.py                        # 校验正式目录
    python validate.py generated              # 校验 staging
    python validate.py --promote generated    # 校验通过后复制到正式目录

退出码 0 = 全过；1 = 有缺失或不达标。
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent


def check_one(path: Path, asset: dict) -> list[str]:
    errs: list[str] = []
    try:
        with Image.open(path) as im:
            if im.size != (asset["width"], asset["height"]):
                errs.append(f"尺寸 {im.width}×{im.height} ≠ {asset['width']}×{asset['height']}")
            mode = im.mode
            has_alpha = mode in ("RGBA", "LA") or "transparency" in im.info
        if asset["transparent"] and not has_alpha:
            errs.append(f"缺少透明通道（mode={mode}）")
        if asset["transparent"] and has_alpha:
            with Image.open(path) as im:
                alpha = im.convert("RGBA").getchannel("A")
                lo, _ = alpha.getextrema()
                if lo > 250:
                    errs.append("透明底但 alpha 全不透明，可能没抠干净")
    except FileNotFoundError:
        errs.append("文件不存在")
    except Exception as exc:  # noqa: BLE001
        errs.append(f"无法读取：{exc}")
    return errs


def main() -> int:
    spec = json.loads((ROOT / "spec.json").read_text("utf-8"))
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", nargs="?", default=str(ROOT / spec["target_dir"]))
    ap.add_argument("--promote", metavar="SRC", help="校验 SRC 通过后复制到 dir")
    ap.add_argument("--only", help="只校验逗号分隔的若干文件")
    args = ap.parse_args()

    check_dir = Path(args.promote) if args.promote else Path(args.dir)
    if not check_dir.is_absolute():
        check_dir = (ROOT / check_dir).resolve()
    if not check_dir.exists():
        print(f"目录不存在：{check_dir}", file=sys.stderr)
        return 2

    assets = spec["assets"]
    if args.only:
        wanted = {n if n.endswith(".png") else f"{n}.png" for n in args.only.split(",")}
        assets = [a for a in assets if a["file"] in wanted]

    bad = 0
    print(f"{'文件':30} {'状态':8} 说明")
    print("-" * 78)
    for a in assets:
        errs = check_one(check_dir / a["file"], a)
        if errs:
            bad += 1
            print(f"{a['file']:30} {'FAIL':8} {'; '.join(errs)}")
        else:
            print(f"{a['file']:30} {'OK':8} {a['width']}×{a['height']}"
                  f"{' 透明' if a['transparent'] else ''}")

    print("-" * 78)
    print(f"{len(assets) - bad}/{len(assets)} 通过")
    if bad:
        return 1

    if args.promote:
        target = Path(args.dir)
        if not target.is_absolute():
            target = (ROOT / target).resolve()
        target.mkdir(parents=True, exist_ok=True)
        for a in assets:
            src = check_dir / a["file"]
            if src.exists():
                shutil.copy2(src, target / a["file"])
        print(f"已复制 {len(assets)} 张到 {target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
