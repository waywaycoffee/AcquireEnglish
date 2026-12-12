# 森林守卫 · 实现状态（2026-12-12）

> 资产口径：魔触 37 张（`apps/mobile/assets/word_guard/`，含两页 atlas）。
> 玩法口径：`GAME-DESIGN.md`（五环保留，营地/夺金/联盟不做）。

## 一、已接进界面的资产

| 界面 | 文件 | 用到的资产 |
|---|---|---|
| 大厅 | `presentation/wg_hall_screen.dart` | `bg_hall`、宠物立绘、`ui_icon_candy/marble/box/shard` |
| 关卡地图 | `presentation/wg_stage_map_screen.dart` | `bg_map`、`ui_panel_stagecard` |
| 塔防战斗 | `presentation/wg_battle_screen.dart` | `bg_lane_zone1..6`、`mob_mushroom_puff`、`boss_moss_golem`、`icon_thunder_orb`、`ui_bar_reward`、atlas `candy-burst / shield-on / ult-charge` |
| 弹珠台 | `presentation/wg_pachinko_screen.dart` | `bg_pachinko`、`ui_icon_marble/candy/box/shard`、atlas `marble-hit / egg-appear / egg-hatch / candy-burst / result-stars` |
| 宠物房 | `presentation/wg_pet_room_screen.dart` | `bg_pet_room`、`ui_panel_petcard`、atlas `evolve / star-up / egg-hatch` |
| 糖果小铺 | `presentation/wg_shop_sheet.dart` | `scene_candy_shop`、货币图标 |
| 结算 | `word_guard_result_screen.dart` | 沿用 `settlement-stars` 等 atlas 演出 |
| 视觉基元 | `presentation/game/wg_skin.dart` | `ui_btn_primary/secondary`、`ui_bar_reward`、六类货币图标、区战场映射 |

未使用但已入库：`scene_forest_gate`、`scene_treehouse_hut`、`pet_frog_candy`、`pet_fox_wind`（留给后续大厅装饰与宠物皮肤）。

## 二、五环实现

1. **学习攒糖果**：`wordGuardCollectiblesProvider.onReviewGood / onReviewSessionClear` 已有；大厅"去学一局"直达复习页。
2. **糖果兑弹珠**：20 糖 / 颗，日上限 3，`buyMarble`；小铺可买进化盒（12 糖）与护盾符。
3. **弹珠抽奖**：真实重力 + 圆-钉碰撞 + 左右墙反弹；六槽权重 55/15/12/10/6/2，落槽后发糖 / 宠物碎片 / 进化盒 / 护盾材料 / 弹珠返还 / 大奖。
4. **宠物养成**：出战、升星（10 碎片 / 星，最多 2 星，每星 +12% 攻击）、进化（T1→T2 20 盒，T2→T3 70 盒）；进化/升星/孵化都有 atlas 演出。
5. **多关卡塔防**：6 区 × 5 关，每关 5–8 波，怪物沿林间路推进、宠物自动齐射、答对全体强击、答错屏障受损且前排加速；最后一波首领出场与半血各来一段三题，按正确率放大招伤害；结算按屏障剩余评 1–3 星，首通发糖 / 碎片 / 进化盒。

## 三、状态与存档

`WordGuardCollectiblesState` 新增：`marbles`、`boxes`、`marblesBoughtToday`、`stageStars`、`petStars`；全部进入 `toJson/fromJson`，仍是 `word_guard_collectibles_v1`（缺字段走默认值，老档可直接升级）。

## 四、待办（下一轮）

- 首领六题里的口语跟读段（当前三段都是选择题，复用 `BossSpeakSheet` 即可）。
- 塔防波次机制词条：flyer / shield / split / heal / summon 目前只影响血量与波数，尚未做行为差异。
- 弹珠台钉子布局按屏幕自适应（当前固定 6 行）。
- 大厅宠物待机动画（atlas `pet-enter`）与宠物图鉴页。
