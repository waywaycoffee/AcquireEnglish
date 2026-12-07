# 闪卡收集（Word Flashcard Collection）PRD

> 版本 v0.2 · 2026-12-06
> 目标：把每天各模块学过的词收进词袋，抽卡开出一张带稀有度的场景故事卡；背面中译英，成品进卡册。
> 视觉首版已签核：`apps/mobile/design/word_flashcard_draw.pen`。玩法（券/保底/双环）见 `word-flashcard-gacha-prd.md`（暂不开发）。

## 1. 一句话定义

各模块结束后，用户从当天接触过的词/短语里挑 **最多 5 个**，系统把它们编成一个 **5W1H 的荒诞故事**，正面是场景卡、背面是中文故事 + 中译英输入框，成品进「卡册」按日期归档。

## 2. 边界

| 收 | 不收 |
| --- | --- |
| 单词（lemma） | 整句、台词、例句 |
| 短语（≤4 词，如 `look forward to`） | 段落、长句 |
| 用户手动补录的词（可选，后置） | 语法点、汉字 |

一次成卡 **5–10 个**：少于 5 个不给成卡（提示再选）；超过 10 个禁止勾选。

为什么从 3–5 改成 5–10：出图按张计费（Seedream 5.0 Flash ¥0.12/张），同样一批词摊到更少的卡上，单词语成本从约 ¥0.028–0.047 降到 ¥0.012–0.024。服务端保留 3 词下限，仅为兼容既有调用方与旧卡口径。

**收藏与抽卡分离**（首版定稿）：

- **收藏**：任意模块（背单词、视频、阅读、语法…）遇到想加深记忆的词/短语，点「收进词袋」 → 进同一个「词袋」，带来源标签（`vocab / video / reading`）与日期。
- **抽卡**：只在「背单词 · 单词闪卡」里做。用户在这里看到词袋，勾 5–10 个，开包出一张场景故事卡。
- 其他模块不做抽卡入口，只做收词入口。

## 3. 主流程

```
各模块学习时 → 点★收进词袋 → 写入「词袋」（带来源标签）
      ↓
进「背单词」模块 → 顶部提示「词袋 N 词 · 还可抽 x 张」
      ↓
抽卡页：chip 多选（最多 5，显示来源与收藏时间）
      ↓ 点「抽卡 / 开包」（轻开包动画）
服务端出故事（2–4s）→ 卡片落库，status=READY，写入 rarity（N/R/SR/SSR）
      ↓ 异步入队出图（Seedream 5.0 Flash，约 5–15s）
status=ILLUSTRATED；若 rarity=SSR 则升为 UR → 卡册热更新
      ↓
卡册 → 翻到背面 → 写英文翻译 → 提交 → 判分反馈
      ↓
成卡的词从词袋移出（打上卡片 ID，不再重复选）
```

稀有度（3–10 词口径）：3–5 词=N · 6–7 词=R · 8–9 词=SR · 10 词单模块=SR · 10 词≥2 来源=SSR · 出图成功 SSR→UR。

跳过不阻塞主流程：不选词直接走，词袋保留，下次再选。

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
- **字数**：词少（3–5）时 60–90 字、3–5 句（约 40–60 个英文词）；词多（8–10）时放宽到 90–140 字、4–7 句（60–100 个英文词），保证每个词都有着落。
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

-- 词袋（跨模块收藏；表名历史保留 word_candidate_pool）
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
| `POST` | `/api/flashcards` | 入参 `{date_key, pool_ids[]}`；校验 3–10 个（客户端 5–10）与配额，生成故事，返回卡片（`status=READY`），同时异步入队出图 |
| `GET` | `/api/flashcards` | 按 `date_key desc` 分页，返回卡片 + 缩略图 URL |
| `GET` | `/api/flashcards/{id}` | 单卡详情（含签名的图片 URL） |
| `POST` | `/api/flashcards/{id}/attempt` | 提交英文翻译，返回覆盖率/扣分点/建议 |
| `POST` | `/api/flashcards/{id}/image` | 手动补图（异步状态查询用） |

限流：单用户每天最多 6 张（约 30 个词），防脚本刷故事。

## 9. 页面

1. **抽卡页**（背单词 · 单词闪卡 /「抽卡」Tab）：词袋 chips、已选计数 `3/5`、开包 CTA；轻开包动效。
2. **卡册**（同页「卡册」Tab）：顶部「已收集 / 已学习」、日期分段，卡片列表带稀有度角标与「待翻译」。
3. **闪卡详情**：整屏卡面 + 稀有度徽章 + 正反翻卡 + 背面输入区 + 提交后反馈区。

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

**定价：免费 3 张 → 按张 ¥0.8 → 包月 ¥9（30 张）。**（2026-12-07 按张由 ¥0.5 上调至 ¥0.8，包月档不变）

