# 爱快英语 AI 私教｜开发总纲（Cursor 导入版）

> **范围：仅「私教」口语课堂 FSM**（App `/private-tutor`，本目录 `tools/aitutor/`）。  
> **不是**素材绑定「伴读」：视频 / 阅读 / 绘本上的随时问与素材精讲见 [`../teacher_loop/teacher_loop.md`](../teacher_loop/teacher_loop.md)（`CompanionMode` + `POST /api/learn-loop/tutor/ask`）。二者勿混用。

> 一份文档包含：架构决策、全部提示词、前端文案包、HTTP 与流式协议、9 个源文件全文、验收标准。
> 生成日期：2026-11-30　适用：K12 英语阅读 + 口语 + FSRS 生词闭环
> 文档内源码与 `ai_tutor_demo/data/copy.json` 为运行态唯一事实来源，改动请改文件后回写本文档。

---

## 目录

0. 给 Cursor 的启动指令
1. 架构与设计决策
2. 提示词库（全局基座 / 六状态 / 输出约束 / 兜底）
3. 源码（9 个文件全文）
4. 接口与流式协议
5. 验收标准与上线前必改项
6. 前端文案包（copy.json 全文）
7. 待做事项与已知限制

---

## 〇、给 Cursor 的启动指令

把本文档内容整体粘贴给 Cursor 后，第一条消息用这段：

```
按本文档第 3 节「源码」，在 ai_tutor_demo/ 下创建以下文件，路径与文件名保持完全一致，逻辑不要改写：
config.py  copy_loader.py  prompts.py  llm_client.py  memory.py
fsm.py  streaming.py  main.py  api_server.py
再按第 6 节创建 data/copy.json。

创建完成后按第 5 节「验收标准」逐条自测，把每条的执行结果贴出来：
python3 main.py --script  与  python3 main.py --stream  必须无报错通过。

约束：
1. 状态跳转只能走 fsm.event() 的白名单，不允许让模型自己决定进入哪个环节。
2. 学情（等级/错题/生词）必须从 memory 读取后每轮注入 prompt，不准依赖对话历史记忆。
3. 改文案只改 data/copy.json 与 prompts.py，不要把文案散落到业务代码里。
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


def build_messages(state: str, profile: dict, history: list, user_text: str,
                   fallback: str | None = None) -> list:
    """组装一次完整请求。history 为 [(role, content)]，仅保留最近若干轮。"""
    system_parts = [GLOBAL_BASE, STATE_PROMPTS.get(state, ""), _profile_block(profile), OUTPUT_RULES]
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
        self.state = "level_test"
        self.history: list = []          # 仅保留最近若干轮，防上下文膨胀
        self.new_words: list = []        # 本课时收集的生词
        self.wrong_streak = 0            # 连续答错计数，触发兜底
        self.log: list = []              # 事件轨迹，便于排查
        self.cancel_event = None         # 流式生成时的打断标志（由 streaming 注入）

    # ---------- 内部 ----------
    def _profile(self) -> dict:
        return {
            "level": self.mem.get_level(self.user_id),
            "top_errors": self.mem.top_errors(self.user_id),
            "due_words": self.mem.due_words(self.user_id),
            "new_words": self.new_words,
        }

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

        # 环节内的"重复事件"（如阅读下一段）不产生转场
        if nxt == prev:
            self._record("event_in_state", name)
            return {"ok": True, "state": self.state, "transition_copy": ""}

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


if __name__ == "__main__":
    if "--script" in sys.argv:
        run_script()
    elif "--stream" in sys.argv:
        run_stream()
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


@app.post("/session/start")
def start(req: StartReq):
    s = _get(req.user_id)
    return {
        "state": s.state,
        "ui_title": copy.get(f"states.{s.state}.ui_title"),
        "enter_copy": copy.get(f"states.{s.state}.enter"),
        "level": s.mem.get_level(s.user_id),
    }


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
5. `reading` 的素材供给：文章分段、生词标注、理解题生成，需接题库与 RAG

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
| fsm.py | 状态机与事件路由 | 中 |
| streaming.py | 断句缓冲与打断 | 中 |
| main.py | CLI 演示 | 中 |
| api_server.py | HTTP 接口 | 中 |
| data/copy.json | 前端文案包 | 数据 |
