# B 站候选发现对比：Agent-Reach vs 仓库自研搜索（2026-12-19）

目的：回答「Agent-Reach 能不能帮 B 站视频精准分类入库、和自研脚本比哪个更好」，并把结论落成代码改动。

## 结论

1. **Agent-Reach 只解决「候选发现」**（搜索 / 读视频信息 / 热门 / 字幕），不下载、不转码、不分类，不能单独完成入库。
2. **同条件对比（20 条英文查询，每词请求 20 条）**：Agent-Reach 1.6.2 每词稳定返回 20 条、带回播放量，过门禁率 31.2%，但耗时是自研直连的 4 倍（2.87s vs 0.65s）；且过门禁的候选里混有直播回放、OST、钢琴翻弹、预告片等非学习向内容。**不把它放进入库主链路，只保留为可选补充源。**
3. **真正拖后腿的不是搜索源，而是自研的排序参数和门禁规则**：
   - `search_bilibili_videos` 原本固定 `order=totalrank`，英文标题占比只有 24.7%；同接口改 `order=click` 后到 75.7%，单查询耗时从约 2.1s 降到约 0.7s。
   - 门禁有 3 个可复现的漏洞：`\bOST\b` 在中文紧贴时失效（「游戏OST原声合集」漏过）、「中配 / 中文语音」不在拒绝词里、游戏类「全流程 / 实况」被 `LECTURE` 当成讲解课误杀。
4. **建议口径**：主链路 = 自研（`click` + `totalrank` 两路合并去重）+ 修好的门禁；Agent-Reach 通过 `tools/video/agent_reach_candidates.py` 转成同 schema 行后并入 `--out`，参与同一套门禁与去重。

## 对比方法

- 查询集：5 个分类（旅行/口语/少儿/游戏/科技）× 4 条英文关键词，共 20 条（与原 `search_watch_categories.py` 的查询风格一致）。
- 三条对照臂：
  - `ours(改前)`：ECS 上 `app.bilibili_search.search_bilibili_videos`（`wbi/search/type`，`order=totalrank`，page 1，20 条）。
  - `ours(click)`：同一接口改 `order=click`。
  - `agent-reach 1.6.2`：`agent-reach bilibili search "<kw>" --limit 20`（backend `bili-cli 0.6.2`，账号为无 cookie 匿名调用）。
- 统一口径：把三边结果都喂给**同一份** `tools/video/search_watch_categories._kind(category, title, author)`（改后版）判定是否过门禁；「英文标题」= 标题里 ≥3 个英文词。
- 说明：Agent-Reach 部分条目的 `bvid` 为空（400 条中 14 条，3.5%），入库前必须过滤；它的 `duration` 是 `mm:ss` 字符串，需要解析。

## 汇总数据（20 词合计）

| 臂 | 返回条数 | 门禁通过(改后门禁) | 英文标题占比 | 单查询耗时 mean / median / max |
|---|---:|---:|---:|---|
| ours（改前：totalrank，ECS 带 cookie） | 384 | 76（19.8%） | 24.7% | 2.07s / 1.75s / 5.85s |
| ours（wbi click） | 346 | 168（48.6%） | 75.7% | 0.65s / 0.46s / 1.36s |
| Agent-Reach 1.6.2（bili-cli） | 400 | 125（31.2%） | 55.5% | 2.87s / 2.84s / 3.29s |
| ours（click + totalrank 合并去重） | 614 | 216（35.2%） | — | 约 2.7s（两次请求） |

分类过门禁条数（改后门禁）：

| 分类 | ours(click) | agent-reach |
|---|---:|---:|
| 旅行 | 37 / 70 | 16 / 80 |
| 口语 | 40 / 67 | 22 / 80 |
| 少儿 | 42 / 72 | 34 / 80 |
| 游戏 | 26 / 64 | 30 / 80 |
| 科技 | 23 / 73 | 23 / 80 |

