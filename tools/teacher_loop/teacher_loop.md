# 爱快英语｜伴读（素材绑定 Companion）PRD

文档版本：v1.1  
状态：语音 UX 收口（意图 → 表情 atlas；不以完整数字人为门槛）  
代码事实来源：

- `apps/mobile/lib/features/ai_tutor/domain/companion_mode.dart`
- `apps/mobile/lib/features/ai_tutor/domain/companion_teach_policy.dart`
- `apps/mobile/lib/features/ai_tutor/domain/companion_voice_intent.dart`
- `apps/mobile/lib/features/ai_tutor/presentation/companion_digital_human_ball.dart`
- `apps/mobile/lib/features/ai_tutor/presentation/companion_proactive_teach.dart`
- `apps/mobile/lib/features/ai_tutor/presentation/immersive_tutor_launch.dart`
- `apps/mobile/lib/features/digital_human/domain/coach_animation_timeline.dart`（`CoachMotion`）
- `apps/mobile/lib/features/learn_loop/data/learn_loop_client.dart`
- `services/api/app/routers/learn_loop.py`（`POST /api/learn-loop/tutor/ask`、`…/tutor/asr`）
- `services/api/app/services/tutor_persona.py`

> **易混文档**：本目录曾误放「接受性词汇量 Yes/No 测试」PRD。该文档已迁至 [`../vocab_yesno/VOCAB_YESNO_PRD.md`](../vocab_yesno/VOCAB_YESNO_PRD.md)。  
> **私教 ≠ 伴读**：口语私教课堂 FSM 见 [`../aitutor/AI私教开发总纲.md`](../aitutor/AI私教开发总纲.md)（`/private-tutor`）。

---

## 1. 产品定位

### 1.1 伴读是什么

**伴读** = 绑在当前学习素材上的 Companion：用户在看视频、读小说/教材、点读绘本时，围绕**当前句 / 当前页 / 附近上下文**提问、讲解、出题；语音侧走 **ASR → 本地意图 → 表情/动作反馈**，而不是必须渲染完整数字人舞台。

- 路由主表面：`/ai-tutor`、`/ai-tutor/session`（历史 route id 保持稳定）
- **主入口**：系统级伴读悬浮球（见 §2.2），不是左侧 rail 主入口
- 会话 API：ECS `POST /api/learn-loop/tutor/ask`；语音识别：ECS `POST /api/learn-loop/tutor/asr`（密钥只在 ECS）

### 1.2 伴读 vs 私教

| | **伴读 Companion** | **私教 Private Tutor** |
|---|---|---|
| 绑定 | 当前素材（episode / reading / tapbook…） | AI 生成的口语课堂 / 独立课表 |
| 入口 | **系统悬浮球**、字幕「随时问」、阅读页、绘本 | `/private-tutor`、侧栏「私教」 |
| 模式 | 伴学 / 精讲（`CompanionTeachPolicy`）+ API `ask_anytime` / `daily_lesson` | `tools/aitutor/` 六状态口语课 FSM |
| 表现 | 轻量 **伴读表情**（`CoachMotion` / cartoon atlas GIF 帧） | 可含更重课堂舞台；勿与伴读混用 |
| API | `learn-loop/tutor/ask` + `tutor/asr` + `companion_mode` | 私教 curriculum / 独立 demo |
| 文档 | **本文** | `tools/aitutor/AI私教开发总纲.md` |

原则：整节「生成口语私教课」走私教；「围着这集字幕 / 这篇课文 / 这页绘本问」走伴读。

---

## 2. 伴学 vs 精讲（产品模式）

系统悬浮球上的讲解策略（`CompanionTeachPolicy`），与 API `companion_mode` 正交但可映射：

| 产品名 | `CompanionTeachPolicy` | 行为 | 典型 API |
|--------|------------------------|------|----------|
| **伴学** | `banxue` | **主动暂停讲解**：学到要点时 pause 媒体 → 半屏伴读讲解 → 用户说「懂了/停止」后 resume | `ask_anytime` + proactive teach |
| **精讲** | `jingjiang` | **先静默记点**：播放/阅读中不打断，把知识点入队；今日视频+阅读任务完成后批量讲解 | `daily_lesson` 批量坐讲 |
| 关闭 | `off` | 不主动讲解；仍可点球「随时问」 | — |

