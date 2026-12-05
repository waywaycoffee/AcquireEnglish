# 闪卡收集（Word Flashcard Collection）PRD

> 版本 v0.1 草案 · 2026-12-06
> 目标：把每天各模块学过的词收进一张卡，卡背面用中文故事逼用户做一次中译英，形成按时间归档的闪卡库。

## 1. 一句话定义

各模块结束后，用户从当天接触过的词/短语里挑 **最多 5 个**，系统把它们编成一个 **5W1H 的荒诞故事**，正面是场景卡、背面是中文故事 + 中译英输入框，成品进「闪卡库」按日期归档。

## 2. 边界

| 收 | 不收 |
| --- | --- |
| 单词（lemma） | 整句、台词、例句 |
| 短语（≤4 词，如 `look forward to`） | 段落、长句 |
| 用户手动补录的词（可选，后置） | 语法点、汉字 |

一次成卡 **3–5 个**：少于 3 个不给成卡（提示再选）；超过 5 个禁止勾选。

**收藏与成卡分离**（首版定稿）：

- **收藏**：任意模块（背单词、视频、阅读、语法…）遇到想加深记忆的词/短语，点收藏 → 进同一个「待成卡词池」，带来源标签（`vocab / video / reading`）与日期。
- **成卡**：只在「背单词」模块里做。用户在这里看到词池，勾 5 个，生成一张闪卡。
- 其他模块不做成卡入口，只做收藏入口。

## 3. 主流程

```
各模块学习时 → 点★收藏 → 写入「待成卡词池」（带来源标签）
      ↓
进「背单词」模块 → 顶部提示「词池里有 N 个词待成卡」
      ↓
选词页：chip 多选（最多 5，显示来源与收藏时间）
      ↓ 点「生成闪卡」
服务端出故事（2–4s）→ 卡片落库，status=READY
      ↓ 异步入队出图（Seedream 5.0 Flash，约 5–15s）
status=ILLUSTRATED → 闪卡库热更新
      ↓
闪卡库 → 翻到背面 → 写英文翻译 → 提交 → 判分反馈
      ↓
成卡的词从词池移出（打上卡片 ID，不再重复选）
```

跳过不阻塞主流程：不选词直接走，词池保留，下次再选。

## 4. 卡片结构

### 正面
- 场景插画（有图时）或纯排版卡（无图时，也不阻塞）
- 5 个词条：英文主词（60–76px 等效）、IPA、中文释义，来自词库原值，不由模型生成
- 右上角日期与「第 N 张」；点击任意位置翻到背面

### 背面
- 中文故事（5W1H 齐全，60–90 字）
- 5 个目标词在故事里对应位置的提示（不直接给英文，否则失去练习意义；只标 `①②③` 序号）
- 中译英输入框 + 提交
- 判分结果：是否用上全部 5 个词 / 语法问题 / 更地道的表达

### 翻转
复用 `apps/mobile/lib/features/shared/presentation/book_page_flip.dart` 的 3D 折页参数（`BookFlip.maxAngle=0.92`、`turnDuration=220ms`），做正反翻卡；卡片之间用 `PageView` 横滑切卡。

## 5. 故事生成规范（提示词约束）

- **5W1H 必须齐全**：Who / Where / When / What / Why / How，缺一项即重生成。
- **荒诞但可理解**：荒诞来自设定错位（如「一只穿西装的章鱼在早高峰的地铁里给乘客算命」），不靠堆砌无意义名词。要求「一句话能讲完，画面能画出来」。
- **5 个词必须全部自然出现**的语义位：故事里 5 个词各自有明确的落点，不能为了塞词硬凑。
- **字数 60–90 字**，句子 3–5 句，适合中译英一次写完（约 40–60 个英文词）。
- **难度贴合**：目标词以外的用词控制在 A2–B1，避免用户卡在生词上。
- 输出 JSON：`{"story_zh": "...", "slots": [{"n":1,"word":"..."}], "5w1h": {"who":"","where":"","when":"","what":"","why":"","how":""}}`

## 6. 判分规范

不做「标准答案逐字比对」，三项打分：

