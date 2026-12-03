# 拍照识物英语伴学（多源语料）

把 BBC 纪录片、Bob in Canadian、Volka 三套素材提炼成统一语料，接到现有拍照识物链路上：孩子拍一张照片，识别出物体，系统按选定素材源的风格给出一句地道英文 + 一句中文 + 一个提问，再交给 TTS 和数字人。

## 1. 数据流

```
拍照
  → ML Kit 端侧标签（scene_word_recognizer.dart）
  → POST /api/learning/scene-recognize（Qwen-VL 云端精修，已有）
  → POST /api/learning/photo-coach（本次新增）
        ├─ 语料库命中：shared/data/photo_learning_corpus.*.jsonl
        └─ 未命中：按提示词包让 DeepSeek 现生成
  → 一行 EN / ZH / ASK + 表情
  → TTS + 数字人状态机（开口说话 / 抬手示意 / 认真倾听）
  → 句子入库，进 FSRS 复习
```

语料命中优先于现生成：命中稳定、可控、可离线；现生成只用于补漏，最多 3 条。

## 2. 文件清单

| 文件 | 作用 |
| --- | --- |
| `docs/prompts/aikua_photo_learning_prompts.json` | 提示词包：三源风格、四档难度、输出契约、指令、安全边界、表情映射 |
| `shared/aikua_photo_learning.py` | 提示词包加载、按源/难度拼 prompt、解析 EN/ZH/ASK 输出 |
| `shared/photo_learning_corpus.py` | 语料行校验、加载、按物体检索（含复数/别名归一化） |
| `shared/data/photo_learning_corpus.seed.jsonl` | 种子语料 21 行，三源覆盖 19 个常见物体 |
| `tools/photo_learning/srt_to_corpus.py` | 字幕 → 语料 JSONL 提炼脚本（离线打标 / 在线补全） |
| `tools/photo_learning/samples/bbc_sample.srt` | 脚本自测样例 |
| `docs/prompts/PHOTO_LEARNING_CORPUS_DISTILL.md` | 给 WorkBuddy / 任意大模型批量提炼用的提示词与验收口径 |
| `services/api/app/services/photo_coach.py` | 业务编排：先查语料，再按需生成 |
| `services/api/app/routers/photo_coach.py` | `GET/POST /api/learning/photo-coach` |
| `docs/skills/photo-learning-coach/SKILL.md` | 可直接上传 WorkBuddy 项目组的技能文件 |

## 3. 语料 Schema（JSONL，一行一条）

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 否 | 稳定主键，缺省按 source-tag-level 生成 |
| `source` | 是 | `bbc` / `bob` / `volka` |
| `item_tag` | 是 | 具体可拍名词，小写，单位或两词短语 |
| `aliases` | 否 | 复数、口语变体，如 `["butterflies"]` |
| `level` | 是 | `a1` / `a2` / `b1` / `b2` |
| `topic` | 否 | `nature` / `animal` / `home` / `food` / `first words` … |
| `en` | 是 | 原句，只做最小清洗 |
| `zh` | 否 | ≤20 字中文直译 |
| `ask` | 否 | 一句英文小提问 |
| `media` | 否 | 素材名 + 集号 |
| `start` | 否 | 原句开始时间（秒） |
| `tags` | 否 | 扩展标签 |

约定：

- 上位词不当 `item_tag`：`animal` / `food` / `plant` / `object` 这类要落到具体名词。
- 同一物体在三源都能出现，这对孩子是「同一件东西的三种说法」，不是重复。
- 一行一句，一句一个 `item_tag`。

## 4. 检索规则

`shared/photo_learning_corpus.lookup()` 的顺序，命中即返回并带 `match` 字段：

1. `exact`：同源 + 同词 + 同难度
2. `source_level_shift`：同源 + 同词，取难度最接近的一档
3. `cross_source`：跨源同词（`allow_cross_source=False` 时关闭）
4. 查不到 → 返回 `None`，交给生成

词形归一化：小写、去标点、复数还原（`butterflies→butterfly`、`dogs→dog`），再查最小同义词表（`puppy→dog`、`rock→stone`、`brook→stream`）。不扩成大词表，避免误命中。

## 5. API 契约

### GET `/api/learning/photo-coach/options`

返回三源、四档难度、合法表情、语料统计（条数 / 覆盖物体数 / 各源分布），供 App 设置页做切换控件。

### POST `/api/learning/photo-coach`

请求：

