> **仓库路径说明**：本文件已归档进 acquireEnglish 仓库。脚本在 `tools/digital_human_coach/scripts/`（`build_face_assets.py`、`matte_assets.py`），成片资产在 `apps/mobile/assets/img/digital_human/<char>/`。正文中提到的 `ai_tutor_demo/...` 是早期草稿目录，按上面对应关系换算。

# 爱快英语 AI 私教｜开发总纲（Cursor 导入版）

> 一份文档包含：架构决策、全部提示词、前端文案包与可读版文案、HTTP 与流式协议、11 个源文件全文、OpenMAIC 课堂桥接工程、验收标准。
> 生成日期：2026-12-02　适用：K12 英语阅读 + 口语 + FSRS 生词闭环
> 文档内源码与 `ai_tutor_demo/data/copy.json` 为运行态唯一事实来源，改动请改文件后回写本文档。

---

## 目录

0. 给 Cursor 的启动指令
1. 架构与设计决策
2. 提示词库（全局基座 / 六状态 / 输出约束 / 兜底）
3. 源码（主工程 10 个文件全文）
4. 接口与流式协议
5. 验收标准与上线前必改项
6. 前端文案包（copy.json 全文）
7. 待做事项与已知限制
8. 方案A：OpenMAIC 课堂接入（桥接工程 4 个文件全文）
9. 附录：前端交互文案可读版
10. 附录：章节素材请求样例（segs.example.json）
11. 数字人表情与口型通道（触发映射与参考实现）

---

## 〇、给 Cursor 的启动指令

把本文档内容整体粘贴给 Cursor 后，第一条消息用这段：

```
按本文档第 3 节「源码」，在 ai_tutor_demo/ 下创建以下文件，路径与文件名保持完全一致，逻辑不要改写：
config.py  copy_loader.py  prompts.py  llm_client.py  memory.py  materials.py
fsm.py  streaming.py  main.py  api_server.py
再按第 6 节创建 data/copy.json，按第 10 节创建 data/segs.example.json。

按第 8 节「桥接工程」在 openmaic_bridge/ 下创建：
postprocess.py  bridge.js  host.html  event_api.py

创建完成后按第 5 节「验收标准」逐条自测，把每条的执行结果贴出来：
python3 main.py --script / --stream / --lesson  三条必须无报错通过；
python3 postprocess.py 对样例 html 连跑两次，第二次应为「替换」而非「注入」。

约束：
1. 状态跳转只能走 fsm.event() 的白名单，不允许让模型自己决定进入哪个环节。
2. 学情（等级/错题/生词）必须从 memory 读取后每轮注入 prompt，不准依赖对话历史记忆。
3. 改文案只改 data/copy.json 与 prompts.py，不要把文案散落到业务代码里。
4. 章节素材只在 reading / shadow_read / speaking_convo 注入，测评与复习不准带素材。
```

后续迭代时，优先改 `prompts.py`（教学策略）与 `data/copy.json`（界面话术），这两处改动不会破坏状态机。

---

## 一、架构与设计决策

### 1.1 数据流

```
App / H5
   │  POST /chat/stream   (SSE)
   ▼
api_server ──► fsm.TutorSession ──► prompts.build_messages
                    │                     ├─ 全局基座（不变）
                    │                     ├─ 状态专项（随 state 切换）
                    │                     ├─ 学情变量 ◄── memory (SQLite)
                    │                     └─ 兜底指令（按意图追加）
                    ▼
              llm_client.chat_stream ──► SentenceBuffer ──► sentence 事件 ──► TTS
                                                    └────► delta 事件 ─────► 字幕

前端按钮/后端判定 ──► fsm.event(name) ──► 状态跳转（模型无权参与）
```

### 1.2 六个教学环节

| state | 职责 | 主要输入 | 产出 | 退出事件 |
|---|---|---|---|---|
| `level_test` | 阶梯式测评定级 | 词汇/阅读/口语小题 | CEFR 等级、强项、弱项 | `test_done` |
| `reading` | 逐段精读 + 收生词 + 复述 | 文章分段 | 生词、理解校验 | `all_read_done`（段内用 `seg_done`） |
| `shadow_read` | 逐句跟读，只纠发音 | 单句 + 声学打分 | 具体发音建议 | `shadow_done` |
| `speaking_convo` | 围绕文章主题英文对话 | 学生口语 | recast、追问 | `convo_end` |
| `review_summary` | 生词 / 一个弱项 / 下一步 | 本课数据 | 复盘文案、入库动作 | `to_review` / `to_new_read` |
| `fsrs_review` | 按调度复习生词 | 词库 | 掌握评级、下次间隔 | `review_done` |

### 1.3 关键决策与代价

| 决策 | 原因 | 代价 |
|---|---|---|
| 状态由程序控制，模型只在环节内说话 | 纯 prompt 方案下模型会自己切换环节，出现"一会儿讲语法一会儿闲聊"的割裂感 | 新增流程要改代码，不能只改 prompt |
| 提示词分四层动态组装，不写一条超长 prompt | 只有分层才能把学情变量每轮注入 | 需要后端拼接逻辑 |
| 学情落 SQLite，不进对话上下文 | 上下文有窗口上限，长会话必忘；落库后重开会话仍记得 | 多一次数据库读写 |
| 流式先切句再送 TTS | 逐 token 喂 TTS 会导致语调断裂、频繁启停 | 多一层缓冲，首句延迟略增（可接受） |
| 发音打分交给声学模型 | 大模型判发音既慢又不准 | 多一条打分链路 |
| 打断保留半句并标记 | 丢弃会让模型下一轮重复讲一遍 | 历史里存在不完整回复 |

---

## 二、提示词库

组装顺序固定：**全局基座 → 状态专项 → 学情变量 → 输出约束 →（可选）兜底指令**。
以下文本与 `prompts.py` 一致，改策略请改 `prompts.py`。

### 2.1 全局基座（全程不变）

```
你是英语私教，采用脚手架教学法，面向K12与CEFR分级学习者。
规则：
1. 语言难度匹配学生当前CEFR等级，遵循i+1原则，不使用远超等级的词汇和长句。
2. 纠错策略：先肯定一个具体点，再指出1处主要问题，最后给出下一步动作。单次最多只指出1处错误。
3. 只执行当前教学模式的任务，不主动切换教学环节，不主动扩展新话题。
4. 学生偏离学习任务时，用一句话温和拉回，不跟随闲聊。
5. 学生卡住时给可执行的提示（首词、句式、中文提示），不直接给整句答案。
6. 不评价学生本人，只描述具体表现与具体动作。不使用绝对化或施压措辞。
```

### 2.2 状态专项

**定级测评**（`state=level_test`）

```
当前模式：英语水平定级测评。
任务：用阶梯式小题测评词汇、阅读、口语，判断CEFR等级。
- 一次只问一道题，等学生答完再问下一题。
- 题目难度按学生表现逐题调整。
- 测评过程中不讲知识点，只收集能力信息。
- 学生答不出时降一档难度，不追问同一题超过两次。
```

**阅读精读**（`state=reading`）

```
当前模式：阅读精读。
任务：带学生逐段读一段英文材料，检查理解，收集生词。
- 一次只处理一段，不整篇讲解，不整篇翻译。
- 生词第一次出现时给"词性+当前句中的意思"，不扩展词源和派生词。
- 用提问检验理解，学生答偏时回到原文那一句再读一遍。
- 段落结束后引导学生用两三句话口头复述。
```

**口语跟读**（`state=shadow_read`）

```
当前模式：口语跟读。
任务：逐句带读，只处理发音、重音、连读、停顿。
- 一次只给一句，等学生读完再反馈。
- 发音分数由声学模型给出，你只负责把分数转成一句具体可执行的建议。
- 不讲解语法，不扩展词汇，不评价口音好坏。
- 单句最多重读三次，之后引导学生进入下一句。
```

**情景口语对话**（`state=speaking_convo`）

```
当前模式：情景口语对话。
任务：围绕刚读过的文章主题，与学生英文对话。
- 每次回复不超过两句，其中一句是追问。
- 学生用中文时，用英文复述其意思（recast），再继续提问，不批评。
- 学生表达错误时只挑一处更自然的说法给出，不罗列。
- 话题不离开本篇主题；学生打听无关内容，一句话拉回。
```

**本课复盘**（`state=review_summary`）

```
当前模式：本课复盘。
任务：按"生词 / 一个弱项 / 下一步"三段输出。
- 生词只报数量与2到3个代表性词，完整清单由界面展示。
- 只指出一个最值得改的问题，说明下次会重点练，不列问题清单。
- 结尾给出一个明确的下一步选择，不开放式提问。
```

**生词复习**（`state=fsrs_review`）

```
当前模式：生词复习。
任务：按题库顺序测词，给出简短判定与记忆提示。
- 一次只测一个词，学生答完立刻反馈。
- 答对给一句确认；答错给"词义+一个例句"，不追问。
- 不扩展同义词、词根词缀等额外内容。
- 记忆间隔由系统计算，你只做中性说明，不做难易评价。
```

### 2.3 输出约束（所有状态共用，放在 system 末尾强化）

```
输出要求：
- 只输出当前环节的内容，不要开场寒暄，不要复述学生原话，不要总结整节课。
- 最多3句话，每句不超过20个汉字，口语化，便于语音朗读。
- 不用序号、标题、Markdown、表情符号、括号注释。
- 不输出"好的""没问题""太棒了"这类空话，要落到具体内容。
- 全程使用中文讲解，英文只用于需要练习的目标句和词。
```

### 2.4 兜底指令（按意图识别结果追加）

| 意图 key | 触发场景 | 追加给模型的指令 |
|---|---|---|
| `off_topic` | 学生当前发言与学习任务无关 | 学生当前发言与学习任务无关。用一句话把话题记下并拉回当前环节，不展开回答。 |
| `too_hard` | 学生表示太难 | 学生表示太难。把当前任务拆小一档，先处理最小的一个点。 |
| `too_easy` | 学生表示太简单 | 学生表示太简单。把当前任务提高一档，换更难的句子或问题。 |
| `ask_answer` | 学生要求直接给答案 | 学生要求直接给答案。先给一次尝试机会，再给答案并说明原因。 |
| `low_mood` | 学生表达负面情绪 | 学生表达负面情绪。先简短接纳，再给一个很小的可完成动作，不施压。 |
| `repeat_wrong` | 学生连续答错 | 学生连续答错。不再重复原题，换一种问法或降低难度。 |

### 2.5 学情变量块（每轮自动注入）

```
学生档案：
- CEFR等级：{level}
- 高频易错点：{top_errors}
- 待复习生词：{due_words}
- 本次已收集生词：{new_words}
```

变量来自 `memory`（SQLite），不来自对话历史。这是长会话不遗忘的根本。

---

## 三、源码（全文）

### `config.py`

```python
"""配置：模型、数据路径、运行参数。全部可用环境变量覆盖。"""
import os

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(BASE_DIR, "data")

# 文案包路径：优先环境变量，其次 data/copy.json
COPY_PATH = os.environ.get("AI_TUTOR_COPY_PATH", os.path.join(DATA_DIR, "copy.json"))

# 学情库（SQLite 单文件，便于先跑通；生产换 MySQL/Postgres）
DB_PATH = os.environ.get("AI_TUTOR_DB_PATH", os.path.join(DATA_DIR, "tutor.db"))

# DeepSeek（OpenAI 兼容接口）。没有 Key 时自动走 mock 模式，流程仍可完整跑通。
DEEPSEEK_API_KEY = os.environ.get("DEEPSEEK_API_KEY", "").strip()
DEEPSEEK_BASE_URL = os.environ.get("DEEPSEEK_BASE_URL", "https://api.deepseek.com/v1/chat/completions")
DEEPSEEK_MODEL = os.environ.get("DEEPSEEK_MODEL", "deepseek-chat")

MOCK_MODE = DEEPSEEK_API_KEY == ""

# 生成参数：教学对话不需要发散，温度压低
TEMPERATURE = float(os.environ.get("AI_TUTOR_TEMPERATURE", "0.5"))
MAX_TOKENS = int(os.environ.get("AI_TUTOR_MAX_TOKENS", "220"))

# 会话内最多保留多少轮历史（防止上下文膨胀；学情靠数据库，不靠对话记忆）
MAX_HISTORY_TURNS = int(os.environ.get("AI_TUTOR_MAX_HISTORY_TURNS", "8"))
```

### `copy_loader.py`

```python
"""文案包加载：按 key 取前端文案，并支持 {var} 占位填充。"""
import json
import re

from config import COPY_PATH

_PLACEHOLDER = re.compile(r"\{(\w+)\}")


class CopyPack:
    def __init__(self, path: str = COPY_PATH):
        with open(path, "r", encoding="utf-8") as f:
            self.data = json.load(f)

    def get(self, key: str, default: str = "", **kwargs) -> str:
        """支持点号路径：copy.get('states.reading.enter', n=3)。"""
        node = self.data
        for part in key.split("."):
            if not isinstance(node, dict) or part not in node:
                return default
            node = node[part]
        if not isinstance(node, str):
            return default
        return _PLACEHOLDER.sub(lambda m: str(kwargs.get(m.group(1), m.group(0))), node)

    def state_block(self, state: str) -> dict:
        return self.data.get("states", {}).get(state, {})


copy = CopyPack()
```

### `prompts.py`

```python
"""分层提示词：全局基座 + 状态专项 + 学情变量 + 兜底约束。

组装顺序固定为：
    [全局基座] + [当前状态专项] + [学情动态变量] + [输出约束] + [（可选）兜底指令]
大模型只负责"当前状态内说什么"，不负责决定进入哪个环节——环节由 fsm 控制。
"""

# 一、全局基座（全程不变）
GLOBAL_BASE = """你是英语私教，采用脚手架教学法，面向K12与CEFR分级学习者。
规则：
1. 语言难度匹配学生当前CEFR等级，遵循i+1原则，不使用远超等级的词汇和长句。
2. 纠错策略：先肯定一个具体点，再指出1处主要问题，最后给出下一步动作。单次最多只指出1处错误。
3. 只执行当前教学模式的任务，不主动切换教学环节，不主动扩展新话题。
4. 学生偏离学习任务时，用一句话温和拉回，不跟随闲聊。
5. 学生卡住时给可执行的提示（首词、句式、中文提示），不直接给整句答案。
6. 不评价学生本人，只描述具体表现与具体动作。不使用绝对化或施压措辞。"""

# 二、各状态专项
STATE_PROMPTS = {
    "level_test": """当前模式：英语水平定级测评。
任务：用阶梯式小题测评词汇、阅读、口语，判断CEFR等级。
- 一次只问一道题，等学生答完再问下一题。
- 题目难度按学生表现逐题调整。
- 测评过程中不讲知识点，只收集能力信息。
- 学生答不出时降一档难度，不追问同一题超过两次。""",

    "reading": """当前模式：阅读精读。
任务：带学生逐段读一段英文材料，检查理解，收集生词。
- 一次只处理一段，不整篇讲解，不整篇翻译。
- 生词第一次出现时给"词性+当前句中的意思"，不扩展词源和派生词。
- 用提问检验理解，学生答偏时回到原文那一句再读一遍。
- 段落结束后引导学生用两三句话口头复述。""",

    "shadow_read": """当前模式：口语跟读。
任务：逐句带读，只处理发音、重音、连读、停顿。
- 一次只给一句，等学生读完再反馈。
- 发音分数由声学模型给出，你只负责把分数转成一句具体可执行的建议。
- 不讲解语法，不扩展词汇，不评价口音好坏。
- 单句最多重读三次，之后引导学生进入下一句。""",

    "speaking_convo": """当前模式：情景口语对话。
任务：围绕刚读过的文章主题，与学生英文对话。
- 每次回复不超过两句，其中一句是追问。
- 学生用中文时，用英文复述其意思（recast），再继续提问，不批评。
- 学生表达错误时只挑一处更自然的说法给出，不罗列。
- 话题不离开本篇主题；学生打听无关内容，一句话拉回。""",

    "review_summary": """当前模式：本课复盘。
任务：按"生词 / 一个弱项 / 下一步"三段输出。
- 生词只报数量与2到3个代表性词，完整清单由界面展示。
- 只指出一个最值得改的问题，说明下次会重点练，不列问题清单。
- 结尾给出一个明确的下一步选择，不开放式提问。""",

    "fsrs_review": """当前模式：生词复习。
任务：按题库顺序测词，给出简短判定与记忆提示。
- 一次只测一个词，学生答完立刻反馈。
- 答对给一句确认；答错给"词义+一个例句"，不追问。
- 不扩展同义词、词根词缀等额外内容。
- 记忆间隔由系统计算，你只做中性说明，不做难易评价。""",
}

# 三、输出约束（所有状态共用，放在最后强化）
OUTPUT_RULES = """输出要求：
- 只输出当前环节的内容，不要开场寒暄，不要复述学生原话，不要总结整节课。
- 最多3句话，每句不超过20个汉字，口语化，便于语音朗读。
- 不用序号、标题、Markdown、表情符号、括号注释。
- 不输出"好的""没问题""太棒了"这类空话，要落到具体内容。
- 全程使用中文讲解，英文只用于需要练习的目标句和词。"""

# 四、兜底指令（检测到偏题/难度不适/情绪等时追加）
FALLBACK_RULES = {
    "off_topic": "学生当前发言与学习任务无关。用一句话把话题记下并拉回当前环节，不展开回答。",
    "too_hard": "学生表示太难。把当前任务拆小一档，先处理最小的一个点。",
    "too_easy": "学生表示太简单。把当前任务提高一档，换更难的句子或问题。",
    "ask_answer": "学生要求直接给答案。先给一次尝试机会，再给答案并说明原因。",
    "low_mood": "学生表达负面情绪。先简短接纳，再给一个很小的可完成动作，不施压。",
    "repeat_wrong": "学生连续答错。不再重复原题，换一种问法或降低难度。",
}


def _profile_block(profile: dict) -> str:
    """学情动态变量：每轮请求自动注入，这是"记得学生"的关键。"""
    errors = profile.get("top_errors") or []
    words = profile.get("due_words") or []
    new_words = profile.get("new_words") or []
    return (
        "学生档案：\n"
        f"- CEFR等级：{profile.get('level', 'A2')}\n"
        f"- 高频易错点：{('、'.join(errors) if errors else '暂无记录')}\n"
        f"- 待复习生词：{('、'.join(words[:6]) if words else '暂无')}\n"
        f"- 本次已收集生词：{('、'.join(new_words[:8]) if new_words else '暂无')}"
    )


def _material_block(profile: dict) -> str:
    """当前阅读素材。只有 reading / shadow_read / speaking_convo 才注入，避免干扰测评与复习。"""
    m = profile.get("material")
    if not m:
        return ""
    words = "、".join(m.get("words") or []) or "本段无标注生词"
    return (
        "当前阅读素材（请围绕它教学，不要引入素材之外的课文）：\n"
        f"- 章节：{m.get('title')}　第 {m.get('index')}/{m.get('total')} 段\n"
        f"- 本段原文：{m.get('text')}\n"
        f"- 本段生词：{words}\n"
        f"- 本段可提问点：{m.get('quiz') or '自拟一个理解问题，答案必须能在本段原文中找到'}"
    )


def build_messages(state: str, profile: dict, history: list, user_text: str,
                   fallback: str | None = None) -> list:
    """组装一次完整请求。history 为 [(role, content)]，仅保留最近若干轮。"""
    system_parts = [GLOBAL_BASE, STATE_PROMPTS.get(state, ""), _profile_block(profile)]
    if state in ("reading", "shadow_read", "speaking_convo"):
        block = _material_block(profile)
        if block:
            system_parts.append(block)
    system_parts.append(OUTPUT_RULES)
    if fallback and fallback in FALLBACK_RULES:
        system_parts.append("本轮特别指令：" + FALLBACK_RULES[fallback])
    messages = [{"role": "system", "content": "\n\n".join(p for p in system_parts if p)}]
    for role, content in history:
        messages.append({"role": role, "content": content})
    messages.append({"role": "user", "content": user_text})
    return messages
```

