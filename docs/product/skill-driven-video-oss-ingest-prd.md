# 技能驱动视频自动入库 PRD

> 版本：V1.2（2026-12-06）  
> 状态：可行性 + 栏目 + 流水线 + 字幕策略已确认；文档落盘；**未开工**批量拉片 / Flutter / API 改造  
> 关联：`video-channel-architecture-prd.md`、`video-channel-automation-workflow.md`、`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`、`authorized_channel_videos.json`  
> 约束：密钥只在 ECS；音视频只走 OSS；禁止打进 APK

## 0. 可行性结论

**能做：半自动「精选 → 字幕（可自生成）→ seeds → OSS」。不能做：无标准全站乱爬。**

硬顺序锁定为本 PRD **唯一主路径**（select-before-upload）：

| 步 | Skill / 工具 | 做什么 | 门禁 |
|---|---|---|---|
| **1** | `/grill-me` + `/teach` | 定推荐栏 / 语料目标：场景覆盖、难度、片长 | 无 goals 不选片 |
| **2** | `curate_bob_volka_sets.py`（实用打分：场景 / 趣味 / 可跟读 / 时长） | 批量筛 URL → 白名单 **reco50** / **corpus100**（reco ⊆ corpus） | 无白名单不拉媒体 |
| **3** | `video-notes` + `video-transcribe` / `extract_en_srt_smart` | 对入选片做笔记 / 字幕（平台轨 → ASR 自生成） | 仅处理白名单 |
| **4** | `book-to-skill --mode word_clips` / `srt_to_seeds` | 从字幕抽结构 → seeds JSONL | 有可用字幕才建句级库；**无字幕不阻塞步骤 5 入库** |
| **5**（人工或 `--allow-*`） | yt-dlp / B 站拉取 + `upload_samples_oss` | 仅白名单进 OSS；推荐栏 catalog **只挂 reco50** | 必须 `--allow-download` / `--allow-upload` |

```mermaid
flowchart TD
  step1[grill_me_teach_goals] --> step2[curate_whitelist_reco50_corpus100]
  step2 --> step3[video_notes_transcribe_or_ASR]
  step3 --> step4[book_to_skill_word_clips]
  step4 --> gate{human_or_allow_flags}
  gate -->|yes| step5[download_OSS_catalog]
  gate -->|no| stopNode[no_upload]
```

与仓库门禁对齐：`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`、`tools/word_clips/run_curation_pipeline.py`。

### VEA 边界

| 用途 | 是否用 |
|---|---|
| 主选片：场景 / 趣味 / 可跟读 | **否** — 用本仓库 `curate_*.py` 启发式（对齐 grill/teach） |
| 增强字幕提取（平台 / 内嵌 / 兜底） | **是**（步骤 3 可选，与 WhisperX 并列） |
| 镜头美学 / best_shots / Gemini 视觉「好看」分 | **否**（明确排除；禁止 `pipeline_enhanced` / `scene_scores` 美学路径） |

## 1. 一句话

用已接入 skills 做「精选 URL → 字幕（可自生成）→ OSS → 一次打标事实层 → 派生视图/语料共用」的半自动入库；不是全站爬虫。缺字幕不阻塞入库。

## 2. 目标 / 非目标

### 目标

- 白名单 URL（YouTube / B 站）入库：`mp4`（+ 可选字幕）→ OSS
- 事实层一次打标：`skill_tag` / `topic_tags` / `series_id|package_id` / CEFR / `subtitle_langs` / 授权态
- 同一对象服务：追更新·课程·兴趣·推荐派生视图 + word_clips seeds
- 把**现有 OSS 视频**纳入分类清单（见 §8）
- 流水线：**先精选再下载**（§0 五步）

### 非目标

- 无人值守全站爬取
- VEA 镜头美学打分 / VEA 主选片
- 媒体打进 APK
- 用 `column_id` 当入库主键或再灌 351 空栏目
- **以字幕齐全作为上架硬门禁**

## 3. 栏目决议（已确认 · Confirm-columns）

原计划 A / B / C **不单选其一**，合并为三层（用户采纳 Confirm-columns / 豆包修订）：

| 原选项 | 落点 |
|---|---|
| **A** 新五层（今日 / 课程 / 追更新 / 兴趣 / 推荐） | → **派生视图层**（读时计算） |
| **B** App 现状轨（Bob / Volka / TED / 口语…） | → **事实层** `series_id` / `skill_tag` + 旧栏 `legacy_columns` 映射 |
| **C** 三轴 15 栏 × 水平 × 年龄 | → **播种计划层**（配额表，`deprecated_readonly`，不作入库主键） |

**入库只写标签，不写 `column_id`。**

| 层 | 内容 | 谁维护 | 是否入库 |
|---|---|---|---|
| 事实层 | `skill_tag`×1、`topic_tags`×1–3、`series_id`+`episode` 或 `package_id`、语言、难度、时长、`subtitle_langs` | 入库/审核一次打标 | **是**（唯一写入点） |
| 派生视图层 | 今日 / 英语学习 / 追更新 / 兴趣 / 推荐 | 规则 + 运营配置 | **否**（读时计算） |
| 播种计划层 | 旧 15 栏 × 水平 × 年龄 = 351 格 × 5 槽 | 内容运营排期 | **否**（配额表，`deprecated_readonly`） |

