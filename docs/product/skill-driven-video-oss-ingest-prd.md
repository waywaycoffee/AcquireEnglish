# 技能驱动视频自动入库 PRD

> 版本：V1.3（2026-12-06）  
> 状态：可行性 + 栏目 + 流水线 + **播放源/OSS 职责重大调整**已确认；文档落盘；实现按 §0.1 分期  
> 关联：`video-channel-architecture-prd.md`、`video-channel-automation-workflow.md`、`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`、`docs/MEDIA_ECS.md`、`authorized_channel_videos.json`  
> 约束：密钥只在 ECS；**禁止把媒体打进 APK**；OSS 以字幕（+YouTube 封面）为主，不默认镜像整片

## 0. 可行性结论

**能做：半自动「精选 → 软字幕优先 → OSS 存字幕（+封面）→ 源站播视频 → seeds」。不能做：无标准全站乱爬、默认把整片 mp4 灌满 OSS。**

硬顺序锁定为本 PRD **唯一主路径**（select-before-upload）：

| 步 | Skill / 工具 | 做什么 | 门禁 |
|---|---|---|---|
| **1** | `/grill-me` + `/teach` | 定推荐栏 / 语料目标：场景覆盖、难度、片长 | 无 goals 不选片 |
| **2** | `curate_bob_volka_sets.py`（实用打分：场景 / 趣味 / 可跟读 / 时长） | 批量筛 URL → 白名单 **reco50** / **corpus100**（reco ⊆ corpus） | 无白名单不入库 |
| **3** | 平台软字幕 / `video-notes` / `extract_en_srt_smart` | **已有软字幕则直接用，不另生成**；仅缺轨时 ASR/译制 | 仅处理白名单 |
| **4** | `book-to-skill --mode word_clips` / `srt_to_seeds` | 从字幕抽结构 → seeds JSONL | 有可用字幕才建句级库 |
| **5**（人工或 `--allow-*`） | 按 §0.1 上架：OSS **字幕（+YT 封面）**；视频走源站 | 必须显式 allow；**默认不上传整片 mp4** |

### 0.1 播放源与 OSS 职责（V1.3 重大调整 · 已拍板）

原则：**视频在源站播；OSS 负责「字幕秒出」**（YouTube 另加封面，便于列表/起播）。

| # | 场景 | 视频怎么播 | OSS 存什么 | 字幕规则 |
|---|---|---|---|---|
| **1** | B 站已有该片 | 直接用 **B 站链接**（现有 durl + 本地代理链路可保留） | **只存字幕**（从 B 站软字幕导出/同步） | 有软字幕 → 用软字幕，**不另生成** |
| **2** | B 站没有、在百度网盘 | **OpenList** 打开（顺畅则优先流式，不强制先下整片） | **只存字幕** | 同左；侧车/内嵌软字幕优先 |
| **3** | YouTube 导入（含 Bob/Volka 授权精选） | 用 **YouTube 链接/解析流** 播 | **封面 + 字幕**（便于直接拉起播放与列表） | 有 CC/软字幕 → 用它；缺了再 ASR |
| **4** | （总则）软字幕 | — | — | **已有软字幕一律优先，禁止重复生成** |

**明确停做 / 降级：**

- **停止** α 路线「reco50 整片 mp4 补传到 OSS」作为主路径（本机已下的缓存可留作 ASR/seeds 原料，不强制镜像上云）。
- 已在 OSS 的历史 mp4（盘点中的 Bob/Volka 等）可作 **离线兜底**，新品入库 **不再默认上传整片**。
- 发布课「网盘 → OSS 整片迁移」改为可选例外，默认保持 OpenList 播 + OSS 字幕。

**`catalog_ready`（V1.3）**：授权 cleared + 有可播源（`bilibili_watch_url` / `openlist_play` / `youtube_watch_url`）+（推荐）OSS 或等价通道可取到字幕；**不要求** OSS 上有 mp4。

