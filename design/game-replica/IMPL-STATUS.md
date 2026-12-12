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

## 四、已完成的行为差异

- 首领每段 = 两道选择 + 一道口语跟读（`BossSpeakSheet`），三段平均分决定大招伤害，保底 55%。
- 怪物机制：flyer 速度 ×1.35 且齐射伤害减半；shield 半血前减伤 50%（带护盾圈）；
  split 死亡裂成两只半血小怪；heal 每 2.4s 给附近同伴回 2 点；summon 每 3s 召一只小怪（场上上限 5）。
- 大厅宠物用 atlas `pet-enter` 待机，点击直接进宠物房。
- 弹珠台钉子按屏幕尺寸重建，不再固定 6 行坐标。

## 五、美术管线口径

魔触出图是当前唯一成品来源；需要补图时把现有宠物立绘 + 面板图作为参考图再生成，
并统一「粗描边 / 扁平色块 / 低饱和奶油底 / 圆润比例」四条风格约束，避免两套管线各画各的。

## 2026-12-12 战斗玩法对齐设计文档

- 删除逐波三选一答题卡：普通波不再打断操作，答题只出现在首领两段（各 3 题）。
- 标记怪：每关前 6 只挂单词铭牌的怪，铭牌显示英文；击杀时 TTS 读英文 + 中文，铭牌位置弹出中英对照横幅，卡片飞向词卡袋并落库（`WordGuardCollectiblesState.wordCards`）。
- 漏怪或答题错误计入结算「漏词卡」；词卡袋在背包面板展示，可看到累计次数。
- 小怪血量改为文档口径 `100 × 区内台阶 × 区倍率 × 波内 +6%`，首领 `1500 × 区倍率 × 台阶`。
- 进关前「今日弹药」配装页：从当前词书/生词本里勾选 6–20 个词，默认 6 个，可随机；这一局的标记词怪、首领六题、词卡袋全部只出这些词。
- 取消战斗中的定时自动问答（原每 16 秒弹一次），答题只保留首领两段，以及底部「考官」按钮的手动小考。