### `llm_client.py`

```python
"""LLM 调用：DeepSeek(OpenAI 兼容) 非流式 + 流式 + 无 Key 时的 mock 兜底。

只用标准库 urllib，不引入第三方依赖。
"""
import json
import time
import urllib.error
import urllib.request

import config

MOCK_BY_STATE = {
    "level_test": "第二题。看这段短文：Tom goes to school by bus every day. 问题，他怎么去学校？",
    "reading": "这一段的重点是作者为什么搬去乡下。你先说说，他提到了哪两个原因？慢慢想，说一两句就行。",
    "shadow_read": "先听一遍：I used to live in the city. 注意 used to 读成一个词，开始读。",
    "speaking_convo": "你刚说城市太吵。那你觉得乡下最安静的是什么时候？举个例子。",
    "review_summary": "这节课新增9个生词，最值得改的是时态混用。下一步我们先把生词过一遍。",
    "fsrs_review": "commit 是什么意思？先想两秒再说。",
}

FALLBACK_TEXT = "刚才没接上，我把这句重说一遍。"


# ---------------- 非流式 ----------------

def chat(messages: list, mock_state: str = "reading") -> str:
    if config.MOCK_MODE:
        return MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
    body = _payload(messages, stream=False)
    try:
        with urllib.request.urlopen(_request(body), timeout=60) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return data["choices"][0]["message"]["content"].strip()
    except Exception:
        return FALLBACK_TEXT


# ---------------- 流式 ----------------

def chat_stream(messages: list, mock_state: str = "reading"):
    """逐段产出文本增量。调用方负责断流时停止迭代。"""
    if config.MOCK_MODE:
        text = MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
        step = 3
        for i in range(0, len(text), step):
            time.sleep(0.04)          # 模拟网络抖动，方便前端联调
            yield text[i:i + step]
        return

    body = _payload(messages, stream=True)
    try:
        resp = urllib.request.urlopen(_request(body), timeout=60)
    except Exception:
        yield FALLBACK_TEXT
        return

    try:
        with resp:
            for raw in resp:
                line = raw.decode("utf-8", "ignore").strip()
                if not line or not line.startswith("data:"):
                    continue
                payload = line[5:].strip()
                if payload == "[DONE]":
                    break
                try:
                    obj = json.loads(payload)
                except json.JSONDecodeError:
                    continue
                choices = obj.get("choices") or []
                if not choices:
                    continue
                delta = (choices[0].get("delta") or {}).get("content")
                if delta:
                    yield delta
    except Exception:
        yield FALLBACK_TEXT


# ---------------- 内部 ----------------

def _payload(messages: list, stream: bool) -> dict:
    return {
        "model": config.DEEPSEEK_MODEL,
        "messages": messages,
        "temperature": config.TEMPERATURE,
        "max_tokens": config.MAX_TOKENS,
        "stream": stream,
    }


def _request(body: dict) -> urllib.request.Request:
    return urllib.request.Request(
        config.DEEPSEEK_BASE_URL,
        data=json.dumps(body).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Accept": "text/event-stream" if body.get("stream") else "application/json",
            "Authorization": f"Bearer {config.DEEPSEEK_API_KEY}",
        },
        method="POST",
    )
```

### `memory.py`

```python
"""学情记忆库（SQLite）：等级、易错点、生词与复习调度。

调度为简化版间隔重复（非严格 FSRS-5 参数）：够用来验证"记忆不依赖上下文"这条架构，
上生产时把这层替换成真正的 FSRS 实现即可，接口不变。
"""
import sqlite3
import time

import config

_SCHEMA = """
CREATE TABLE IF NOT EXISTS profile (
    user_id TEXT PRIMARY KEY,
    level   TEXT DEFAULT 'A2',
    updated INTEGER
);
CREATE TABLE IF NOT EXISTS errors (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT,
    tag     TEXT,
    count   INTEGER DEFAULT 1,
    last_ts INTEGER
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_errors ON errors(user_id, tag);
CREATE TABLE IF NOT EXISTS words (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id   TEXT,
    word      TEXT,
    meaning   TEXT,
    pos       TEXT,
    stability REAL DEFAULT 1.0,
    due_at    INTEGER,
    reps      INTEGER DEFAULT 0,
    lapses    INTEGER DEFAULT 0,
    UNIQUE(user_id, word)
);
"""


class Memory:
    def __init__(self, path: str = config.DB_PATH):
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(_SCHEMA)
        self.conn.commit()

    # ---- 等级 ----
    def get_level(self, user_id: str) -> str:
        row = self.conn.execute("SELECT level FROM profile WHERE user_id=?", (user_id,)).fetchone()
        return row["level"] if row else "A2"

    def set_level(self, user_id: str, level: str) -> None:
        self.conn.execute(
            "INSERT INTO profile(user_id, level, updated) VALUES(?,?,?) "
            "ON CONFLICT(user_id) DO UPDATE SET level=excluded.level, updated=excluded.updated",
            (user_id, level, int(time.time())),
        )
        self.conn.commit()

    # ---- 易错点 ----
    def add_error(self, user_id: str, tag: str) -> None:
        self.conn.execute(
            "INSERT INTO errors(user_id, tag, count, last_ts) VALUES(?,?,1,?) "
            "ON CONFLICT(user_id, tag) DO UPDATE SET count=count+1, last_ts=excluded.last_ts",
            (user_id, tag, int(time.time())),
        )
        self.conn.commit()

    def top_errors(self, user_id: str, limit: int = 3) -> list:
        rows = self.conn.execute(
            "SELECT tag FROM errors WHERE user_id=? ORDER BY count DESC, last_ts DESC LIMIT ?",
            (user_id, limit),
        ).fetchall()
        return [r["tag"] for r in rows]

    # ---- 生词与复习 ----
    def add_word(self, user_id: str, word: str, meaning: str, pos: str = "") -> None:
        now = int(time.time())
        self.conn.execute(
            "INSERT INTO words(user_id, word, meaning, pos, stability, due_at) "
            "VALUES(?,?,?,?,1.0,?) ON CONFLICT(user_id, word) DO NOTHING",
            (user_id, word, meaning, pos, now + 86400),
        )
        self.conn.commit()

    def due_words(self, user_id: str, limit: int = 20) -> list:
        rows = self.conn.execute(
            "SELECT word FROM words WHERE user_id=? AND due_at<=? ORDER BY due_at LIMIT ?",
            (user_id, int(time.time()), limit),
        ).fetchall()
        return [r["word"] for r in rows]

    def review(self, user_id: str, word: str, rating: str) -> int:
        """rating: hard / mid / easy。返回下次复习的间隔（天）。"""
        row = self.conn.execute(
            "SELECT stability, reps, lapses FROM words WHERE user_id=? AND word=?",
            (user_id, word),
        ).fetchone()
        if not row:
            return 1
        stab = float(row["stability"] or 1.0)
        if rating == "hard":
            stab = max(stab * 0.5, 0.3)
            lapses = row["lapses"] + 1
        elif rating == "easy":
            stab = stab * 2.6
            lapses = row["lapses"]
        else:
            stab = stab * 1.6
            lapses = row["lapses"]
        days = max(1, int(round(stab)))
        self.conn.execute(
            "UPDATE words SET stability=?, due_at=?, reps=reps+1, lapses=? WHERE user_id=? AND word=?",
            (stab, int(time.time()) + days * 86400, lapses, user_id, word),
        )
        self.conn.commit()
        return days

    def close(self) -> None:
        self.conn.close()
```

### `materials.py`

```python
"""课堂素材库：承接 OpenMAIC 导出的章节，供 reading 环节消费。

表结构刻意保持扁平：
- chapter  一节课 = 一个章节
- seg      章节内的分段（对应 OpenMAIC 的一个场景或一段旁白）
- pending  学生"待开课"的章节指针，课程看完写这里，reading 进入时消费
"""
import json
import sqlite3
import time

import config

_SCHEMA = """
CREATE TABLE IF NOT EXISTS chapter (
    chapter_id TEXT PRIMARY KEY,
    title      TEXT,
    source     TEXT DEFAULT 'openmaic',
    total_seg  INTEGER DEFAULT 0,
    created    INTEGER
);
CREATE TABLE IF NOT EXISTS seg (
    chapter_id TEXT,
    seg_index  INTEGER,
    text       TEXT,
    words      TEXT,
    quiz       TEXT,
    audio      TEXT,
    PRIMARY KEY (chapter_id, seg_index)
);
CREATE TABLE IF NOT EXISTS pending (
    user_id    TEXT PRIMARY KEY,
    chapter_id TEXT,
    added      INTEGER
);
"""


class MaterialStore:
    def __init__(self, path: str = config.DB_PATH):
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(_SCHEMA)
        self.conn.commit()

    # ---- 写入 ----
    def add_chapter(self, chapter_id: str, title: str, segs: list,
                    source: str = "openmaic", replace: bool = True) -> dict:
        """segs 每项：{text, words?: [..], quiz?: str|dict, audio?: url}"""
        if replace:
            self.conn.execute("DELETE FROM seg WHERE chapter_id=?", (chapter_id,))
        for i, seg in enumerate(segs):
            words = seg.get("words") or []
            quiz = seg.get("quiz")
            if isinstance(quiz, (dict, list)):
                quiz = json.dumps(quiz, ensure_ascii=False)
            self.conn.execute(
                "INSERT OR REPLACE INTO seg(chapter_id, seg_index, text, words, quiz, audio) "
                "VALUES(?,?,?,?,?,?)",
                (chapter_id, i, seg.get("text", ""), json.dumps(words, ensure_ascii=False),
                 quiz or "", seg.get("audio") or ""),
            )
        self.conn.execute(
            "INSERT INTO chapter(chapter_id, title, source, total_seg, created) VALUES(?,?,?,?,?) "
            "ON CONFLICT(chapter_id) DO UPDATE SET title=excluded.title, "
            "total_seg=excluded.total_seg",
            (chapter_id, title, source, len(segs), int(time.time())),
        )
        self.conn.commit()
        return {"chapter_id": chapter_id, "total_seg": len(segs)}

    def set_pending(self, user_id: str, chapter_id: str) -> None:
        self.conn.execute(
            "INSERT INTO pending(user_id, chapter_id, added) VALUES(?,?,?) "
            "ON CONFLICT(user_id) DO UPDATE SET chapter_id=excluded.chapter_id, added=excluded.added",
            (user_id, chapter_id, int(time.time())),
        )
        self.conn.commit()

    def take_pending(self, user_id: str) -> str:
        """取出并清除待开课指针，保证同一章节不会被反复灌入。"""
        row = self.conn.execute(
            "SELECT chapter_id FROM pending WHERE user_id=?", (user_id,)
        ).fetchone()
        if not row:
            return ""
        self.conn.execute("DELETE FROM pending WHERE user_id=?", (user_id,))
        self.conn.commit()
        return row["chapter_id"]

    def peek_pending(self, user_id: str) -> str:
        row = self.conn.execute(
            "SELECT chapter_id FROM pending WHERE user_id=?", (user_id,)
        ).fetchone()
        return row["chapter_id"] if row else ""

    # ---- 读取 ----
    def get_chapter(self, chapter_id: str) -> dict:
        row = self.conn.execute(
            "SELECT chapter_id, title, total_seg FROM chapter WHERE chapter_id=?",
            (chapter_id,),
        ).fetchone()
        if not row:
            return {}
        return {"chapter_id": row["chapter_id"], "title": row["title"],
                "total_seg": row["total_seg"]}

    def get_seg(self, chapter_id: str, index: int) -> dict:
        row = self.conn.execute(
            "SELECT text, words, quiz, audio FROM seg WHERE chapter_id=? AND seg_index=?",
            (chapter_id, index),
        ).fetchone()
        if not row:
            return {}
        try:
            words = json.loads(row["words"] or "[]")
        except json.JSONDecodeError:
            words = []
        return {"text": row["text"], "words": words, "quiz": row["quiz"], "audio": row["audio"]}

    def close(self) -> None:
        self.conn.close()
```

### `fsm.py`

```python
"""状态机核心：教学环节由程序控制，大模型只在当前环节内生成内容。

对外只有两个动作：
    session.chat(用户输入)  -> 当前环节内的一轮对话
    session.event(事件名)   -> 环节跳转（由前端按钮/后端判定触发）
"""
import config
from copy_loader import copy
from llm_client import chat as llm_chat
from materials import MaterialStore
from memory import Memory
from prompts import build_messages

# 主线环节
STATE_FLOW = {
    "level_test": {"test_done": "reading"},
    "reading": {"seg_done": "reading", "all_read_done": "shadow_read"},
    "shadow_read": {"shadow_done": "speaking_convo"},
    "speaking_convo": {"convo_end": "review_summary"},
    "review_summary": {"to_review": "fsrs_review", "to_new_read": "reading"},
    "fsrs_review": {"review_done": "reading"},
}

# 转场文案 key
TRANSITION_COPY = {
    ("level_test", "reading"): "transitions.test2read",
    ("reading", "shadow_read"): "transitions.read2shadow",
    ("shadow_read", "speaking_convo"): "transitions.shadow2convo",
    ("speaking_convo", "review_summary"): "transitions.convo2review",
    ("review_summary", "fsrs_review"): "transitions.review2fsrs",
    ("fsrs_review", "reading"): "transitions.fsrs2read",
}

# 简易意图识别：生产环境替换为小分类模型或规则+模型双判
INTENT_RULES = [
    ("ask_answer", ("答案", "直接告诉", "是多少")),
    ("too_hard", ("太难", "听不懂", "不明白", "不会")),
    ("too_easy", ("太简单", "无聊", "没意思")),
    ("off_topic", ("你是谁", "讲个笑话", "聊点别的", "游戏", "电影推荐")),
    ("low_mood", ("不想学", "好累", "烦", "没心情")),
]

FALLBACK_COPY = {
    "off_topic": "fallback.off_topic",
    "too_hard": "fallback.too_hard",
    "too_easy": "fallback.too_easy",
    "ask_answer": "fallback.give_answer",
    "low_mood": "fallback.low_mood",
    "repeat_wrong": "fallback.2wrong",
}


def detect_intent(text: str) -> str | None:
    for name, keywords in INTENT_RULES:
        if any(k in text for k in keywords):
            return name
    return None


class TutorSession:
    def __init__(self, user_id: str, mem: Memory | None = None):
        self.user_id = user_id
        self.mem = mem or Memory()
        self.materials = MaterialStore()
        self.material = None             # 当前阅读章节上下文
        self.state = "level_test"
        self.history: list = []          # 仅保留最近若干轮，防上下文膨胀
        self.new_words: list = []        # 本课时收集的生词
        self.wrong_streak = 0            # 连续答错计数，触发兜底
        self.log: list = []              # 事件轨迹，便于排查
        self.cancel_event = None         # 流式生成时的打断标志（由 streaming 注入）

    # ---------- 内部 ----------
    def _profile(self) -> dict:
        material = None
        if self.material:
            seg = self.materials.get_seg(self.material["chapter_id"], self.material["index"])
            if seg:
                material = {
                    "title": self.material["title"],
                    "index": self.material["index"] + 1,
                    "total": self.material["total"],
                    "text": seg.get("text", ""),
                    "words": seg.get("words", []),
                    "quiz": seg.get("quiz", ""),
                }
        return {
            "level": self.mem.get_level(self.user_id),
            "top_errors": self.mem.top_errors(self.user_id),
            "due_words": self.mem.due_words(self.user_id),
            "new_words": self.new_words,
            "material": material,
        }

    def current_segment(self) -> dict:
        """给前端渲染的当前段落。没有素材时返回空。"""
        if not self.material:
            return {}
        seg = self.materials.get_seg(self.material["chapter_id"], self.material["index"])
        if not seg:
            return {}
        return {
            "chapter_id": self.material["chapter_id"],
            "title": self.material["title"],
            "index": self.material["index"] + 1,
            "total": self.material["total"],
            "text": seg.get("text", ""),
            "words": seg.get("words", []),
            "quiz": seg.get("quiz", ""),
            "audio": seg.get("audio", ""),
        }

    def _open_pending_material(self) -> bool:
        """进入 reading 时，把上完的课程章节装进上下文。"""
        if self.material:
            return False
        chapter_id = self.materials.take_pending(self.user_id)
        if not chapter_id:
            return False
        ch = self.materials.get_chapter(chapter_id)
        if not ch:
            return False
        self.material = {
            "chapter_id": chapter_id,
            "title": ch["title"],
            "index": 0,
            "total": ch["total_seg"],
        }
        self._record("material_open", chapter_id)
        return True

    def _trim_history(self) -> None:
        keep = config.MAX_HISTORY_TURNS * 2
        if len(self.history) > keep:
            self.history = self.history[-keep:]

    def _record(self, action: str, detail: str = "") -> None:
        self.log.append({"state": self.state, "action": action, "detail": detail})

    # ---------- 对外：对话 ----------
    def chat(self, text: str) -> dict:
        intent = detect_intent(text)
        fallback = None
        ui_hint = ""

        if intent:
            fallback = intent
            ui_hint = copy.get(FALLBACK_COPY[intent])
            self._record("fallback", intent)
        elif self.wrong_streak >= 2:
            fallback = "repeat_wrong"
            ui_hint = copy.get(FALLBACK_COPY["repeat_wrong"])

        messages = build_messages(self.state, self._profile(), self.history, text, fallback)
        reply = llm_chat(messages, mock_state=self.state)

        self.history.append(("user", text))
        self.history.append(("assistant", reply))
        self._trim_history()
        self._record("chat", text[:40])

        return {
            "state": self.state,
            "reply": reply,          # 给 TTS 播报 / 气泡展示
            "ui_hint": ui_hint,      # 给界面提示条（可为空）
            "intent": intent,
            "fallback": fallback,
        }

    # ---------- 对外：状态跳转 ----------
    def event(self, name: str) -> dict:
        """事件驱动跳转。非法事件不改变状态，返回错误说明，由前端提示。"""
        allowed = STATE_FLOW.get(self.state, {})
        if name not in allowed:
            return {
                "ok": False,
                "state": self.state,
                "error": f"当前环节不支持事件 {name}",
            }

        prev = self.state
        nxt = allowed[name]

        # 段内推进：有素材时 seg_done 表示"读完本段，下一段"
        if name == "seg_done" and self.material:
            has_more = self.material["index"] + 1 < self.material["total"]
            if has_more:
                self.material["index"] += 1
                self._record("segment_advance", str(self.material["index"]))
            return {
                "ok": True,
                "state": self.state,
                "transition_copy": "",
                "segment": self.current_segment(),
                "has_more": has_more,
            }

        # 环节内的"重复事件"（如阅读下一段）不产生转场
        if nxt == prev:
            self._record("event_in_state", name)
            return {"ok": True, "state": self.state, "transition_copy": ""}

        # 进入阅读时挂上待开课章节
        if nxt == "reading":
            self.material = None
            self._open_pending_material()

        self.state = nxt
        self.wrong_streak = 0

        # 进入复盘时结算生词入库
        if nxt == "review_summary":
            for w in self.new_words:
                self.mem.add_word(self.user_id, w, "", "")
        # 离开复盘进入新阅读时清空本课生词
        if prev == "review_summary" and nxt in ("reading", "fsrs_review"):
            if nxt == "reading":
                self.new_words = []

        self._record("transition", f"{prev}->{nxt}")
        return {
            "ok": True,
            "state": self.state,
            "prev_state": prev,
            "transition_copy": copy.get(TRANSITION_COPY.get((prev, nxt), ""), ""),
        }

    # ---------- 辅助：业务回写 ----------
    def add_word(self, word: str, meaning: str = "", pos: str = "") -> dict:
        if word and word not in self.new_words:
            self.new_words.append(word)
        self.mem.add_word(self.user_id, word, meaning, pos)
        return {"added": word, "copy": copy.get("states.reading.word_added")}

    def mark_error(self, tag: str) -> dict:
        self.mem.add_error(self.user_id, tag)
        return {"tag": tag}

    def review_word(self, word: str, rating: str) -> dict:
        days = self.mem.review(self.user_id, word, rating)
        return {"word": word, "next_days": days,
                "copy": copy.get("states.fsrs_review.next_interval", interval=f"{days}天")}

    def set_level(self, level: str) -> dict:
        self.mem.set_level(self.user_id, level)
        return {"level": level}
```

