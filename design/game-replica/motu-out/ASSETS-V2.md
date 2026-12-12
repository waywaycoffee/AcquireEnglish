# 魔触素材包 v2（2026-12-12 生成）

风格模型：`J190丨Q版·塔塔冒险队·UI`，权重 0.9，统一 1 张/次、原图尺寸免费下载。
本轮共出 **37 张**成品（另有 12-07/12-08 的 20 张在 `pack/`，两批合计 57 张）。

目录：

- `ui/` 21 张：面板、按钮、图标、弹珠机本体、4 张竖屏背景
- `anim/` 12 张：横排 sprite sheet（每组帧数见下表，合计 63 帧）
- `screen/` 4 张：整屏界面效果图（战斗/配装/首领/结算）
- `manifest.json`：文件名、尺寸、体积、帧数清单
- `overview-v2.png`：37 张总览
- `pack/` + `pack.md`：上一批 20 张（9 路径背景、6 角色、5 横版场景）

## ui/（21）

| 文件 | 尺寸 | 用途 |
|---|---|---|
| panel-base | 1200×1200 | 大厅主面板底 |
| panel-dialog | 1200×1200 | 通用弹窗底 |
| panel-daily | 1200×1200 | 每日任务条 |
| btn-primary / btn-secondary | 1200×1200 | 主/次按钮底（文字代码画） |
| bar-reward | 1200×1200 | 奖励条幅 |
| icon-candy / marble / box / shard / shield | 1200 宽 | 五种资源图标 |
| icon-egg-element | 1200×669 | 五色属性蛋横排 |
| hud-top | 1200×900 | 顶部资源条 |
| panel-stagecard | 1200×900 | 关卡卡片（缩略图窗 + 星级凹槽） |
| panel-shop | 1200×900 | 商店柜台框 |
| panel-petcard | 1104×1472 | 宠物卡框（3:4） |
| pachinko-machine | 928×1664 | 弹珠机本体（9:16） |
| bg-hall / bg-pachinko / bg-pet-room / bg-map | 928×1664 | 大厅 / 弹珠台 / 宠物窝 / 关卡地图 |

## anim/（12 组，横排 sheet）

| 文件 | 帧数 | 触发 |
|---|---|---|
| anim-candy-fly | 4 | 击杀掉糖飞入 |
| anim-candy-burst | 5 | 糖入袋 |
| anim-marble-drop | 5 | 投弹珠下落 |
| anim-marble-hit | 4 | 弹珠命中奖励格 |
| anim-egg-appear | 5 | 抽到属性蛋 |
| anim-egg-hatch | 6 | 蛋孵化 |
| anim-pet-enter | 6 | 宠物登场 |
| anim-star-up | 6 | 升星 |
| anim-evolve | 8 | 进化 |
| anim-shield-on | 4 | 护盾生成 |
| anim-ult-charge | 5 | 首领战大招蓄力 |
| anim-result-stars | 5 | 结算三星 |

## screen/（4）

`ui-battle`、`ui-loadout`、`ui-boss`、`ui-result`：9:16 整屏效果图，图上文字是糊的属正常，落地时文字与控件全部由 Flutter 代码画，只取配色、布局比例、图标位置。

## 已知待处理

1. **透明底**：UI 散件靠模型自己出透明底，边缘偶有半透明脏边；要干净 alpha 得开「一键抠图」重导（按张另扣积分）。动画帧内自带深色林子背景，不是透明底。
2. **尺寸归一**：`btn-*` 本该 3:1、`bar-reward` 4:1，魔触没有超长比例，实出 1:1；落地用前要在代码里按九宫格拉伸或重新裁切。
3. **接入点**：App 现有游戏素材在 `apps/mobile/assets/word_guard/`，换图必须同名同尺寸；本批资产尚未接入代码。

## 帧切分（已完成）

12 组 sheet 已切成 `anim/<name>/f1.webp … fn.webp`，共 **60 帧**；同一动画内每帧尺寸一致，索引见 `anim/frames.json`。

| 动画 | 帧数 | 帧尺寸 | 取格方式 |
|---|---|---|---|
| anim-candy-fly | 4 | 336×767 | 单行 4 格 |
| anim-candy-burst | 5 | 270×771 | 单行 5 格 |
| anim-marble-drop | 5 | 456×250 | 3×3 取 1-1、1-2、2-2、2-3、3-2 |
| anim-marble-hit | 4 | 336×767 | 单行 4 格 |
| anim-egg-appear | 5 | 270×771 | 单行 5 格 |
| anim-egg-hatch | 4 | 452×376 | 2×3 取 1-1、1-2、2-2、2-3（跳过重复蛋） |
| anim-pet-enter | 5 | 452×376 | 2×3 取 5 格 |
| anim-star-up | 6 | 456×250 | 3×3 取 1-1、1-2、1-3、2-2、3-2、3-3 |
| anim-evolve | 8 | 270×380 | 2×5 上行 5 格 + 下行 3 格（跳过重复帧） |
| anim-shield-on | 4 | 336×767 | 单行 4 格 |
| anim-ult-charge | 5 | 270×250 | 3×5 取中间一行主序列 |
| anim-result-stars | 5 | 270×251 | 3×5 取下行（空槽 → 逐颗亮起） |

## 打进 App（已完成）

全部落在 `apps/mobile/assets/word_guard/`（pubspec 已声明该目录，无需改动）：

- 21 张 UI：`ui_*.webp`（`bg-*.webp` 保留 `bg_` 前缀，`pachinko_machine.webp` 单独一份）
- 4 张整屏图：`screen_ui_*.webp`
- 60 帧压成两页 atlas：`atlas_fx_a.webp`（2048×3088，393KB）+ `atlas_fx_b.webp`（2048×2536，347KB）+ `atlas_fx.json`（7KB）
  - 分两页是因为单页打包会到 2048×5488，超过常见 4096 纹理上限
  - json 里 `anims` 给每条动画的帧数、fps、单帧逻辑尺寸；`frames` 给每帧所在页与矩形

代码入口：

- `lib/features/word_guard/domain/word_guard_assets.dart`：新增 UI/整屏/atlas 路径常量，`all` 列表仍是老 19 张
- `lib/features/word_guard/domain/word_guard_fx_atlas.dart`：`WordGuardFxAtlas.load()` 读 json + 解码两页图；`WordGuardFxSprite(anim: ..., height: ...)` 直接按 fps 循环播放

单帧资源仍保留在 `design/game-replica/motu-out/anim/<name>/` 作为源文件，App 内只带 atlas。
