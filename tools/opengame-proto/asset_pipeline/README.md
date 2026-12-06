# 塔塔守卫森林 · 素材流水线

按 `spec.json` 批量出图，自动规整成游戏契约的尺寸和透明底，先进 staging 再手工升级，避免覆盖已认可的素材。

## 目录

```
asset_pipeline/
├── spec.json          # 唯一的素材清单：文件名、尺寸、透明底、提示词
├── gen.py             # 调 Seedream 批量出图 → staging
├── postprocess.py     # 贴边去底、裁边、等比缩放、居中合成
├── validate.py        # 校验文件名/尺寸/alpha；--promote 通过后复制到正式目录
└── generated/         # staging，默认落这里，可整目录删
```

正式素材目录：`../forest-vite/public/assets/`（Vite 版原型加载的就是这里）。

## 用法

统一用 `services/api/.venv` 里的 Python，它已经装了 Pillow：

```bash
cd tools/opengame-proto/asset_pipeline
PY=~/程序/acquireEnglish/services/api/.venv/bin/python

$PY gen.py --dry-run                       # 看会发哪些请求，不花钱
$PY gen.py --only wg-mob-boss              # 出一张
$PY gen.py --category pet --workers 2      # 按分类批量
$PY gen.py --all --workers 2               # 全量 17 张
$PY gen.py --seed 12345 --only wg-td-bg    # 固定种子复现

$PY validate.py generated                  # 校验 staging
$PY validate.py --promote generated        # 校验通过后复制到正式目录
$PY gen.py --export-prompts prompts.md     # 只导出提示词，走别的渠道
```

密钥：优先读环境变量 `ARK_API_KEY`，否则读 `services/api/.env`。模型默认
`doubao-seedream-5-0-flash-260915`，可用 `--model` 或 `ARK_IMAGE_MODEL` 覆盖。

## 三条硬规则

1. **提示词只写在 `spec.json` 里**。要改画风改 `style_prefix`，改单个角色改 `assets[].prompt`，别在脚本里硬编码。
2. **不在 staging 之外生成**。`--out` 指到正式目录等于绕过校验，别这么干。
3. **UI 不进 PNG 清单**。按钮、血条、答案块、星级全用代码画（JSON 或 Canvas 九宫格），只有角色、怪物、背景、图标走生图。改主题色时改一个配置，不用重出一批图。

## 尺寸契约

| 类型 | 尺寸 | 底 |
|---|---|---|
| 背景 | 1080×1920 | 不透明 |
| 萌宠 / 首领 | 512×512 | 透明 |
| 小怪 | 256×256 | 透明 |
| UI 图标 | 128×128 | 透明 |
| 装饰（门/底座） | 512×512 / 320×200 | 透明 |

`postprocess.py` 会把主体缩到画布 88% 并居中，边缘只删“与四边连通的同色区域”，角色内部的浅色细节不会被误挖。
裁边按 alpha 阈值（>24）进行，跳过残留柔光；单条资产可用 `fill` 覆盖占比（图标统一 0.95）。

条目可选字段：

- `suffix`：覆盖默认后缀。图标写“单件物件、无人物”，道具写“纯道具、无生物”，否则模型会照默认的“全身立绘”画人。
- `fill`：主体占画布比例，0–1，默认 0.88。

## 在 Cursor 里接生成能力

当前可用的两条路，按是否需要 GPU 选：

**A. 云端（本机无需 GPU，仓库已在用）**：`gen.py` 走火山方舟 Seedream，密钥沿用 `services/api/.env` 的 `ARK_API_KEY`。适合角色、怪物、背景这类“要好看”的资产。

**B. 本地 ComfyUI（需要 GPU，5060Ti 那台机器）**：装 `comfyui-mcp`，MCP 配置片段：

```json
{
  "mcpServers": {
    "comfyui": {
      "command": "npx",
      "args": ["-y", "comfyui-mcp"],
      "env": { "COMFYUI_URL": "http://127.0.0.1:8188" }
    }
  }
}
```

本地这条的价值是**一致性与可控性**：用同一角色 LoRA + 固定 seed + ControlNet 锁姿势，批量出“同一只蛙的 5 个动作”，云端生图很难保证这一点。技能特效类（火、冰、爆炸）用 ComfyUI 工作流或 `Pixelbolt` 的 recipe 更稳，因为可复现。

**C. 免费 CC0 兜底**：Kenney（UI Pack、Tiny 系列）、Pixel Frog（Tiny Swords）、16×16 Dungeon Tileset II。先拼可玩版本验证玩法，再逐张换皮。

## 新增一张素材

1. 往 `spec.json` 的 `assets` 里加一条：`file / category / role / width / height / transparent / prompt`。
2. `$PY gen.py --dry-run --only 新文件名` 确认提示词。
3. 出图 → `validate.py generated` → `--promote`。

代码侧按文件名加载，缺文件自动回退旧图，所以加新资产不会打断现有渲染。