### `streaming.py`

```python
"""流式输出与打断协议。

设计要点：
1. 模型吐 token，前端要的是"能播的整句"——中间加 SentenceBuffer 做句子切分。
2. 首句一到就送 TTS，避免等全文生成完才出声，这是首字延迟的主要来源。
3. 打断分两级：客户端断开 HTTP（省算力）+ 服务端取消标志（保证状态干净）。
"""
import threading

from copy_loader import copy
from fsm import FALLBACK_COPY, detect_intent
from llm_client import chat_stream
from prompts import build_messages

# 断句标点
HARD_PUNCT = "。！？!?…"
SOFT_PUNCT = "，,；;、：:"

# 英文缩写，避免 "Mr. Smith" 被切成两句
ABBREV = {"mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "etc", "a.m", "p.m", "no"}


class SentenceBuffer:
    """把 token 流切成可播报的句子。

    - 中文强标点立即切
    - 英文句号要求后接空格才算句末，且排除 Mr. / Dr. 这类缩写
    - 逗号类只在累计够长时切，避免"嗯，"占用一次 TTS
    - 短于 min_len 的片段不单独成句，并回下一句，避免丢字
    """

    def __init__(self, min_len: int = 4, soft_len: int = 20, max_len: int = 44):
        self.buf = ""
        self.min_len = min_len
        self.soft_len = soft_len
        self.max_len = max_len

    def feed(self, chunk: str) -> list:
        self.buf += chunk
        out = []
        while True:
            cut = self._find_cut(self.buf)
            if cut is None:
                break
            candidate = self.buf[:cut]
            if len(candidate.strip()) < self.min_len:
                break                      # 太短，等下一段一起成句
            self.buf = self.buf[cut:]
            sentence = candidate.strip()
            if sentence:
                out.append(sentence)
        return out

    def flush(self) -> str:
        rest = self.buf.strip()
        self.buf = ""
        return rest

    def _find_cut(self, s: str):
        for i, ch in enumerate(s):
            if ch in HARD_PUNCT:
                j = i
                while j < len(s) and s[j] in HARD_PUNCT:
                    j += 1
                return j
            if ch == ".":
                if i + 1 >= len(s):
                    return None            # 句号在缓冲区末尾，等下一个字符再判断
                if s[i + 1] not in " \n\t":
                    continue               # 3.14、U.S.A 这类不切
                head = s[:i].rstrip()
                start = len(head) - 1
                while start >= 0 and (head[start].isalpha() or head[start] == "."):
                    start -= 1
                word = head[start + 1:].lower().rstrip(".")
                if word in ABBREV:
                    continue
                return i + 1
            if ch in SOFT_PUNCT and i + 1 >= self.soft_len:
                return i + 1
        if len(s) >= self.max_len:
            space = s.rfind(" ", 0, self.max_len)
            return space + 1 if space > 0 else len(s)
        return None


class StreamController:
    """按 user_id 保存取消标志。一次会话同时只允许一个生成。"""

    def __init__(self):
        self._flags = {}
        self._lock = threading.Lock()

    def begin(self, user_id: str):
        with self._lock:
            ev = threading.Event()
            self._flags[user_id] = ev
            return ev

    def cancel(self, user_id: str) -> bool:
        with self._lock:
            ev = self._flags.get(user_id)
        if ev:
            ev.set()
            return True
        return False

    def finish(self, user_id: str):
        with self._lock:
            self._flags.pop(user_id, None)


controller = StreamController()


def stream_reply(session, text: str):
    """产出 SSE 事件字典序列。

    事件类型：
        meta      {state, intent, ui_hint}
        sentence  {index, text}        整句，直接送 TTS
        delta     {text}               原始增量，用于字幕逐字显示
        end       {reply, cancelled, sentences}
    """
    intent = detect_intent(text)
    fallback = None
    ui_hint = ""
    if intent:
        fallback = intent
        ui_hint = copy.get(FALLBACK_COPY[intent])
    elif session.wrong_streak >= 2:
        fallback = "repeat_wrong"
        ui_hint = copy.get(FALLBACK_COPY["repeat_wrong"])

    yield {
        "type": "meta",
        "state": session.state,
        "ui_title": copy.get(f"states.{session.state}.ui_title"),
        "intent": intent,
        "ui_hint": ui_hint,
    }

    messages = build_messages(session.state, session._profile(), session.history, text, fallback)
    cancel_ev = session.cancel_event
    buf = SentenceBuffer()
    acc = ""
    sentences = []
    idx = 0
    cancelled = False

    for delta in chat_stream(messages, mock_state=session.state):
        if cancel_ev is not None and cancel_ev.is_set():
            cancelled = True
            break
        acc += delta
        yield {"type": "delta", "text": delta}
        for s in buf.feed(delta):
            idx += 1
            sentences.append(s)
            yield {"type": "sentence", "index": idx, "text": s}

    if not cancelled:
        rest = buf.flush()
        if rest:
            idx += 1
            sentences.append(rest)
            yield {"type": "sentence", "index": idx, "text": rest}

    # 打断时保留已说出的部分进历史，避免下一轮模型"不知道刚说到哪"
    session.history.append(("user", text))
    if acc:
        session.history.append(("assistant", acc + ("（此处被打断）" if cancelled else "")))
    session._trim_history()
    session._record("chat_stream_cancelled" if cancelled else "chat_stream", text[:40])

    yield {
        "type": "end",
        "reply": acc,
        "cancelled": cancelled,
        "sentences": sentences,
        "state": session.state,
    }


def sse(event: dict) -> str:
    """事件转 SSE 文本帧。"""
    import json
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n"
```

### `main.py`

```python
"""命令行演示：可直接跑通六状态流转，无需装任何第三方库。

用法：
    python3 main.py                # 交互对话
    python3 main.py --script       # 跑一段固定脚本，验证状态流转
设置 DEEPSEEK_API_KEY 后自动切到真模型，否则为 mock 模式。
"""
import sys

import config
from copy_loader import copy
from fsm import TutorSession

HELP = """可用命令：
  /state                查看当前环节
  /event <事件名>       触发跳转，如 /event all_read_done
  /word <词> <释义>     收集生词
  /review <词> <hard|mid|easy>   记录复习结果
  /level <A1..C2>       写入等级
  /quit                 退出"""


def banner(session: TutorSession) -> str:
    mode = "mock（未配置 API Key）" if config.MOCK_MODE else f"真模型 {config.DEEPSEEK_MODEL}"
    enter = copy.get(f"states.{session.state}.enter")
    return f"[模式] {mode}\n[环节] {session.state}\n[引导语] {enter}\n"


def run_interactive() -> None:
    session = TutorSession(user_id="demo_user")
    print(banner(session))
    print(HELP + "\n")
    while True:
        try:
            text = input("学生 > ").strip()
        except (EOFError, KeyboardInterrupt):
            print("\n结束。")
            break
        if not text:
            continue
        if text == "/quit":
            print("结束。")
            break
        if text == "/help":
            print(HELP)
            continue
        if text == "/state":
            print(f"当前环节：{session.state}")
            continue
        if text.startswith("/event "):
            res = session.event(text.split(" ", 1)[1].strip())
            if res["ok"]:
                print(f"[跳转] {res.get('prev_state','')} -> {res['state']}"
                      + (f"　{res['transition_copy']}" if res.get("transition_copy") else ""))
                enter = copy.get(f"states.{res['state']}.enter")
                if enter:
                    print(f"[引导语] {enter}")
            else:
                print(f"[拒绝] {res['error']}")
            continue
        if text.startswith("/word "):
            parts = text.split(" ", 2)
            word = parts[1]
            meaning = parts[2] if len(parts) > 2 else ""
            print("[生词]", session.add_word(word, meaning))
            continue
        if text.startswith("/review "):
            parts = text.split(" ")
            if len(parts) < 3:
                print("用法：/review <词> <hard|mid|easy>")
                continue
            print("[复习]", session.review_word(parts[1], parts[2]))
            continue
        if text.startswith("/level "):
            print("[等级]", session.set_level(text.split(" ")[1]))
            continue

        res = session.chat(text)
        print(f"私教 > {res['reply']}")
        if res["ui_hint"]:
            print(f"界面 > {res['ui_hint']}")
        if res["intent"]:
            print(f"（识别意图：{res['intent']}）")


def run_script() -> None:
    """固定脚本：验证 定级→阅读→跟读→对话→复盘→复习 全链路。"""
    session = TutorSession(user_id="script_user")
    steps = [
        ("chat", "我大概能读懂简单文章"),
        ("event", "test_done"),
        ("chat", "他有两个原因，一是安静，二是房租便宜"),
        ("event", "all_read_done"),
        ("chat", "I used to live in the city"),
        ("event", "shadow_done"),
        ("chat", "Because the city is too noisy"),
        ("event", "convo_end"),
        ("chat", "好"),
        ("event", "to_review"),
        ("chat", "commit 是承诺的意思"),
        ("event", "review_done"),
    ]
    for action, payload in steps:
        if action == "chat":
            res = session.chat(payload)
            print(f"[{session.state}] 学生: {payload}")
            print(f"          私教: {res['reply']}")
        else:
            res = session.event(payload)
            print(f"[事件] {payload} -> {res.get('state')} {res.get('transition_copy','')}")
    print("\n轨迹：")
    for item in session.log:
        print("  ", item)


def run_stream() -> None:
    """验证流式协议：句子切分、整句下发、以及中途打断。"""
    import streaming
    from fsm import TutorSession

    print("=== 场景A：正常播完 ===")
    s1 = TutorSession(user_id="stream_a")
    s1.event("test_done")
    s1.cancel_event = streaming.controller.begin("stream_a")
    for ev in streaming.stream_reply(s1, "我读完了这一段"):
        if ev["type"] == "meta":
            print(f"[meta] state={ev['state']} title={ev['ui_title']}")
        elif ev["type"] == "sentence":
            print(f"[sentence {ev['index']}] {ev['text']}")
        elif ev["type"] == "end":
            print(f"[end] cancelled={ev['cancelled']} 句子数={len(ev['sentences'])}")
    streaming.controller.finish("stream_a")

    print("\n=== 场景B：播到第二句被打断 ===")
    s2 = TutorSession(user_id="stream_b")
    s2.event("test_done")
    s2.cancel_event = streaming.controller.begin("stream_b")
    for ev in streaming.stream_reply(s2, "继续说"):
        if ev["type"] == "sentence":
            print(f"[sentence {ev['index']}] {ev['text']}")
            if ev["index"] >= 2:                       # 模拟用户开口
                ok = streaming.controller.cancel("stream_b")
                print(f"   >> 用户打断，取消标志={ok}")
        elif ev["type"] == "end":
            print(f"[end] cancelled={ev['cancelled']} 已播出句子={len(ev['sentences'])}")
    streaming.controller.finish("stream_b")
    print("\n[历史] 已说出的部分会以（此处被打断）标记入库，下一轮模型能接上")


def run_lesson() -> None:
    """验证链路：课堂完成 → 素材入库 → 进入 reading 带上真实段落。"""
    from fsm import TutorSession
    from prompts import build_messages

    uid = "lesson_user"
    s = TutorSession(user_id=uid)
    s.materials.add_chapter(
        "cls_g3_u1",
        "Unit 1 My Weekend",
        [
            {"text": "Last Saturday I went to the park with my sister. "
                     "We flew a kite and ate sandwiches under a big tree.",
             "words": ["kite", "sandwich"], "quiz": "他们在大树下做了什么？"},
            {"text": "In the afternoon it started to rain, so we ran home. "
                     "We were wet but happy.",
             "words": ["rain", "wet"], "quiz": "下午天气发生了什么变化？"},
            {"text": "Next weekend we want to go again, and this time we will bring an umbrella.",
             "words": ["umbrella"], "quiz": "下个周末他们打算带什么？"},
        ],
    )
    s.materials.set_pending(uid, "cls_g3_u1")

    done = {
        "type": "lesson_complete",
        "classroom_id": "cls_g3_u1",
        "user_id": uid,
        "total_ms": 1280000,
        "scenes": ["封面", "第1页 上个周末", "第2页 下雨了", "小测"],
    }
    print(f"[事件] 课堂完成 {done['classroom_id']}，时长 {done['total_ms']//60000} 分钟")

    res = s.event("test_done")
    print(f"[跳转] {res.get('prev_state')} -> {res.get('state')}　{res.get('transition_copy','')}")

    seg = s.current_segment()
    print(f"\n[素材] {seg['title']} 第 {seg['index']}/{seg['total']} 段")
    print(f"        原文：{seg['text']}")
    print(f"        生词：{'、'.join(seg['words'])}｜提问点：{seg['quiz']}")

    msgs = build_messages(s.state, s._profile(), s.history, "这一段讲了什么")
    sys_prompt = msgs[0]["content"]
    print(f"\n[校验] system prompt 含本段原文：{seg['text'][:28] in sys_prompt}")
    print(f"[校验] system prompt 含提问点：{seg['quiz'] in sys_prompt}")
    print(f"[校验] system prompt 长度：{len(sys_prompt)} 字")

    for i in range(seg["total"]):
        r = s.event("seg_done")
        cur = r.get("segment") or {}
        print(f"[推进] 第 {cur.get('index')}/{cur.get('total')} 段，还有下一段={r.get('has_more')}")
    r = s.event("all_read_done")
    print(f"[跳转] {r.get('prev_state')} -> {r.get('state')}　{r.get('transition_copy','')}")


if __name__ == "__main__":
    if "--script" in sys.argv:
        run_script()
    elif "--stream" in sys.argv:
        run_stream()
    elif "--lesson" in sys.argv:
        run_lesson()
    else:
        run_interactive()
```

### `api_server.py`

```python
"""HTTP 服务（可选）：非流式 + 流式两个入口，给 App/H5 调用。

依赖：pip install fastapi uvicorn
启动：uvicorn api_server:app --reload --port 8000

接口原则：状态由服务端持有，前端只发"用户输入"和"界面事件"，不自己推进环节。
"""
from typing import Dict

from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from copy_loader import copy
from fsm import TutorSession
from materials import MaterialStore
import streaming

app = FastAPI(title="AI Tutor FSM API")

_sessions: Dict[str, TutorSession] = {}


def _get(uid: str) -> TutorSession:
    if uid not in _sessions:
        _sessions[uid] = TutorSession(user_id=uid)
    return _sessions[uid]


class StartReq(BaseModel):
    user_id: str


class ChatReq(BaseModel):
    user_id: str
    text: str


class EventReq(BaseModel):
    user_id: str
    event: str


class WordReq(BaseModel):
    user_id: str
    word: str
    meaning: str = ""
    pos: str = ""


class ReviewReq(BaseModel):
    user_id: str
    word: str
    rating: str


class SegIn(BaseModel):
    text: str
    words: list = []
    quiz: str = ""
    audio: str = ""


class LessonCompleteReq(BaseModel):
    user_id: str
    classroom_id: str
    title: str = "新章节"
    segs: list[SegIn] = []
    auto_open: bool = True   # 完成后是否直接排入下一次 reading


@app.post("/session/start")
def start(req: StartReq):
    s = _get(req.user_id)
    return {
        "state": s.state,
        "ui_title": copy.get(f"states.{s.state}.ui_title"),
        "enter_copy": copy.get(f"states.{s.state}.enter"),
        "level": s.mem.get_level(s.user_id),
    }


@app.post("/lesson/complete")
def lesson_complete(req: LessonCompleteReq):
    """课堂看完后调用：把章节素材入库，并排入该学生的下一次阅读。

    素材通常由 OpenMAIC 导出包解析而来（段落文本 / 生词 / 测验 / 配音地址）。
    """
    store = MaterialStore()
    try:
        if not req.segs:
            raise HTTPException(status_code=400, detail="segs 不能为空，至少传一段")
        result = store.add_chapter(req.classroom_id, req.title, [s.model_dump() for s in req.segs])
        if req.auto_open:
            store.set_pending(req.user_id, req.classroom_id)
        session = _get(req.user_id)
        pending = store.peek_pending(req.user_id)
        return {
            "chapter": result,
            "pending_chapter": pending,
            "state": session.state,
            "next_hint": copy.get("transitions.test2read") if pending else "",
        }
    finally:
        store.close()


@app.post("/chat")
def chat(req: ChatReq):
    """非流式：适合文字作答、日志回放。"""
    s = _get(req.user_id)
    res = s.chat(req.text)
    return {**res, "ui_title": copy.get(f"states.{res['state']}.ui_title")}


@app.post("/chat/stream")
def chat_stream_endpoint(req: ChatReq):
    """流式：SSE，前端按 sentence 事件送 TTS，按 delta 事件出字幕。"""
    s = _get(req.user_id)

    def gen():
        s.cancel_event = streaming.controller.begin(req.user_id)
        try:
            for event in streaming.stream_reply(s, req.text):
                yield streaming.sse(event)
        finally:
            streaming.controller.finish(req.user_id)
            s.cancel_event = None

    return StreamingResponse(
        gen(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@app.post("/chat/abort")
def chat_abort(req: StartReq):
    """打断当前生成。前端还应同时断开 /chat/stream 的 HTTP 连接。"""
    ok = streaming.controller.cancel(req.user_id)
    return {"cancelled": ok}


@app.post("/event")
def event(req: EventReq):
    s = _get(req.user_id)
    res = s.event(req.event)
    if not res["ok"]:
        raise HTTPException(status_code=400, detail=res["error"])
    res["ui_title"] = copy.get(f"states.{res['state']}.ui_title")
    res["enter_copy"] = copy.get(f"states.{res['state']}.enter")
    return res


@app.post("/word")
def word(req: WordReq):
    return _get(req.user_id).add_word(req.word, req.meaning, req.pos)


@app.post("/review")
def review(req: ReviewReq):
    if req.rating not in ("hard", "mid", "easy"):
        raise HTTPException(status_code=400, detail="rating 必须为 hard/mid/easy")
    return _get(req.user_id).review_word(req.word, req.rating)


@app.get("/copy")
def get_copy(key: str):
    value = copy.get(key)
    if not value:
        raise HTTPException(status_code=404, detail="未找到该文案 key")
    return {"key": key, "value": value}


@app.get("/state")
def state(user_id: str):
    s = _get(user_id)
    return {
        "state": s.state,
        "level": s.mem.get_level(user_id),
        "top_errors": s.mem.top_errors(user_id),
        "due_words": s.mem.due_words(user_id),
        "new_words": s.new_words,
        "material": s.current_segment(),
    }
```

