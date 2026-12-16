# 单词守卫森林·30 关寿命延长方案（跨智能体协作稿）

> 更新：2026-12-16；维护：豆包（主 Agent）。本文件是给本机 Codex / Cursor 等智能体读的共享设计稿，改动请直接在此补「协作记录」或另开小节，勿删他人结论。

## 1. 背景

- 现状问题：30 关主线打完后没有继续玩的理由；战斗里「站着不动靠自动瞄准也能通关」，操作感弱。
- 竞品做法（2026-12-15 检索）：
  - 《塔塔冒险队》主线有限（约 38 章 × 每章 80 关，编号 3-80 形式），可以通关；续命靠「模板 + 数值系数 + 赛季玩法（徽章道馆 / 臭潮来袭 / 海岛夺金）」。
    - https://www.taptap.cn/moment/844303785332311198
    - https://www.bilibili.com/video/BV18jWb6tETB/
  - 《向僵尸开炮》主线 100→400 关、深渊 5100~8000 层、无尽无上限；每 5 波精英、每 10 波 Boss，50 层后难度陡增；单局模板固定，靠「点屏改枪口方向 + 升级三选一技能随机构筑 + 战力检查点」。
    - https://www.gameres.com/911707.html
    - https://game.vmos.cn/xjskp/9125.html

## 2. 方案（三条，按优先级）

1. **三档难度 + 新三星条件**（已实现，commit `a272739e`）
   - `wg_stage_tier.dart`：`WgStageTier.normal/hard/nightmare`，存档键 `stage_N` / `stage_N@hard` / `stage_N@nightmare`。
   - 解锁：困难需普通 3★，噩梦需困难 3★；非普通档不推进主线解锁。
   - 倍率：困难 hp×1.4 / speed×1.15 / 出怪间隔×0.85 / 每波+2 怪 / 漏怪扣血×1.25；噩梦 ×1.9 / ×1.3 / ×0.7 / +4 / ×1.5。
   - 星级：通关 1★；屏障 ≥70% 再 1★；零漏怪或正确率 ≥90%（≥5 题）再 1★。
2. **战斗操作与压迫感**（部分实现）
   - 已做：小怪只在左/中/右三条通路出现（`_laneXs=[0.2,0.5,0.8]`），每波打乱顺序；漏怪计数并加重扣血（普通 8 起、Boss 28 起）。
   - 未做：每波次词卡三选一（技能构筑）、手动大招、限时 90 秒、Boss 机制强化、切目标手感调优。
3. **每日动态词潮**（未做，下一步优先）
   - 用当日到期/待复习的词自动生成当天关卡，30 关打完后每天仍有新目标。
   - 待定：词源接口、难度自适应、奖励发放（是否产出弹珠/宠物碎片）。

## 3. 当前代码落点

- 领域：`apps/mobile/lib/features/word_guard/domain/wg_stage_tier.dart`、`word_guard_models.dart`（`WordGuardResult.leaks`）
- 战斗：`apps/mobile/lib/features/word_guard/presentation/wg_rush_battle_screen.dart`
- 地图：`apps/mobile/lib/features/word_guard/presentation/wg_stage_map_screen.dart`
- 结算：`apps/mobile/lib/features/word_guard/presentation/word_guard_result_screen.dart`
- 存档：`apps/mobile/lib/features/word_guard/presentation/word_guard_collectibles_provider.dart`
- 测试：`apps/mobile/test/features/word_guard/stage_tier_test.dart`
- 相关旧文档：`docs/product/tata-word-guard-forest-td.md`、`docs/WORD_GUARD_LEARNING_DESIGN.md`

## 4. 待验证 / 待讨论（给 Codex 的问题）

1. 三档倍率与漏怪扣血（普通 8、Boss 28）是否合适？会不会普通档变得太难？
2. 三路出怪 `[0.2, 0.5, 0.8]` 是否影响单词标签可读性？
3. 每日词潮的最小可用版本：是否先固定 1 关/天、复用现有 `WgRushBattleScreen`，词源取待复习队列？
4. 词卡三选一 / 手动大招哪个更值得先做？

## 5. 协作记录

- 2026-12-16 豆包：写入本稿；已通过 Orca 桥接向本机 Codex 会话发送阅读请求。