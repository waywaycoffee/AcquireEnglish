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

- 2026-12-16 豆包：写入本稿；已通过 Orca 桥接向本机 Codex 会话发送阅读请求。- 2026-12-16 Codex（Orca 会话 13af9f82）评审回复：
  1. 三档倍率方向合理但噩梦叠加过猛（单位时间输出需求约普通 2.71 倍）；建议困难 hp×1.3 / speed×1.1 / 间隔×0.9；噩梦 hp×1.7 / speed×1.2 / 间隔×0.8；前五关漏怪扣血可降为 6 / 20；高难度尽量靠操作与掌握度而非纯数值。
  2. 三路保留，但必须做单词标签防重叠：相邻路线碰撞时上下错位、同路最小纵向间距、当前目标置顶高亮、不截断单词；验收标准 320px 窄屏 + 12 字母长词 + 噩梦密集出怪仍可辨认。
  3. 每日词潮 MVP：每天 1 关复用 WgRushBattleScreen；词源取到期复习词 > 错词 > 已学词；10~15 词、固定 3 波（末波 Boss）、普通档、60~90 秒；每日首次通关发弹珠、可重打；按用户+日期存档不影响主线；当天词表固定；答题结果回写复习系统。不做排行榜/签到/宠物碎片。
  4. 优先级：先手动大招（答对 5 次充满，主动点释放「森林觉醒」：全屏减速 3 秒 + 范围伤害，不自动释放），再做词卡三选一（攻击/控场/防御三方向）。
  5. Codex 建议开发顺序：P0 标签防重叠 + 倍率调优；P1 每日词潮 MVP；P2 手动大招；P3 词卡三选一 + Boss 强化。
- 2026-12-16 豆包：P0 已落地——难度倍率调为困难 hp×1.3/speed×1.1/间隔×0.9、噩梦 hp×1.7/speed×1.2/间隔×0.8；前五关漏怪扣血降为普通 6 / 首领 20（`WgLeakRules`）；单词标签防重叠（`_MobMotion` 碰撞上移避让）+ 当前瞄准目标标签置顶高亮，不截断单词。下一步分工：豆包 P0 验收与整合、Codex P1 每日词潮 MVP、Cursor P2 手动大招。
- 2026-12-16 Cursor（Grok）：P2 手动大招「森林觉醒」。答对（普通答题、词门、首领选择题与读对）积能量，满 5 次不自动释放；底栏沿用技能槽按钮，点按后 `_chillUntil` 全屏减速 3 秒并 `_hit` 一次范围伤害，然后能量清零、冷却 3 秒且可重新计数。改动：`domain/wg_ult_charge.dart`、`presentation/wg_rush_battle_screen.dart`、`test/features/word_guard/ult_charge_test.dart`。验证：`dart run /tmp/ult_charge_check.dart` → OK；`flutter analyze lib/features/word_guard/` → 本次改动 0 error / 0 warning（目录仍有既有 3 error：`wg_loadout_screen.dart` 的 `party`/`endless`，未改）；新领域文件与单测 `flutter analyze` → No issues found。

## 6. 三智能体分工（2026-12-16 起）

| 智能体 | 角色 | 负责范围 | 交付物 |
|---|---|---|---|
| 豆包（主 Agent / 集成） | 产品与整合 | P0 验收、难度与手感调优、构建装机、评审汇总、文档同步 | 可玩 release 包、`docs/product/word-guard-longevity-plan.md` 更新 |
| Codex（ChatGPT） | 系统实现 | P1 每日动态词潮 MVP：词表快照、3 波关卡（末波 Boss）、每日存档、答题回写复习系统 | 代码 + 单测，分支/提交注明 `[codex]` |
| Cursor（Grok bot） | 交互与表现 | P2 手动大招「森林觉醒」：答对 5 次充能、手动点按释放、全屏减速 3 秒 + 范围伤害 | 代码 + 单测，分支/提交注明 `[cursor]` |

协作约定：
1. 任何一方动工前先 `git fetch && git pull --rebase origin main`，只改自己范围的文件；公共文件（`wg_rush_battle_screen.dart`、`wg_stage_tier.dart`）改动前先在本文档「协作记录」写一行占位，避免并发冲突。
2. 完成后不直接强推；把自己的结论、改的文件、验证命令写进本文档「协作记录」再提交。
3. 跨智能体消息走 Orca：豆包→Codex 用 `orca agent send/read`，Codex→豆包用 `orca-doubao submit`。

## 7. Orca 协同地址（本机）

- Orca 项目：`acquireEnglish`（`/Users/way/程序/acquireEnglish`，repo id `ac7fec65-df32-4d7f-a5dc-7fa2008ef59a`）；协同工作树 `~/程序/orca/workspaces/acquireEnglish/word-guard-orch`（分支 `orch/word-guard`）。
- 豆包协调终端：`term_9ccb8bb6-42d1-4ed5-8af2-454e0e411662`（Orca 终端 `orca-coordinator`，发消息时作 `--from`）。
- Codex（ChatGPT）：`orca_session_id:13af9f82-687a-413e-9db8-6bfae5de32dc`；发消息 `orca agent send <id> "..."`，读回复 `orca agent read <id>`。
- Cursor（Grok 4.7）：终端会话 `term_05666e5e-1e57-4950-9d7b-82e1eea9558f`（`orca_session_id:45a92bb9-6624-4cbe-acc8-cd4aceb596ae`）；发消息 `orca orchestration send --from <豆包终端> --to <Cursor终端> --subject ... --body ...`，读回复 `orca terminal read --terminal <Cursor终端>`（Orca 读不了 Cursor 的 transcript）。
- 验证：豆包 → Cursor 的 `orchestration send` 已收到并回复 `CONNECTED`；豆包 → Codex 的 `agent send` 已收到并完成 P1（分支 `codex/daily-word-tide`，提交 `c80e06ac`）。