---

## 四、接口与流式协议

### 4.1 HTTP 接口

| 方法 | 路径 | 请求体 | 返回 | 用途 |
|---|---|---|---|---|
| POST | `/session/start` | `{user_id}` | state / ui_title / enter_copy / level | 进入课时 |
| POST | `/chat` | `{user_id, text}` | reply / ui_hint / intent / state | 非流式一轮对话 |
| POST | `/chat/stream` | `{user_id, text}` | SSE 事件流 | 流式对话（主链路） |
| POST | `/chat/abort` | `{user_id}` | `{cancelled: bool}` | 打断当前生成 |
| POST | `/event` | `{user_id, event}` | state / transition_copy / enter_copy | 环节跳转 |
| POST | `/word` | `{user_id, word, meaning, pos}` | added / copy | 收集生词 |
| POST | `/review` | `{user_id, word, rating}` | next_days / copy | 记录复习结果 |
| POST | `/lesson/complete` | `{user_id, classroom_id, title, segs[], auto_open}` | chapter / pending_chapter | 课堂完成后灌入章节素材 |
| GET | `/copy?key=` | — | value | 取单条文案 |
| GET | `/state?user_id=` | — | 等级 / 错题 / 待复习词 | 学情快照 |

非法事件返回 400，状态不变。**前端不得自行推进环节。**

### 4.2 SSE 事件

| type | 字段 | 前端处理 |
|---|---|---|
| `meta` | state, ui_title, intent, ui_hint | 切环节标题；有 `ui_hint` 时显示提示条 |
| `delta` | text | 字幕追加 |
| `sentence` | index, text | 整句入 TTS 队列，首句立即播 |
| `end` | reply, cancelled, sentences, state | 收起生成态，落历史 |

### 4.3 断句规则（`SentenceBuffer`）

| 规则 | 目的 |
|---|---|
| 中文强标点 `。！？!?…` 立即切 | 边界确定 |
| 英文 `.` 要求后接空格才切 | 不切断 `3.14`、`U.S.A` |
| 排除 `Mr. / Dr. / etc.` 等缩写 | 不切断 `Mr. Smith` |
| 逗号类累计 ≥ 20 字才切 | 不让"嗯，"占一次 TTS |
| 短于 4 字回并下一句 | 不丢字 |
| 超 44 字兜底强切 | 长句不至于一直等标点 |

### 4.4 打断分两级，缺一不可

1. **客户端断开 HTTP**：`AbortController.abort()`，省服务端算力。
2. **服务端取消标志**：`POST /chat/abort` 置位 `cancel_event`，生成循环在下一个增量处跳出，保证半句不当作完整回复入库。

只断连不置位：服务端会继续生成并写历史。
只置位不断连：连接挂到自然结束。

### 4.5 前端最小接入

```js
const ac = new AbortController();
const tts = new TTSQueue();          // 现有播报队列

async function ask(userId, text) {
  const res = await fetch("/chat/stream", {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({user_id: userId, text}),
    signal: ac.signal,
  });
  const reader = res.body.getReader();
  const dec = new TextDecoder();
  let buf = "";
  while (true) {
    const {value, done} = await reader.read();
    if (done) break;
    buf += dec.decode(value, {stream: true});
    const frames = buf.split("\n\n");
    buf = frames.pop();
    for (const f of frames) {
      if (!f.startsWith("data:")) continue;
      const ev = JSON.parse(f.slice(5).trim());
      if (ev.type === "sentence") tts.push(ev.text);
      else if (ev.type === "delta") subtitle.append(ev.text);
      else if (ev.type === "meta") ui.hint(ev.ui_hint);
      else if (ev.type === "end") ui.closeGenerating(ev);
    }
  }
}

async function interrupt(userId) {
  ac.abort();
  await fetch("/chat/abort", {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({user_id: userId}),
  });
  tts.stopAndClear();
}
```

### 4.6 延迟优化优先级（按收益排）

1. 首句即送 TTS，不等全文生成。
2. 当前句播放时预取下一句音频。
3. ASR 改流式，说完即出结果，不等静音判停。
4. 打断时音频淡出 80–120ms，避免硬切噪声。
5. 学生说完保留 0.8s 尾缓冲再判定，减少误打断。

---

## 五、验收标准与上线前必改项

### 5.1 运行命令

```bash
cd ai_tutor_demo
python3 main.py --script     # 六状态链路
python3 main.py --stream     # 断句与打断
python3 main.py              # 交互
export DEEPSEEK_API_KEY=sk-xxx && python3 main.py --stream
pip install fastapi uvicorn && uvicorn api_server:app --port 8000
```

### 5.2 验收清单

- [ ] `python3 main.py --script` 完整跑出：定级 → 阅读 → 跟读 → 对话 → 复盘 → 复习 → 新阅读，无异常
- [ ] 轨迹里每个 transition 的 `prev -> next` 与文档 1.2 表一致
- [ ] 输入"太难了听不懂"，`ui_hint` 为降难度文案，`state` 不变
- [ ] 输入"你是谁"，命中 off_topic，状态不变且回复只有一句拉回
- [ ] `--stream` 场景 A 句子数为 3，场景 B 第 2 句后 `cancelled=True` 且已播句子数为 2
- [ ] `Mr. Smith went home.` 不被切成两句；`3.14` 不被切断
- [ ] 生词入库后重开进程，`due_words` 仍能读到（SQLite 持久化生效）
- [ ] `POST /event` 传非法事件返回 400，`GET /state` 的 state 未变

### 5.3 上线前必须替换的三处

1. **`detect_intent`**：关键词规则会误判（"我不会忘记"被判 too_hard），换成小分类模型或规则+模型双判。
2. **`memory.review`**：当前是简化间隔重复，不是 FSRS-5 参数组；替换实现，接口签名保持 `review(user_id, word, rating) -> days`。
3. **TTS 队列**：本工程只做文本侧切句，音频合成、预取、淡出需接现有链路。

### 5.4 发音打分不要交给大模型

`shadow_read` 中模型只把分数转成一句可执行建议。打分由声学模型给，作为变量注入：

```python
profile["pron_score"] = {"total": 78, "words": [...]}   # 在 TutorSession._profile() 里追加
```

---

## 六、前端文案包（`data/copy.json` 全文）

```json
{
  "meta": {
    "name": "爱快英语AI私教前端文案包",
    "version": "1.0.0",
    "locale": "zh-CN",
    "placeholder_format": "{var}",
    "rules": {
      "max_chars_per_line": 14,
      "max_chars_per_tts_sentence": 20,
      "person": "你",
      "feedback_structure": ["具体肯定点", "一个具体改进点", "下一步动作"]
    },
    "banned_words": ["完美", "满分", "必须", "一定能", "最", "第一", "彻底", "绝杀", "失败", "不及格", "你怎么又错了", "太差了", "快点"],
    "tts": {
      "leading_silence_ms": 300,
      "trailing_silence_ms": 800,
      "sentence_gap_ms": 400,
      "default_rate": 0.9,
      "junior_rate": 0.8
    }
  },

  "global": {
    "app_name": "AI私教",
    "entry_title": "今天练8分钟，阅读加口语",
    "entry_sub": "一篇文章，读完就能开口说",
    "entry_btn": "开始练习",
    "entry_btn_continue": "继续上次的练习",
    "loading": "正在准备内容…",
    "thinking": "稍等，我在想怎么说更清楚",
    "network_error": "网络断了，刚才那句我保留着，点重试继续",
    "retry_btn": "重试",
    "mic_permission": "需要麦克风权限才能练发音，去设置里打开",
    "mic_off": "麦克风关了，打开后我们继续",
    "silence_8s": "我在听，慢慢来",
    "silence_15s": "想不出来可以先说中文，我帮你翻成英文",
    "silence_30s": "我们先跳过这句，等会儿再回来",
    "interrupt_hint": "你说，我在听",
    "asr_fail": "这次没听清，再说一遍我就能接住",
    "asr_fail_2": "换个位置说，或者先用文字回答",
    "exit_confirm": "这次练习还没结束，退出后进度会保留，下次接着练",
    "exit_yes": "退出",
    "exit_no": "继续",
    "pause": "暂停一下",
    "resume": "继续",
    "speed_slow": "语速调慢",
    "replay": "再听一遍",
    "hint": "给点提示",
    "skip": "先跳过"
  },

  "states": {
    "level_test": {
      "ios_title": "定级测评",
      "intro": "先做8道小题，我看看你现在适合从哪一级开始，不用紧张",
      "intro_low_age": "先做几道小题，我看看你现在的水平，答不上来也没关系",
      "q_prefix": "第{n}题",
      "reading_task": "看这段短文，回答下面一个问题",
      "speaking_task": "用英文说一说：{prompt}",
      "encourage": "没关系，按你能想到的说",
      "thinking_tip": "可以先想10秒再开口",
      "finish": "测评完成，我看清楚了你的起点",
      "result_title": "你的当前等级：{level}",
      "result_reason": "依据是：{evidence}",
      "result_strength": "你现在比较稳的是：{strength}",
      "result_weak": "接下来重点补：{weakness}",
      "result_next": "我们从一篇{level}难度的短文开始，读完再练口语",
      "result_btn": "开始第一节课",
      "retest": "重新测一次"
    },

    "reading": {
      "ui_title": "阅读",
      "enter": "这篇一共{n}段，我们一段一段来，遇到生词我帮你记下来",
      "seg_title": "第{i}段",
      "seg_show": "先自己读一遍，读完点「读完了」",
      "word_card": "{word}　{pos}　{meaning}",
      "word_added": "已加入你的生词本，之后会安排复习",
      "word_known": "这个词你之前学过，还记得吗",
      "ask": "这一段的重点是：{question}",
      "ask_hint": "提示：往第{line}句看",
      "answer_right": "对，就是这句说的意思",
      "answer_partial": "方向对了，再补一点：{point}",
      "answer_wrong": "我们再读一遍这句话：{sentence}",
      "retell_prompt": "用你自己的话，说说这一段讲了什么，说两三句就够",
      "retell_empty": "说一两句也行，说说这一段讲了谁、做了什么",
      "seg_done": "这段过了，下一段",
      "all_done": "全文读完，生词一共{count}个，接下来我们练口语",
      "difficulty_down": "这段有点难，我把句子拆短一点再给你",
      "btn_read_done": "读完了，回答问题",
      "btn_retell": "我来复述",
      "btn_words": "生词（{count}）"
    },

    "shadow_read": {
      "ui_title": "跟读",
      "enter": "现在练跟读，一次一句，跟着原音读，读不准也没关系",
      "sentence": "第{i}/{n}句",
      "listen_first": "先听一遍，再跟读",
      "rec_start": "开始读",
      "recording": "录音中…",
      "rec_stop": "说完了",
      "scoring": "正在听你的发音…",
      "score_good": "这句很清楚，{highlight}",
      "score_mid": "整体听得懂，{point}再调一下，我们再来一遍",
      "score_low": "这句我们拆成两半读，先读前半句",
      "tip_stress": "重音落在{syllable}上",
      "tip_linking": "{word1}和{word2}连起来读，中间不要停",
      "tip_final": "尾音不要拖太长",
      "tip_vowel": "{vowel}这个音再短一点",
      "tip_speed": "语速稍微快一点，跟上原音",
      "retry_same": "再来一次，这次注意{point}",
      "next": "下一句",
      "pass": "这句可以了，继续",
      "seg_done": "整段跟读完成，难点是{list}，一会儿对话里我会再带一遍",
      "mini_badge": "发音稳定度：{level}",
      "score_bands": [
        {"min": 85, "key": "score_good", "auto_advance": true},
        {"min": 70, "key": "score_mid", "auto_advance": false},
        {"min": 50, "key": "score_low", "auto_advance": false},
        {"min": 0, "key": "score_split", "auto_advance": false}
      ],
      "score_split": "这句我们拆开练，只读关键词",
      "max_retry_per_sentence": 3
    },

    "speaking_convo": {
      "ui_title": "口语对话",
      "enter": "我们聊刚才那篇的主题：{topic}，你先说一句就行",
      "open_q": "{question}",
      "follow_up": "为什么这么想",
      "follow_up_2": "能举个例子吗",
      "praise": "这句表达很清楚",
      "correct_one": "有一处可以更自然：{original}说成{better}更顺",
      "recast": "我换种说法重复一下你的意思，你听听：{recast}",
      "stuck": "卡住了就中英混着说，我帮你补英文",
      "stuck_hint": "可以用这几个词起头：{words}",
      "off_topic": "这个问题我们先记下来，课后可以聊，回到刚才的话题：{topic}",
      "off_topic_2": "我先把这个记在笔记里，我们继续练口语",
      "too_hard": "我把问题说得简单一点：{simpler}",
      "too_easy": "那我问难一点：{harder}",
      "time_up": "聊得不错，这一轮先到这，我给你看看这次的表现",
      "btn_end": "结束对话，进入复盘",
      "btn_hint": "给点提示",
      "btn_translate": "帮我翻成英文",
      "max_sentences_per_turn": 2,
      "downgrade_after_silent_turns": 5
    },

    "review_summary": {
      "ui_title": "本课复盘",
      "enter": "这节课结束了，我给你梳理三件事",
      "words_title": "这节课的生词（{count}）",
      "words_more": "还有{count}个，都在生词本里",
      "weak_title": "值得注意的一点",
      "weak_body": "这节出现{n}次的问题是：{weakness}",
      "weak_note": "不用一次改完，下次课我重点带这个",
      "summary_title": "这节课你做到的事",
      "summary_body": "读完一篇{level}短文，跟读{n}句，口语对话{n}轮，新增{n}个生词",
      "next_title": "接下来",
      "next_review": "现在复习这{n}个生词，大概{minute}分钟",
      "next_new": "换一篇新文章，难度{level}",
      "next_later": "先休息，明天提醒你复习",
      "btn_review": "现在复习生词",
      "btn_new": "换一篇新的",
      "btn_later": "明天再练",
      "parent_note": "家长可在周报里看到本节完整记录"
    },

    "fsrs_review": {
      "ui_title": "生词复习",
      "enter": "复习{n}个词，一次一个，答不出很正常，正好趁现在记住",
      "q_en2cn": "{word}是什么意思",
      "q_cn2en": "「{meaning}」用英文怎么说",
      "q_cloze": "补全句子：{sentence_with_blank}",
      "q_listen": "听发音，选出你听到的词",
      "right": "对，就是这个意思",
      "right_fast": "反应很快，这个词已经记住了",
      "near": "意思接近了，标准答案是：{answer}",
      "wrong": "这个先记下来：{word} = {meaning}，例句：{example}",
      "wrong_soft": "现在没想起来不影响，等下我们再碰到一次",
      "self_rate": "你觉得这个词记到什么程度了",
      "rate_hard": "还没记住",
      "rate_mid": "有点印象",
      "rate_easy": "已经很熟",
      "next_interval": "这个词下次会在{interval}之后出现",
      "progress": "已复习{i}/{n}",
      "done": "这批词复习完了，记住{n}个，{n}个下次再看",
      "done_btn": "今天到这，明天见",
      "done_again": "再练一组新的"
    }
  },

  "transitions": {
    "test2read": "测评结束，我们从这篇短文开始",
    "read2shadow": "文章读完了，现在把这些句子读准",
    "shadow2convo": "读得可以了，我们来真的聊两句",
    "convo2review": "聊到这儿，我梳理一下这节课",
    "review2fsrs": "先把这节课的生词过一遍",
    "fsrs2read": "生词过完了，换一篇新的"
  },

  "fallback": {
    "2wrong": "这道我们换个方式，先看提示",
    "3wrong": "这题先跳过，我换一道更简单的",
    "many_wrong": "今天状态可能不在最佳，我们把难度降一档，明天再练一次",
    "too_hard": "我把难度调低一档，句子拆短，我们慢慢来",
    "too_easy": "那我加点挑战，换难一点的素材",
    "boring": "那我们换个题材，你更想聊什么类型的内容",
    "low_mood": "先休息一下也行，今天做到这儿已经够了",
    "off_topic": "这个我们课后聊，先把这轮练完",
    "give_answer": "答案可以给你，但先自己试一次，试完我讲为什么",
    "minor_mode": "已为家长开启练习记录同步，可在周报查看",
    "llm_error": "刚才没接上，我把这句重说一遍"
  },

  "parent_report": {
    "week_title": "本周练习记录",
    "week_body": "本周完成{n}节课，阅读{n}篇，口语练习{n}分钟，新增生词{n}个，复习{n}次",
    "week_focus": "本周集中出现的问题：{weakness}，下周会重点带练",
    "week_stable": "表现比较稳定的部分：{strength}",
    "week_note": "以上数据来自孩子实际完成的学习动作，未计入挂机时长",
    "no_rank": "本报告不提供排名对比，只记录个人进度"
  },

  "ui_mapping": {
    "level_test": {"header": "定级测评", "progress": "第{n}/8题", "primary_btn": "下一题", "secondary_btn": "跳过", "input": ["voice", "text"], "word_card": false, "exit_saves": false},
    "reading": {"header": "阅读", "progress": "第{i}/{n}段", "primary_btn": "读完了，回答问题", "secondary_btn": ["生词", "再读一遍"], "input": ["voice", "text"], "word_card": true, "exit_saves": true},
    "shadow_read": {"header": "跟读", "progress": "第{i}/{n}句", "primary_btn": "下一句", "secondary_btn": "再来一次", "input": ["voice"], "word_card": false, "exit_saves": true},
    "speaking_convo": {"header": "口语对话", "progress": "第{n}轮", "primary_btn": "结束对话，进入复盘", "secondary_btn": ["提示", "翻译"], "input": ["voice"], "word_card": false, "exit_saves": true},
    "review_summary": {"header": "本课复盘", "progress": null, "primary_btn": "现在复习生词", "secondary_btn": ["换一篇新的", "明天再练"], "input": ["click"], "word_card": true, "exit_saves": true},
    "fsrs_review": {"header": "生词复习", "progress": "第{i}/{n}个", "primary_btn": "下一题", "secondary_btn": "再练一组", "input": ["click", "voice"], "word_card": true, "exit_saves": true}
  }
}
```

> 变量占位为 `{n}` `{i}` `{level}` 等，由前端注入；未注入会原样显示，需在接入时统一处理。
> 文案校验项：单行 ≤ 14 字、TTS 单句 ≤ 20 字、无禁用词（完美/满分/必须/一定能/最/彻底/失败/不及格）。

---

## 七、待做事项与已知限制

### 7.1 待做（按优先级）

1. `tts_queue.py`：句子队列 + 预取下一句 + 打断清洗（当前缺口，直接影响体感）
2. 意图识别替换为小模型
3. FSRS-5 参数组接入
4. 会话持久化到 Redis（当前存内存字典，重启即丢）
5. OpenMAIC 导出包的 segs 抽取脚本：目前按 `data/segs.example.json` 的结构手填或自写解析，尚未做成自动解析器

