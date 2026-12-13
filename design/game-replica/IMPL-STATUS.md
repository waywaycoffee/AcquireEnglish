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

## 资产缺口补齐（14 张，魔触生成 + Mediakit 抠图入库）

- 来源：魔触 `J190丨Q版·塔塔冒险队·UI`，1:1，提示词见 `motu-prompts-gap14.md`；原图 PNG 留档 `motu-out/monsters/`。
- 入库（`apps/mobile/assets/word_guard/`，webp，首领/机制怪 1024、图标 512）：
  - 5 区首领：`boss_vine_warden` `boss_rain_witch` `boss_ice_warden` `boss_lava_king` `boss_shadow_twin`；区 6 沿用 `boss_tree_forget_portrait`。战斗按 `WordGuardAssets.bossForZone(stage.zoneId)` 取图。
  - 4 机制怪：`enemy_shield_beetle` `enemy_split_slime` `enemy_heal_mushroom` `enemy_summon_totem`，按 `_MobKind` 分派，飞行怪仍用蝙蝠。
  - 5 属性图标：`icon_element_{water,fire,grass,rock,thunder}`，宠物卡左上角显示，映射见 `petElementIcon()`。
- 清理：`screen_ui_*` 4 张设计稿与 `ui_icon_{marble,box,shard}` 3 张误用长图已从包体移除，小店/角标改 emoji。
- 接线：`scene_forest_gate` 作大厅横幅，`scene_treehouse_hut` 作宠物房页头；补上 `marble-drop`（弹珠起手）、`candy-fly`（弹珠奖励）、`pet-enter`（出战切换）、`ult-charge`（战斗施放技能）四处触发。
- 版本：0.2.613+600186 已装机。

## 宠物阵容收敛到魔触原产三只（2026-12-12 夜）

- 口径：不再自己出宠物立绘，直接用魔触早已成套产出的三只 —— 糖糖蛙 `pet-frog-candy`、冰霜猫 `pet-cat-frost`、风狐 `pet-fox-wind`。它们与 `anim-evolve`、`anim-pet-enter`、`anim-star-up`、`anim-egg-hatch` 属同一批，进化 / 登场 / 升级动画可直接套用。
- 下架：小蘑菇 `mushScout`、守卫蛙 `frogGuard`、焰焰虫 `flameWorm`（早期豆包直出，带夜景背景与水印），对应的 12 个三尺寸 webp 与提示词条目一并作废。
- 默认出战与唯一初始宠物为糖糖蛙；老存档里已下架的宠物 id 在 `WordGuardCollectiblesState.fromJson` 里被过滤，出战宠回落糖糖蛙。
- 语法关卡 `grammar_stage_screen.dart` 的演员表同步换为糖糖蛙 / 冰霜猫 / 风狐。

## 宠物改为魔触 Q 版四只（2026-12-13 凌晨）

- 口径：用户选定魔触那套 Q 版小宠物卡（白猫 / 仓鼠 / 黑猫 / 绿蜥 / 火兽），要求直接用这套，不再用半写实毛绒立绘。
- 本轮用魔触 `J190丨Q版·塔塔冒险队·UI`（权重 0.9、1:1）逐只生成 4 张单只立绘：雪铃猫 `pet_cat_snow`、栗栗鼠 `pet_hamster`、苔苔蜥 `pet_gecko`、焰尾兽 `pet_ember`；Mediakit `remove-image-background --scene general` 抠透明底，裁 alpha bbox 后按 1024 / 512 两档导出 webp。原图存 `motu-out/pets/`。
- 阵容：栗栗鼠（初始，岩 34/125/30）、雪铃猫（50 糖，水 38/105/28）、苔苔蜥（90 糖，草 42/100/26）、焰尾兽（150 糖，火 48/110/32）。黑猫（暗雷）尚未出图，后续可补第五只。
- 下架：半写实三只 `pet-cat-frost` / `pet-fox-wind` / `pet-frog-candy` 的 12 张三尺寸资产与常量已删除，`enum` 只剩四只；老存档 id 一并回落到栗栗鼠。
- 动画沿用 `anim-evolve`（仓鼠 / 绿蛙进化）、`anim-pet-enter`（仓鼠登场）、`anim-star-up`、`anim-egg-hatch`。

## 修复：看中文选英文的选项误用中文（2026-12-13）