1. **覆盖率**：5 个词是否都用上（可变形，`ran` 对 `run` 算命中）；
2. **准确性**：意思是否与中文故事一致（漏译/错译要指出具体句）；
3. **地道度**：给出 1 条改写建议，不重写整篇。

结果只做正反馈呈现：满分给「今日闪卡完成」，未覆盖的词高亮提示，不出现打击性措辞。

## 7. 数据模型

```sql
-- 闪卡
create table word_flashcards (
  id            uuid primary key,
  user_id       bigint not null,
  date_key      date not null,          -- 归属日期（用户本地时区）
  words         jsonb not null,         -- [{lemma, pos, ipa, gloss, module, ref_id}]
  story_zh      text,
  story_slots   jsonb,                  -- [{n, word}]
  story_5w1h    jsonb,
  image_key     text,                   -- OSS object key（media/wordscenes/...）
  status        text not null,          -- DRAFT | READY | ILLUSTRATED | FAILED
  created_at    timestamptz default now()
);
create index on word_flashcards (user_id, date_key desc);

-- 待成卡词池（跨模块收藏）
create table word_candidate_pool (
  id          bigserial primary key,
  user_id     bigint not null,
  lemma       text not null,
  pos         text,
  ipa         text,
  gloss       text,
  module      text not null,          -- vocab | video | reading | grammar
  ref_id      text,                   -- 来源对象 id（episode / book / unit）
  date_key    date not null,
  card_id     uuid,                   -- 已用进某张卡后回填
  created_at  timestamptz default now(),
  unique (user_id, lemma, date_key)
);
create index on word_candidate_pool (user_id, card_id) where card_id is null;

-- 配额
create table user_flashcard_quota (
  user_id      bigint primary key,
  free_used    int not null default 0,
  free_limit   int not null default 3,
  plan         text not null default 'free',   -- free | monthly
  period_key   text,                            -- 2026-12
  month_used   int not null default 0,
  month_limit  int not null default 30
);

-- 翻译作答
create table word_flashcard_attempts (
  id          uuid primary key,
  card_id     uuid references word_flashcards(id) on delete cascade,
  user_id     bigint not null,
  answer_en   text not null,
  coverage    jsonb,                    -- {used:[], missed:[]}
  feedback    jsonb,
  score       int,                      -- 0-100
  created_at  timestamptz default now()
);
```

图片遵循既有约定：不进 APK，落 OSS，走 `services/api/app/services/content_media.py` 的 `public_url()` 签名。

## 8. 接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `POST` | `/api/flashcards/pool` | 任意模块收藏一个词/短语入池（幂等，按 `user_id+lemma+date` 去重） |
| `GET` | `/api/flashcards/pool` | 列出未成卡的词，按 `created_at desc` |
| `DELETE` | `/api/flashcards/pool/{id}` | 从池中移除 |
| `GET` | `/api/flashcards/quota` | 剩余免费次数 / 订阅状态 / 本月已用 |
| `POST` | `/api/flashcards` | 入参 `{date_key, pool_ids[]}`；校验 3–5 个与配额，生成故事，返回卡片（`status=READY`），同时异步入队出图 |
| `GET` | `/api/flashcards` | 按 `date_key desc` 分页，返回卡片 + 缩略图 URL |
| `GET` | `/api/flashcards/{id}` | 单卡详情（含签名的图片 URL） |
| `POST` | `/api/flashcards/{id}/attempt` | 提交英文翻译，返回覆盖率/扣分点/建议 |
| `POST` | `/api/flashcards/{id}/image` | 手动补图（异步状态查询用） |

限流：单用户每天最多 6 张（约 30 个词），防脚本刷故事。

## 9. 页面

1. **模块结束页的选词弹层**（`BottomSheet`）：本次会话词池 chips、已选计数 `3/5`、生成按钮。
2. **闪卡库**（新入口，建议放在「学习」或底部导航第三位）：顶部日期分段（今天 / 昨天 / 更早），卡片网格或横滑列表，未完成的卡显示「待翻译」角标。
3. **闪卡详情**：整屏卡面 + 正反翻卡 + 背面输入区 + 提交后反馈区。

## 10. 埋点与验收