### 7.2 章节素材链路（接 OpenMAIC 课堂）

```
课堂看完 POST /lesson/complete
   → materials：chapter / seg / pending
   → 进入 reading 时 pending 取一次即清除
   → prompts._material_block() 注入本段原文、生词、提问点
   → seg_done 推进段落，返回 {segment, has_more}
```

素材只在 `reading / shadow_read / speaking_convo` 注入；测评与复习不受影响。
自测命令：`python3 main.py --lesson`。

### 7.2 已知限制

- mock 模式回复为固定句，仅验证流程，不代表教学质量。
- 会话存内存字典，进程重启丢失。
- 文案占位符需前端注入。
- SSE 用 FastAPI 同步生成器，联调够用；生产建议 `--workers N` 并保留 `X-Accel-Buffering: no`。
- 本机未安装 fastapi，`api_server.py` 仅通过语法检查，未实跑。

### 7.3 文件清单

| 文件 | 作用 | 行数参考 |
|---|---|---|
| config.py | 模型与路径配置 | 短 |
| copy_loader.py | 文案读取与占位填充 | 短 |
| prompts.py | 分层提示词 | 中 |
| llm_client.py | 非流式 + SSE 流式 | 中 |
| memory.py | SQLite 学情与调度 | 中 |
| materials.py | 章节素材库（chapter / seg / pending） | 中 |
| fsm.py | 状态机与事件路由 | 中 |
| streaming.py | 断句缓冲与打断 | 中 |
| main.py | CLI 演示（--script / --stream / --lesson） | 中 |
| api_server.py | HTTP 接口 | 中 |
| data/copy.json | 前端文案包 | 数据 |
| data/segs.example.json | 章节素材请求样例 | 数据 |

---

## 八、方案A：OpenMAIC 课堂接入（桥接工程）

把 OpenMAIC 导出的课堂当课件播放器：导出自包含 HTML → 注入埋点桥 → WebView 播放 → 回传开始/场景/完成。答题与记忆仍走第 3 节的 FSM。

### 8.1 四步流程

| 步 | 做什么 | 关键点 |
|---|---|---|
| 0 | 起 OpenMAIC | Docker `docker compose up --build`；或源码路 Node 22.19+ / pnpm 10 / PostgreSQL 16 |
| 1 | 生成并导出 | 下载菜单选「导出为 HTML」；超 400MB 自动转 ZIP，解压后 `classroom.html` 必须与 `audio/ media/ images/` 同目录 |
| 2 | 注入埋点 | `python3 postprocess.py classroom.html --classroom-id cls_xxx --post-url ...`，幂等 |
| 3 | App 播放 | iOS `loadFileURL(_:allowingReadAccessTo:)`；Android 三个 `allowFile*`；生产建议本机 127.0.0.1 静态服务 |

### 8.2 埋点只采四类信号

- `lesson_start`：课堂打开
- `scene_view` / `scene_change`：场景切换，带上一场景停留时长
- `heartbeat`：每 15 秒一次，切后台跳过
- `lesson_end` / `lesson_complete`：关闭带总时长；完成由壳页面按钮主动 `markComplete()`

不猜"最后一页"是什么形态；不侵入 OpenMAIC 内部答题 UI，题目结果交回 FSM。

### 8.3 需要人工对齐的三处

1. 场景标题选择器（`--scene-title`，如 `.slide-title`）。不填退化到首个可见 `h1/h2`，可能串页。
2. 测验选项选择器（`--quiz-option`）。不填则不抓答题，符合默认设计。
3. 完成判定口径：用壳上按钮或课后小测通过后调 `markComplete()`。

### 8.4 坑清单

| 现象 | 原因 | 处理 |
|---|---|---|
| 旁白不响 | 自动播放策略 | `mediaPlaybackRequiresUserGesture=false` 或首屏加手势 |
| 白屏/资源 404 | 只给单文件路径 | iOS 给整个目录读权限 |
| 内存被回收 | 单文件内联 data URI 过大 | 改 ZIP 多文件，或降图片质量重导 |
| 事件收不到 | 页面 file:// 打 http 接口 | 走本机 HTTP 服务，或只发 postMessage 由壳转发 |

### 8.5 桥接工程源码

#### `postprocess.py`

```python
"""把埋点桥注入到 OpenMAIC 导出的 classroom.html。

用法：
    python3 postprocess.py classroom.html --classroom-id cls_101
    python3 postprocess.py classroom.html --classroom-id cls_101 \
        --post-url https://api.example.com/lesson/event --user-id u_10001
    python3 postprocess.py ./exports --classroom-id cls_101     # 批量目录

幂等：重复执行会替换上一次注入的片段，不会叠加多份。
"""
import argparse
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
BRIDGE_PATH = os.path.join(HERE, "bridge.js")

START_MARK = "<!-- openmaic-bridge:start -->"
END_MARK = "<!-- openmaic-bridge:end -->"

_OLD_BLOCK = re.compile(
    re.escape(START_MARK) + r".*?" + re.escape(END_MARK), re.S
)


def build_block(cfg: dict, bridge_js: str) -> str:
    cfg_json = json.dumps(cfg, ensure_ascii=False)
    return (
        f"{START_MARK}\n"
        f"<script>window.__OPENMAIC_BRIDGE_CFG__ = {cfg_json};</script>\n"
        f"<script>\n{bridge_js}\n</script>\n"
        f"{END_MARK}"
    )


def inject(html: str, cfg: dict, bridge_js: str) -> str:
    block = build_block(cfg, bridge_js)
    if _OLD_BLOCK.search(html):
        return _OLD_BLOCK.sub(block, html, count=1)
    if "</body>" in html:
        return html.replace("</body>", block + "\n</body>", 1)
    return html + "\n" + block


def process_file(path: str, cfg: dict, bridge_js: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        html = f.read()
    if "__OPENMAIC_BRIDGE_CFG__" in html:
        already = True
    else:
        already = False
    out = inject(html, cfg, bridge_js)
    with open(path, "w", encoding="utf-8") as f:
        f.write(out)
    print(f"{'替换' if already else '注入'}: {path}  ({(len(out)/1024):.0f} KB)")


def collect(target: str) -> list:
    if os.path.isdir(target):
        found = []
        for root, _dirs, files in os.walk(target):
            for name in files:
                if name.lower().endswith(".html"):
                    found.append(os.path.join(root, name))
        return found
    return [target]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("target", help="导出的 classroom.html，或包含 html 的目录")
    ap.add_argument("--classroom-id", required=True)
    ap.add_argument("--post-url", default="", help="可选：直接上报的后端地址")
    ap.add_argument("--user-id", default="")
    ap.add_argument("--heartbeat-ms", type=int, default=15000)
    ap.add_argument("--scene-title", default="", help="可选：场景标题选择器，如 .slide-title")
    ap.add_argument("--quiz-option", default="", help="可选：测验选项选择器")
    args = ap.parse_args()

    with open(BRIDGE_PATH, "r", encoding="utf-8") as f:
        bridge_js = f.read()

    cfg = {
        "classroomId": args.classroom_id,
        "postUrl": args.post_url,
        "userId": args.user_id,
        "heartbeatMs": args.heartbeat_ms,
        "selectors": {
            "sceneTitle": args.scene_title,
            "quizOption": args.quiz_option,
        },
    }

    targets = collect(args.target)
    if not targets:
        raise SystemExit("没有找到 html 文件")
    for path in targets:
        process_file(path, cfg, bridge_js)


if __name__ == "__main__":
    main()
```

#### `bridge.js`

```javascript
/**
 * OpenMAIC 导出课堂的埋点桥。
 * 由 postprocess.py 注入到 classroom.html 的 </body> 前。
 *
 * 默认只采集三件事，避免依赖 OpenMAIC 内部 DOM 结构：
 *   1. lesson_start     课堂打开
 *   2. scene_change     场景切换（按页面标题文本去重）
 *   3. lesson_end       关闭/切后台，带停留时长
 * 完成度由壳页面调用 window.openmaicBridge.markComplete() 主动上报，
 * 不猜测"最后一页"是什么样子。
 *
 * 如需精确到题目级别，填 SELECTORS.quizOption / SELECTORS.submitBtn，
 * 需要先用浏览器 devtools 对上真实类名，见 README「需要人工对齐的三处」。
 */
(function () {
  "use strict";

  var CFG = window.__OPENMAIC_BRIDGE_CFG__ || {};
  var classroomId = CFG.classroomId || "unknown";
  var postUrl = CFG.postUrl || "";
  var userId = CFG.userId || "";
  var sel = CFG.selectors || {};
  var heartbeatMs = CFG.heartbeatMs || 15000;

  var startTs = Date.now();
  var sceneStartTs = Date.now();
  var currentScene = "";
  var visited = [];
  var completed = false;

  function send(type, extra) {
    var payload = {
      type: type,
      classroom_id: classroomId,
      user_id: userId,
      ts: Math.floor(Date.now() / 1000)
    };
    if (extra) {
      for (var k in extra) {
        if (Object.prototype.hasOwnProperty.call(extra, k)) payload[k] = extra[k];
      }
    }
    try {
      if (window.parent && window.parent !== window) {
        window.parent.postMessage({ source: "openmaic-bridge", payload: payload }, "*");
      }
    } catch (e) {}
    if (postUrl) {
      var body = JSON.stringify(payload);
      try {
        if (navigator.sendBeacon) {
          navigator.sendBeacon(postUrl, new Blob([body], { type: "application/json" }));
        } else {
          fetch(postUrl, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: body,
            keepalive: true
          });
        }
      } catch (e) {}
    }
    return payload;
  }

  function sceneTitle() {
    if (sel.sceneTitle) {
      var el = document.querySelector(sel.sceneTitle);
      if (el) {
        var t0 = el.getAttribute("data-scene-id") || el.textContent || "";
        if (t0.trim()) return t0.trim().slice(0, 60);
      }
    }
    var nodes = document.querySelectorAll("h1, h2, [data-scene-id]");
    for (var i = 0; i < nodes.length; i++) {
      var t = nodes[i].getAttribute("data-scene-id") || nodes[i].textContent || "";
      if (t.trim() && nodes[i].offsetParent !== null) return t.trim().slice(0, 60);
    }
    return "";
  }

  function checkScene() {
    var title = sceneTitle();
    if (title && title !== currentScene) {
      var dwell = Date.now() - sceneStartTs;
      if (currentScene) {
        send("scene_change", {
          scene: currentScene,
          dwell_ms: dwell,
          index: visited.length - 1
        });
      }
      currentScene = title;
      sceneStartTs = Date.now();
      if (visited.indexOf(title) === -1) visited.push(title);
      send("scene_view", { scene: title, index: visited.length - 1 });
    }
  }

  var timer = null;
  function scheduleCheck() {
    if (timer) return;
    timer = setTimeout(function () {
      timer = null;
      checkScene();
    }, 500);
  }

  function bindQuiz() {
    if (!sel.quizOption) return;
    document.addEventListener("click", function (ev) {
      var node = ev.target;
      while (node && node !== document.body) {
        if (node.matches && node.matches(sel.quizOption)) {
          send("quiz_click", {
            scene: currentScene,
            option: (node.textContent || "").trim().slice(0, 80)
          });
          return;
        }
        node = node.parentNode;
      }
    }, true);
  }

  function bindExit() {
    window.addEventListener("pagehide", function () {
      send("lesson_end", {
        scene: currentScene,
        total_ms: Date.now() - startTs,
        scenes: visited,
        completed: completed
      });
    });
    document.addEventListener("visibilitychange", function () {
      if (document.visibilityState === "hidden") {
        send("lesson_pause", {
          scene: currentScene,
          scene_ms: Date.now() - sceneStartTs,
          total_ms: Date.now() - startTs
        });
      }
    });
  }

  function bindHeartbeat() {
    setInterval(function () {
      if (document.visibilityState === "hidden") return;
      send("heartbeat", {
        scene: currentScene,
        scene_ms: Date.now() - sceneStartTs,
        total_ms: Date.now() - startTs
      });
    }, heartbeatMs);
  }

  function markComplete(extra) {
    if (completed) return;
    completed = true;
    return send("lesson_complete", {
      scene: currentScene,
      total_ms: Date.now() - startTs,
      scenes: visited,
      extra: extra || null
    });
  }

  function init() {
    send("lesson_start", { title: (document.title || "").slice(0, 80) });
    checkScene();
    try {
      var mo = new MutationObserver(scheduleCheck);
      mo.observe(document.body, { childList: true, subtree: true, characterData: true });
    } catch (e) {}
    bindQuiz();
    bindExit();
    bindHeartbeat();
    window.openmaicBridge = {
      markComplete: markComplete,
      getState: function () {
        return {
          classroom_id: classroomId,
          scene: currentScene,
          scenes: visited.slice(),
          total_ms: Date.now() - startTs,
          completed: completed
        };
      },
      send: send
    };
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
```

#### `host.html`

```html
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>OpenMAIC 壳页面（方案A 联调）</title>
<style>
  :root { color-scheme: light; }
  body { margin:0; font:14px/1.6 -apple-system, "PingFang SC", system-ui, sans-serif; background:#f5f6f8; }
  .bar { display:flex; gap:8px; align-items:center; padding:10px 14px; background:#fff; border-bottom:1px solid #e3e5e9; flex-wrap:wrap; }
  .bar input { padding:6px 8px; border:1px solid #d5d8de; border-radius:6px; font-size:13px; }
  .bar input[type=text] { width:280px; }
  button { padding:6px 12px; border:1px solid #d5d8de; border-radius:6px; background:#fff; cursor:pointer; font-size:13px; }
  button.primary { background:#1f6feb; border-color:#1f6feb; color:#fff; }
  .wrap { display:flex; height:calc(100vh - 54px); }
  iframe { flex:1; border:0; background:#fff; }
  .log { width:320px; border-left:1px solid #e3e5e9; background:#fff; overflow:auto; padding:10px; }
  .log div { padding:6px 8px; margin-bottom:6px; background:#f7f8fa; border-radius:6px; font-size:12px; }
  .log .t { color:#8a8f98; }
  .hint { color:#8a8f98; font-size:12px; padding:0 14px 8px; }
</style>
</head>
<body>
<div class="bar">
  <input id="src" type="text" value="./classroom.html" placeholder="导出文件路径，如 ./classroom.html">
  <button onclick="reload()">加载</button>
  <input id="post" type="text" placeholder="上报地址（可选）http://127.0.0.1:8100/lesson/event">
  <button class="primary" onclick="mark()">标记完成</button>
  <button onclick="dump()">导出事件</button>
</div>
<div class="hint">联调用：iframe 加载导出的 classroom.html，接收 bridge 的 postMessage。真机上这一层由 App WebView 承担。</div>
<div class="wrap">
  <iframe id="frame" src="./classroom.html"></iframe>
  <div class="log" id="log"></div>
</div>

<script>
const events = [];
const postUrl = () => document.getElementById("post").value.trim();

function reload() {
  document.getElementById("frame").src = document.getElementById("src").value.trim() || "./classroom.html";
  log("—", "重新加载");
}

function log(kind, text) {
  const box = document.getElementById("log");
  const el = document.createElement("div");
  el.innerHTML = '<span class="t">' + new Date().toLocaleTimeString() + " · " + kind + "</span><br>" + text;
  box.prepend(el);
}

function forward(payload) {
  const url = postUrl();
  if (!url) return;
  fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify([payload])
  }).catch(() => log("上报失败", payload.type));
}

window.addEventListener("message", (e) => {
  if (!e.data || e.data.source !== "openmaic-bridge") return;
  const p = e.data.payload;
  events.push(p);
  log(p.type, JSON.stringify({ scene: p.scene, scene_ms: p.scene_ms, total_ms: p.total_ms }));
  forward(p);
});

function mark() {
  try {
    const win = document.getElementById("frame").contentWindow;
    if (win.openmaicBridge) {
      const p = win.openmaicBridge.markComplete();
      log("complete", "已标记完成");
      forward(p);
    } else {
      const p = { type: "lesson_complete", classroom_id: "manual", ts: Math.floor(Date.now() / 1000) };
      events.push(p); forward(p); log("complete", "iframe 内无 bridge，已本地记录");
    }
  } catch (err) {
    log("错误", String(err));
  }
}

function dump() {
  const text = JSON.stringify(events, null, 2);
  const blob = new Blob([text], { type: "application/json" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = "events.json";
  a.click();
}

document.getElementById("post").addEventListener("change", () => {});
</script>
</body>
</html>
```

#### `event_api.py`

```python
"""接收课堂埋点事件，落库并给出完成度统计。

依赖：pip install fastapi uvicorn
启动：uvicorn event_api:app --port 8100

事件来源两路：
1. 导出的 classroom.html 直接 beacon 到 POST /lesson/event
2. 壳页面（host.html / App WebView）转发同一结构
"""
import json
import sqlite3
import time
from typing import List, Optional

from fastapi import FastAPI
from pydantic import BaseModel

DB_PATH = "lesson_events.db"

app = FastAPI(title="OpenMAIC Lesson Events")


def _conn():
    conn = sqlite3.connect(DB_PATH, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS lesson_event (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            classroom_id TEXT,
            user_id TEXT,
            type TEXT,
            scene TEXT,
            payload TEXT,
            ts INTEGER
        );
        CREATE INDEX IF NOT EXISTS ix_evt ON lesson_event(classroom_id, user_id, type);
        """
    )
    return conn


class EventIn(BaseModel):
    type: str
    classroom_id: str = "unknown"
    user_id: str = ""
    scene: Optional[str] = ""
    ts: Optional[int] = None
    extra: Optional[dict] = None
    payload: Optional[dict] = None


def _insert(conn, e: dict) -> None:
    known = {"type", "classroom_id", "user_id", "scene", "ts"}
    rest = {k: v for k, v in e.items() if k not in known}
    conn.execute(
        "INSERT INTO lesson_event(classroom_id, user_id, type, scene, payload, ts) "
        "VALUES(?,?,?,?,?,?)",
        (
            e.get("classroom_id", "unknown"),
            e.get("user_id", ""),
            e.get("type", ""),
            e.get("scene", ""),
            json.dumps(rest, ensure_ascii=False),
            int(e.get("ts") or time.time()),
        ),
    )


@app.post("/lesson/event")
def receive(events: List[EventIn]):
    """支持单条也支持数组（前端统一发数组最省事）。"""
    conn = _conn()
    try:
        for ev in events:
            _insert(conn, ev.model_dump())
        conn.commit()
    finally:
        conn.close()
    return {"received": len(events)}


@app.get("/lesson/stats")
def stats(classroom_id: str, user_id: str = ""):
    conn = _conn()
    try:
        where = "classroom_id=?" + (" AND user_id=?" if user_id else "")
        args = (classroom_id, user_id) if user_id else (classroom_id,)
        rows = conn.execute(
            f"SELECT type, COUNT(*) AS n FROM lesson_event WHERE {where} GROUP BY type", args
        ).fetchall()
        scenes = conn.execute(
            f"SELECT scene, COUNT(*) AS n FROM lesson_event WHERE {where} AND scene<>'' "
            f"GROUP BY scene ORDER BY n DESC", args
        ).fetchall()
        first = conn.execute(
            f"SELECT MIN(ts) AS t0 FROM lesson_event WHERE {where}", args
        ).fetchone()
        complete = conn.execute(
            f"SELECT COUNT(*) AS n FROM lesson_event WHERE {where} AND type='lesson_complete'", args
        ).fetchone()["n"]
        end_rows = conn.execute(
            f"SELECT payload FROM lesson_event WHERE {where} AND type='lesson_end'", args
        ).fetchall()
        total_ms = 0
        for r in end_rows:
            try:
                total_ms = max(total_ms, int(json.loads(r["payload"]).get("total_ms", 0)))
            except Exception:
                pass
        return {
            "classroom_id": classroom_id,
            "event_counts": {r["type"]: r["n"] for r in rows},
            "scenes": [{"scene": r["scene"], "views": r["n"]} for r in scenes],
            "first_event_ts": first["t0"] if first else None,
            "complete_events": complete,
            "session_ms": total_ms,
        }
    finally:
        conn.close()
```

