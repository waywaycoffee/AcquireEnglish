# Learning value + CEFR audit (interest-loose)

- Rows: **148** · transcript-backed: **137** · high-conf CEFR: **118** · uncertain: **30**
- Softsub both: **137** · missing EN: **11**
- Actions: KEEP=148 (follow-up softsub/CEFR only; DROP/REPLACE not redone)

## Pipeline (yesterday → now)

1. Softsub / DeepSeek EN on ECS
2. Pull EN → `tools/video/.work/ingest/subs/bilibili/*/en.srt`
3. `run_skill_ingest.py --reanalyze --write-catalog` → `daily_video_ingest.classify()`
4. learning_help + audience audit → DROP/REPLACE → refill topic ≥20
5. VEA aesthetics **not** used

## Topic after decisions (before swaps)
- travel: KEEP 15 / REPLACE 3 / DROP 3
- film: KEEP 16 / REPLACE 1 / DROP 3
- gaming: KEEP 28 / REPLACE 21 / DROP 5
- campus: KEEP 18 / REPLACE 1 / DROP 1
- workplace: KEEP 12 / REPLACE 2 / DROP 6
- tech: KEEP 15 / REPLACE 0 / DROP 5
- daily_life: KEEP 11 / REPLACE 0 / DROP 9

## Example level changes
| id | prev→new | wpm | skill | conf |
|---|---|---:|---|---:|
| `loose-bilibili-tech-BV1ms411a7LH` | C1→A2 | 110.4 | listening_explain | 0.9 |
| `loose-bilibili-tech-BV1zt4y1Z75v` | B2→C1 | 194.9 | listening_explain | 0.9 |
| `loose-bilibili-travel-BV1h8411V7Qy` | A2→B1 | 142.1 | shadowing | 0.9 |
| `loose-bilibili-gaming-BV12QKNeNEXb` | A0→C1 | 186.5 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV1N5b96eE5Y` | A2→A1 | 93.9 | shadowing | 0.9 |
| `loose-bilibili-gaming-BV1ynbv62EXb` | B1→A1 | 70.7 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV1iU1AzKEHu` | B2→C1 | 171.6 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV1Eg411B7k5` | A2→C1 | 201.5 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV195k8zYERK` | B1→B2 | 147.0 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV1mN4y1B7qY` | A2→A1 | 75.7 | listening_explain | 0.9 |
| `loose-bilibili-gaming-BV1rY4y1372B` | B2→A1 | 75.6 | listening_explain | 0.9 |

## DROP
| help | topic | title | flags |
|---:|---|---|---|
| 0 | travel | 啃下英语播客EnglishPod 365全集 之 第1-100集  彻底搞定 英语听力 英语口语【中英字幕】 | absurd_duration |
| 13 | workplace | 【全集】超实用听力口语方法课 | non_en |
| 19 | gaming | Gaming English · AAA/Genshin · 4K HDR《最后生还者 第一部》电影剪辑版丨全 | absurd_duration |
| 19 | travel | 【A1英语】（52集全）英语听力不再难，A1级别实战练习！丨英语听力练习丨A1 English Listeni | absurd_duration |
| 19 | film | BBC六分钟英语-初级版 Real Easy English 2025+2026合集持续更新中 | absurd_duration |
| 19 | film | Let&#x27;s Talk in English 2026年1月 | absurd_duration |
| 19 | campus | 牛津大学官方出品！Oxford Spoken English 重塑你的英语表达 | absurd_duration |
| 19 | daily_life | BBC Real Easy English｜日常英语合集·中英双语字幕 | absurd_duration |
| 19 | daily_life | 【英语-合集】情景会话系列（40+） English conversation 英语情景会话40集全 | absurd_duration |
| 19 | workplace | 【享受英语讲座：播客】享受英语讲座：播客｜Enjoy English Talks 初级到中级｜3集合集｜英语听 | absurd_duration |
| 19 | tech | 慢速英语听说训练学习视频Slow Easy English（英文课程篇）听不懂算我输 | absurd_duration |
| 19 | tech | 专为英语小白准备的英语播客-Special English Podcast 慢速英语CGTN | absurd_duration |
| 19 | tech | 【Easy English】油管几千万播放，日常生活对话，日常英语口语练习素材，最新最全合集，英语口语/英语听 | absurd_duration |
| 19 | daily_life | Real Easy English | absurd_duration |
| 20 | travel | Travel English · airport hotel sightseeing · 旅行·零基础·小学· | non_en |
| 20 | daily_life | Daily English · everyday routine vlog · 日常生活·A1·高中·挑战合集 | non_en |
| 27 | daily_life | 【EnglishPod】英语口语听力阅读学习视频（365期全对话文本持续更新）【上】 | absurd_duration |
| 28 | workplace | 英语会话 / 2025年 / English Conversations / BBC Learning Eng | mega_dump |
| 33 | tech | 每日英语听写 Daily English Dictation 1-400 | absurd_duration |
| 34 | film | American Spoken English- Master Spoken English-Tape 01- | absurd_duration |
| 34 | daily_life | Basic English Conversation Practice for Kids  Conversat | absurd_duration |
| 34 | workplace | 【合集一】All Ears English / 外教交互性讨论口语 / 双语字幕 | mega_dump |
| 34 | workplace | Easy English Podcast 【新手英语播客】 | mega_dump |
| 34 | tech | 轻松英语/街头采访英语口语&amp;文化教程(38集全，easy english，雅思托福考研) | mega_dump |
| 44 | daily_life | 听力干货200集全 轻松学英语 Effortless English | absurd_duration |
| 44 | gaming | Intermediate English Listening - Minecraft LIVE (Part 1 | mega_dump |
| 44 | workplace | BBC Real Easy English 真正简单的英语 系列播客 2024 | mega_dump |
| 44 | daily_life | 1500 Daily English Sentences _ Listen, Repeat _ Speak E | mega_dump |
| 70 | gaming | Gaming English · Resident Evil 4 · 【完结】《生化危机4重制版》4K无解说观 | absurd_duration |
| 72 | gaming | Gaming English · AAA/Genshin · 【玩游戏学英语】荒野大镖客2 | absurd_duration |
| 72 | gaming | Gaming English · Resident Evil 4 · 【4K英文】生化危机4：重制版 全流程实 | absurd_duration |
| 85 | daily_life | 【Lucy Max】 Basic English Conversation Practice for Kids | absurd_duration |

## REPLACE (lowest help)
| help | topic | cefr_status | title |
|---:|---|---|---|
| 38 | travel | level_uncertain | 恐怖游戏《The Guidelines : Hotel Napoli》直播实况全流程 |
| 38 | travel | level_uncertain | [432] black stockings at the hotel |
| 38 | travel | level_uncertain | 《Hotel Lobby》—马思唯 &amp; 艾志恒Asen |
| 43 | workplace | level_uncertain | Business English · workplace meeting interview · 职 |
| 43 | film | level_uncertain | 【老友记中级跟读】Shadowing English Firends#1 - Word  testi |
| 43 | workplace | level_uncertain | 【英语字幕】商务英语学习播客 Confident Business English 英语外教课程 职 |
| 43 | gaming | level_uncertain | Minecraft双语教学1 / 活过第一晚！ |
| 43 | campus | level_uncertain | [45集全]初级慢速英语对话 多场景下的英语对话 动画视频(清晰美音-有字幕)-Daily Engl |
| 54 | gaming | level_uncertain | 《我的世界》英语课 #14：修建铁轨（地道慢速英语） |
| 54 | gaming | level_uncertain | 《我的世界》英语课 #26：下界生存（中英字幕，地道慢速英语） |
| 54 | gaming | level_uncertain | Zelda Breath of the Wild - All Cutscenes The Movie |
| 59 | gaming | level_uncertain | Learn English with Minecraft Hardcore #19 - Desert |
| 59 | gaming | level_uncertain | Gaming English · AAA/Genshin · 【中英双字】《战神》纪录片「God o |
| 64 | gaming | level_uncertain | Learn English with Minecraft Hardcore #14 - Enchan |
| 64 | gaming | level_uncertain | Gaming English · AAA/Genshin · 【跟原神学英语】7.3版本PV：「她所 |
| 64 | gaming | level_uncertain | Gaming English · AAA/Genshin · 【跟原神学英语-米提亚】角色pv、角色 |
| 64 | gaming | level_uncertain | Gaming English · AAA/Genshin · 【跟原神学英语-钟离篇】素材：角色pv |
| 74 | gaming | low_confidence | Learn English with Minecraft Hardcore #15 - Diamon |
| 82 | gaming | low_confidence | [双语/MrFudgeMonkeyz] MrFudgeMonkeyz plays Minecraft |
| 82 | gaming | low_confidence | 《我的世界》英语课 #24：农场烘焙（中英字幕，地道慢速英语） |
| 87 | gaming | low_confidence | 在Roblox努力講英語的Ado / Ado trying her best to speak En |
| 92 | gaming | low_confidence | Gaming English · AAA/Genshin · 【跟原神学英语】过场动画 - 【折枝落 |
| 92 | gaming | low_confidence | Gaming English · AAA/Genshin · 【跟原神学英语-提纳里】角色pv，角色 |
| 98 | gaming | classified | Gaming English · Resident Evil 4 · 【4K60帧】《生化危机4重制 |
| 100 | gaming | classified | Gaming English · AAA/Genshin · 4K 21:9 收藏级 / 荒野大镖客 |
| 100 | gaming | classified | Gaming English · AAA/Genshin · GTAV｜《难兄难弟》剧情双语 |
| 100 | gaming | classified | Gaming English · Resident Evil 4 · 【4K学习版】Leo《生化危机 |
| 100 | gaming | classified | Gaming English · Resident Evil 4 · 《生化危机4 重制版》剧情动画 |

## KEEP top learning_help
| help | topic | level | skill | title |
|---:|---|---|---|---|
| 100 | film | A1 | listening_explain | Movie clip English · film drama series · 影视·零基础· |
| 100 | gaming | A2 | listening_explain | Minecraft gameplay English · gaming walkthrough  |
| 100 | daily_life | C1 | listening_explain | Daily English · everyday routine vlog · 日常生活·零基础 |
| 100 | campus | A1 | listening_explain | Campus life English · university student life ·  |
| 100 | campus | A1 | shadowing | Campus life English · university student life ·  |
| 100 | daily_life | B2 | oral_scene | Daily English · everyday routine vlog · 日常生活·B2· |
| 100 | tech | C1 | listening_explain | Tech review English · science news gadget · 科技·B |
| 100 | travel | C1 | listening_explain | Travel English · airport hotel sightseeing · 旅行· |
| 100 | daily_life | B2 | listening_explain | Daily English · everyday routine vlog · 日常生活·A2· |
| 100 | daily_life | B2 | listening_explain | Daily English · everyday routine vlog · 日常生活·B1· |
| 100 | daily_life | A2 | listening_explain | Daily English · everyday routine vlog · 日常生活·零基础 |
| 100 | daily_life | A1 | oral_scene | Daily English · everyday routine vlog · 日常生活·A1· |

## Final snapshot (post-swap)
- KEEP **148** · DROP/trim **56**
- Topics `{'film': 20, 'gaming': 28, 'campus': 20, 'workplace': 20, 'tech': 20, 'daily_life': 20, 'travel': 20}` · gaps `{'travel': 0, 'film': 0, 'gaming': 0, 'campus': 0, 'workplace': 0, 'tech': 0, 'daily_life': 0}`
- Softsub `{'both': 115, 'missing': 33}`
- Transcript-backed **115** · high-conf CEFR **100** · uncertain/no-EN **48**


## Softsub follow-up (2026-12-06)

- Softsub both: **116** → **137** (zh-only/missing EN: **32** → **11**)
- Transcript-backed: **115** → **137** · high-conf CEFR: **100** → **118**
- Uncertain / no-EN: **48** → **30**
- DeepSeek zh2en ok: 21 · softsub fetch ZH-only: 6 · still both-missing: 11
- skill-analyze --reanalyze: analyzed 137 · level_changes 19 · {'review': 19, 'keep': 118}
