# 视频栏目首批入库方案

> 版本：V1.0（2026-12-06）
> 口径来源：`skill-driven-video-oss-ingest-prd.md`（事实层 + 派生频道）、`video-channel-architecture-prd.md`（四层架构）、`video_taxonomy.json`（唯一事实源）
> 本文只回答三件事：**先开哪些栏目、每类内容怎么打标、字幕怎么预生成**。

## 1. 结论

- **首批只开 2 个频道**：追更新（`follow`）、英语学习（`learn`）。兴趣（`interest`）暂缓，推荐（`recommend`）随兴趣一起暂缓，今日（`today`）先不做独立入口。
- **入库不写栏目**，只写 `skill_tag` / `topic_tags` / `series_id|package_id` / `level` / `subtitle_langs` / `license_status` 六类事实字段。
- **字幕在 OSS 侧预生成，不是上架门禁**：`catalog_ready = mp4 + license cleared`，字幕缺失只降级「跟读 / 精听 / 语块」能力。

## 2. 为什么先只开两个频道

以 2026-12-06 的实测清单为据（`tools/video/video_pipeline_status.py`）：

| 频道 | 现有可用供给 | 结论 |
|---|---|---|
| 追更新 `follow` | 56 条，全部 `cleared`（bob 30 / volka 23 / housewives 3） | 立即开，唯一零成本可上的频道 |
| 英语学习 `learn` | 108 条（see_talk 100 / walk 6 / minecraft 2），全部 `review` | 内容够，卡在授权；字幕可先做 |
| 兴趣 `interest` | **0 条散片**（`series_id == null` 且 `cleared` 的内容为零） | 无货，强开就是空态，暂缓 |
| 推荐 `recommend` | 依赖散片，同样为 0 | 随兴趣暂缓 |
| 今日 `today` | 依赖运营位，本质是 `follow` 的时效切片 | 先挂推荐位，不做独立频道 |

这条结论直接来自数据，不来自栏目规划：**能上的只有追更新，第二能上的取决于 see_talk 的授权，兴趣类目前一条货都没有。**

## 3. 逐包打标映射（首批 8 个内容源）

| 内容源 | 条数 | `series_id` | `package_id` | `skill_tag` | `topic_tags` | 派生频道 | 授权 | 字幕 |
|---|---|---|---|---|---|---|---|---|
| Bob the Canadian | 30 | `bob` | — | `oral_scene` | `daily_life` | follow | cleared | EN 有，ZH 待补 |
| Volka English | 23 | `volka` | — | `oral_scene` | `daily_life` | follow | cleared | EN 有，ZH 待补 |
| Desperate Housewives 高光 | 3 | `desperate-housewives` | — | `story_retell` | `film` | follow | cleared | EN+ZH 有 |
| See & Talk | 100 | `see_talk` | `see_talk` | `oral_scene` | `daily_life` | learn | **review** | 无，需预生成 |
| Walk | 6 | `walk` | `walk` | `listening_explain` | `daily_life` | learn | **review** | 无，需预生成 |
| Minecraft Easy English | 2 | `minecraft-easy-english` | 同左 | `oral_scene` | `gaming` | learn | **review** | 无，需预生成 |
| 演示片 `teach_*` / `mvp_sample` | 8 | — | — | `oral_scene` | `daily_life` | **不入任何频道** | review | 不生成 |
| 四个纯字幕课程包（美式 IPA / 英式 IPA / 口语 9000 / Phonics） | — | — | 各自 id | 按包定 | — | learn | — | 已 srt_only，无 mp4 不上视频流 |

三个约束必须同时成立，缺一个就不入库：

1. 一条内容只能有 1 个 `skill_tag`——所以 `see_talk` 不能同时标「场景口语」和「跟读」。
2. `series_id` 非空的内容不进兴趣与推荐——Bob / Volka / Walk 永远只在追更新或英语学习里出现。
3. `topic_tags` 最多 3 个，且必须是 `video_taxonomy.json` 里那 7 个 id 之一。

## 4. 字幕预生成方案（OSS 侧离线）

### 4.1 定位

字幕是**能力字段，不是上架闸**：

- 有 EN 字幕 → 可跟读、可切句、可进 word_clips 语料
- 有 EN + ZH → 可做双语对照与精听讲解
- 两者都没有 → 仍可播视频本身，只是能力降级

