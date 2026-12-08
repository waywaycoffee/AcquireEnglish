# 受控伴读闭环 P0 落地说明（块级问答 + 双维判定 + 跟读）

> 对齐方案：`伴读状态机-差距分析与改进方案.md`（会话—块—轮次三层）
> 既有口径：`docs/product/reading-companion-prd.md`、`docs/sql/reading.sql`
> 落地日期：2026-12-08 ｜ 状态：P0 后端骨架，测试通过

## 1. 定位与边界

本闭环是挂在阅读 / 口语环节内部的**受控伴读子循环**，对照案例"读一块 → 提问 → 口述作答 → 先肯定要点 → 规范句 → 跟读收口"。

- **不替代**既有"读后集中讨论课"（PRD §7）：默认仍保留"读完整篇再讨论"的心流设计；块级当场问答作为可选档位，由素材配置 / 级别开关启用。
- **不重做**：ASR 发音打分、FSRS 调度、词库命中、TTS、数字人渲染；跟读分数由既有 ASR 链路给出，本模块只判定达标与计数。
- 自由话题对练仍走 `/api/learn-loop/tutor/ask` 与 `tutor_sessions`，不在本闭环内。

## 2. 三层状态机

```
会话级 reading_companion_sessions
  S0 加载（取素材 / 当前块 / 级别 / 同源词池）
  S1 阅读输入
  S2 块级问答循环（块级状态 block_state）
  S3 块级小结（要点 / 用对语块 / 错句 / 规范句）
  S4 会话收尾（进度落库，中断可续接）
        └─ 轮次级 reading_companion_turns
             T1 出题（锚定当前块，L1 事实题为主）
             T2 等待作答（语音 / 文本，VAD 收束）
             T3 双维判定：meaning_status × form_status
             T4 反馈分支（表扬 / 规范句跟读 / 提示重答）
             T5 跟读收口（领读规范句 → ASR 达标判定）
             T6 沉淀（错句标签 / 规范句 / 语块，进小结与卡片候选）
```

### 2.1 枚举口径

| 维度 | 取值 |
| --- | --- |
| 语义要点 `meaning_status` | `correct / partial / wrong` |
| 表达形式 `form_status` | `ok / minor_error / heavy_error` |
| 错误标签 `error_tags` | `tense / article / preposition / word_order / chunk / grammar / pronunciation / other` |
| 块状态 `block_state` | `pending / active / passed / reteach / skipped` |
| 轮次结果 `outcome` | `praise / model_readback / hint_retry / reteach / skipped` |

### 2.2 反馈分支矩阵

| 语义 \ 表达 | ok | minor_error | heavy_error |
| --- | --- | --- | --- |
| correct | 回指式表扬 → 下一题 | 肯定要点 + 规范句 + 跟读 | 肯定要点 + 规范句 + 跟读 |
| partial | 提示重答；超限给规范句 | 提示重答；超限给规范句 | 同左 |
| wrong | 提示重答；超限给规范句 | 同左 | 同左 |

原则：语义优先于形式；要点不对时不先纠表达；要点对了但表达有误，先保护开口意愿再给规范句。

## 3. 数据表

ORM 模型：`app/models.py` → `ReadingCompanionSession` / `ReadingCompanionTurn`；MySQL DDL：`docs/sql/reading.sql` 第 9、10 节。

### 3.1 `reading_companion_sessions`（会话级）

| 字段 | 说明 |
| --- | --- |
| session_id | 会话唯一标识 |
| user_id / material_type / material_id | 用户与素材；同一用户 + 素材复用会话 |
| current_chunk | 当前块引用（块号 / 句序 id） |
| block_state | 块级状态枚举 |
| passed_count / reteach_count | 通过 / 需巩固块计数 |
| total_turns | 本会话累计轮次 |
| upstream_session_id | 上游 DeepTutor 会话回链（可空） |
| meta_json | 级别、词池等扩展元数据 |

### 3.2 `reading_companion_turns`（轮次级）

| 字段 | 说明 |
| --- | --- |
| turn_id | 轮次唯一标识 |
| chunk_ref / turn_no | 所属块、块内题号 |
| prompt_text / spoken_text | 提问、孩子口述转写 |
| meaning_status / form_status | 双维判定结果 |
| error_tags | 表达错误标签数组 |
| model_sentence | AI 规范完整句（表达正确时可为空） |
| hint_used | 本轮给过的提示（语块 / 句型） |
| readback_score / readback_attempts | 跟读 ASR 分数、跟读次数 |
| outcome | 本轮分支结果 |

## 4. 接口（前缀 `/api/reading/companion`）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/sessions` | 开启 / 复用伴读会话；入参 material_type、material_id、current_chunk、meta |
| GET | `/state?session_id=` | 返回会话状态、块状态、计数与历史轮次 |
| POST | `/turn/question` | T1 出题：依据当前块生成一道理解题；通道全失败返回 `ok:false` |
| POST | `/turn` | 提交一轮作答；返回双维判定、反馈、是否需跟读 / 重答 |
| POST | `/turns/{turn_id}/readback` | 提交规范句跟读分数，判定达标；超限记 reteach |
| POST | `/block/finish` | 块收口，定 passed / reteach，可推进到 next_chunk |

### 4.0 `/turn/question` 入参

```json
{
  "session_id": "cmp_xxxxxxxxxxxx",
  "chunk_text": "The five brothers lived with their father.",
  "chunk_ref": "c1",
  "reference_points": ["He picked an apple from the magistrate's garden."],
  "level": "A2",
  "question_level": "L1"
}
```