验收要点：

1. 伴学：pause → teach sheet → `CompanionTeachSessionResult.stopped` → resume video/reading hooks  
2. 精讲：silent enqueue → 今日任务完成后 batch CTA（「今日精讲」）  
3. 文案称「伴学 / 精讲 / 伴读表情」，避免把伴读主路径宣传成「完整数字人精讲」

### 2.1 模式与 CompanionMode（API）对照

| 产品名 | API `companion_mode` | 路由 `mode=` | 路由 `companion=` | 行为 |
|--------|----------------------|--------------|-------------------|------|
| 随时问伴读 | `ask_anytime` | `ask` | `ask_anytime` | 词义、语法、怎么说；挂上 excerpt/passage 后偏 immersive |
| 素材精讲 | `daily_lesson` | `guided` | `daily_lesson` | 素材内 teach → practice → feedback；**不是**独立私教口语课 |

解析规则（App / ECS 一致）：

- `companion` 优先：`ask_anytime|anytime|companion` → ask；`daily_lesson|daily|lesson|teacher` → daily
- 否则看 `mode`：`ask|qa|anytime` → ask；`guided` / 空 → daily（App 默认）；ECS `normalize_companion_mode` 无值时默认 **`ask_anytime`**
- 带字幕/段落 `excerpt` 且未显式 `companion` 时，会话屏默认切到随时问

### 2.2 入口 = 系统悬浮球（非左轨）

- **主入口**：App 全局 / 播放器壳上的伴读悬浮球（`CompanionDigitalHumanBall`），可拖拽；点按 / 长按打开模式菜单（伴学 / 精讲 / 随时问 / 关闭）
- **不是** Pad 左侧 rail 的主「伴读」入口；rail 文案可保留历史路由，但产品验收以悬浮球为准
- 视频字幕「随时问」、阅读页局部入口仍可深链进会话，但讲解策略跟球上当前 `CompanionTeachPolicy`

### 2.3 语音闭环（hold-to-talk）

```text
按住说话 → 录音
  → ECS POST /api/learn-loop/tutor/asr（DashScope，密钥只在 ECS）
  → 本地 parseCompanionVoiceIntent（中英短句）
  → 意图分支：stop_teach / understood / ask_explain / repeat / continue_learn / unknown
  → teach FSM：结束讲解并 resume 媒体 / 再讲 / 追问 / 转发 tutor/ask
  → 表情层：CoachMotion → CartoonCoachSprite atlas 帧
```

约束：

- App **不**收集腾讯云 / DeepSeek / 百炼密钥；ASR/TTS/ask 一律 ECS 代理  
- 长句（非短指令）保持 `unknown`，原样进 `tutor/ask`  
- 用户可见错误：「评测服务暂未开通 / 请先登录 / 请稍后重试」，勿引导去设置填密钥

### 2.4 意图表（本地）

实现：`companion_voice_intent.dart` → `CompanionVoiceIntent`。

| 用户说法（例） | Intent | 行为 |
|----------------|--------|------|
| 懂了、知道了、明白了、got it | `understood` | **结束讲解** + resume 媒体；表情 encouraging |
| 停止、停一下、别讲了、结束讲解 | `stopTeach` | **结束讲解** + resume 媒体；表情 idle |
| 不会、不懂、什么意思、解释一下 | `askExplain` | 继续教：改写追问进 `tutor/ask`；表情 thinking |
| 再讲一遍、再说一次、repeat | `repeat` | 重复上一讲要点；表情 speaking |
| 继续、接着讲、go on | `continueLearn` | 继续下一要点；表情 speaking |
| 其它短句 / 长问 | `unknown` | 原样 `tutor/ask`；听音时 listening |

`isCompanionStopPhrase` = `understood ‖ stopTeach`（兼容旧调用）。

### 2.5 表情层（Expression）

- 状态机 / 意图 → `CoachMotion`：`idle` / `listening` / `thinking` / `speaking` / `encouraging`
- 渲染：已有 `CartoonCoachSprite` + 人设 `*-cartoon.webp` 3×3 atlas（**禁止**再往 APK 打新音视频）
- UI 标签：**伴读表情**（非「数字人精讲」舞台）
- 优先级：录音中 listening → 思考 thinking → TTS speaking → 最近意图表情 → idle
- **完整数字人 / LiveTalking 舞台不是伴读 P0 门槛**；口语陪练等其它产品线可另用，勿绑进伴读验收