| 产品 | 价格 | 直接成本（含免费摊薄） | 毛利率 | 加价倍数 |
| --- | --- | --- | --- | --- |
| 免费体验 | ¥0（3 张） | ¥0.42 | — | — |
| 按张 | ¥0.8/张 | ¥0.14 | **83%** | **5.7×** |
| 包月（转化 10%） | ¥9 | ¥8.40 | **7%** | 1.07× |
| 包月（转化 15%） | ¥9 | ¥7.00 | 22% | 1.29× |
| 包月（转化 20%） | ¥9 | ¥6.30 | 30% | 1.43× |
| 包月（转化 30%） | ¥9 | ¥5.60 | 38% | 1.61× |

**注意**：包月 ¥9 / 30 张（折合 ¥0.3/张，低于按张单价）**在不计免费获客成本时**直接成本 ¥4.20、毛利率 53%、加价 2.14×；把 3 张免费（¥0.42）按转化率摊薄后，转化率 10% 时成本升到 ¥8.40、毛利率只剩 7%、加价 1.07×，等于用免费额度补贴订阅。上调按张单价到 ¥0.8 的作用是拉开档差、把用户导向包月，而不是改善包月本身的毛利；包月要做到加价 ≥ 2×，转化率仍需约 58%。

**配套护栏（必须做，否则这档会亏）**：

1. **出图失败不计次**：失败自动降级为纯排版卡并退还额度，单卡成本硬顶在 ¥0.14，避免重试翻倍。
2. 每卡最多重试 1 次，第 2 次失败直接降级。
3. 同一组词 hash 去重，重复请求不重新出图。
4. 免费 3 张的有效期 30 天，过期不补，减少沉睡用户的沉没成本。

若要守住 2× 加价，可选调整（任选其一，待定）：
- 包月 ¥12 / 30 张（转化 10% 时毛利率 34%）；
- 包月 ¥9 / 20 张（转化 10% 时毛利率 10%，成本 5.58，加价 1.61×，仍不达 2×）；
- 免费额度降到 1 张（转化 32% 时达标）。

加量包（2026-12-07 新增，原「不单独售卖」作废）：

| 产品 | 价格 | 折合单价 | 成本（¥0.14/张） | 毛利率 | 加价倍数 | 有效期 |
| --- | --- | --- | --- | --- | --- | --- |
| 加量包 10 张 | ¥7 | ¥0.70 | ¥1.40 | **80%** | **5.0×** | 180 天 |
| 加量包 30 张 | ¥18 | ¥0.60 | ¥4.20 | **77%** | **4.3×** | 180 天 |

两档都低于按张 ¥0.8、高于包月 ¥0.3，作用是给「包月额度月中用完、又不想订阅」的用户一个中间档，同时把加价倍数守在 4× 以上。

实现口径：

- 商品走 commerce 的 efficiency SKU（`flashcard.pack.10` / `flashcard.pack.30`），`grant_quantity=10/30`、`duration_days=180`，支付到账后落成 `efficiency / flashcard_pack` 权益；支付链路复用会员页的微信支付。
- 扣减顺序：**包月当月额度 → 免费体验 → 加量包**；加量包支持叠加购买、按最近到期优先消耗。
- **独占订阅**：订阅期内只消耗月度额度，**免费体验与加量包都不动**（保留到订阅结束后启用）。订阅额度当月用尽直接 402，提示里说明原因。开关在后端常量 `_SUBSCRIPTION_EXCLUSIVE`，改成 `False` 即退化为「订阅额度用尽后可继续消耗加量包」。
- 出图失败时，按扣减来源原路退还 1 张（加量包以再发放 1 张权益的方式退还）。
- 只读接口：`GET /api/flashcards/packs`（剩余张数 + 在售 SKU）、`GET /api/flashcards/quota` 的 `pack_left`。

配额落库在 `user_flashcard_quota`（`user_id, free_used, plan, period_key, month_used`），计数在 `POST /api/flashcards` 成功创建时 +1；免费额度用尽返回 `402 FREE_QUOTA_EXHAUSTED`，客户端弹订阅页。

## 12. 分期

| 期 | 范围 |
| --- | --- |
| P0 | 跨模块词袋 + 背单词抽卡开包 + 故事生成 + 异步出图 + 卡册 + 稀有度视觉 + 翻卡 + 中译英判分 + 免费 3 次配额 |
| P1 | 日期归档与「待翻译」提醒；（已完成）出图失败自动降级为纯排版卡；（已完成）加量包 10 张 ¥7 / 30 张 ¥18（180 天）；（已完成）独占订阅（订阅期不消耗免费与加量包） |
| P2 | 闪卡接入 FSRS 复习；导出图片分享；连拍成「本周故事集」 |

## 13. 已定结论（2026-12-06）

1. **正面要插画**，风格照原仓库 `demo/` 那套（暖米白底、圆润线稿、绘本厚涂、儿童向），出图参数：Seedream 5.0 Flash / 1200×1600（1.92M 像素，不越任何像素档）/ 单张 / 带 1 张风格参考图。
2. **免费 3 次，之后按张 ¥0.8 或包月 ¥9（30 张）**，见第 11 节（2026-12-07 按张上调至 ¥0.8）。
3. **抽卡入口只在背单词模块**；其他模块只提供收词入口，统一汇入「词袋」。收词入口已覆盖背单词、视频、阅读、语法四个模块；语法走「点例句中的单词 → 弹窗内收词」（2026-12-07 补齐），不收整句。
4. 判分用大模型（覆盖率 + 准确性 + 一条地道建议）。
5. **视觉首版（2026-12-06 签核）**：文案 抽卡/词袋/卡册；稀有度角标；开包动效。券/保底/十连见 `word-flashcard-gacha-prd.md`（暂不开发）。