权威配置：`services/api/data/video_taxonomy.json`  
分类清单：`services/api/data/video_classified_catalog.json`  
OSS 原始盘点：`services/api/data/video_oss_inventory_raw.json`

### 派生规则（硬编码）

- `package_id != null` → **英语学习**
- `series_id != null` 且非课程包主路径 → **追更新**（Bob / Volka / TED / 剧集高光…）
- `series_id == null` → 可进 **兴趣**（按 `topic_tags` + 用户订阅）与 **推荐**
- **今日** = 运营/规则时效位，不按入库 column 写入
- `series_id != null` 的内容**不进**兴趣 / 推荐
- 同一内容 7 天内不重复进推荐流（复习类除外）
- 每条恰好 1 个 `skill_tag`

Bob / Volka：**就是 series**（`series_id=bob|volka`），与 TED 共用追更新机制；不单独造「来源栏目类型」。首页推荐栏专用轨仍可挂 **reco50**（兼容现状 B）。

### 旧栏目映射

见 `video_taxonomy.json` → `legacy_columns`（`daily_pick`→今日，`for_you`→推荐，`interest_*`→题材过滤，`oral/listening/pronunciation`→`skill_tag`，`bilingual`→`subtitle_langs`）。

## 4. Skills 分工

| Skill / 工具 | 职责 |
|---|---|
| grill-me / teach | 定学习目标、难度、片长、场景覆盖（步骤 1） |
| `curate_bob_volka_sets.py` | URL 精选 → reco50 / corpus100（步骤 2） |
| video-transcribe / video-notes + `extract_en_srt_smart` | EN/ZH 字幕提取或自生成（步骤 3；非门禁） |
| book-to-skill `--mode word_clips` / `srt_to_seeds` | 句级 seeds（步骤 4；有字幕时） |
| yt-dlp / 现有 B 站导入 + `upload_samples_oss` | 拉片上 OSS（步骤 5） |
| VEA | **仅**字幕提取适配；不做选片、不做镜头评分 |

## 5. 字幕策略（已确认 · 无硬门禁）

相对原「强制中英齐套」与「EN 必有、ZH 可后补」二选一：**两者都不作上架闸**。字幕可以自己生成；缺 EN/ZH **不阻塞**下载、上 OSS、写入事实层与派生清单。

| 项 | 策略 |
|---|---|
| 上架条件 | `mp4` 已上 OSS + `license_status=cleared`（或白名单授权路径等价）即可进播放 catalog |
| 字幕 | 尽力补齐；缺失时 `subtitle_langs=[]`，`zh_status`/`en_status` ∈ `{ready, pending, missing, generated}` |
| 生成优先级 | 平台轨（CC/官方）→ `extract_en_srt_smart` / WhisperX（本机 5060 Ti）→ ECS 译制补 ZH → 人工抽检 |
| 记录字段 | `subtitle_source`、`subtitle_langs`、`en_status`、`zh_status`（独立于 `catalog_ready`） |
| 体验 | 有字幕更好（跟读 / word_clips）；无字幕仍可播视频本身 |

`catalog_ready` **定义**：`mp4` 存在且授权可播；**不再**要求 EN/ZH 齐全。

## 6. 平台策略

- **YouTube（Bob/Volka 等已授权）**：优先 EN CC，再自生成/补 ZH；媒体路径 `misc/word_clips/samples/{bob\|volka}/`
- **B 站**：须过精选白名单；多数无 EN → 本机 5060 Ti ASR 生成；合集解析 / Cookie 沿用现链路
- 播放一律 `/api/content/media/oss-redirect?rel=…`，不把 CDN 写死进 APK

## 7. 容量与节奏（reco50 / corpus100）

| 集合 | 条数 | 用途 | 规模参考（本机估） |
|---|---|---|---|
| **reco50** | 50（≈30 Bob + 20 Volka） | 首页视频推荐栏 → `authorized_channel_videos.json` | ~6.0 GB / ~14.1 h |
| **corpus100** | 100（**reco ⊆ corpus**） | word_clips 语料 / OSS ingest；多出的 50 不上推荐栏 | ~11.7 GB / ~27.2 h |

- 全频道不上；只下白名单
- 351 格清单停止作为入库主键；`generate_column_collections_plan.py` 冻结新 `column_id` 产出
- 白名单文件：`tools/word_clips/whitelists/reco50.json`、`corpus100.json`

## 8. 现网 OSS 分类清单（2026-12-06 盘点）

扫描机：广州 ECS（Tailscale）；Bucket `acquireenglish`；前缀 `media/`。

### 8.1 总览