- 选词弹层曝光/完成率；跳过率；
- 生成成功率、平均出图时延、失败原因；
- 翻译提交率、平均覆盖率、平均分；
- 次日回看率（次日打开前一天闪卡的比例）。

验收线（首版）：
- 选词弹层从模块结束到成卡 ≤ 3 次点击；
- 故事生成 P50 ≤ 3s；
- 插画失败不影响卡片可读（纯排版兜底）；
- 翻卡动画在 1200×2670 屏上无掉帧。

## 11. 成本与定价

### 单卡成本（实测目录价，2026-12-05）

选定 **Seedream 5.0 Flash**：`输出 0.12 元/张`，**输入图免费**，且该模型不按像素分档。<RichMediaReference>["https://ark.volcengine.com/region:cn-beijing/docs/model-pricing"]</RichMediaReference>

- **像素风、降分辨率都压不下价**：Flash 是「按张一口价」，与风格、尺寸、像素无关。同类里它已经是最低档（万相 turbo ¥0.14、Seedream 4.0 ¥0.20、5.5 ¥0.13 且另收输入图费）。
- 真正的成本项是**重试**：一次成功率 70% → 实际单价 ¥0.17；90% → ¥0.13。
- 故事文案（LLM）约 ¥0.002–0.005/卡，可忽略。

### 商业模型（2026-12-06 定稿）

**口径说明**：毛利率 = (收入 − 成本) / 收入，上限 100%，不可能超过；能超过 100% 的是「毛利额 ÷ 成本」，即加价倍数 ≥ 2。

单卡综合成本 ¥0.14（出图 0.12 × 1.1 重试 + LLM 0.004 + 存储带宽 0.016）。

**定价：免费 3 张 → 按张 ¥0.5 → 包月 ¥9（30 张）。**

| 产品 | 价格 | 直接成本（含免费摊薄） | 毛利率 | 加价倍数 |
| --- | --- | --- | --- | --- |
| 免费体验 | ¥0（3 张） | ¥0.42 | — | — |
| 按张 | ¥0.5/张 | ¥0.14 | **72%** | **3.6×** |
| 包月（转化 10%） | ¥9 | ¥7.98 | **11%** | 1.13× |
| 包月（转化 15%） | ¥9 | ¥6.58 | 27% | 1.37× |
| 包月（转化 20%） | ¥9 | ¥5.88 | 35% | 1.53× |
| 包月（转化 30%） | ¥9 | ¥5.18 | 42% | 1.74× |

**注意**：包月 ¥9 / 30 张这一档，**在不计免费获客成本时**毛利率 53%、加价 2.14×；一旦把 3 张免费的摊薄算进去，转化率 10% 时毛利率只剩 11%、加价 1.13×，等于用免费额度补贴订阅。要保持「毛利额 ≥ 2 × 成本」，转化率需要 58%，不现实。

**配套护栏（必须做，否则这档会亏）**：

1. **出图失败不计次**：失败自动降级为纯排版卡并退还额度，单卡成本硬顶在 ¥0.14，避免重试翻倍。
2. 每卡最多重试 1 次，第 2 次失败直接降级。
3. 同一组词 hash 去重，重复请求不重新出图。
4. 免费 3 张的有效期 30 天，过期不补，减少沉睡用户的沉没成本。

若要守住 2× 加价，可选调整（任选其一，待定）：
- 包月 ¥12 / 30 张（转化 10% 时毛利率 34%）；
- 包月 ¥9 / 20 张（转化 10% 时毛利率 10%，成本 5.58，加价 1.61×，仍不达 2×）；
- 免费额度降到 1 张（转化 32% 时达标）。

加量包不单独售卖，超额统一按张 ¥0.5。

配额落库在 `user_flashcard_quota`（`user_id, free_used, plan, period_key, month_used`），计数在 `POST /api/flashcards` 成功创建时 +1；免费额度用尽返回 `402 FREE_QUOTA_EXHAUSTED`，客户端弹订阅页。

## 12. 分期

| 期 | 范围 |
| --- | --- |
| P0 | 跨模块收藏池 + 背单词模块选词成卡 + 故事生成 + 异步出图 + 闪卡库 + 翻卡 + 中译英判分 + 免费 3 次配额 |
| P1 | 日期归档与「待翻译」提醒；独占订阅与加量包；出图失败自动降级为纯排版卡 |
| P2 | 闪卡接入 FSRS 复习；导出图片分享；连拍成「本周故事集」 |

