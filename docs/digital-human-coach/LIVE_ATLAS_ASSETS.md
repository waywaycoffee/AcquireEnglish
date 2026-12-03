# 真人表情 atlas（无 LiveTalking）

伴读 / 引导课 / 口语外教舞台优先使用本地 **真人 3×3 WebP atlas**，与卡通共用 `CartoonCoachSprite` 单元格映射，不依赖 LiveTalking / wav2lip。

## 命名

| 资源 | 路径 |
|------|------|
| 肖像（挑选器） | `assets/img/digital_human/{id}.webp` |
| 真人动作包 | `assets/img/digital_human/{id}-live.webp` |
| 卡通兜底 | `assets/img/digital_human/{id}-cartoon.webp` |

分辨率建议：单格 ≥ 256px（默认生成 300×300，整图 900×900）。

## 单元格（与卡通一致）

| 索引 | 含义 |
|------|------|
| 0–4 | 口型：closed / open / wide / rounded / teeth(playful) |
| 5 | idle 眨眼 |
| 6 | listening |
| 7 | thinking |
| 8 | encouraging |

`CoachMotion.celebrating` → cell 4；说话中由 `CoachAnimationTimeline` 驱动 1/2/3。

## App 解析顺序

`DigitalHumanPersona.motionAtlasPath`：

1. `hasLiveAtlas` → `{id}-live.webp`
2. else `hasCartoonAtlas` → `{id}-cartoon.webp`
3. else `null` → 静止肖像 `assetPath`

设置项仍叫 `cartoonDigitalHuman`（历史兼容）：开启时使用 `motionAtlasPath`，关闭时仅肖像。

## 生成

本机（CPU）或 5060 Ti：

```bash
# deps: pillow opencv-python-headless numpy
apps/mobile/design/.venv/bin/python \
  tools/digital_human_coach/scripts/generate_live_atlases.py
```

默认从肖像做参数形变，并**仅在嘴/眼区域**借用 `{id}-cartoon.webp` 的 Farneback 光流（全脸光流曾造成融化与眨眼黑影）。眨眼格只用眼睑形变，不再压暗。可选 `--frames-dir/{id}/{cell}.png` 注入 LivePortrait/MuseTalk 静帧导出以提升真实度。

Harmony 镜像目录会一并写入 `apps/mobile_harmony/assets/img/digital_human/`。
