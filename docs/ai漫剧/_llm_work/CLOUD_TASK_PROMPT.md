# WorkBuddy 云电脑版 · AI 漫剧生产线任务指令

> 用途：在 WorkBuddy **云电脑（BETA）** 模式下新建任务 / 定时任务时，把下面「任务指令」整段复制粘贴进去。
> 云端任务在腾讯云端 7×24 运行、不依赖本机开机，手机端 WorkBuddy 用同一账号即可查看进度、继续对话。
> 本文件本身不需要提交到 git，仅供复制。

---

## 一、环境准备（只需在云电脑里做一次）

1. WorkBuddy 客户端左上角，把运行位置从「这台电脑」切到「**云电脑 BETA**」。
2. 在「专家·技能·连接器」里，把 **GitHub 连接器** 连上（云端 push 需要它提供写凭证；如果连不上，见任务指令里 push 降级路径）。
3. 新建任务，粘贴下面整段指令发送。

---

## 二、任务指令（复制以下全部）

```
在云端工作目录里继续「AI 漫剧连载小说」融入式重写生产线。每次运行只处理一部书：从队列原子认领 → 完成 8 章创作 → 全链验收 → 打分（无 key 则跳过）→ 登记进度 → 精确 git 提交推送（凭证不足则产出 patch 降级）。本任务在云端运行，本机另有同名任务已让位，你独占生产。

【环境：先准备代码】
- 仓库是公开仓库：https://github.com/waywaycoffee/AcquireEnglish.git ，正式分支 main。
- 若当前目录已有 AcquireEnglish：cd 进去执行 git fetch origin main && git checkout main && git pull --ff-only origin main。
- 若没有：执行 git clone --filter=blob:none https://github.com/waywaycoffee/AcquireEnglish.git （用 --filter=blob:none 避免拉取 4.4G 的完整 .git，按需取文件），然后 cd AcquireEnglish && git checkout main。
- 之后所有相对路径都基于仓库根目录；本任务只动 docs/ai漫剧 下的文件。
- 云端没有本机密钥与评委 key：不要去找 judge_config.json / SSH key，按下面的降级规则处理，不要卡住。

【0. 认领】
1. 先 python3 docs/ai漫剧/queue_claim.py status 看全局状态。若 _llm_work/rewrite_queue.json 有 pending 的低分书，优先处理（见步骤5）；否则用 python3 docs/ai漫剧/queue_claim.py next --owner automation-cloud --json 原子认领下一本（自动跳过他人认领的）。若无书可领，先 python3 docs/ai漫剧/queue_claim.py gc 清理过期租约再试一次；仍无书则输出「队列已全部完成」并结束。
2. 认领后立刻 python3 docs/ai漫剧/queue_claim.py heartbeat --owner automation-cloud <书名> 续租，写作中每完成 2 章续租一次。若发现草稿 mtime 正被别人更新，release 租约并结束本轮，不要抢写。

【1. 必读规范与任务包】
- 写作规范：docs/ai漫剧/_llm_work/WRITING_GUIDE.md（v2 融入式），严格遵守。
- 评分细则：docs/ai漫剧/_llm_work/WEBNOVEL_RUBRIC.md；目标 percentile ≥90 PASS_HIGH；全书共性弱项=角色平衡度，须给配角独立动机与台词，避免工具人。
- 达标样章：docs/ai漫剧/_llm_work/agent_drafts/071_修仙_守药园那一夜.ch01.md，动笔前完整读一遍。
- 任务包：docs/ai漫剧/_llm_work/agent_tasks/<书名>.json，per_chapter 8 项，每项 no 与 words，每词含 word/gloss/first/mark。mark 是本章必须使用的标注形态：首现【word 释义】，复现 word【释义】。逐字照抄 mark，不改释义、不加括号、不换词形，每词每章只标一次。任务包很长，先用脚本提取每章 mark 清单再动笔，不要整读。

【2. 创作（由你直接写草稿）】
- 先设计整部：3 个中文名人物（前后一致）、一个埋到底的反转、8 章起承转合；按书名题材定场景道具。
- 每章先把该章所有词分配到具体情节节点（谁在哪、做什么、为何此刻需要这个词），再写正文。
- 逐章写正文到 docs/ai漫剧/_llm_work/agent_drafts/<书名>.chNN.md（NN=01..08），只输出正文，不要章名/markdown/说明。
- 硬性要求：每章 ≥1400 汉字（留 5% 余量）；本章 words 每个都用掉、只标一次；只用词表内英文；一行最多 2 个标注（≥3 必拆）；严格照 per_chapter 分章，不漏词不挪章；单词必须长在故事里（物件被看见/拿起/使用/损坏，动作有后果，抽象词落在判断/对白/回忆），禁止整行词表罗列、分号串词、「想起X想起Y」排比、拿手册清单当借口念词、串题材、空洞句式；对白像真人说话，开头直接进场景，章末留具体钩子。

【3. 每章自检】
- 按任务包 mark 精确串逐章比对：每词 count==1、形态正确（首现/复现写反是最大失分源，写完必须批量转形）。
- 词池−本章清单差集检查：本章禁词连裸英文都不能出现。
- 段内【总数 ≥3 预警、≥4 必拆；汉字数 ≥1400；检查裸英文；草稿勿留作者笔记残句。

【4. 全链验收（任一 FAIL 就修草稿重跑，直到全过）】
python3 docs/ai漫剧/check_literary.py --drafts <书名> → python3 docs/ai漫剧/agent_assemble.py <书名>（须见 [OK]）→ python3 docs/ai漫剧/verify.py（新稿书名不得出现在错误列表）。

【5. 打分与分层（云端降级）】
- 云端没有评委 key：先尝试 python3 docs/ai漫剧/_llm_work/webnovel_score.py <书名> --judge。若报缺 key / 调用失败，跳过打分、不要阻塞：把 percentile 记为 null、verdict 记为 UNJUDGED，并在报告里写明「云端无评委 key，评分待本机补跑」。
- 若 --judge 成功，按 percentile 分层：LOW(<35) 按 weak_dims 定向重写弱项章节；35–70 improve；≥70 达标出队，目标 ≥90；同一本最多重写 2 次防死循环。
- UNJUDGED 时不做低分重写，按「验收全过即达标」处理，等本机补分后再决定是否重跑。
- 若处理的是 pending 低分书，按 rewrite_queue.json 的 weak_dims 修改对应章节，重走步骤4→5，复评 ≥70 后登记。

【6. 登记与提交】
- python3 docs/ai漫剧/queue_claim.py register --owner automation-cloud <书名>（有分数再加 --score <percentile> --verdict <verdict>）。
- 更新 docs/ai漫剧/_llm_work/QUEUE_STATUS.md 顶部进度（新书要点、经验教训）。
- 精确提交，只 add 本次实际改动的文件：git add docs/ai漫剧/books/<书名>.md docs/ai漫剧/books_index.json docs/ai漫剧/_llm_work/handover_progress.json docs/ai漫剧/_llm_work/draft_signatures.json docs/ai漫剧/_llm_work/QUEUE_STATUS.md docs/ai漫剧/_llm_work/progress/<书名>.json docs/ai漫剧/_llm_work/rewrite_queue.json docs/ai漫剧/_llm_work/scores/<书名>.score.json 。绝不 git add -A，绝不提交密钥/缓存/生成文件。
- git commit -m "feat(ai漫剧): 融入式重写 <书名> 全8章并完成验收（云端）"。
- push 分两种情况：
  a) 云端已连接 GitHub 连接器且能写：git push origin main（被拒先 git pull --rebase origin main 再 push）。
  b) 无写凭证 / push 失败：不要强推、不要卸载或重置。执行 git format-patch -1 HEAD -o /tmp/cloud_patch/ ，把生成的 .patch 作为任务产物输出，并在报告里明确写「云端无 push 权限，需本机执行 git am /tmp/cloud_patch/*.patch 并 push」。此时本轮仍算创作完成。

【7. 收尾】
报告：书名、汉字数、验收结果、打分结果（或 UNJUDGED）、commit hash、push 状态（成功 / 需本机应用 patch）、以及 status 显示的当前完成数/剩余数。

【红线】每英文词必须长在故事里；只用词表内英文且标注形态逐字照 mark；每章 ≥1400 汉字、每行 ≤2 标注；精确 git add，不提交密钥/缓存/无关文件；不修改 ECS/App 代码，本任务只做小说稿；云端不接触任何本机密钥文件。
```