返回：`{ "ok": true, "question": "Why did the brother go to jail?", "chunk_ref": "c1", "question_level": "L1" }`；全通道不可用时 `{ "ok": false, "reason": "question_unavailable", "question": "" }`。

### 4.1 `/turn` 入参

```json
{
  "session_id": "cmp_xxxxxxxxxxxx",
  "prompt_text": "Why did the brother go to jail?",
  "spoken_text": "He pick an apple from the garden.",
  "chunk_ref": "c1",
  "chunk_text": "The five brothers lived with their father.",
  "reference_points": ["He picked an apple from the magistrate's garden."],
  "level": "A2"
}
```

### 4.2 `/turn` 返回要点

```json
{
  "ok": true,
  "outcome": "model_readback",
  "meaning_status": "correct",
  "form_status": "minor_error",
  "error_tags": ["tense"],
  "praise": "You got the main reason right.",
  "model_sentence": "He picked an apple from the magistrate's garden.",
  "focus_words": ["pick an apple"],
  "need_readback": true,
  "need_retry": false,
  "block_state": "active"
}
```

## 5. 判定与 LLM 兜底

- 判定由后端状态机控走向，模型只产出当前轮的判定标注与文案；不依赖模型自评"懂了没"。
- 三级兜底：DeepTutor（WS）→ 本地 Ollama JSON → DeepSeek/OpenAI 兼容 HTTP；任一通道产出合法判定即采用，全部失败降级为 `skipped`，不阻断阅读。
- 判定 JSON 字段：`meaning_status / form_status / error_tags / model_sentence / praise / focus_words`；解析对代码块、裸 JSON 做宽松兜底。

## 6. 闸门（环境变量可覆盖）

| 闸门 | 默认 | 触发后 |
| --- | --- | --- |
| 单题重答 `COMPANION_MAX_RETRY` | 2 | 不再提示，直接给规范句 |
| 单句跟读重试 `COMPANION_MAX_READBACK` | 2 | 记 reteach，推进下一题，不阻塞 |
| 单块轮次 `COMPANION_MAX_BLOCK_TURNS` | 5 | 标记 skipped 推进下一块 |
| 跟读达标分 `COMPANION_READBACK_PASS` | 80 | 分数 ≥ 阈值判达标 |

## 7. 埋点

模块 `reading_companion`，事件：`companion_session_start / companion_turn / companion_readback / companion_block_finish`，经既有 `learn_loop.ingest_event` 落 `learn_events`。复盘维度：双维通过率、跟读达标率、reteach 率、块级流失点。

## 8. 验证

- 单测：`tests/test_reading_companion.py`，18 例通过（分支矩阵、归一化、JSON 解析、闸门、降级、会话复用、跟读达标 / 超限 reteach、块收口推进、出题三级兜底与降级、会话归属校验）。
- 回归：`test_tutor_curriculum_fsm / test_tutor_companion_mode` 通过；`test_learn_loop` 整组通过（混合跑时个别用例存在既有的跨文件临时 DB 隔离问题，单独运行通过，与本次改动无关）。
- 应用导入与 6 条 companion 路由挂载校验通过；前端两个新增文件 `flutter analyze` 无 issue。

## 8.1 前端最小通路（本批）

- 数据层：`apps/mobile/lib/features/reading/data/reading_companion_client.dart`，对齐 6 个端点（sessions / state / turn/question / turn / readback / block/finish），鉴权与 baseUrl 复用既有 `authSessionProvider`、`learningSettingsProvider`。
- 页面：`features/reading/presentation/reading_companion_screen.dart`，气泡式对话，状态覆盖 出题 → 作答 → 反馈（表扬 / 提示重答 / 规范句）→ 跟读收口；题目与规范句复用既有 `speakReadingText` 播 TTS。
- 入口：阅读器工具条「AI 伴读」按钮（`reading_reader_screen.dart` 的 `_openCompanion`），以当前文章 `doc.id`、slice 内原文 `plainText`、`level` 作为素材上下文直推伴读页；参考要点暂留空，由后端基于原文出题。
- 文本输入始终保留为兜底；语音链路见 8.2。

## 8.2 P1 语音链路（本批）

- **作答转写**：输入栏麦克风录制 m4a，经 `/api/learn-loop/tutor/asr`（DashScope）转写为文本后提交一轮判定；识别为空 / 服务不可用时提示并回退到打字，不阻断。
- **跟读打分**：跟读卡片录制 PCM16 16kHz 单声道（`RecordPronunciationMicrophone`），裁首尾静音后上传 `/api/pronunciation/evaluate-audio`（腾讯 SOE），取 `SuggestedScore / PronAccuracy` 归一到 0–100 提交 readback；评测返回无法解析或不可用时提示重试，不再伪造达标分。
- **状态持久化口径**：块级状态（`block_state`、`passed_count`、`reteach_count`、`total_turns`、`current_chunk`）已落 `reading_companion_sessions` 表；与既有媒体学习状态表按 `media_identity_id` 关联，阅读文档暂无对应 identity，跨表回写留待素材侧补齐映射后再做。

## 9. 待办（未在本批落地）

- **P1 剩余**：块级 / 伴读结果回写到既有阅读进度（待阅读文档与媒体 identity 映射补齐）；提示语块 / 句型从素材语块池检索取词，而非仅靠 prompt 约束同源词；为出题补充素材侧参考要点（当前 `reference_points` 接口已贯通，素材字段暂缺，后端依据原文生成）。
- **P2**：会话级跨端续接与历史轮次回放；回指式表扬文案强化；错句标签统计与小结回流 FSRS 句型卡；基于错误数据的主题 / 语块分层。