因此字幕任务与上架解耦，跑在 GPU 工作站，产物回写 OSS，`catalog_ready` 不受影响。

### 4.2 生成链路

```text
OSS mp4（签名 URL）
  → faster-whisper small.en（5060 Ti，CUDA）
  → {name}.en.srt
  → 本地 Qwen（ollama，OpenAI 兼容）逐条译制
  → {name}.zh.srt
  → oss_storage.put_file 回写同目录
```

已写好两个脚本：

- `tools/subtitle/backfill_oss_missing_subs.py`：按清单挑缺字幕条目，下载 → 转写 → 译制 → 写 srt + manifest
- `tools/subtitle/push_srt_to_oss.py`：`--mode stage` 在本地组成镜像目录树，`--mode push` 在 ECS 用 `oss_storage.put_file` 上传
- `tools/subtitle/sign_oss_urls.py`：在 ECS 上给任意 rel 签 URL（公开 redirect 接口只放行 `misc/word_clips/` 等少数前缀，`reading/` 取不到）

### 4.3 优先级与量级

| 批次 | 内容 | 条数 | 单条体积 | 估时长 | 预估 GPU 耗时 |
|---|---|---|---|---|---|
| 第一批 | see_talk 100 | 100 | 约 10.8 MB | 约 2.5–3 分钟 | 20–30 分钟 |
| 第二批 | walk 6 | 6 | 约 663 MB | 约 30–45 分钟 | 40–60 分钟 |
| 第三批 | minecraft 2 | 2 | 425–850 MB | 每集约 30 分钟+ | 30–40 分钟 |
| 不做 | 演示片 8 | 8 | 20–50 KB | 数十秒 | 无意义，跳过 |

时长按已有实测码率反推（3.3–4.2 MB/分钟），实际值由脚本每条打印，跑完以 manifest 为准。50 分钟以内的视频 `small.en` 精度够用；Bob/Volka 这类发音清晰的口播可直接批量。

### 4.4 状态字段

每条内容独立记录，互不阻塞：

- `subtitle_langs`：`["en"]` / `["en","zh"]` / `[]`
- `en_status` / `zh_status`：`ready` / `pending` / `missing` / `generated`
- `subtitle_source`：`platform` / `whisperx` / `faster-whisper` / `translated`
- `catalog_ready`：只看 `mp4` 与 `license_status`，不看字幕

## 5. 授权是当前唯一硬门禁

`learn` 频道 108 条全部 `review`，这意味着：

- 可以入库、可以打标、可以预生成字幕
- **不能进正式播放流**，App 端看不到
- 转 `cleared` 需要人工确认授权（see_talk / walk / minecraft 三个来源）

所以真正的排期关键路径是授权确认，而不是字幕产能。字幕可以今晚就跑完，授权不点头，`learn` 频道仍然是空的。

## 6. 分阶段排期

**P0（本周）**

1. 跑当晚字幕批：see_talk 100 条，回写 OSS
2. 补 Bob/Volka 的中文字幕（EN 已有，只差译制）
3. `follow` 频道上线，56 条直接可播
4. see_talk 授权进入确认流程

**P1（授权通过后）**

5. see_talk 100 条改 `cleared`，`learn` 频道开闸
6. walk / minecraft 字幕补齐后同上
7. 兴趣频道开始备货：先做 `daily_life` 与 `film` 两类，各 20 条起

**P2**

8. 兴趣 7 类全部达标（每类 ≥30 条）后全量展开，推荐流随之开放
9. 今日频道做成运营位

## 7. 验收

- `python3 tools/video/video_pipeline_status.py --strict` 通过，无断言失败
- 抽 5 条生成字幕人工核对：断句合理、时间轴对齐、中文无整段漏译
- OSS 上 srt 与 mp4 同目录、同名不同后缀，`subtitle_langs` 与实体文件一致
- `follow` 频道 56 条全部可播；`learn` 频道仅在授权转 `cleared` 后可见

## 8. 风险

- **授权**：see_talk / walk / minecraft 均无明确授权结论，这是唯一能卡住整个方案的点
- **ASR 质量**：small.en 对多人对话与口音重的素材会漏词，必要时对 walk 换 large-v3
- **译制质量**：本地 3B–8B 模型直译会出现生硬句，双语对照场景建议抽样复检
- **网络**：ECS 到本机的签名下载走公网，第一批 1.7 GB 可接受，walk 4 GB 建议分批