---

## 三、手机端怎么接着干

- 云电脑任务的数据存在云端、多端同步：手机上打开 WorkBuddy（同一账号），在任务列表里就能看到这条任务，点进去可查看进度、继续追问（例如「下一本继续」）。
- 悬浮任务卡片会显示类型为「云电脑」；云端任务没有「打开文件夹」入口（产物在云端，不在本机）。
- 想把云端产物落到本机：用「另存为 / 复制 Markdown」，或在云端产出 patch 后由本机 `git am` 应用。

## 四、已知限制（务必知道）

1. **跨端互斥**：本机那条每小时的「AI漫剧小说生产线」自动化必须暂停，否则本机与云端各持一份 `claims.json`，会抢同一批书、重复创作。切换前先把本机任务设为 PAUSED。
2. **评委 key 不上云**：`judge_config.json` 是 gitignore 的密钥，按项目红线不上传。云端首轮多为 UNJUDGED，需本机补跑评分。
3. **push 凭证**：云端命令行 `git push` 是否有写权限取决于 GitHub 连接器能否提供凭证；不确定时走 patch 降级，别强推。
4. **BETA 限制**：云电脑不支持专家团/技能套件；本地技能、连接器使用前会自动上传云端。云端定时任务能力以客户端实际界面为准（部分版本显示「云端即将上线」），若无入口就在云电脑里手动新建任务触发。

## 五、迁移步骤清单

1. [ ] 用 WorkBuddy 客户端把本机「AI漫剧小说生产线」自动化设为 **PAUSED**。
2. [ ] 左上角运行位置切到「云电脑 BETA」。
3. [ ] 连接 GitHub 连接器（提供 push 写凭证）。
4. [ ] 新建云端任务，粘贴「二、任务指令」整段发送 → 手机端确认能看到该任务。
5. [ ] 若客户端有「云端定时任务」入口，按每小时一次创建，替代原本机定时任务。
6. [ ] 首轮观察：确认能 clone、认领、创作、验收、登记；打分 UNJUDGED 与 push patch 降级属预期，不算失败。