| 指标 | 数量 |
|---|---|
| OSS 上 `.mp4` | **172** |
| 已写入分类清单条目 | **172** |
| 有 EN 字幕（盘点快照） | **56**（Bob 30 + Volka 23 + 剧集高光 3） |
| `catalog_ready`（按 V1.1+：mp4 + cleared） | 以清单脚本重算为准；盘点时 Bob/Volka/高光已 cleared |
| 缺字幕 / 演示片 | **116**（可入库后异步补字幕，不阻塞） |
| 仅有双语字幕、无 mp4 的课程包 | **4**（american_ipa_20 / british_ipa_bbc / oral_core_9000 / phonics_nessy） |
| 首页 reco50（`authorized_channel_videos.json`） | **50**（OSS 上 Bob/Volka 多出 3 条 corpus） |

### 8.2 按系列 / 包

| 身份 | 条数 | 派生频道 | 字幕 | 授权 | 说明 |
|---|---|---|---|---|---|
| `series:bob` | 30 | 追更新 | EN；ZH pending | cleared | 其中 30 进 reco50 |
| `series:volka` | 23 | 追更新 | EN；ZH pending | cleared | 20 进 reco50；3 条 OSS-only |
| `series:desperate-housewives` | 3 | 追更新 | EN+ZH | cleared | `drama_highlights.json` |
| `package:see_talk` | 100 | 英语学习 | 无 | review | `reading/see_talk/NNN/video.mp4`；可后补 ASR |
| `package:walk` | 6 | 英语学习 | 无 | review | `reading/walk/video/S01E0x.mp4` |
| `package:minecraft-easy-english` | 2 | 英语学习 | 无 | review | ep01 / ep03 |
| 演示 `teach_*` / `mvp_sample` | 8 | — | 无 | review | 默认不进正式播放流（授权/演示策略，非字幕门禁） |

### 8.3 清单文件怎么用

```bash
# 本地根据 OSS 盘点 + 现有 catalog 重建分类清单
python3 tools/word_clips/build_classified_video_catalog.py
```

字段（事实层）：`skill_tag`、`topic_tags`、`series_id`、`episode`、`package_id`、`level`、`subtitle_langs`、`license_status`、`video_rel`…  
注解（非主键）：`derived_channels`、`catalog_ready`（mp4+cleared）、`en_status`/`zh_status`、`legacy_column_hint`（可空，仅历史 B 站导入）。

## 9. 后续实现步骤（结构层已开工，数据层待做）

已落地：

- 每日入库判别：`python3 tools/video/daily_video_ingest.py --self-check` / `--dry-run` / 正式跑
- 计划文件：`tools/video/data/daily_plan.json`（空 items 表示当天不入库）
- 定时：`deploy/cron/acquireenglish-video.cron`（ECS；字幕补全在 GPU 工作站跑）
- 客户端结构：视频页单层货架（今日 / 英语学习 / 追更新 / 兴趣 / 推荐）

仍待开工：

1. 冻结 `generate_column_collections_plan.py` 新 `column_id`；计划 JSON 标 `deprecated_readonly`
2. App `video_home_taxonomy.dart` 改为消费 `video_taxonomy.json` 派生配置（或 API 下发）
3. 入库 API/脚本只写事实层；`column_id` → 可空 `legacy_column_hint`
4. 双跑校验：旧规则 vs 新规则 diff；断言 §3 派生硬规则
5. 存量异步补字幕：Bob/Volka 补 ZH；`see_talk` / `walk` / Minecraft 自生成字幕 + 授权审核后再进正式播放流
6. 按需重跑清单脚本，使 JSON 中 `catalog_ready` / `subtitle_policy` 与 §5 一致（脚本逻辑已对齐，盘点 JSON 可择机刷新）

## 10. 验收

- 白名单新片：OSS 有 `mp4` + 授权 cleared 即可 catalog；字幕字段如实标记（可空 / generated / pending）
- 字幕链路可跑通：平台轨或 WhisperX / 译制 → 写入 `subtitle_langs` 与来源
- cleared 且有句级字幕时可被 word_clips search 命中；ECS 索引同步
- 分类清单与 OSS 盘点可复跑一致（§8 脚本）
- 文档与实现均**无**「必须双语/必须 EN 才上架」硬门禁
- 推荐栏仅 reco50；语料可达 corpus100

## 11. 风险

- 版权/授权（尤其 `see_talk` / `walk` / Minecraft / B 站）
- B 站风控与 Cookie
- 自生成字幕质量（ASR / 机翻）
- ASR 队列积压（5060 Ti）
- SSH/ECS 同步；本机无 OSS 密钥时须经 Tailscale 上 ECS 盘点

## 12. 本轮已完成 / 未做

**已完成**

- 可行性结论与五步主路径写入本 PRD
- 栏目：Confirm-columns 三层（A/B/C 落点说明）+ `video_taxonomy.json`
- 流水线：select-before-upload；VEA 仅字幕、不选片
- 字幕：可自生成、无上架硬门禁
- ECS 实扫 OSS 并生成 `video_oss_inventory_raw.json` / `video_classified_catalog.json`
- 清单脚本 `catalog_ready` / `subtitle_policy` 文案与 §5 对齐

**未做（明确不开工）**

- Flutter / API 路由改造
- 批量拉片或 OSS 上传
- 改写 `authorized_channel_videos.json` 内容本身（仅被分类清单引用）
- 强制重跑全量分类 JSON（可选运维动作，非本 PRD 阻塞项）
