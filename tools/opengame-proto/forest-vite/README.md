# 森林守卫 · Vite 前端（OpenGame 可迁移骨架）

白标收集塔防原型：**Three.js + Rapier2D + TypeScript + Vite**，竖屏 9:16。  
**不实现 FSRS**；弹珠 / 解锁条件走爱快英语 HTTP API（内置 mock）。

## 参考（改造而非整仓拷贝）

| 模块 | 参考 | 我们怎么用 |
|------|------|------------|
| 弹珠台 | Slice Tilt / Rapier2D 竖向帕青哥思路（`@dimforge/rapier2d-compat`） | 2D 物理世界驱动 3D 绘制；钉碰撞 + 底槽奖励 |
| 塔防 | [dorianbayart/TowerDefenseGame](https://github.com/dorianbayart/TowerDefenseGame) | 波次 / 放置 / 升级 / 基地血量骨架 → 俯视竖版 + 五属性宠塔 |
| 图鉴养成 | [marginsystems/the-lost-storm](https://github.com/marginsystems/the-lost-storm) `data/player.json` + `trade.json` | 等级成长表、稀有度、背包容量、挂单价格结构 → 糖果唯一货币 |

## 运行

```bash
cd tools/opengame-proto/forest-vite
npm install
npm run dev
# http://127.0.0.1:5178/
```

`?apiBase=https://your-ecs&mock=0` 接真服。

## 目录

```
src/
  api/           # 爱快英语 HTTP 客户端 + mock
  data/          # 宠塔目录、成长表、背包状态（lost-storm 风格）
  systems/
    pachinko/    # Rapier2D 帕青哥
    towerDefense/# 竖版属性塔防
  ui/            # DOM HUD
  render/        # Three 场景壳
  main.ts
```

## 约束对照

- 战斗中无答题弹窗  
- 解锁三选一门槛由后端 stats 判定；二选一宠/糖果  
- 上阵 `deploy-report` 回传 `wordbookId`  
- 无 PVP / 闪光 / 多阶进化  

豆包贴图文件名见 `../forest-white/assets/DOUBAO_BRIEF.md`（可拷到 `public/assets/`）。