### 2.6 非目标（语音 / 形象）

- **不要求** LiveTalking / wav2lip / 重 avatar 作为伴读交付物  
- 不把私教 FSM 搬进伴读悬浮球  
- 不在 App 内嵌 vendor API Key；不把音视频打进 APK  

---

## 3. 素材模块

| 模块 | `material_type`（规范） | 典型 `material_id` / `media` | 伴读上下文 |
|------|-------------------------|------------------------------|------------|
| **Video（剧集）** | `episode` | episodeId | 当前字幕句 → `excerpt`；附近行 / 中英对照 → `passage`；`time` 秒 |
| **Reading（小说 / 教材）** | `reading` | docId | 当前句 / 页窗口 → `excerpt`/`passage` |
| **TapBook（绘本）** | `tapbook` | bookId（+ 页时可进 passage） | 页英文 / 卡拉OK 词句 |

其它已有 wire 值（伴读可复用，非本 PRD 主推模块）：`word` / `chunk` / `today_journey` / `oral_coach` / `private_tutor` / `battle` 等。  
小说与教材在伴读层统一用 `reading`（不另造 `novel`/`textbook` API 枚举，除非后续专门扩展）。

---

## 4. 启动契约（Launch）

### 4.1 `ImmersiveTutorLaunchContext` 字段

| 字段 | 含义 | → API / 路由 |
|------|------|--------------|
| `contextExcerpt` | 焦点句 / 选区 | query `excerpt` → body `context_excerpt` |
| `contextPassage` | 更大窗口（附近字幕、页段落） | query `passage` → body `context_passage` |
| `timedMediaId` | 时轴媒体 id | query `media` → body `timed_media_id` |
| `timeSeconds` | 字幕起点秒 | query `time` → body `time_seconds` |
| `materialId` | 素材 id | query `material` → body `material_id` |
| `materialType` | 见 §3 | query `type` → body `material_type` |
| `chinese` | 对照中文（可选） | query `zh`（会话 UI；ask body 不强制） |

工厂：`ImmersiveTutorLaunchContext.fromSubtitleLine`（视频）默认 `materialType: episode`。

### 4.2 路由示例

```text
/ai-tutor/session?mode=ask&companion=ask_anytime&auto=explain
  &material={id}&type=episode&excerpt={en}&passage={en+zh}
  &media={id}&time={sec}&zh={zh}
```

登录且 `excerpt` 非空：`openImmersiveTutorOrGrammar` → push 伴读会话；否则回退语法分析 sheet。

`AiTutorSessionScreen` 读取：`material` / `type` / `mode` / `companion` / `excerpt` / `passage` / `media` / `time` / `auto=explain`。

---

## 5. API（仅 ECS）

### 5.1 `POST /api/learn-loop/tutor/ask`

鉴权：登录用户。Vendor 密钥（DeepSeek / DeepTutor / DashScope TTS/ASR）**只在 ECS** `.env`；App 不收集腾讯云 / DeepSeek 密钥。

**请求（与 `TutorAskIn` / `LearnLoopClient.askTutor` 对齐）**

| 字段 | 说明 |
|------|------|
| `message` | 用户问题（必填） |
| `session_id` | 可空；空则 `start_tutor_session` |
| `material_id` / `material_type` | 当前素材 |
| `history` | 近轮 user/assistant |
| `context_excerpt` / `context_passage` | 焦点与窗口；有其一则 DeepTutor 走 `immersive_reading` |
| `timed_media_id` / `time_seconds` | 视频定位 |
| `with_tts` / `voice_fast` / `tutor_voice_style` | TTS：`cn_teacher` \| `native_teacher` |
| `companion_mode` | `ask_anytime` \| `daily_lesson` |

**响应要点**

- `reply` / `session_id` / `followups` / `audio_url`（可选）
- `companion_mode`（规范化后）
- `suggest_guided_lesson`：仅当 mode == `daily_lesson` 时为 true
- `source`：`deeptutor` \| `deepseek` \| `fallback`
- 用户可见错误宜「伴学暂时无法答疑 / 请先登录 / 请稍后重试」，勿引导去设置填密钥

### 5.2 相关伴读周边（已存在，非本文新造）