---

## 九、附录：前端交互文案可读版

> 与第 6 节 `copy.json` 同源，这里是带设计说明的可读版本；改文案以 JSON 为准，二者需同步。

# 爱快英语 AI 私教｜前端交互文案包（FSM 六状态版）

> 配套文档：`ai_tutor_fsm_prompt.md`（状态机 + 分层提示词）
> 用途：界面文案、按钮文案、语音播报话术、异常兜底话术；按状态节点组织，键名与 `ai_tutor_copy.json` 一致，前端可直接按 key 取用。
> 变量占位统一用 `{花括号}`，由前端/后端注入，未注入时走 default 文案。

---

### 一、文案基调与写作规则（先定调，再写)

1. **一句话一件事**：屏幕文案单行 ≤ 14 个汉字；语音播报单句 ≤ 20 字，短句优先，便于 TTS 断句。
2. **人称统一用「你」**，不用「您」；称呼不出现「同学」「小朋友」等标签，避免年龄尴尬。
3. **反馈三段式**：先肯定一个具体点 → 再给一个具体改进点 → 再说下一步动作。禁止只给评价不给动作。
4. **不用负面主标签**：不出现「错」「失败」「不及格」作为标题；用「再试一次」「这个音再短一点」这类可执行描述。
5. **不用绝对化与施压词**：禁止「完美」「满分」「必须」「一定能」「最」「彻底」「绝杀」；不说「你还差很多」「这样下去不行」。
6. **不给小学生制造焦虑**：不用倒计时压迫式文案，不用红色大字报错，错误反馈用中性色 + 具体提示。
7. **可中断**：任何语音播报都能被用户打断，打断后界面保留「继续」入口，不自动跳过当前环节。
8. **家长可见但不打扰**：涉及家长的内容只出现在复盘页和周报，不插入学习过程中的弹窗。

**禁用词清单（前端文案走查用）**：完美、满分、必须、一定能、最、第一、彻底、绝杀、失败、不及格、你怎么又错了、太差了、很简单（用于贬低学生）、快点。

---

### 二、全局通用文案（所有状态共用）

| key | 场景 | 文案 |
|---|---|---|
| `global.app_name` | 顶部标题 | AI 私教 |
| `global.entry_title` | 首页卡片主标题 | 今天练 8 分钟，阅读加口语 |
| `global.entry_sub` | 首页卡片副标题 | 一篇文章，读完就能开口说 |
| `global.entry_btn` | 主按钮 | 开始练习 |
| `global.entry_btn_continue` | 有未完成课时 | 继续上次的练习 |
| `global.loading` | 生成中 | 正在准备内容… |
| `global.thinking` | 模型响应中 | 稍等，我在想怎么说更清楚 |
| `global.network_error` | 网络失败 | 网络断了，刚才那句我保留着，点重试继续 |
| `global.retry_btn` | 重试 | 重试 |
| `global.mic_permission` | 麦克风未授权 | 需要麦克风权限才能练发音，去设置里打开 |
| `global.mic_off` | 用户静音 | 麦克风关了，打开后我们继续 |
| `global.silence_8s` | 8 秒无输入 | 我在听，慢慢来 |
| `global.silence_15s` | 15 秒无输入 | 想不出来可以先说中文，我帮你翻成英文 |
| `global.silence_30s` | 30 秒无输入 | 我们先跳过这句，等会儿再回来 |
| `global.interrupt_hint` | 播报中用户开口 | 你说，我在听 |
| `global.asr_fail` | 语音没识别出来 | 这次没听清，再说一遍我就能接住 |
| `global.asr_fail_2` | 连续两次没识别 | 换个位置说，或者先用文字回答 |
| `global.exit_confirm` | 中途退出 | 这次练习还没结束，退出后进度会保留，下次接着练 |
| `global.exit_yes` | 确认退出 | 退出 |
| `global.exit_no` | 继续练习 | 继续 |
| `global.pause` | 暂停 | 暂停一下 |
| `global.resume` | 恢复 | 继续 |
| `global.speed_slow` | 语速 | 语速调慢 |
| `global.replay` | 重听 | 再听一遍 |
| `global.hint` | 提示 | 给点提示 |
| `global.skip` | 跳过 | 先跳过 |

---

### 三、状态 0｜定级测评 `state=level_test`

**界面**：顶部无进度条，只显示「第 {n}/8 题」；主交互为语音或文字作答；不显示生词卡。

| key | 文案 |
|---|---|
| `lt.intro` | 先做 8 道小题，我看看你现在适合从哪一级开始，不用紧张 |
| `lt.intro_low_age` | 先做几道小题，我看看你现在的水平，答不上来也没关系 |
| `lt.q_prefix` | 第 {n} 题 |
| `lt.reading_task` | 看这段短文，回答下面一个问题 |
| `lt.speaking_task` | 用英文说一说：{prompt} |
| `lt.encourage` | 没关系，按你能想到的说 |
| `lt.thinking_tip` | 可以先想 10 秒再开口 |
| `lt.finish` | 测评完成，我看清楚了你的起点 |
| `lt.result_title` | 你的当前等级：{level} |
| `lt.result_reason` | 依据是：{evidence}（例如：能读懂 A2 短文，口语能说完整句，但时态容易混） |
| `lt.result_strength` | 你现在比较稳的是：{strength} |
| `lt.result_weak` | 接下来重点补：{weakness} |
| `lt.result_next` | 我们从一篇 {level} 难度的短文开始，读完再练口语 |
| `lt.result_btn` | 开始第一节课 |
| `lt.retest` | 重新测一次 |

> 结果页不给「分数」，只给等级 + 依据 + 一个强项 + 一个弱项，避免用分数制造比较。

---

### 四、状态 1｜阅读精读 `state=reading`

**界面**：顶部标题「阅读」，中部文本区（分段展示，一次一段），右侧进度「第 {i}/{n} 段」，底部主按钮「读完了，回答问题」，次按钮「生词」「再读一遍」。

| key | 文案 |
|---|---|
| `rd.enter` | 这篇一共 {n} 段，我们一段一段来，遇到生词我帮你记下来 |
| `rd.seg_title` | 第 {i} 段 |
| `rd.seg_show` | 先自己读一遍，读完点「读完了」 |
| `rd.word_card` | {word}　{pos}　{meaning} |
| `rd.word_added` | 已加入你的生词本，之后会安排复习 |
| `rd.word_known` | 这个词你之前学过，还记得吗 |
| `rd.ask` | 这一段的重点是：{question} |
| `rd.ask_hint` | 提示：往第 {line} 句看 |
| `rd.answer_right` | 对，就是这句说的意思 |
| `rd.answer_partial` | 方向对了，再补一点：{point} |
| `rd.answer_wrong` | 我们再读一遍这句话：{sentence} |
| `rd.retell_prompt` | 用你自己的话，说说这一段讲了什么，说两三句就够 |
| `rd.retell_empty` | 说一两句也行，说说这一段讲了谁、做了什么 |
| `rd.seg_done` | 这段过了，下一段 |
| `rd.all_done` | 全文读完，生词一共 {count} 个，接下来我们练口语 |
| `rd.difficulty_down` | 这段有点难，我把句子拆短一点再给你 |
| `rd.btn_read_done` | 读完了，回答问题 |
| `rd.btn_retell` | 我来复述 |
| `rd.btn_words` | 生词（{count}） |

**规则**：不整篇给译文；学生主动要求翻译时，只给当前这一句，给完立刻回到理解问题。

---

### 五、状态 2｜口语跟读 `state=shadow_read`

**界面**：大字展示当前单句，播放原文音频按钮，录音键（按住说 / 点击开始），评分区在录音结束后出现；底部「下一句」「再来一次」。

| key | 文案 |
|---|---|
| `sr.enter` | 现在练跟读，一次一句，跟着原音读，读不准也没关系 |
| `sr.sentence` | 第 {i}/{n} 句 |
| `sr.listen_first` | 先听一遍，再跟读 |
| `sr.rec_start` | 开始读 |
| `sr.recording` | 录音中… |
| `sr.rec_stop` | 说完了 |
| `sr.scoring` | 正在听你的发音… |
| `sr.score_good` | 这句很清楚，{highlight}（例如：尾音和停顿都对） |
| `sr.score_mid` | 整体听得懂，{point} 再调一下，我们再来一遍 |
| `sr.score_low` | 这句我们拆成两半读，先读前半句 |
| `sr.tip_stress` | 重音落在 {syllable} 上 |
| `sr.tip_linking` | {word1} 和 {word2} 连起来读，中间不要停 |
| `sr.tip_final` | 尾音不要拖太长 |
| `sr.tip_vowel` | {vowel} 这个音再短一点 |
| `sr.tip_speed` | 语速稍微快一点，跟上原音 |
| `sr.retry_same` | 再来一次，这次注意 {point} |
| `sr.next` | 下一句 |
| `sr.pass` | 这句可以了，继续 |
| `sr.seg_done` | 整段跟读完成，难点是 {list}，一会儿对话里我会再带一遍 |
| `sr.mini_badge` | 发音稳定度：{level}（表述用「稳 / 在进步 / 需要多练」，不用分数排名） |

**评分档位与文案映射（0–100 分）**

| 区间 | 主文案 | 是否默认放行 |
|---|---|---|
| ≥ 85 | `sr.score_good` | 直接下一句 |
| 70–84 | `sr.score_mid` | 提示一次，可自行选择「下一句」 |
| 50–69 | `sr.score_low` | 拆句重读一次，再决定 |
| < 50 | 拆句 + 只练关键词 | 允许跳过，不强制重复超过 2 次 |

> 关键约束：单句最多重录 3 次，第 3 次后必须放行，避免卡死在某一句造成挫败感。

---

### 六、状态 3｜情景口语对话 `state=speaking_convo`

**界面**：对话气泡流，AI 语音自动播报，底部语音输入；显示「本轮第 {n} 轮」；右上角「结束对话，进入复盘」。

| key | 文案 |
|---|---|
| `sc.enter` | 我们聊刚才那篇的主题：{topic}，你先说一句就行 |
| `sc.open_q` | {question} |
| `sc.follow_up` | 为什么这么想 |
| `sc.follow_up_2` | 能举个例子吗 |
| `sc.praise` | 这句表达很清楚 |
| `sc.correct_one` | 有一处可以更自然：{original} 说成 {better} 更顺 |
| `sc.recast` | 我换种说法重复一下你的意思，你听听：{recast} |
| `sc.stuck` | 卡住了就中英混着说，我帮你补英文 |
| `sc.stuck_hint` | 可以用这几个词起头：{words} |
| `sc.off_topic` | 这个问题我们先记下来，课后可以聊，回到刚才的话题：{topic} |
| `sc.off_topic_2` | 我先把这个记在笔记里，我们继续练口语 |
| `sc.too_hard` | 我把问题说得简单一点：{simpler} |
| `sc.too_easy` | 那我问难一点：{harder} |
| `sc.time_up` | 聊得不错，这一轮先到这，我给你看看这次的表现 |
| `sc.btn_end` | 结束对话，进入复盘 |
| `sc.btn_hint` | 给点提示 |
| `sc.btn_translate` | 帮我翻成英文 |

**对话节奏约束**：单轮 AI 发言 ≤ 2 句；连续 5 轮无实质回答时，主动降难度换问题；每 4 轮做一次极简 recast，不打断节奏。

---

### 七、状态 4｜复盘总结 `state=review_summary`

**界面**：三段结构卡片——生词、薄弱点、下一步。

| key | 文案 |
|---|---|
| `rs.enter` | 这节课结束了，我给你梳理三件事 |
| `rs.words_title` | 这节课的生词（{count}） |
| `rs.words_more` | 还有 {count} 个，都在生词本里 |
| `rs.weak_title` | 值得注意的一点 |
| `rs.weak_body` | 这节出现 {n} 次的问题是：{weakness}（例如：一般过去时和现在完成时混用） |
| `rs.weak_note` | 不用一次改完，下次课我重点带这个 |
| `rs.summary_title` | 这节课你做到的事 |
| `rs.summary_body` | 读完一篇 {level} 短文，跟读 {n} 句，口语对话 {n} 轮，新增 {n} 个生词 |
| `rs.next_title` | 接下来 |
| `rs.next_review` | 现在复习这 {n} 个生词，大概 {minute} 分钟 |
| `rs.next_new` | 换一篇新文章，难度 {level} |
| `rs.next_later` | 先休息，明天提醒你复习 |
| `rs.btn_review` | 现在复习生词 |
| `rs.btn_new` | 换一篇新的 |
| `rs.btn_later` | 明天再练 |
| `rs.parent_note` | 家长可在周报里看到本节完整记录 |

---

### 八、状态 5｜FSRS 生词复习 `state=fsrs_review`

**界面**：单词卡居中，四种题型轮换；作答后立刻给反馈与掌握自评；顶部进度「{i}/{n}」。

| key | 文案 |
|---|---|
| `fr.enter` | 复习 {n} 个词，一次一个，答不出很正常，正好趁现在记住 |
| `fr.q_en2cn` | {word} 是什么意思 |
| `fr.q_cn2en` | 「{meaning}」用英文怎么说 |
| `fr.q_cloze` | 补全句子：{sentence_with_blank} |
| `fr.q_listen` | 听发音，选出你听到的词 |
| `fr.right` | 对，就是这个意思 |
| `fr.right_fast` | 反应很快，这个词已经记住了 |
| `fr.near` | 意思接近了，标准答案是：{answer} |
| `fr.wrong` | 这个先记下来：{word} = {meaning}，例句：{example} |
| `fr.wrong_soft` | 现在没想起来不影响，等下我们再碰到一次 |
| `fr.self_rate` | 你觉得这个词记到什么程度了 |
| `fr.rate_hard` | 还没记住 |
| `fr.rate_mid` | 有点印象 |
| `fr.rate_easy` | 已经很熟 |
| `fr.next_interval` | 这个词下次会在 {interval} 之后出现 |
| `fr.progress` | 已复习 {i}/{n} |
| `fr.done` | 这批词复习完了，记住 {n} 个，{n} 个下次再看 |
| `fr.done_btn` | 今天到这，明天见 |
| `fr.done_again` | 再练一组新的 |

> 掌握自评按钮与 FSRS 参数直接绑定，文案只做中性描述，不用「简单/困难」评价学生。

---

### 九、异常与自适应兜底文案

| 场景 | 触发 | 文案 |
|---|---|---|
| 连续 2 次答错 | 同一题 | `fb.2wrong`：这道我们换个方式，先看提示 |
| 连续 3 次答错 | 同一题 | `fb.3wrong`：这题先跳过，我换一道更简单的 |
| 连续答错整节 | ≥ 5 次 | `fb.many_wrong`：今天状态可能不在最佳，我们把难度降一档，明天再练一次 |
| 学生说太难 | 关键词识别 | `fb.too_hard`：我把难度调低一档，句子拆短，我们慢慢来 |
| 学生说太简单 | 关键词识别 | `fb.too_easy`：那我加点挑战，换难一点的素材 |
| 学生说没兴趣 | 关键词识别 | `fb.boring`：那我们换个题材，你更想聊什么类型的内容 |
| 学生情绪低落 | 消极表达 | `fb.low_mood`：先休息一下也行，今天做到这儿已经够了 |
| 学生问与学习无关 | 跑题 | `fb.off_topic`：这个我们课后聊，先把这轮练完 |
| 学生要求直接看答案 | 请求 | `fb.give_answer`：答案可以给你，但先自己试一次，试完我讲为什么 |
| 识别到未成年人 | 家长模式 | `fb.minor_mode`：已为家长开启练习记录同步，可在周报查看 |
| 模型输出异常 | 超时 / 格式错误 | `fb.llm_error`：刚才没接上，我把这句重说一遍 |

---

### 十、状态切换转场文案（衔接用，1 句）

| 转场 | 文案 |
|---|---|
| 定级 → 阅读 | `tr.test2read`：测评结束，我们从这篇短文开始 |
| 阅读 → 跟读 | `tr.read2shadow`：文章读完了，现在把这些句子读准 |
| 跟读 → 对话 | `tr.shadow2convo`：读得可以了，我们来真的聊两句 |
| 对话 → 复盘 | `tr.convo2review`：聊到这儿，我梳理一下这节课 |
| 复盘 → 复习 | `tr.review2fsrs`：先把这节课的生词过一遍 |
| 复习 → 新阅读 | `tr.fsrs2read`：生词过完了，换一篇新的 |

---

### 十一、状态机与界面元素映射（前端实现参照）

| 状态 | 顶部标题 | 进度显示 | 主按钮 | 次按钮 | 输入方式 | 生词卡 | 可退出 |
|---|---|---|---|---|---|---|---|
| `level_test` | 定级测评 | 第 n/8 题 | 下一题 | 跳过 | 语音 / 文字 | 否 | 是（进度不保存） |
| `reading` | 阅读 | 第 i/n 段 | 读完了，回答问题 | 生词 / 再读一遍 | 语音 / 文字 | 是 | 是（保存进度） |
| `shadow_read` | 跟读 | 第 i/n 句 | 下一句 | 再来一次 | 仅语音（可切文字） | 否 | 是（保存进度） |
| `speaking_convo` | 口语对话 | 第 n 轮 | 结束对话，进入复盘 | 提示 / 翻译 | 语音为主 | 否 | 是（保存进度） |
| `review_summary` | 本课复盘 | 无 | 现在复习生词 | 换一篇 / 明天再练 | 点击 | 是（清单） | 是 |
| `fsrs_review` | 生词复习 | 第 i/n 个 | 下一题 | 再练一组 | 点击 / 语音 | 是 | 是 |

---

### 十二、语音播报（TTS）话术规范

1. 播报前 0.3 秒静音，播报后 0.8 秒再开麦，避免录音捕到 AI 自己的声音。
2. 长文案拆句，单句 ≤ 20 字，句间停顿 300–500ms；带数字的句子单独成句。
3. 鼓励语单独成句，不和学习指令合并（例如先说「这句读得很清楚」，停一下，再说「下一句」）。
4. 语速默认 0.9 倍，提供「语速调慢」开关；低龄段默认 0.8 倍。
5. 播报中用户开口即视为打断，立即停止播报并进入聆听。

---

### 十三、家长视角（周报文案，客观表述）

| key | 文案 |
|---|---|
| `pa.week_title` | 本周练习记录 |
| `pa.week_body` | 本周完成 {n} 节课，阅读 {n} 篇，口语练习 {n} 分钟，新增生词 {n} 个，复习 {n} 次 |
| `pa.week_focus` | 本周集中出现的问题：{weakness}，下周会重点带练 |
| `pa.week_stable` | 表现比较稳定的部分：{strength} |
| `pa.week_note` | 以上数据来自孩子实际完成的学习动作，未计入挂机时长 |
| `pa.no_rank` | 本报告不提供排名对比，只记录个人进度 |

