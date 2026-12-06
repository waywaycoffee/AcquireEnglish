# 塔塔守卫森林 · Vite 前端（OpenGame 可迁移骨架）

白标收集塔防原型：**Three.js + TypeScript + Vite**，竖屏 9:16，单屏闯关。  
核心循环：**选萌宠 → 点石台上阵 → 开波 → 答单词放技能 → 守住树门**。  
**不实现 FSRS**；学习进度与解锁走爱快英语 HTTP API（内置 mock）。

> 弹珠台（`src/systems/pachinko/`）属于另一款竖版小游戏，已从本工程入口移除，源码保留备查。

## 参考（改造而非整仓拷贝）

| 模块 | 参考 | 我们怎么用 |
|------|------|------------|
| 塔防 | [dorianbayart/TowerDefenseGame](https://github.com/dorianbayart/TowerDefenseGame) | 波次 / 放置 / 基地血量骨架 → 竖版 + 五属性宠塔 + 首领波 |
| 图鉴养成 | [marginsystems/the-lost-storm](https://github.com/marginsystems/the-lost-storm) `data/player.json` + `trade.json` | 等级成长表、稀有度、挂单价格结构 → 糖果唯一货币 |
| 答题 | 单词守卫森林设计稿 `docs/product/tata-word-guard-forest-td.md` | 波次开头出题，答对全场落雷，答错怪物加速 |

## 运行

```bash
cd tools/opengame-proto/forest-vite
npm install
npm run dev
# http://127.0.0.1:5178/
```

- `?apiBase=https://your-ecs&mock=0` 接真服。
- `?dev=1` 把 `window.__forest` 暴露出来，便于脚本化回归（`battle.startWave()` / `battle.debugClearWave()`）。

## 目录

```
src/
  api/            # 爱快英语 HTTP 客户端 + mock
  data/           # 宠塔目录、成长表、背包状态、关卡词库
  systems/
    towerDefense/ # 竖版属性塔防（波次、首领、答题结算）
    wordGuard/    # 单词答题卡（题面与选项同卡）
    pachinko/     # 另一款游戏的弹珠台，已停用
  ui/             # DOM HUD（顶部战况、出战码头、底部导航）
  style.css
  main.ts
```

## 战场坐标系

正交相机固定 `x∈[-4.5,4.5]`、`y∈[-8,8]`，与 9:16 画布一一对应，所以 `wg-td-bg` 手绘土路的像素位置可以直接换算成世界坐标，不再画 3D 路面。

## 约束

- 战斗有答题，但出题时战场降到 0.15 倍速，掉血压力接近零。
- 答案选项紧贴题面放在同一张卡里，避免视线在屏幕上下跳。
- 解锁门槛由后端 stats 判定；二选一宠/糖果。
- 无 PVP / 闪光 / 多阶进化。

素材契约见 `../forest-white/assets/DOUBAO_BRIEF.md`；批量生成走 `../asset_pipeline/`。