- `POST /api/learn-loop/tutor/sessions` / `.../touch`
- `POST /api/learn-loop/tutor/asr`（按住说话 → DashScope；伴读语音主路径）
- `POST /api/learn-loop/tutor/quiz/generate`、`mastery-path`、`oral-practice`、`audio-overview`、`mark-hard`
- 素材内精讲层可挂 `POST /api/learn-loop/lessons/basic`（guided lesson script）

---

## 6. 何时用哪种能力（决策表）

| 用户意图 | 用什么 | 不要用 |
|----------|--------|--------|
| 这句什么意思 / 语法 / 怎么记 | **伴读** `ask_anytime` + excerpt/passage | 整节私教课 |
| 学到要点想被主动讲 | **伴学** 悬浮球 + pause-teach | LiveTalking 全屏数字人 |
| 先学完再集中讲 | **精讲** 静默入队 + 今日 batch | 播放中强行打断 |
| 围着本集/本篇讲练反馈 | **伴读** `daily_lesson`（可再开 guided lesson 层） | `/private-tutor` 独立课 |
| 自由场景口语对练、角色扮演 | **口语陪练**（oral coach，可选重形象） | 把陪练当伴读主入口 |
| AI 生成整节口语私教（状态机课堂） | **私教** `/private-tutor` + `tools/aitutor/` | 伪装成伴读 |
| 未登录只想看语法拆解 | 语法分析 sheet 兜底 | 强行走 ask（会失败） |

产品约定（P0）：**系统悬浮球**主路径 → 伴学/精讲/随时问；口语陪练与完整数字人降为次要/非伴读门槛。

---

## 7. 模块入口期望

| 模块 | 入口 | 必须带上 |
|------|------|----------|
| Video | **系统悬浮球**；字幕「随时问」 | `type=episode` + excerpt（+ 附近 passage、time） |
| Reading | **系统悬浮球**；阅读页局部入口 | `type=reading` + 当前句或页窗口 |
| TapBook | 绘本阅读器伴读入口 | `type=tapbook` + 页文案 / 词句（见 `tools/reading/TAPBOOK.md`） |

实现细节以 App 代码为准；本表是产品验收 checklist。

---

## 8. Roadmap（P0–P3）

| 优先级 | 项 | 说明 |
|--------|----|------|
| **P0** | 入口与语音 | 系统悬浮球主入口；伴学/精讲策略；ASR→本地意图→stop/resume；表情 atlas；文案「伴读表情」 |
| **P1** | 体验与上下文 | 视频传附近字幕；半屏少打断；焦点选择器补 episode/tapbook；文案覆盖视频/小说/绘本 |
| **P2** | API / 人设 | 绘本短答人设；规范 `material_type`：`episode\|reading\|tapbook`；正式伴读统一 ECS |
| **P3** | 文档收口 | 本文 v1.1；词汇 Yes/No PRD 迁出；私教总纲标明边界；明确 LiveTalking 非伴读门槛 |

不新增未实现的 HTTP 契约；意图表仅 App 本地解析。

---

## 9. 非目标

- 不把 Yes/No 词汇量测试当作伴读规格（见 `tools/vocab_yesno/`）
- 不在 App 内嵌 vendor API Key；不把音视频打进 APK
- 不把私教 FSM 状态机搬进伴读会话屏 / 悬浮球
- 不发明未在 `TutorAskIn` / `LearnLoopClient` 出现的字段
- **不要求** LiveTalking / 重数字人舞台作为伴读交付（见 §2.5–2.6）

---

## 10. 验收速查

1. 登录后从视频当前句进伴读：路由含 `companion=ask_anytime`、`type=episode`、`excerpt`；ask 带同名字段。  
2. 悬浮球可选伴学/精讲；伴学说「懂了/停止」→ sheet `stopped` → 媒体 resume。  
3. 按住说话走 ECS `tutor/asr`；短句意图命中 `CompanionVoiceIntent`；表情为 `CoachMotion` atlas，标签「伴读表情」。  
4. `companion_mode=daily_lesson` 时响应可出现 `suggest_guided_lesson: true`。  
5. 未配置 ECS 密钥时用户看到服务暂不可用类文案，而非「去设置填密钥」。  
6. 伴读验收**不依赖** LiveTalking；文档交叉链接正确。
