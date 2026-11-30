# 森林守卫 × 爱快英语 · 定稿玩法原型

> 白标占位（萌宠 / 森林守卫），**不得**使用正版「塔塔」素材。  
> 糖果 = 主站学习积分（唯一货币）。**游戏侧不做 FSRS**，只读主站 stats + 练习回调发弹珠。  
> 本目录为 **可玩程序原型**（Three.js 程序生成 Q 卡通风），非 OpenGame 美术定稿级场景。

## 模块

| 模块 | 行为 |
|------|------|
| 弹珠台 | 消耗弹珠抽奖 → **仅**糖果、碎片；弹珠**不自动恢复** |
| 塔防 | 9:16；放置已拥有萌宠；克制见下；**无战斗答题**；通关糖果；榜只记最高波次+关卡 |
| 图鉴 | 糖果升级 ATK / ASPD / HP，**无升级答题** |
| 交易 | 糖果挂单出售 + 求购（mock 可离线） |

### 属性克制（定稿）

- 火 → 草 → 水 → 火（循环）
- 岩 **抗** 火（火打岩减伤）
- 电 → 草

### 弹珠来源（外部学习）

单词打卡、听音选择、句子跟读、FSRS 复习 → `POST /api/game/forest/practice/complete` 回调发弹珠。  
Mock：每日上限 12 颗防刷。

### 解锁（三条件任一）

1. 词书稳定记忆 ≥ 50  
2. 视频跟读 ≥ 30  
3. 阅读连续打卡 ≥ 3 天  

触发后 **二选一**：  
- **A** 随机属性新宠，绑定当前词书（上阵 `deploy-report` 回传 `wordbookId` 优先 FSRS 复习）  
- **B** 大额糖果（mock 48）

稀有萌宠门槛（mock）：稳定记忆 ≥ 120 **且** 跟读 ≥ 80。

### 词书集齐成就

同一 `wordbookId` 集齐五属性萌宠 → 奖励弹珠（mock +4）。

## 本地运行

```bash
cd tools/opengame-proto/forest-white
python3 -m http.server 8765
# 打开 http://127.0.0.1:8765/
```

| URL 参数 | 含义 |
|----------|------|
| `?mock=1` | 强制 mock（默认无 apiBase 时） |
| `?apiBase=https://ecs.example` | 接真服 |
| `?mock=0` | 与 apiBase 联用 |
| `?simulatePractice=1` | 启动时模拟一次 FSRS 练习 |

## API 约定（ECS 待实现 / 原型已 mock）

### `GET /api/game/forest/stats`

```json
{
  "selectedWordbookId": "cet4_core",
  "selectedWordbookTitle": "四级核心词",
  "fsrsStableRemembered": 52,
  "videoShadowingCount": 31,
  "readingCheckInStreakDays": 3,
  "marbles": 5,
  "marblesCap": 24,
  "candy": 120,
  "petShards": 4,
  "unlockClaims": 1,
  "stageProgress": { "maxStageCleared": 2, "bests": { "1": 5, "2": 7 } }
}
```

### `PUT /api/game/forest/inventory`

持久化 `marbles / candy / petShards / instances / maxWaveByStage`。

### `GET /api/game/forest/practice/deep-link?task=`

`task`: `fsrs_review` | `word_checkin` | `listen_choice` | `sentence_shadowing`

### `POST /api/game/forest/practice/complete`

```json
{ "task": "fsrs_review", "sessionId": "uuid" }
```

→ `{ "ok": true, "marblesGranted": 2, "marbles": 7 }`

### `POST /api/game/forest/unlock/claim`

```json
{ "choice": "pet", "wordbookId": "cet4_core", "rare": false }
```

### `POST /api/game/forest/pets/deploy-report`

塔防放置时上报：`instanceId, defId, wordbookId, stageId, wave`。

### `GET/POST /api/game/forest/leaderboard`

仅 `maxWave`, `stageId`, `stageProgress`（无 PVP）。

### 交易

- `GET /api/game/forest/trade/sell/list`
- `POST /api/game/forest/trade/sell`
- `POST /api/game/forest/trade/buy/fill`（购买出售单）
- `GET /api/game/forest/trade/buy/list`（求购）
- `POST /api/game/forest/trade/wanted`（发布求购）

### `POST /api/game/forest/collection/wordbook`

```json
{ "wordbookId": "cet4_core", "ownedElements": ["fire","water","grass","rock","elec"] }
```

## 视觉说明（诚实边界）

- 已实现：`MeshToonMaterial`、粉彩光、圆角萌宠/史莱姆、糖果色弹珠台 — **程序生成**。
- 试玩衬底：`assets/wg-*.jpg`（来自 `docs/product/mockups/word-guard-*.jpg`，白标非塔塔正版）。
- Juice：屏震、粒子、浮动奖励、糖果飞入 HUD、弹珠槽位预选提示、塔防放置幽灵预览、波次压力条。
- **未**达到：定稿插画级森林场景 / 塔塔冒险队官方 Q 版资源；需后续 OpenGame 换皮或导入 glTF 资产。

## 文件

- `index.html` — 竖屏 HUD + 面板 + mockup 衬底  
- `game.js` — Three.js 双模块玩法  
- `api.js` — 接口形态 + localStorage mock  
- `assets/` — Word Guard 风格 mockup 引用（见 `assets/README.md`）