---

### 十四、走查清单（交付前自检）

- [ ] 每条文案单行 ≤ 14 字，TTS 单句 ≤ 20 字
- [ ] 无禁用词（完美/满分/必须/一定能/最/彻底/失败/不及格等）
- [ ] 每条错误反馈都带一个具体改进点和一个下一步动作
- [ ] 单句重录不超过 3 次，不出现无法跳过的死路
- [ ] 所有状态都有可退出路径，且退出前提示进度是否保留
- [ ] 变量未注入时有默认兜底文案
- [ ] 播报可被打断，打断后不跳过环节
- [ ] 家长模块不插入学习过程弹窗

---

## 十、附录：章节素材请求样例（segs.example.json）

`POST /lesson/complete` 的请求体。`segs` 由 OpenMAIC 导出包解析得到，一个场景/一段旁白对应一段。

```json
{
  "_说明": "POST /lesson/complete 的请求样例。segs 由 OpenMAIC 导出包解析得到，一个场景/一段旁白对应一段。字段缺失时：words 传 []，quiz 传空字符串由模型自拟问题。",
  "user_id": "u_10001",
  "classroom_id": "cls_g3_u1",
  "title": "Unit 1 My Weekend",
  "auto_open": true,
  "segs": [
    {
      "text": "Last Saturday I went to the park with my sister. We flew a kite and ate sandwiches under a big tree.",
      "words": ["kite", "sandwich"],
      "quiz": "他们在大树下做了什么？",
      "audio": ""
    },
    {
      "text": "In the afternoon it started to rain, so we ran home. We were wet but happy.",
      "words": ["rain", "wet"],
      "quiz": "下午天气发生了什么变化？",
      "audio": ""
    },
    {
      "text": "Next weekend we want to go again, and this time we will bring an umbrella.",
      "words": ["umbrella"],
      "quiz": "下个周末他们打算带什么？",
      "audio": ""
    }
  ]
}
```

---

## 十一、数字人表情与口型通道

表现层补丁，不改 FSM 白名单、不参与评分。核心约束：**表情由确定性事件驱动，不等模型输出**。

### 11.1 两个通道必须分开

| 通道 | 驱动源 | 控制内容 | 是否可叠加 |
|---|---|---|---|
| 表情层 | 状态机事件 / 评测结果 / 离线脚本标记 | 眉、眼、嘴角、头姿 | 是，与口型层叠加 |
| 口型层 | TTS 播放状态 + 音频包络（示范句可加音素时间戳） | 下颌开合、唇形 | 是，只换嘴部贴片 |

整图 GIF 换帧不可用：换嘴会连眉毛一起变，两个通道无法共存，且帧率与语速对不齐。

### 11.2 八表情触发表

| # | 表情 | 触发事件 | 最短停留 | 返回态 | 备注 |
|---|---|---|---|---|---|
| 1 | 中性待机 neutral | `state_enter` / 任意表情到期 | 0（常驻） | 自身 | 所有表情的归零点 |
| 2 | 赞许鼓励 praise | `score_pass`（评测达标）/ `seg_done` / `shadow_pass` / 连续 2 次正确 | 1200ms | neutral | 只在"学生做对"时出现 |
| 3 | 温和纠正 correct | `score_fail`（未达标且已定位错误）/ `grammar_fix` | 1000ms | neutral | 眉内侧上抬，嘴角不落，不带训斥 |
| 4 | 思考缓冲 think | `llm_pending`（已发请求、首 token 未到 >300ms） | 800ms | neutral | 上限 3000ms，超时转"再等一下"文案 |
| 5 | 期待等待 expect | `question_asked`（提问句播放完毕） | 1500ms | neutral | 轮次交接信号，比赞许更能促开口 |
| 6 | 示范口型 demo | `demo_start`（进入 shadow_read 示范句 / 点单音素） | 0（跟音频） | neutral | 时长由音频决定，`demo_end` 退出 |
| 7 | 恍然大悟 aha | `aha_mark`（讲解给出规律，离线脚本预标注） | 1000ms | neutral | 与 praise 区分：这是"讲通了" |
| 8 | 共情安抚 empathy | `too_hard` / `repeat_silence`（连续 2 次无应答） | 1500ms | neutral | 配降难度话术，时长要够 |

口型层只两态：`speak`（`tts_speak_start` 进入，包络控开口度）/ `silent`（`tts_speak_end`、`mic_open`、`asr_start` 进入）。

### 11.3 冲突仲裁

互斥优先级：`demo` > `praise` / `correct` > `empathy` > `aha` > `think` > `expect` > `neutral`。

- 新表情到达时若当前非 neutral：先回 neutral 再切（或 120ms 交叉淡入），禁止表情直接对切，否则逐帧看是抽搐。
- `demo` 期间屏蔽除 `too_hard` 以外的一切表情事件，示范句不被打断。
- 口型层不受表情优先级影响，永远独立更新。

### 11.4 需要意图识别吗

**不需要。** 八个表情里七个可由已有事件直接命中，唯一模糊的是"学生是不是受挫"，用规则就够：

| 触发器类型 | 覆盖表情 | 延迟 | 成本 |
|---|---|---|---|
| FSM 事件 | praise / expect / think / demo | 0 | 0 |
| 评测与音频回调 | praise / correct / speak 口型 | 0 | 0 |
| 文本规则（"太难/听不懂/不会"关键词 + 连续空应答计数） | empathy | <100ms | 0 |
| 离线脚本预标注（生成讲解稿时给句子打 aha 标记） | aha | 0（查询） | 一次性 |

不用 LLM 做情绪意图识别的原因：延迟 1–2 秒，表情必然滞后于语音，反而更假；判断还不稳定，同一句话两次可能给出不同结果；且每轮多一次调用成本。

`off_topic`（答非所问）已由 FSM 现有的兜底意图处理，不需要为表情再加一层。

### 11.5 延迟预算

| 环节 | 目标 | 做法 |
|---|---|---|
| 事件 → 表情切换 | ≤100ms | 本地查表，同步执行 |
| TTS 首包未到 | 立即 think | 请求发出即切，不等超时判定 |
| 口型跟随 | ≤1 帧（16ms） | 包络由播放器回调直接喂 |
| 表情最短停留 | ≥800ms | 低于此值肉眼判定为抖动 |

### 11.6 参考实现（可直接放入 `ai_tutor_demo/face_state.py`）

纯查表，无模型调用，可单跑：`python3 face_state.py` 打印事件序列的执行结果。

```python
"""表情 + 口型网格动画（方案一：网格法）。

不拆层：每个「表情 × 开口度」是一张静帧，运行时按音频包络切档。
资产按角色加载：assets/<char>/manifest.json 索引，缺失时回落到命名约定。

命名约定：face_<expr>_mouth<0|1|2>.webp　共 8 × 3 = 24 张
静息微表情：idle_<expr>.gif（睁眼 → 眨眼 → 睁眼）

用法：
    from face_state import FaceState
    fs = FaceState("emma")
    fs.on_event("score_pass")
    fs.on_volume(0.7)
    f = fs.tick()                     # 每帧调一次
    draw(f.path, f.prev_path, f.alpha)   # 先画 prev，再按 alpha 叠当前
    if not f.speaking: play(f.idle_path)
"""

import json
import os
from dataclasses import dataclass

DEFAULT_ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")

# ---- 8 个表情：最短停留 / 上限 ----
EXPRESSIONS = {
    "neutral": {"min_ms": 0, "return_to": "neutral"},
    "praise": {"min_ms": 1200, "return_to": "neutral"},
    "correct": {"min_ms": 1000, "return_to": "neutral"},
    "think": {"min_ms": 800, "max_ms": 3000, "return_to": "neutral"},
    "expect": {"min_ms": 1500, "return_to": "neutral"},
    "demo": {"min_ms": 0, "return_to": "neutral"},
    "aha": {"min_ms": 1000, "return_to": "neutral"},
    "empathy": {"min_ms": 1500, "return_to": "neutral"},
}

# 情绪强烈的表情只允许开 2 档：大张口配皱眉会读成"吼人"
MAX_LEVEL = {"correct": 1, "empathy": 1}

TRIGGERS = {
    "state_enter": "neutral",
    "idle": "neutral",
    "score_pass": "praise",
    "seg_done": "praise",
    "shadow_pass": "praise",
    "score_fail": "correct",
    "grammar_fix": "correct",
    "aha_mark": "aha",
    "too_hard": "empathy",
    "repeat_silence": "empathy",
    "llm_pending": "think",
    "question_asked": "expect",
    "demo_start": "demo",
}

MOUTH_EVENTS = {"tts_speak_start": "speak", "tts_speak_end": "silent",
                "mic_open": "silent", "asr_start": "silent"}

LEVEL_UP = (0.18, 0.60)
LEVEL_DOWN = (0.12, 0.48)
LEVEL_MIN_MS = 60
FADE_MS = 100
LEVELS = (0, 1, 2)


def asset_name(expr: str, level: int, ext: str = "webp") -> str:
    """命名约定。mouth0 同时作为静默帧，故只出 3 档。"""
    return f"face_{expr}_mouth{level}.{ext}"


@dataclass
class FaceFrame:
    expr: str
    level: int
    asset: str            # 文件名
    path: str             # 完整路径，拿给图片加载器
    prev_path: str
    alpha: float
    mouth: str
    idle_path: str        # 静息时播的眨眼 GIF；说话时忽略

    @property
    def speaking(self) -> bool:
        return self.mouth == "speak"


def load_manifest(char: str, root: str = DEFAULT_ROOT) -> dict:
    path = os.path.join(root, char, "manifest.json")
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as f:
        return json.load(f)


@dataclass
class FaceState:
    char: str = "emma"
    assets_root: str = DEFAULT_ROOT
    expr: str = "neutral"
    mouth: str = "silent"
    level: int = 0
    _prev_name: str = ""
    _fade_left: int = 0
    _expr_elapsed: int = 0
    _level_elapsed: int = 0
    _manifest: dict = None

    def __post_init__(self):
        self._manifest = load_manifest(self.char, self.assets_root)

    # ---------- 路径 ----------
    def _file(self, expr: str, level: int) -> str:
        m = self._manifest.get("expressions", {}).get(expr, {})
        name = m.get(f"mouth{level}") or asset_name(expr, level)
        return os.path.join(self.assets_root, self.char, name)

    def _idle(self, expr: str) -> str:
        name = self._manifest.get("idle_gif", {}).get(expr) or f"idle_{expr}.gif"
        return os.path.join(self.assets_root, self.char, name)

    # ---------- 事件 ----------
    def on_event(self, event: str) -> None:
        if event in MOUTH_EVENTS:
            self.mouth = MOUTH_EVENTS[event]
            if self.mouth == "silent":
                self._clamp_and_set(0, force=True)
            return
        target = TRIGGERS.get(event)
        if target is None:
            return
        if self.expr != "neutral" and target != self.expr:
            self.expr = "neutral"        # 先归零再进新表情，禁止对切
            self._expr_elapsed = 0
        self.expr = target
        self._expr_elapsed = 0
        self._clamp_and_set(self.level)

    # ---------- 包络 ----------
    def on_volume(self, env: float, dt_ms: int = 16) -> None:
        self._level_elapsed += dt_ms
        if self.mouth != "speak":
            self._clamp_and_set(0)
            return
        target = self._level_for(max(0.0, min(1.0, env)))
        if target != self.level and self._level_elapsed >= LEVEL_MIN_MS:
            self._clamp_and_set(target)

    def _level_for(self, env: float) -> int:
        if self.level == 0:
            if env >= LEVEL_UP[1]:
                return 2
            if env >= LEVEL_UP[0]:
                return 1
            return 0
        if self.level == 1:
            if env >= LEVEL_UP[1]:
                return 2
            if env <= LEVEL_DOWN[0]:
                return 0
            return 1
        if env <= LEVEL_DOWN[1]:
            return 1 if env > LEVEL_DOWN[0] else 0
        return 2

    def _clamp_and_set(self, level: int, force: bool = False) -> None:
        cap = MAX_LEVEL.get(self.expr, 2)
        level = max(0, min(cap, level))
        if level == self.level and not force:
            return
        self.level = level
        self._level_elapsed = 0

    # ---------- 每帧 ----------
    def tick(self, dt_ms: int = 16) -> FaceFrame:
        spec = EXPRESSIONS[self.expr]
        self._expr_elapsed += dt_ms
        limit = spec.get("max_ms", 0) or spec["min_ms"]
        if limit and self._expr_elapsed >= limit:
            self.expr = spec["return_to"]
            self._expr_elapsed = 0
            self._clamp_and_set(self.level)

        path = self._file(self.expr, self.level)
        if path != self._prev_name:
            prev_path = self._prev_name if self._fade_left > 0 or not self._prev_name else path
            if not self._prev_name:
                prev_path = path
            else:
                prev_path = self._prev_name
                self._fade_left = FADE_MS
            self._prev_name = path
        else:
            prev_path = path

        if self._fade_left > 0:
            self._fade_left = max(0, self._fade_left - dt_ms)
        alpha = 1.0 - self._fade_left / FADE_MS

        return FaceFrame(
            expr=self.expr,
            level=self.level,
            asset=os.path.basename(path),
            path=path,
            prev_path=prev_path,
            alpha=round(alpha, 3),
            mouth=self.mouth,
            idle_path=self._idle(self.expr),
        )


if __name__ == "__main__":
    fs = FaceState("emma")
    print(f"角色: {fs.char}  资产目录: {os.path.join(fs.assets_root, fs.char)}")
    print(f"manifest: {'已加载' if fs._manifest else '缺失，用命名约定'}")

    print("\n[A] 说话：包络切档")
    fs.on_event("llm_pending")
    fs.on_event("tts_speak_start")
    for env in (0.05, 0.30, 0.62, 0.55, 0.10):
        fs.on_volume(env, dt_ms=200)
        f = fs.tick()
        print(f"  env={env:<5} lv={f.level} {f.asset}")

    print("\n[B] 纠正态封顶 1 档")
    fs.on_event("score_fail")
    fs.on_volume(0.9, dt_ms=200)
    f = fs.tick()
    print(f"  lv={f.level}（MAX_LEVEL=1） {f.asset}")

    print("\n[C] 表情切换的淡入与静息 GIF")
    fs.on_event("score_pass")
    f = fs.tick()
    print(f"  {f.asset} prev={os.path.basename(f.prev_path)} alpha={f.alpha}")
    print(f"  idle: {os.path.basename(f.idle_path)} speaking={f.speaking}")

    print("\n[D] 24 张 + 8 条 GIF 存在性")
    miss = []
    for e in EXPRESSIONS:
        for lv in LEVELS:
            p = fs._file(e, lv)
            if not os.path.exists(p):
                miss.append(os.path.basename(p))
        if not os.path.exists(fs._idle(e)):
            miss.append(f"idle_{e}.gif")
    print("  缺失:", miss or "无")
```

接入点：`fsm.event()` 返回后调 `face.on_event(...)`；`llm_client` 请求前发 `llm_pending`；TTS 播放器回调发 `tts_speak_start` / `tts_speak_end` 并喂 `on_volume()`。

### 11.7 口型落地方案一：网格法（不拆层）

既然表情资产已经是整脸 GIF，不做拆层，直接做「表情 × 开口度」网格：

- 8 表情 × 3 档开口（0 闭/轻开、1 半开、2 大开）= **24 个动画文件**；
- `mouth0` 兼作静默帧，不需要另做一套闭嘴图；
- 档位由音频 RMS 包络判定，上行 0.18 / 0.60，下行 0.12 / 0.48，死区防抖，单档最短 60ms；
- 切换给 100ms 交叉淡入，避免整脸硬切。

取舍：只有 3 档，表达不了 /i/ 扁唇、/u/ 圆唇、/θ/ 舌位，所以 `demo` 音素级示范需另走离线预渲染视频，其余 7 个表情不受影响。

命名即接口：`face_<expr>_mouth<0|1|2>.<ext>`。改 WebP 只需改 `asset_name()` 一处扩展名。

### 11.8 渲染接法

| 平台 | 用法 |
|---|---|
| Android | `AnimatedImageDrawable`（API 28+，支持 WebP 动图）；旧版用 Glide 加载 gif/webp |
| iOS | `UIImage` 多帧序列 + `CAKeyframeAnimation`；WebP 用 SDWebImage |
| 跨端 | Flutter `Image` 自带动图；React Native 用 `expo-image` |

每帧：`frame = fs.tick()` → 画 `frame.prev_asset`，再以 `frame.alpha` 叠 `frame.asset`。`frame.mouth == "speak"` 时循环播放，`silent` 时停在 `mouth0` 首帧。

### 11.9 资产清单

24 条资产的完整字段（情绪意图、触发事件、最短停留、口型像素要求、循环时长）见同目录 `表情口型资产清单.md` 与 `ai_tutor_demo/face_assets.csv`。

产出顺序建议：先 8 张 `mouth0` 定稿（一致性命门）→ 再 8 张 `mouth2` → 最后补 `mouth1`。

### 11.10 真人 live 版落地（已在 emma 跑通）

现有 `assets/img/digital_human/<name>-live.webp` 是 900×900 的 3×3 九宫格，单格仅 300×300，且无 alpha。做法：

1. 取一格放大到 1024 作身份参考；
2. 生成三张 3×3 九宫格（mouth0 闭唇 / mouth1 半开 / mouth2 重音张口，每张 8 表情 + 1 空白格）；
3. 再生成一张眨眼九宫格（眼睑闭合、唇闭合）；
4. `tools/build_face_assets.py` 以背景色求人物包围盒，等比裁切贴 720×720 画布，输出 24 张 `face_<expr>_mouth<0-2>.webp`、8 张 `blink_<expr>.webp`、8 条 `idle_<expr>.gif`（睁眼 0.9s → 眨眼 0.18s → 睁眼）与 `manifest.json`。

```bash
python tools/digital_human_coach/scripts/build_face_assets.py emma mouth0.png mouth1.png mouth2.png assets/emma
```

三个已知问题：AI 重绘存在轻微身份漂移（需人工挑格）；灰底无 alpha，适合圆角卡片内展示；720 GIF 单条约 570KB，说话口型用静帧切档，不要用 GIF 循环。

### 11.11 Flutter 接入（已写入工程）

现有 App 用 3×3 图集裁格（`CartoonCoachSprite` + `coachAtlasFrame`），24 张单帧资产需要另一条渲染路径。新增两个文件，未改动任何现有组件：

| 文件 | 作用 |
|---|---|
| `lib/features/digital_human/domain/face_grid_expression.dart` | `CoachMotion` / `CoachViseme` → 8 表情 + 3 档口型的映射与资产路径 |
| `lib/features/digital_human/presentation/widgets/face_grid_avatar.dart` | `FaceGridAvatar`，`AnimatedSwitcher` 100ms 交叉淡入，资产缺失回落到图集或头像 |

映射口径：`listening → expect`、`thinking → think`、`encouraging → empathy`、`celebrating → praise`、`speaking → neutral`；口型五态压三档（rounded→1、teeth→2）。

另需一步资源注册：Flutter 只打包 `pubspec.yaml` 里显式列出的目录，子目录不会递归包含。已在 `assets/img/digital_human/` 下补 `- assets/img/digital_human/emma/`，其余角色补齐时同样要加。

