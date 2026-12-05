# 技能驱动视频自动入库 PRD

> 版本：V1.0（2026-12-06）  
> 状态：栏目模型已确认；文档落盘；**未开工**批量拉片 / Flutter / API 改造  
> 关联：`video-channel-architecture-prd.md`、`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`、`authorized_channel_videos.json`  
> 约束：密钥只在 ECS；音视频只走 OSS；禁止打进 APK

## 1. 一句话

用已接入 skills 做「精选 URL → 中英字幕 → OSS → 一次打标事实层 → 派生视图/语料共用」的半自动入库；不是全站爬虫。

## 2. 目标 / 非目标

### 目标

- 白名单 URL（YouTube / B 站）入库：`mp4` + 字幕 → OSS
- 事实层一次打标：`skill_tag` / `topic_tags` / `series_id|package_id` / CEFR / `subtitle_langs` / 授权态
- 同一对象服务：追更新·课程·兴趣·推荐派生视图 + word_clips seeds
- 把**现有 OSS 视频**纳入分类清单（见 §8）

### 非目标

- 无人值守全站爬取
- VEA 镜头美学打分（仅可复用字幕提取适配）
- 媒体打进 APK
- 用 `column_id` 当入库主键或再灌 351 空栏目

## 3. 栏目决议（已确认 · 修订版）

**入库只写标签，不写 `column_id`。** 原 A/B/C 合并为三层：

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

Bob / Volka：**就是 series**（`series_id=bob|volka`），与 TED 共用追更新机制；不单独造「来源栏目类型」。

### 旧栏目映射

见 `video_taxonomy.json` → `legacy_columns`（`daily_pick`→今日，`for_you`→推荐，`interest_*`→题材过滤，`oral/listening/pronunciation`→`skill_tag`，`bilingual`→`subtitle_langs`）。

## 4. Skills 分工

| Skill / 工具 | 职责 |
|---|---|
| grill-me / teach | 定栏目目标、难度、片长、场景覆盖 |
| 白名单 curate | URL 精选；先白名单再下载 |
| video-transcribe / video-notes + `extract_en_srt_smart` | EN（+ZH）字幕 |
| book-to-skill `--mode word_clips` / `srt_to_seeds` | 句级 seeds |
| yt-dlp / 现有 B 站导入 | 拉片上 OSS |
| VEA | **仅**字幕提取适配，不做镜头评分 |

## 5. 中英字幕门禁

| 场景 | 策略 |
|---|---|
| **新白名单入库（目标）** | `en.srt` + `zh.srt` 齐全再进正式播放 catalog |
| **现网存量（已确认务实策略）** | **EN 必有；ZH 可延后**（`zh_status=pending`），Bob/Volka 已授权语料可先播 |
| ZH 来源优先级 | 平台 zh / 译制轨 → ECS 翻译服务 → 人工抽检 |

验收字段：`subtitle_langs`、`zh_status` ∈ `{ready, pending, missing}`。

## 6. 平台策略

- **YouTube（Bob/Volka 等已授权）**：优先 EN CC，再补 ZH；媒体路径 `misc/word_clips/samples/{bob\|volka}/`
- **B 站**：须过精选白名单；多数无 EN → 5060 Ti ASR 成本；合集解析 / Cookie 沿用现链路
- 播放一律 `/api/content/media/oss-redirect?rel=…`，不把 CDN 写死进 APK

## 7. 容量与节奏

- 起步保持 reco50 / corpus100 量级；全频道不上
- OSS 粗算：精选 100 条 720p ≈ 十余 GB；现网仅 Bob+Volka 视频已约 **6 GB**
- 351 格清单停止作为入库主键；`generate_column_collections_plan.py` 冻结新 `column_id` 产出

## 8. 现网 OSS 分类清单（2026-12-06 盘点）

扫描机：广州 ECS（Tailscale）；Bucket `acquireenglish`；前缀 `media/`。