## 14. 实现记录（2026-12-06，P0 已落地）

### 代码位置

| 层 | 文件 |
| --- | --- |
| 数据模型 | `services/api/app/models.py`：`WordCandidate` / `WordFlashcard`（含 `rarity`）/ `WordFlashcardAttempt` / `UserFlashcardQuota` |
| 故事与判分 | `services/api/app/services/flashcard_story.py`（DeepSeek，5W1H 硬校验） |
| 插画出图 | `services/api/app/services/flashcard_illustration.py`（Seedream 5.0 Flash → OSS/本地）；SSR→UR 升阶在 `_run_illustration` |
| 接口 | `services/api/app/routers/flashcards.py`（含 `_rarity_for_words`） |
| 测试 | `services/api/tests/test_flashcards.py`（含稀有度 / SSR→UR） |
| 客户端 | `apps/mobile/lib/features/flashcards/`（domain / data / providers / hub·library·study + `flashcard_rarity_badge` / `flashcard_open_pack_overlay`） |
| 收藏入口 | 单词卡 `rich_word_card_panel.dart`、点词弹窗 `word_lookup_popup.dart`（阅读=reading / 播放器=video / 语法=grammar）；语法在 `grammar_node_screen.dart` 用 `GrammarExampleText` 把例句按词切开，点词开弹窗收词 |

### 出图链路（`POST /api/flashcards` 之后异步跑）

1. 成卡请求先返回（含故事），`status=READY`，同时 `asyncio` 后台任务启动；
2. 后台把 `status` 置 `ILLUSTRATING`，拼 prompt（场景要素 + 逐词点名 + 词性提示 + 禁文字 + 风格块），附 `assets/flashcard_style_ref.png` 作参考图；
3. 调 `POST {ARK_BASE_URL}/images/generations`，`size=2K`、`response_format=b64_json`、`output_format=png`、`watermark=false`；
4. 落盘 `misc/flashcards/{user_id}/{card_id}.png`：OSS 已配置则传 OSS，同时保留本地副本；
5. `status=ILLUSTRATED`，`image_key` 落库；`image_url` 由 `content_media.public_url()` 生成（OSS 公读/签名 URL 或 `/media/misc/...`）。

失败处理：单次重试 1 次，仍失败则 `status=FAILED`，**不扣额度**；客户端卡面降级为**纯排版卡**（序号 + 词 + 音标 + 中文），不再是空白占位，用户可直接用排版卡复习；重新出图走 `POST /{id}/illustrate`。

### 关键参数

- 模型 `doubao-seedream-5-0-flash-260915`，`size=2K`（3:4 → 1536×2048），按张计价与像素无关；
- 全局并发 `asyncio.Semaphore(3)`，避免打满 Ark 的 IPM；
- 单次超时 180s（真实联调 24–84s，90s 余量不足）；
- 出图为异步后台任务 + 单次重试：卡先出、图后到，避免阻塞成卡体验。

### 2026-12-07 变更

- 按张单价 ¥0.5 → ¥0.8（后端 `flashcards.py` 的 `price_per_card` 与 402 文案、客户端 `FlashcardQuota` 默认值、hub 页文案同步）；包月 ¥9/30 张与每日 6 张上限不变。
- 语法模块补收词入口：`GrammarExampleText` 逐词可点 → `WordLookupPopupCard(flashcardModule: 'grammar', flashcardRefId: nodeId)`；后端 `_ALLOWED_MODULES` 早已含 `grammar`，无需改动。
- P1「出图失败自动降级为纯排版卡」落地：`flashcard_study_screen.dart` 的 `_ScenePlaceholder` 改为排版视图，`READY`（未出图）与 `FAILED`（出图失败）都直接以「序号 + 词 + 音标 + 中文」呈现，按钮文案区分「生成插画 / 重新生成插画」。额度退还逻辑不变。
- P1「加量包」落地（后端）：`services/api/app/services/commerce/catalog.py` 的 `EFFICIENCY_SKUS` 增加 `flashcard.pack.10`（¥7/10 张）与 `flashcard.pack.30`（¥18/30 张），`duration_days=180`；`routers/flashcards.py` 增加 `GET /packs`、`quota.pack_left`、扣减顺序「包月 → 免费 → 加量包」与加量包失败退还 1 张。测试 `tests/test_flashcards.py` 13 条全绿（新增 2 条：SKU 目录、免费额度用尽后由加量包接上）。
- 客户端：`FlashcardQuota.packLeft` 解析与 hub 额度横幅显示、402 兜底文案改为「闪卡额度已用完」、额度弹窗补充加量包档位。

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
