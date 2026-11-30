# AI 私教状态机最小实现（含流式与打断）

复刻"教学环节由程序控制、模型只在当前环节内说话"的架构。零第三方依赖即可跑通全链路，配置 Key 后切真模型。

## 目录

```
ai_tutor_demo/
├── config.py        模型与路径配置（环境变量可覆盖）
├── copy_loader.py   文案包读取，支持 {var} 占位填充
├── prompts.py       分层提示词：全局基座 + 状态专项 + 学情变量 + 兜底
├── llm_client.py    DeepSeek 调用（非流式 + SSE 流式）+ mock 兜底
├── memory.py        SQLite 学情库：等级 / 易错点 / 生词 / 复习调度
├── fsm.py           状态机核心：chat() 与 event()
├── streaming.py     流式协议：句子切分 + 打断控制
├── main.py          命令行演示（--script / --stream / 交互）
├── api_server.py    FastAPI 接口（可选，含 SSE 与 abort）
└── data/
    ├── copy.json    前端文案包（来自 ai_tutor_copy.json）
    └── tutor.db     学情库（首次运行自动生成）
```

## 快速开始

```bash
cd ai_tutor_demo

python3 main.py --script     # 验证六状态跳转
python3 main.py --stream     # 验证句子切分与打断
python3 main.py              # 交互对话

export DEEPSEEK_API_KEY=sk-xxxx   # 接真模型
python3 main.py --stream

pip install fastapi uvicorn       # HTTP 服务
uvicorn api_server:app --reload --port 8000
```

## 两个核心动作

**`session.chat(text)`** — 当前环节内对话一轮（非流式）
返回 `state / reply / ui_hint / intent / fallback`。

**`session.event(name)`** — 环节跳转，模型无权改状态
非法事件返回 `ok: false`，状态不变。

```
level_test --test_done--> reading --all_read_done--> shadow_read
--shadow_done--> speaking_convo --convo_end--> review_summary
--to_review--> fsrs_review --review_done--> reading
```

## 每轮请求的组装顺序

```python
messages = [
    system( 全局基座 + 当前状态专项 + 学情变量 + 输出约束 + 可选兜底指令 ),
    最近 N 轮历史,
    本轮用户输入,
]
```

学情变量来自 SQLite，不依赖对话历史——这是"模型记得学生"的关键。

---

## 流式与打断协议

### 为什么不能直接把 token 推给前端

TTS 需要整句才能自然断句和控语调。逐 token 送进 TTS，会出现语调断裂、频繁启停、首字延迟反而更高。所以链路是：

```
模型 token 流 → SentenceBuffer 切句 → sentence 事件 → TTS
                     ↓
                  delta 事件 → 字幕逐字显示
```

### 句切规则（`SentenceBuffer`）

| 规则 | 目的 |
|---|---|
| 中文强标点 `。！？!?…` 立即切 | 边界确定，无歧义 |
| 英文 `.` 要求后接空格才切 | 避免把 `3.14`、`U.S.A` 切断 |
| 排除 `Mr. / Dr. / etc.` 等缩写 | 避免 "Mr. Smith" 被切成两句 |
| 逗号类需累计 ≥ 20 字才切 | 避免"嗯，"这种碎片占一次 TTS |
| 短于 4 字的片段回并下一句 | 避免丢字 |
| 超 44 字兜底强切 | 防止长句一直等不到标点 |

### 事件表（SSE）

| type | 字段 | 前端处理 |
|---|---|---|
| `meta` | state, ui_title, intent, ui_hint | 切环节标题、显示提示条 |
| `delta` | text | 字幕追加显示 |
| `sentence` | index, text | 入 TTS 队列，首句立即播 |
| `end` | reply, cancelled, sentences, state | 收起生成态，落历史 |

### 打断分两级

1. **客户端断开 HTTP**：`fetch` 的 `AbortController.abort()` 或关掉 EventSource，省服务端算力。
2. **服务端取消标志**：`POST /chat/abort {user_id}` 置位 `cancel_event`，生成循环在下一个增量处跳出，保证会话状态干净、不把半句当完整回复入库。

两个都要做。只断连不置位，服务端可能继续生成并写历史；只置位不断连，连接会挂到自然结束。

### 前端最小实现

```js
const ac = new AbortController();
const tts = new TTSQueue();          // 你现有的播报队列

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
      if (ev.type === "sentence") tts.push(ev.text);   // 整句入队
      else if (ev.type === "delta") subtitle.append(ev.text);
      else if (ev.type === "meta") ui.hint(ev.ui_hint);
      else if (ev.type === "end") ui.closeGenerating(ev);
    }
  }
}

// 用户开口打断
async function interrupt(userId) {
  ac.abort();                                   // 一级：断连
  await fetch("/chat/abort", {method:"POST", headers:{"Content-Type":"application/json"}, body: JSON.stringify({user_id: userId})});
  tts.stopAndClear();                           // 本地音频也要停
}
```

### 延迟优化顺序（按收益排）

1. **首句即送 TTS**：不等全文，第一句到就出声。这是感知延迟的最大项。
2. **预取下一句音频**：当前句播放时合成下一句，句间不留空。
3. **流式 ASR**：边说边识别，说完立刻出结果，不等静音判停。
4. **音频淡出 80–120ms**：打断时避免硬切噪声。
5. **文本层保留 0.8s 尾巴**：学生说完后给 0.8 秒缓冲再判定，减少误打断。

### 打断后的历史处理

被打断的回复以 `已说出的部分 + （此处被打断）` 入库，而不是丢弃。否则下一轮模型不知道刚才说到哪，会出现"重复讲一遍"的观感问题。

---

## 上线前需要替换的三处

1. **`detect_intent`**：关键词规则会误判（如"我不会忘记"被判成 too_hard），换小分类模型或规则+模型双判。
2. **`memory.review`**：简化间隔重复，不是真正 FSRS-5 参数组，替换实现即可，接口签名不变。
3. **`streaming` 的 TTS 队列**：本仓库只做文本侧切句，音频合成与队列需接你现有链路（如火山 TTS 流式接口）。

## 发音打分不要交给大模型

`shadow_read` 里模型只负责把分数翻译成可执行建议。打分由声学模型给出，作为变量注入：

```python
profile["pron_score"] = {"total": 78, "words": [...]}   # 追加进 _profile()
```

## 已知限制

- mock 模式下回复为固定句，只用于验证流程。
- 会话存内存字典，进程重启即丢；生产改 Redis 持久化 `user_id -> state`。
- 文案里 `{n}`、`{i}` 需前端注入，未注入会原样显示。
- SSE 走 FastAPI 同步生成器，单进程足够联调；生产建议 `uvicorn --workers N` + `X-Accel-Buffering: no`（已加该响应头）。