### 8.1 总览

| 指标 | 数量 |
|---|---|
| OSS 上 `.mp4` | **172** |
| 已写入分类清单条目 | **172** |
| `catalog_ready`（mp4+EN，可进播放精选） | **56**（Bob 30 + Volka 23 + 剧集高光 3） |
| 缺字幕 / 演示片 | **116** |
| 仅有双语字幕、无 mp4 的课程包 | **4**（american_ipa_20 / british_ipa_bbc / oral_core_9000 / phonics_nessy） |
| 首页 reco50（`authorized_channel_videos.json`） | **50**（OSS 上 Bob/Volka 多出 3 条 corpus） |

### 8.2 按系列 / 包

| 身份 | 条数 | 派生频道 | 字幕 | 授权 | 说明 |
|---|---|---|---|---|---|
| `series:bob` | 30 | 追更新 | EN；ZH pending | cleared | 其中 30 进 reco50 |
| `series:volka` | 23 | 追更新 | EN；ZH pending | cleared | 20 进 reco50；3 条 OSS-only |
| `series:desperate-housewives` | 3 | 追更新 | EN+ZH | cleared | `drama_highlights.json` |
| `package:see_talk` | 100 | 英语学习 | 无 | review | `reading/see_talk/NNN/video.mp4` |
| `package:walk` | 6 | 英语学习 | 无 | review | `reading/walk/video/S01E0x.mp4` |
| `package:minecraft-easy-english` | 2 | 英语学习 | 无 | review | ep01 / ep03 |
| 演示 `teach_*` / `mvp_sample` | 8 | — | 无 | review | 不进正式 catalog |

### 8.3 清单文件怎么用

```bash
# 本地根据 OSS 盘点 + 现有 catalog 重建分类清单
python3 tools/word_clips/build_classified_video_catalog.py
```

字段（事实层）：`skill_tag`、`topic_tags`、`series_id`、`episode`、`package_id`、`level`、`subtitle_langs`、`license_status`、`video_rel`…  
注解（非主键）：`derived_channels`、`catalog_ready`、`zh_status`、`legacy_column_hint`（可空，仅历史 B 站导入）。

## 9. 后续实现步骤（仍待开工）

1. 冻结 `generate_column_collections_plan.py` 新 `column_id`；计划 JSON 标 `deprecated_readonly`
2. App `video_home_taxonomy.dart` 改为消费 `video_taxonomy.json` 派生配置（或 API 下发）
3. 入库 API/脚本只写事实层；`column_id` → 可空 `legacy_column_hint`
4. 双跑校验：旧规则 vs 新规则 diff；断言 §3 三条硬规则
5. 存量补齐：Bob/Volka 补 ZH；`see_talk` / `walk` / Minecraft 补字幕与授权审核后再 `catalog_ready`

## 10. 验收

- 白名单新片：OSS 有 `mp4` + `en.srt` + `zh.srt`；catalog 可播
- 存量 cleared：至少 `en.srt`；`zh_status` 显式标记
- cleared 可被 word_clips search 命中；ECS 索引同步
- 分类清单与 OSS 盘点可复跑一致（§8 脚本）

## 11. 风险

- 版权/授权（尤其 `see_talk` / `walk` / Minecraft / B 站）
- B 站风控与 Cookie
- ZH 翻译质量
- ASR 队列积压（5060 Ti）
- SSH/ECS 同步；本机无 OSS 密钥时须经 Tailscale 上 ECS 盘点

## 12. 本轮已完成 / 未做

**已完成**

- 栏目三层模型确认并写入本 PRD + `video_taxonomy.json`
- ECS 实扫 OSS 视频并生成 `video_oss_inventory_raw.json` / `video_classified_catalog.json`

**未做（明确不开工）**

- Flutter / API 路由改造
- 批量拉片或 OSS 上传
- 改写 `authorized_channel_videos.json` 内容本身（仅被分类清单引用）