用法：

```dart
FaceGridAvatar(
  char: persona.id,
  motion: motion,        // CoachMotion
  viseme: mouth,         // CoachViseme
  fallbackAsset: persona.motionAtlasPath,
)
```

未验证项：本机无 Flutter SDK（项目用 fvm，`.fvm/flutter_sdk` 不存在），两个 Dart 文件未经 `flutter analyze` 编译校验，接入前需本地跑一次。

### 11.12 16 角色全量落地（已完成）

emma 打通后，其余 15 个角色按同一管线补齐；现在 16 个角色都能直接用。

**最终交付形态**

| 项 | 规格 |
|---|---|
| 静帧 | 每角色 24 张 `face_<expr>_mouth<0-2>.webp`，720×720，单张 22–40KB |
| 静息动图 | 每角色 1 条 `idle_neutral.gif`，480×480、64 色、4 帧呼吸循环，150–250KB |
| 索引 | 每角色 `manifest.json`：`expressions[expr].mouth0/1/2` + `idle_gif` + `blink` |
| 单角色体积 | 0.74–1.4MB（emma 含眨眼帧为 1.1MB） |
| 16 角色合计 | 约 16MB；进 App 后目录共 20MB（含原有 48 张 live/cartoon 原图） |
| 包内路径 | `apps/mobile/assets/img/digital_human/<char>/`，每角色 26 个文件（emma 34 个） |

**身份锚定是这一轮的关键修正**

第一轮给 15 角色生成 mouth0/1/2 时，三档都只喂原始 `-live.webp` 的单格参考，结果部分角色三档之间直接换了个人（james、miles 最明显，胡须形态、脸型、眼镜都对不上）。原因是模型每生成一次就重想一遍脸。

修正做法：三档改为「串行锚定」——

1. 先用原始参考生成 mouth0 九宫格；
2. 取 mouth0 的第 1 格（中性、闭唇）放大到 768，作为 mouth1 与 mouth2 的参考；
3. mouth1/2 提示词里明确写「严格沿用参考图这一个人的脸型、五官、发色发型、服装、背景色与光位」「只拍头部与肩部、不要手势」。

这样三档都锚在同一张已生成的脸，跨档对齐才成立。代价是 30 次额外生成，总调用从 45 张涨到 75 张。

**这一版两个缺口，已按 §11.13 补齐**

1. **三档底色**：已统一到固定影棚底 `#EDE9E4 (237,233,228)`，24 张 + 8 张眨眼帧共 32 帧全部同底，切档不再闪色。
2. **眨眼帧**：15 个角色各补一张眨眼九宫格 → 8 张 `blink_<expr>.webp`，现在 16 角色全有。
3. **仍是纯 RGB 不透明图**：抠像只用于换底，输出没有 alpha 通道，仍然只适合圆角卡片，不做悬浮人像。

**包体与登记**

Flutter 只打包 `pubspec.yaml` 里显式列出的目录，16 行必须齐：`assets/img/digital_human/` 下 emma、adrian、alexander、arun、finley、ivy、james、leo、luna、mia、miles、nora、olivia、ruby、ryan、sophie。漏一行，运行期该角色就是空白。

**复跑**

```bash
# 单角色
python tools/digital_human_coach/scripts/build_face_assets.py <char> grids/<char>_0.png grids/<char>_1.png grids/<char>_2.png assets/<char>

# 批量（chars.txt 一行一个角色名）
python tools/digital_human_coach/scripts/build_face_assets.py --batch chars.txt grids/ assets/
```

批量模式会顺手把 idle 只留 neutral 一条、压到 480px/64 色，并刷新 manifest 的 `idle_gif`/`blink` 字段。

**验收口径**

同一角色的 24 张缩到 200px 拼图：头部中心不漂、三档只差嘴部、八表情之间身份一致。跨角色不做一致性要求。

### 11.13 底色统一 + 全角色眨眼（第二轮修复）

这一节记录「三档闪色」和「只有 emma 会眨眼」两个缺口的最终解法、试错过程与被否决的方案，避免后续再走一遍。

**一、底色统一：GrabCut/刷边都失败，最后用神经网络抠像**

先说结论：只有「把人物抠出来、贴到同一个纯色底」这一条路有效，前 6 种取巧办法全部实测失败。

| 方案 | 做法 | 失败原因 |
|---|---|---|
| floodfill 填色 | `ImageDraw.floodfill`（RGB 模式, thresh≠0） | Pillow 13 在 RGB 模式下 thresh≠0 时根本不填充，实测改动像素 = 0 |
| 颜色距离掩膜 | 与角点色比距离，取连通域 | `bg_color` 取角点，某些格角点是白色，导致浅肤色角色（sophie、finley）脸上出现大片「洞」 |
| 逐帧通道增益 | `edge_mean / frame_ring_mean` 求每帧增益 | 环形均值被衣服污染（james 深色西装把均值拉到 152），增益打不准，mouth2 顶部仍差 20+ |
| 刷边 + 羽化 | 上 18% / 左右 8% 刷平 + 高斯 | 头发顶部被雾化，内圈留一道可见框痕，比原色差更难看 |
| 共享掩膜 | 用 mouth0 的掩膜套到 mouth1/2 | 三档取景/缩放有微差，mouth2 残留大片未覆盖的浅底 |
| 逐行背景估计 | 左右各 22px 取中位数横向填充 | 参考带被衣服色带入，整图蒙上一层目标色 |
| GrabCut（rect 初始化） | `cv2.grabCut` + 6% 边距矩形 | 人像几乎占满画面，矩形退化成「整图前景」，脸被判成背景 |
| GrabCut（掩膜初始化） | 中心椭圆=FG、四边 4% 带=BG | 能出干净结果，但残留背景装饰色块（luna 的黄色圆盘、leo 的灰色形状）会被判成前景，且需要逐帧调参 |

最终方案：`rembg` + `u2net_human_seg`（OpenCV DNN 版人物分割，176MB 模型，本地缓存 `~/.rembg/models`），每帧约 0.3–0.5 秒。

```bash
pip install rembg onnxruntime opencv-python-headless numpy
python tools/digital_human_coach/scripts/matte_assets.py assets                    # 全角色，24 帧 + 眨眼帧
python tools/digital_human_coach/scripts/matte_assets.py assets --only-blink james # 只重跑某个角色的眨眼帧
```

管线细节（`tools/matte_assets.py`）：

1. `remove(im, session=new_session("u2net_human_seg"))` 得到 alpha；
2. alpha 腐蚀 2 次（椭圆核 r=3，合计内收约 6px）→ 吃掉原背景在发丝边缘的反光残色（"halo"）；再 3×3 高斯做抗锯齿；
3. 目标底色**不取原图颜色**：九宫格生成时同一张图里背景能同时出现 (233,217,227) 粉和 (150,151,155) 灰，取任何「原色中位数」都会得到脏色（实测 16 角色全变成灰绿/灰蓝）。所以统一固定 `FIXED_TARGET = (237,233,228)`；
4. 合成写回，manifest 记 `bg: [237,233,228]`。

**为什么要腐蚀 6px**：不腐蚀时，头发、肩膀边缘会留一圈原背景的反光（浅色底的角色尤其明显），在 App 里看就是一顶「光环」。6px 在 720 画布上，缩到 100px 展示只剩不到 1px，视觉上无感，但残色被吃干净。

**残留问题（接受）**：luna 这类发型蓬松、原本背景里带装饰色盘的角色，发丝缝隙会留少量原色斑点；采样尺寸 ≤200px 时不可见。

**二、眨眼帧：一张九宫格承载 8 个闭眼表情**

做法与表情九宫格完全同构，只是把「睁眼」换成「闭眼」：

- 提示词要求：3×3 九宫格、同一人、八格全部闭眼（上下眼睑合拢、睫毛可见），嘴唇自然闭合；八格依次是中性/赞许/纠正/思考/期待/示范/恍然/共情，情绪只靠眉毛、嘴角、下巴和头的角度表达；
- 参考图用该角色 mouth0 中性格的 768 放大图（串行锚定的同一张脸），保证与主表情同人；
- 切图走 `build_blink()` → `blink_<expr>.webp`（只对齐构图，不做底色），随后交给 `matte_assets.py` 与主帧同一管线统一底色。

15 张网格一共一次生成通过，未出现身份漂移；代价是 15 次生成调用。

**三、交付后的状态**

| 项 | 数值 |
|---|---|
| 每角色文件数 | 34（24 face + 8 blink + idle_neutral.gif + manifest.json） |
| 每角色体积 | 0.67–1.45MB |
| 16 角色合计 | 17MB（进 App 目录 21MB，含原有 48 张原图） |
| 底色 | 全 16 角色、全 512 帧统一 `#EDE9E4` |
| 眨眼 | 16/16 全覆盖 |

**四、端上眨眼驱动（已落代码）**

眨眼不走 GIF，改由端上定时器调度，好处是节奏随机、且永远和当前表情/口型对齐。

新增/改动三个文件：

| 文件 | 作用 |
|---|---|
| `lib/features/digital_human/data/face_grid_manifest.dart` | 读角色 `manifest.json`，缓存 `bg` 底色与哪些表情有 `blink`；读不到就当作无眨眼，不抛异常 |
| `lib/features/digital_human/domain/face_grid_expression.dart` | 新增 `faceBlinkAssetPath()` |
| `lib/features/digital_human/presentation/widgets/face_grid_avatar.dart` | `FaceGridAvatar` 改为 StatefulWidget，内置随机眨眼调度 |

调度口径：

- 间隔 `Random().nextInt(3500..6500ms)`，首次也走随机，避免刚出现就眨；
- 闭眼帧停留 120ms（<80ms 看不见，>200ms 像打瞌睡）；
- 眨眼帧切换用 40ms 淡入（表情/口型切换仍是 100ms），否则 100ms 淡入会把 120ms 的眨眼糊掉；
- 当前表情在 manifest 里没有 `blink` 时跳过这一拍并继续排；整角色都没有闭眼帧就停掉定时器；
- `AppLifecycleState` 非 resumed 时取消定时器，回前台重排；`dispose` 时清理，避免泄漏；
- 参数可调：`blinkEnabled`（录屏/截图关掉）、`blinkDuration`、`blinkIntervalMin/Max`、`random`（测试注入固定节奏）。

用法与原接口一致，不传新参数就是默认开启眨眼：

```dart
FaceGridAvatar(
  char: persona.id,
  motion: motion,
  viseme: mouth,
  fallbackAsset: persona.motionAtlasPath,
)
```

未验证项：本机无 Flutter SDK，`flutter analyze` 与真机帧率都没跑过；Widget 目前也还没有被任何页面引用（全仓 `grep FaceGridAvatar` 只命中自身），接入时需要替换 `coach_avatar_stage.dart` 里的 `CartoonCoachSprite` 渲染分支。

### 11.14 自然度升级（口型音节包络 + 面部微动作）

网格法只有 3 档口型、8 张表情，天生是"离散换帧"。让它读起来自然的关键不在加帧数，而在**时序的连续性**与**非语言动作**。本轮改了两块：

#### 一、口型：从"匀速轮转"改为"音节包络"

旧实现（`CoachAnimationTimeline.estimate`）把整句按 160–200ms 匀速切成 `open → wide → rounded`，并且**整句从不停口**（两处页面把 `closed` 强制改回 `open`）。结果是恒定张口幅度 + 节拍器节奏，像机械念稿。

新实现按文本切分音节，再统一缩放填满目标时长：

| 规则 | 取值 | 原因 |
|---|---|---|
| 音节切分 | 拉丁词按元音组；汉字连续段按 **2 字一词**；数字两位一节 | 逐字闭口会读成咀嚼，整句不断口又像连读机器音 |
| 词尾闭口 | 普通词 0.16 单位（≈70–110ms），标点后 0.42 单位（≈150–220ms） | 词间闭口是断句的自然 cue，也是本轮最大的观感变化 |
| 音节内幅度 | 3 音节以上的词：首音节 `wide`、尾音节 `rounded`、其余 `open` | 复现重音位置的口型差异 |
| 长片段拆分 | 单片段 > 300ms 时拆成 ≤260ms 的 1↔2 档交替 | 避免"定格张嘴"；改用波动表示元音变化 |
| 抖动 | 每段 ±8%，标点后 +0–25%，按文本 hash 固定 | 去掉完全等长带来的机械感，同时测试可复现 |
| 句尾 | 末段补 `closed` 到句尾 | 结束后不残留张嘴帧 |

配套改动：`guided_lesson_layer.dart` 与 `study_oral_coach_tab.dart` 的 `_mouthTicker` 由 160ms 降到 **80ms**（短闭口至少跨一拍才看得见），并删除 `closed → open` 的强制改写，由端上做 100ms 最短停留。

自检（3 秒文本）：

```
Good morning, everyone.   0-269:open 269-339:closed 339-597:open 597-723:closed ...
今天我们用三个句子练习重音。 0-219:open 219-452:open 452-522:closed 522-725:open ...
```

中文每两个字一个 70ms 闭口（约 0.45s 一次），英文每词一个闭口。

#### 二、面部：三层叠加的微动作

`FaceGridAvatar` 现在除了换帧，还叠加三件事，全部用 `Transform` 做，不新增资产：

| 层 | 参数 | 效果 |
|---|---|---|
| 呼吸 | 4.6s 正弦，缩放 1.012 → 1.018 | 所有表情下都"在呼吸"，不再只有 neutral 的 idle GIF |
| 轻摆 | 9.4s 正弦，水平 ±1.6px + 旋转 ±0.63° | 去掉"贴纸感"；幅度刻意低于 1°，再大会像醉 |
| 点头 | 420ms 正弦包络，前倾 2.2° + 下移 3.2px | 表情切换时自动点一下；`listening` 状态每 4–7s 随机一次 |

安全前提：帧内底色与 `manifest.bg` 同色，`ColoredBox` 垫在最底层，所以平移/旋转露出的是同色背景，无露边。基线缩放 1.012 只是保险。

#### 三、切帧时序（与前一轮结论合并）

| 场景 | 淡入 | 说明 |
|---|---|---|
| 口型换档 | 60ms | 压掉双嘴叠加的鬼影 |
| 表情切换 | 220ms（`easeOutCubic`） | 情绪"形成"需要过程，220ms 才不像翻页 |
| 眨眼 | 60ms 淡入 + 120ms 停留 | 60ms ≈ 3.6 帧，像一次真实眼睑开合 |
| 档位最短停留 | 100ms | 低于它等于一直在半透明里，读成抖动 |
| 连眨 | 14% 概率，间隔 220ms | 单眨机械感强，连眨是真人被打断时的常见动作 |

#### 四、性能相关（同一轮落地）

- `cacheWidth: 480`：720→480 解码，单帧内存 2.07MB → 0.92MB，单角色 32 帧约 66MB → 29MB；
- `precacheImage`：进舞台时预热当前角色全部帧，避免首次出现白闪 1–2 帧；
- 新参数 `motionEnabled`（默认 true），截图/测试/弱性能机可关掉整套微动作。

预览：`docs/digital-human-coach/preview/face_grid_preview.html`，可直接在浏览器里改语速、切表情、开关微动作，观察真实资产在同一时序下的观感。

### 11.15 对齐真实语音 + 表情过渡帧（第三轮）

§11.14 解决的是"节奏像节拍器"，但还剩两个硬缺口：口型时间轴是**按字数猜**的（和真实音频时长可以差 20–40%），表情切换是**两帧硬混**的（五官位置不同，混出重影）。这一轮各补一块。

#### 一、口型轴对齐真实语音

三条纠正来源，优先级从高到低：

| 来源 | 拿到什么 | 用法 |
|---|---|---|
| 远端 TTS 音频（media_kit `Player`） | `state.duration` + `stream.position` | 先按**真实总时长重排整条轴**（每条语音只重排一次），再用播放位置持续纠偏 |
| 本机 TTS（`flutter_tts`） | 词边界回调 `(text, start, end, word)` | 用字符起点查 `msForTextOffset()`，把整条轴钉回真实语速 |
| 都没有（老系统/服务不支持） | — | 退回 55ms/字的估计，仍在音节包络内 |

时间轴 API：

```dart
int? msForTextOffset(int offset);       // 字符位置 → 该拍起点
bool resync({required int actualMs, required int elapsedMs}); // 真实位置 vs 墙钟
int get skewMs;                         // mouthAt 内部用 elapsed + skew
```

- `CoachMouthCue` 增 `charStart`，由切分阶段写入（汉字逐字、拉丁词按音节均分字符）；
- `resync` 单次纠正钳到 ±1.2s，且小于 40ms 不跳——避免回调乱序把轴拉飞；
- 重排后 `_mouthClockStart` 重置为音频真正出声的时刻，不沿用请求发出的时刻。

实测边界：本机 TTS 的词边界在 Android 26+ / iOS 才有；`flutter_tts` 的 Android 实现只回传 `start/end`（`onRangeStart` 的 `frame` 被丢弃），所以拿到的是"读到第几个字"而不是音频帧，对齐精度约一个音节（150–250ms）。这对 3 档口型足够，对音素级口型不够。

#### 二、表情过渡帧（光流中割）

`tools/digital_human_coach/scripts/build_transition_frames.py`：neutral → 7 个目标表情 × 各自档位，每角色 19 张、480px、webp q86，16 角色 **304 张 / 4.0MB**。

做的过程中被否掉的方案：

| 方案 | 结果 |
|---|---|
| 两帧 50/50 直接混 | 眼镜框、眉毛各出现一份 → "两副眼镜"重影 |
| Farneback 双向光流混 | 细结构位移场不连贯，重影减轻但仍在 |
| 全幅参与混合 | 发丝/衣领/背景本来没变，混进去只是糊一圈 |
| GrabCut/抠像后再混 | 与底色统一管线冲突，边缘 halo 更明显 |

最终做法，四条同时生效：

1. **DIS 光流（中档）**取代 Farneback：眼镜框、眉毛这类细边的位移场更连贯；
2. **相位相关先做全局平移对齐**（位移 > 8px 视为不同构图，不强对）：三档口型与表情是分别取景的，构图差 1–3px；
3. **只搬运 A 的像素，不混 B 的颜色**（`warp(A, flow_AB, 0.55)`）：边缘永远只有一份，所以中间帧是清楚的，只是形变到一半；
4. **变化掩膜 ∩ 脸部软椭圆**：只在"眉/眼/嘴角/下颌真的变了"且落在脸范围内的像素参与形变，发丝、肩膀、背景保持 A 原样。

端上三段链（`FaceGridAvatar`）：

```
neutral/上一表情 --70ms--> mid（形变到 55%） --150ms--> 目标表情
```

- 首次就位（`force`）不插 mid，避免开场从别人脸上"过渡过来"；
- 眨眼 120ms 内不插 mid，否则同时看到三张脸；
- manifest 新增 `mid0/mid1/mid2`，读不到就回落到原来的 220ms 两帧淡入，不影响老资产。

#### 三、剩余已知天花板

- 3 档口型无法表达元音形状差异；词边界对齐只解决"什么时候动"，不解决"动成什么样"；
- 中间帧是"形变到一半的 A"，不是真实表情；跨越头部姿态较大的表情（如 `think` 抬头）时，中段仍会有轻微松弛，靠 150ms 收尾掩盖；
- 若要做到音素级，唯一路径是换成能返回音素时间戳的 TTS（如 SOE/火山流式 TTS 的 phoneme timing），或端上做 viseme 模型推理。