```json
{
  "words": ["cat", "butterflies"],
  "source": "bbc",
  "level": "初中",
  "limit": 4,
  "allow_cross_source": true,
  "allow_llm": true
}
```

响应：

```json
{
  "source": "bbc",
  "source_label": "BBC 自然纪录片",
  "level": "a2",
  "words": ["cat", "butterflies"],
  "items": [
    {
      "word": "butterfly",
      "en": "Look, a butterfly. It's flying slowly.",
      "zh": "看，一只蝴蝶，它飞得很慢。",
      "ask": "What colour is the butterfly?",
      "emotion": "微笑",
      "origin": "corpus",
      "source": "bbc",
      "level": "a1",
      "item_id": "bbc-butterfly-a1-01",
      "match": "source_level_shift",
      "media": "BBC Life · S01E01"
    }
  ],
  "generated": [],
  "missing": []
}
```

- `origin`：`corpus` 表示库命中，`llm` 表示现生成。
- `match`：命中类型，便于灰度统计命中率。
- `missing`：既没命中也没生成的词，前端可以保留原有识物词卡流程，不阻塞。

鉴权沿用 `get_current_user`，与 `scene-recognize` 一致；未配置 DeepSeek key 时只返回语料命中，不报错。

## 6. App 接入点

- 识物入口：`apps/mobile/lib/features/digital_human/data/scene_word_recognizer.dart` 拿到词后调用新接口。
- 展示位：`apps/mobile/lib/features/ai_tutor/presentation/ai_tutor_photo_chat_screen.dart`（词标注图层可直接复用 `anchor_x/anchor_y`，句子走原有的对话/播报通道）。
- 端点常量：加在 `apps/mobile/lib/constants/endpoints.dart`，与 `learningSceneRecognize` 并列。
- 现有 `POST /learning/scene-recognize` 不需要改，识词和取句拆成两步，互不影响。

## 7. 数字人表情映射

引擎当前合法表情是 7 个：平静、微笑、思考、点头、抬手示意、轻思考、认真倾听。产品里规划的 10 个教学动作暂按如下映射，等引擎扩表情再拆开：

| 教学动作 | 当前表情 |
| --- | --- |
| 开口说话 | 微笑 |
| 闭口倾听 | 认真倾听 |
| 平静点头认同 | 点头 |
| 惊喜点赞 / 拍手恭喜 | 微笑（配合奖励动效，不进表情枚举） |
| 失败鼓励 | 轻思考 |
| 温和摇头纠正 | 轻思考 |
| 抬手示意，请你发言 | 抬手示意 |
| 手指指向，提示重点 | 抬手示意（由前端高亮词卡承担指向） |
| 思考停顿 / 提问前停顿 | 思考 |
| 待机 | 平静 |

新增表情属于引擎侧改动，不在本模块里硬编码，避免老包不识别。

## 8. FSRS 与复习

每条命中/生成的句子都是一条可复习素材：`{word, en, zh, ask, source, level}` 直接进现有词条库，`source` 作为标签区分使用场景。建议只把 `origin=corpus` 的句子进复习队列，现生成的句子先给即时反馈，确认质量后再入库。

## 9. 边界

- 不判断物种、毒性、可食性；不确定的动植物统一走 `safety.unknown_creature` 兜底句。
- 遇到明显危险场景，先中文提醒再一句英文安全提示，不继续引导观察。
- 不做医疗、虫咬、过敏判断。
- 不做商品推荐与功效描述。
- 中文只做简短解释，不复述整段。

## 10. 运行与验证

```bash
# 字幕提炼（离线打标）
python tools/photo_learning/srt_to_corpus.py \
  --input tools/photo_learning/samples/bbc_sample.srt \
  --source bbc --level a1 --media "BBC Life · S01E01" \
  --out /tmp/photo.jsonl

# 在线补标签 / 中文 / 提问句
DEEPSEEK_API_KEY=sk-xxx python tools/photo_learning/srt_to_corpus.py \
  --input ep01.srt --source bob --media "Bob in Canadian" \
  --online --append --out shared/data/photo_learning_corpus.seed.jsonl

# 测试
cd shared && ../services/api/.venv/bin/python -m pytest -q test_aikua_photo_learning.py
cd services/api && .venv/bin/python -m pytest -q tests/test_photo_coach.py
```

当前状态：`shared` 16 个用例、`services/api` 5 个用例全部通过，`app.main` 可正常导入且两个新路由已注册。