## 13. 已定结论（2026-12-06）

1. **正面要插画**，风格照原仓库 `demo/` 那套（暖米白底、圆润线稿、绘本厚涂、儿童向），出图参数：Seedream 5.0 Flash / 1200×1600（1.92M 像素，不越任何像素档）/ 单张 / 带 1 张风格参考图。
2. **免费 3 次，之后按张 ¥0.5 或包月 ¥9（30 张）**，见第 11 节。
3. **成卡入口只在背单词模块**；其他模块只提供收藏入口，统一汇入「待成卡词池」。
4. 判分用大模型（覆盖率 + 准确性 + 一条地道建议）。


## 14. 实现记录（2026-12-06，P0 已落地）

### 代码位置

| 层 | 文件 |
| --- | --- |
| 数据模型 | `services/api/app/models.py`：`WordCandidate` / `WordFlashcard` / `WordFlashcardAttempt` / `UserFlashcardQuota` |
| 故事与判分 | `services/api/app/services/flashcard_story.py`（DeepSeek，5W1H 硬校验） |
| 插画出图 | `services/api/app/services/flashcard_illustration.py`（Seedream 5.0 Flash → OSS/本地） |
| 接口 | `services/api/app/routers/flashcards.py`（9 个路由） |
| 测试 | `services/api/tests/test_flashcards.py`（7 条，含出图成功/失败两路） |
| 客户端 | `apps/mobile/lib/features/flashcards/`（domain / data / providers / 4 个页面组件） |
| 收藏入口 | 单词卡 `rich_word_card_panel.dart`、点词弹窗 `word_lookup_popup.dart`（阅读=reading / 播放器=video） |

### 出图链路（`POST /api/flashcards` 之后异步跑）

1. 成卡请求先返回（含故事），`status=READY`，同时 `asyncio` 后台任务启动；
2. 后台把 `status` 置 `ILLUSTRATING`，拼 prompt（场景要素 + 逐词点名 + 词性提示 + 禁文字 + 风格块），附 `assets/flashcard_style_ref.png` 作参考图；
3. 调 `POST {ARK_BASE_URL}/images/generations`，`size=2K`、`response_format=b64_json`、`output_format=png`、`watermark=false`；
4. 落盘 `misc/flashcards/{user_id}/{card_id}.png`：OSS 已配置则传 OSS，同时保留本地副本；
5. `status=ILLUSTRATED`，`image_key` 落库；`image_url` 由 `content_media.public_url()` 生成（OSS 公读/签名 URL 或 `/media/misc/...`）。

失败处理：单次重试 1 次，仍失败则 `status=FAILED`，**不扣额度**；客户端卡面显示「插画生成失败 + 重新生成」，走 `POST /{id}/illustrate` 重跑。

### 关键参数

- 模型 `doubao-seedream-5-0-flash-260915`，`size=2K`（3:4 → 1536×2048），按张计价与像素无关；
- 全局并发 `asyncio.Semaphore(3)`，避免打满 Ark 的 IPM；
- 单次超时 90s（Flash 实测 5–15s）。

### 启用条件

ECS 的 `services/api/.env` 需有 `ARK_API_KEY`。没有 key 时：卡片仍可成、可翻、可判分，卡面显示「还没有插画 / 生成插画」。

```bash
# 本地写入
./deploy/set_ark_key.sh ar-xxxxxxxx
# 同时写 ECS 并重启 API
APPLY_ECS=1 ./deploy/set_ark_key.sh ar-xxxxxxxx
```

### 已知限制

- **抽象词会画偏**：`whisper` 可能画成打哈欠、`hesitation` 只能靠姿态暗示。已按词性分流（n 画实物 / v 画动作 / adj·adv 画姿态氛围），但仍建议：一张卡里具象词 ≥ 3 个时出图质量最稳。
- 客户端插画状态靠 6s 轮询刷新，未做推送。
- 收藏入口暂未接语法模块（语法内容以句子为主，符合「不收句子」的口径）。