门禁通过的去重标题：ours(click+totalrank) 215 条中有 30 条与 AR 重合，185 条仅 ours 有，82 条仅 AR 有 —— 两者来源差异较大，AR 适合做补充池。

## 人工抽检（每个词取过门禁的前 3 条）

- **过门禁 ≠ 可入库**：`order=click` 会把高播放的娱乐向内容排到前面，例如「Animal Crossing let's play English」前 15 条过门禁结果大量是 NCT 成员 TYONG 的韩流直播中字切片、官方预告片；即使门禁通过，也不适合当成英语学习素材。
- Agent-Reach 的额外通过量集中在类似问题：`Hollow Knight` 的直播回放、OST 合集、钢琴翻弹（`Lazypianist` 的 `Resting Grounds` 等）、`Stardew Valley` 的音乐搬运。
- 改前 `ours(totalrank)` 的漏召回来自门禁误杀：`空洞骑士/Hollow Knight 英文版全流程`、`【空洞骑士/Hollow Knight】完整流程（实况）更新中` 被 `LECTURE` 的「全流程 / 实况」拒掉。

## 本次代码改动

1. `services/api/app/bilibili_search.py`
   - `search_bilibili_videos`：`wbi/search/type` 先 `order=click`，再 `order=totalrank`，最后 `all/v2`，按 `bvid` 去重合并（`limit≤20` 时 click 满 20 条即止，与原行为一致；`limit>20` 时两路合并）。
   - `BilibiliSearchHit` 新增 `play` 字段，从搜索结果行解析（支持 `"1.2万"` 与 `stat.view`），门禁的热度判断无需再逐条请求 `/view`。
2. `tools/video/search_watch_categories.py`
   - `_search_page`：`wbi click → wbi totalrank → all/v2 → search/type` 合并去重（≥30 个 bvid 即停），避开 `all/v2` 在 ECS 偶发 5s+ 超时。
   - 门禁修复：OST 改用字母边界 `(?<![A-Za-z])OST(?![A-Za-z])`；`REJECT`/`_full_english` 增加 `中配 / 中文语音 / 直播回放 / 直播录像 / 直播记录 / 录播 / 钢琴 / 翻弹 / 伴奏 / 中字 / 歌单 / remix / lyrics`；新增 `_gameplay_only()`，仅对「游戏」类放行「全流程 / 实况 / 通关 / 攻略 / 速通」等玩法向标题（去掉玩法词后仍要过 `LECTURE` 与英文信号校验，中文攻略仍会被拒）。
3. `tools/video/agent_reach_candidates.py`（新增）：把 `agent-reach bilibili search` 输出转成候选行（过同一门禁、过滤无 `bvid`、解析 `mm:ss` 与播放量），追加进 `--out` 文件即可被 `search_watch_categories.py` 一起去重排名。
4. 测试：`services/api/tests/test_watch_category_gate.py`（新增 7 条）、`services/api/tests/test_bilibili_search.py`（新增 `play` 解析用例）。

## 部署与验证记录

- `bilibili_search.py` 已同步到 ECS `/opt/acquireenglish/services/api/app/`，`systemctl restart acquireenglish-api` 后 `openapi.json` 200、服务 active；线上实测 `search_bilibili_videos("Hollow Knight English", limit=20)` 返回 20 条并带 `play`。
- 本机（无 httpx）跑不了 `app.*` 导入，`test_watch_category_gate.py` 7 条与 ECS 上 `test_bilibili_search.py` 8 条均通过。

## 还没解决的问题（下一步可做）

- `order=click` 带来的娱乐向噪声（韩流中字切条、预告片、官方频道搬运）只能挡一部分，后续可考虑：在门禁里增加「标题/作者需含英语学习信号（English/Learn/英文版/双语/字幕）」一票加分或硬门槛，并对 `play` 过高的娱乐向条目设限。
- 这次只覆盖 20 条查询、匿名 AR 与带 cookie 的自研，样本有限；结论以当前数据为准，后续换词表应复测。