```mermaid
flowchart TD
  step1[grill_me_teach_goals] --> step2[curate_whitelist_reco50_corpus100]
  step2 --> step3[video_notes_transcribe_or_ASR]
  step3 --> step4[book_to_skill_word_clips]
  step4 --> gate{human_or_allow_flags}
  gate -->|yes| step5[OSS_subs_cover_plus_source_play]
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

用已接入 skills 做「精选 URL → 软字幕优先 → OSS 存字幕（YouTube 加封面）→ 源站播视频 → 一次打标事实层 → 派生视图/语料共用」；不是全站爬虫，也不是默认整片上云。缺字幕不阻塞入库。

## 2. 目标 / 非目标

### 目标

- 白名单 URL 入库：绑定 **可播源链接** + OSS **字幕**（YouTube + **封面**）
- 事实层一次打标：`skill_tag` / `topic_tags` / `series_id|package_id` / CEFR / `subtitle_langs` / 授权态 / `play_source`
- 同一对象服务：追更新·课程·兴趣·推荐派生视图 + word_clips seeds
- 存量 OSS 整片纳入分类清单作兜底（见 §8），新品按 §0.1
- 流水线：**先精选再上架**（§0 五步）

### 非目标

- 无人值守全站爬取
- VEA 镜头美学打分 / VEA 主选片
- 媒体打进 APK
- 用 `column_id` 当入库主键或再灌 351 空栏目
- **以字幕齐全作为上架硬门禁**
- **默认把 B 站 / 网盘 / YouTube 整片 mp4 镜像到 OSS**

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
| 字幕上云（新主路径） | 仅上传 `.srt` / 封面图到 OSS；扩展 `oss-redirect` 字幕/封面 allowlist |
| yt-dlp / 整片 `upload_samples_oss` | **降级**：仅无源站不可播、或运营显式要求离线兜底时 |
| VEA | **仅**字幕提取适配；不做选片、不做镜头评分 |

## 5. 字幕策略（已确认 · 无硬门禁 · 软字幕优先）

| 项 | 策略 |
|---|---|
| 上架条件 | 授权 cleared + 可播源链接（§0.1）；**不要求** OSS mp4 |
| 软字幕 | **已有则用，禁止重复 ASR/生成**（对齐 `SubtitleSourcePolicy` / `detectSubtitleCompletionNeed`） |
| 补齐 | 仅缺轨时：平台 CC → `extract_en_srt_smart` / WhisperX（5060 Ti）→ ECS 译制 ZH |
| OSS | 导出后的 `.en.srt` / `.zh.srt`（+ YouTube 封面）写入约定 prefix，供「字幕秒出」 |
| 记录字段 | `subtitle_source` ∈ `{soft, platform_cc, asr, translated, …}`、`subtitle_langs`、`en_status`/`zh_status` |
| 体验 | 有字幕更好（跟读 / word_clips）；无字幕仍可播源站视频 |

`catalog_ready`：**可播源 + cleared**（字幕推荐有、不作硬闸）。

## 6. 平台策略（按源）

- **B 站**：`watch_url` 播；官方软字幕 → OSS（或 shared-subtitles → 再镜像 OSS）；无 EN 软字幕才 ASR
- **百度网盘 / OpenList**：`/api/netdisk/play` 流式优先；侧车/内嵌软字幕 → OSS；App 逐步减少「必须先下整片」
- **YouTube（含 Bob/Volka）**：`youtube_watch_url` + 客户端解析流播；OSS：`subtitle_*_rel` + `cover_rel`（可先用 ytimg，再缓存到 OSS）；`video_rel` 改为可选兜底
- 播放 URL **不写死第三方 CDN 进 APK**；OSS 对象经 `/api/content/media/oss-redirect` 或字幕 API

## 7. 容量与节奏（reco50 / corpus100）

| 集合 | 条数 | 用途 | OSS 预期（V1.3） | 本机整片缓存（可选原料） |
|---|---|---|---|---|
| **reco50** | 50 | 首页推荐栏 | **字幕 + 封面**（MB 级） | ~6 GB（可不上传） |
| **corpus100** | 100 | word_clips 语料 | 同上；seeds 靠字幕 | ~12 GB（可不上传） |

- 全频道不上；只处理白名单
- 351 格清单不作入库主键
- 白名单：`tools/word_clips/whitelists/reco50.json`、`corpus100.json`

## 8. 现网 OSS 分类清单（2026-12-06 盘点）

扫描机：广州 ECS（Tailscale）；Bucket `acquireenglish`；前缀 `media/`。

### 8.1 总览

| 指标 | 数量 |
|---|---|
| OSS 上 `.mp4` | **172** |
| 已写入分类清单条目 | **172** |
| 有 EN 字幕（盘点快照） | **56**（Bob 30 + Volka 23 + 剧集高光 3） |
| 历史 OSS 整片（V1.2 盘点口径） | Bob/Volka 等已有 mp4 可作**兜底**；V1.3 新品不默认再传 |
| `catalog_ready`（V1.3） | 可播源 + cleared；盘点 JSON 待脚本择机按新口径刷新 |
| 缺字幕 | **116**（不阻塞播放；软字幕优先补齐后再上 OSS） |
| 仅有双语字幕、无 mp4 的课程包 | **4**（american_ipa_20 / british_ipa_bbc / oral_core_9000 / phonics_nessy） |
| 首页 reco50（`authorized_channel_videos.json`） | **50**（OSS 上 Bob/Volka 多出 3 条 corpus） |

### 8.2 按系列 / 包

| 身份 | 条数 | 派生频道 | 字幕 | 授权 | 说明 |
|---|---|---|---|---|---|
| `series:bob` | 30 | 追更新 | EN；ZH pending | cleared | 其中 30 进 reco50 |
| `series:volka` | 23 | 追更新 | EN；ZH pending | cleared | 20 进 reco50；3 条 OSS-only |
| `series:desperate-housewives` | 3 | 追更新 | EN+ZH | cleared | `drama_highlights.json` |
| `package:see_talk` | 100 | 英语学习 | 无 | cleared | 2026-12-06 授权通过；可后补 ASR |
| `package:walk` | 6 | 英语学习 | 无 | cleared | 2026-12-06 授权通过 |
| `package:minecraft-easy-english` | 2 | 英语学习 | 无 | cleared | 2026-12-06 授权通过 |
| 演示 `teach_*` / `mvp_sample` | 8 | — | 无 | cleared | 授权已通过，但 `demo_only`，不进播放流与派生频道 |

### 8.3 清单文件怎么用

```bash
# 本地根据 OSS 盘点 + 现有 catalog 重建分类清单
python3 tools/word_clips/build_classified_video_catalog.py
```

字段（事实层）：`skill_tag`、`topic_tags`、`series_id`、`episode`、`package_id`、`level`、`subtitle_langs`、`license_status`、`play_source`、`*_watch_url`、可选 `video_rel`（兜底）…  
注解：`derived_channels`、`catalog_ready`（可播源+cleared）、`en_status`/`zh_status`、`legacy_column_hint`。

## 9. 后续实现步骤（按 V1.3 优先级）

**P0 — 播放源模型（本调整主线）**

1. `authorized_channel_videos`：推荐栏以 `youtube_watch_url` 为主播；`subtitle_*_rel` + `cover_rel` 上 OSS；`video_rel` 标 `optional_fallback`
2. 工具：`upload_whitelist_oss.py` 增加 **subs-only / cover-only** 模式；默认不传 mp4
3. B 站精选：软字幕导出 → OSS（或 shared-subtitles 再镜像）；播放继续 B 站链接
4. 网盘：OpenList 流式优先；字幕上 OSS；减弱「必须先本地下载」
5. 全链路：**软字幕存在则跳过 ASR**（加固现有 policy，禁止误触发重新生成）

**P1 — 栏目 / 结构（可并行）**

- 冻结 351 `column_id`；App 消费 `video_taxonomy.json`；入库只写事实层

**P2 — 语料**

- reco50 / corpus100 用 OSS 字幕建 seeds；本机整片仅作缺软字幕时的 ASR 原料

**已有可复用**

- B 站 watch + 代理播、网盘 OpenList play、软字幕优先 policy、shared-subtitles API
- 每日入库脚本 / 视频页货架结构（若工作区已合入）

## 10. 验收

- B 站条目：无 OSS mp4 也能播；字幕从 OSS/共享通道秒出；有软字幕未再跑 ASR
- 网盘条目：OpenList 可播；OSS 仅字幕（或 DB→OSS 镜像）
- YouTube / reco50：封面+字幕在 OSS；播放走 YouTube；历史 mp4 可选兜底
- 文档与实现均无「必须整片上 OSS / 必须双语才上架」硬门禁
- 推荐栏仅 reco50；语料可达 corpus100（字幕驱动）

## 11. 风险

- B 站 / YouTube 风控导致源站流失败（需保留可选本地/OSS 兜底）
- OpenList / 百度直链稳定性（App 流式体验）
- 软字幕与画面不同步时的误用（已有 duration mismatch → 丢弃再 ASR）
- 自生成字幕质量与 ASR 队列（5060 Ti）
- 版权/授权

## 12. 本轮已完成 / 变更说明

**已完成**

- V1.2 栏目 / 流水线 / 无字幕门禁
- **V1.3**：§0.1 四条播放源规则写入；**停止 α 整片补传 OSS 主路径**

**下一步开工（等本确认后继续写代码）**

1. reco50：**只传缺的字幕（+封面）到 OSS**，catalog 改为主播 YouTube  
2. 不强推 15 条缺口 mp4 上云  
3. 再铺 B 站 / OpenList 字幕上云统一前缀