- 现象：首领考验与「主动抽考」面板标题写「看中文选英文」，但四个选项也是中文释义，等于白送。
- 原因：`wg_rush_battle_screen.dart` 里两处出题（`_openQuiz`、`_runBossSegment`）把 `_shortGloss(card.gloss)` 同时用作题干与选项。
- 修复：题干保留中文 `gloss`，选项改为英文 `lemma`（正确项 = 本题 lemma，干扰项从同一套词卡里取其他 lemma 并按 lemma 去重）。

## 参与感改造：炮口瞄准 + 词门事件（2026-12-13）

- 背景：用户实测后指出「角色不能动、全程半自动、参与感弱」，要求先做两件事，对标《向僵尸开炮》里唯一真实的微操作。
- 炮口瞄准（原有能力，改成可感知）：`Listener` 接管战场按住/拖动，松手回自动锁最前怪；手动状态下弹速 1.35 → 1.95，准星加十字准线与脉动光晕，开局 11 秒给底部提示「按住屏幕任意处瞄准」。
- 词门：场上存活怪 ≥ 2 时每 4.5s 触发一次，每关最多 4 次、12s 超时（超时只飘字「词门溜走了」，不罚）；左右两扇门各写一个候选英文，顶部题干给该词的第一段中文释义（`_gatePrompt`：从第一个汉字截到分隔符）。
- 判定：只有 `manual` 弹（手动瞄准射出的）能打开门，自动弹道不会替玩家做选择。打对 → 攻击 +25% 持续 10s、屏障 +6、朗读该词、金圈脉冲；打错 → 屏障 -8、屏震、飘出「正确答案 X」。
- 配套：关闭 `_quizAutoEvery` 的定时抽考（每 11s 一次会吃掉词门 12s 生命期），答题只保留底部「答题」手动按钮，符合用户「不要自动定时答题」的口径。
- 跨波：词门允许跨波保留到超时，仅在首领波收掉，避免与首领答题撞车。
- 版本：0.2.626+600231 → 0.2.631+600236（设备已装 600236）；提交 `cb458d44`。

## 答题与词门的可读性、可点性修复（2026-12-13 下午）

用户反馈三条：答题选项点不出来、答对没特效奖励、技能整屏静态图遮画面；最小怪与词太小、怪物无动作。本轮落地：

- 答题面板（`boss_quiz_sheet.dart`）：
  - 根因：选项容器硬编码 `Colors.white`，深色主题下文字是白色 → 白底白字，看着像"点不出来/看不清"。改为 `AppDesignTokens` 主题色（sheet `softWhite`、选项 `appWhite`、正确 `successSoft`、错误 `dangerSoft`）。
  - 选项 46 → 58 高、A/B/C/D 圆形标号、`InkWell` 整块可点、选中即时变色 + ✔/✕ 图标 + 结果提示条。
  - 题干 `_promptOf()` 只留第一条中文释义（去音标、词性、字面 `\n`），字号 24；面板可滚动、底部留白 30 避开手势条。
- 词门：
  - 可直接点击：`_onAimDown` 在门存在且未判定时，按触点落在上半屏（y 0.05–0.46）左右侧直接选门，不必等子弹打中；`manual` 弹命中路径保留。
  - 答对反馈：双金色脉冲 + 屏闪 + 屏震 + 飘字「答对了！攻击 +25%」+ 宠物上方「攻击 +25% · Ns」倒计时胶囊（带进度条，`_buffBadgeView`）+ 屏障 +6 + 朗读。答错：屏闪 + 屏震 + 飘「正确答案 X」。
- 战斗画面：
  - 删掉盖住整个战斗的 `ult-charge` 整屏静态图与 `_fxAtlas`/`_ultSeq` 字段；技能特效改为战斗内 `_pulse`（双环 + 径向光晕，随扩散淡出），霜冻 0.6→0.78、词爆 0.75→0.9。
  - 怪物 46 → 78（首领 150）、词标 9 → 15pt（白底 + 投影）、血条 3 → 4；怪物加摆动 + 呼吸缩放；标签顶端钳制在安全区（避免被状态栏裁掉）。
  - 伤害飘字 12 → 17、big 15 → 19。
- 冲突处理：并行会话在工作区加入「路上遇到考官」15s 自动强制抽考，与用户"考官不用了/不要自动定时答题"冲突，已移除。
- 版本：0.2.632+600237 → 0.2.635+600244（设备已装 600244）；提交 `8e1cb2d4`、`99d4e553`、`45c2bcad`。
