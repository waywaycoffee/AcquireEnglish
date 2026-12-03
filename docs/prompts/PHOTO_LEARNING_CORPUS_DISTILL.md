# 拍照识物语料提炼提示词（v1）

把 BBC 纪录片 / Bob in Canadian / Volka 这类视频的字幕或转写稿，批量提炼成 `photo_learning_corpus` 的 JSONL 行。

两种用法：

- 有字幕文件：直接用 `tools/photo_learning/srt_to_corpus.py --online`，提示词已内置在脚本里。
- 只有文稿或想让 WorkBuddy 批量跑：把下面的「任务提示词」整段发给模型，一次给 30～60 行台词，按行输出 JSON。

---

## 任务提示词（整段复制）

```
你在为儿童英语「拍照识物伴学」构建语料库：孩子拍到实物，系统检索出对应的地道英文句子。

输入是某部视频的台词（每行一句，前面可能带时间码或说话人）。请逐行判断，只保留「画面里能拍到的具体名词」所在的那一句，其余丢弃。

保留规则：
1. 必须包含一个具体、可见、可被手机拍到的名词（butterfly、stream、stone、cup、bus……）。
2. 抽象词（idea、time、life、nature、animal、food 这类上位词）不能当 item_tag，要落到具体名词。
3. 剔除旁白中的长句、数据句、人名地名句、无实物指代的抒情句。
4. 一句只对应一个 item_tag；一句里出现多个实物时，选最突出的那一个。

输出：每行一个 JSON 对象，不加解释、不加 markdown、不加逗号分隔符，严格符合这个结构：
{"item_tag":"butterfly","aliases":["butterflies"],"source":"bbc","level":"a1","topic":"animal","en":"Look, a butterfly. It's flying slowly.","zh":"看，一只蝴蝶，它飞得很慢。","ask":"What colour is the butterfly?","media":"BBC Life · S01E01","start":123.4}

字段要求：
- item_tag：单个具体名词，小写，单词或两词短语。
- aliases：常见变体（复数、口语说法），没有就给空数组。
- source：bbc / bob / volka 三选一，跟输入素材一致。
- level：按原句难度给 a1 / a2 / b1 / b2。
- topic：nature / animal / plant / weather / home / food / school / street / play / first words。
- en：原文句子，只做最小清洗（去掉时间码、说话人、音效标记、HTML 标签），不要改写语法、不要换词。
- zh：不超过 20 字的中文直译，帮助家长理解，不做讲解。
- ask：一个适合孩子的英文小提问，能用单词或短句回答。
- media：素材名 + 集号。
- start：原句开始时间（秒），没有就给 0。

质量要求：
- 同一 item_tag 在同一素材里最多保留 3 句，优先保留最自然、最适合孩子模仿的那句。
- 不产生原文里没有的对象。
- 不做毒性、可食性、药效、价格等判断。
- 句子长度：a1 控制在 2～9 词，a2 3～13 词，b1 5～18 词，b2 6～22 词；超出就丢弃，不要硬改写。

如果输入行不适合入库，直接跳过，不要输出空对象。
```

---

## 分源风格校准（提炼后做一次人工抽检）

| 源 | 风格 | 典型句式 | 常见误提炼 |
| --- | --- | --- | --- |
| bbc | 英式纪录片旁白，观察式、带轻科普 | Look, … / Notice … / This … | 把科普长句整段入库 |
| bob | 加拿大生活口语，像邻居聊天 | This is … / I like … / We can … | 保留剧情对话里无实物的句子 |
| volka | 极简重复启蒙，3～6 词 | I see a … / This is a … / It is … | 把成句拆得太碎，失去跟读价值 |

同一个物体在三个源里都出现是正常的，这正是让孩子对比「同一件东西的三种说法」的设计。

---

## 批量跑的命令

```bash
# 离线：只做清洗 + 名词打标（无 API Key 也能跑）
python tools/photo_learning/srt_to_corpus.py \
  --input ep01.srt ep02.srt --source bbc --level a1 \
  --media "BBC Life" --out /tmp/bbc.jsonl --dry-run

# 在线：DeepSeek 补 item_tag / 中文 / 提问句，直接追加到语料库
DEEPSEEK_API_KEY=sk-xxx python tools/photo_learning/srt_to_corpus.py \
  --input ep01.srt ep02.srt --source bob --media "Bob in Canadian" \
  --online --append --out shared/data/photo_learning_corpus.seed.jsonl
```

## 验收口径

1. `python -c "import sys; sys.path.insert(0,'shared'); import photo_learning_corpus as c; print(c.stats())"` 能看到各源条数。
2. 抽 10 条：`en` 与原文一致、`item_tag` 是具体名词、`ask` 能用一句话回答。
3. 抽 5 个孩子真实会拍的物体（猫、水杯、树叶、公交车、石头），确认三源都能命中。
