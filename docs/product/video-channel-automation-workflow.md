# 视频栏目自动化更新工作流

> 版本：V1.0（2026-12-06）
> 状态：口径定稿，可照此排期开工
> 上游依据：`skill-driven-video-oss-ingest-prd.md`（V1.1，技能驱动入库）、`video-channel-architecture-prd.md`（四层架构）
> 实现载体：`tools/video/`、`tools/word_clips/`、ECS `acquireenglish-api`

本文把「精选 → 拉片 → OSS → 打标 → 清单 → 派生视图 → 观测」串成一条固定流水线，明确每一步的输入输出、命令、门禁、频率与失败处理。**核心原则不变：入库只写事实层标签，频道是读时派生，`column_id` 不再作为入库主键。**

## 0. 全链路一图

```text
S0 选题/白名单  →  S1 拉片本地  →  S2 上传 OSS  →  S3 打标事实层
                                                      ↓
S8 观测/告警  ←  S7 派生视图(读时)  ←  S6 发布 ECS  ←  S5 重建清单  ←  S4 补字幕(异步)
                                                      ↑
                                              S9 容量治理（月度）
```

其中 **S4 与主链解耦**：字幕缺失不阻塞任何一步，只影响跟读与 word_clips 能力。

## 1. 阶段定义

| 阶段 | 触发 | 输入 | 产出 | 频率 |
|---|---|---|---|---|
| S0 精选 | 人工/半自动 | grill-me 目标、白名单模板 | `whitelist.json`（含 `series_id`/`package_id`、期望 `topic_tags`、授权态） | 按批次 |
| S1 拉片 | 白名单新增 | `whitelist.json` | `tools/word_clips/cache/samples/**` | 随批次，增量 |
| S2 上传 | 本地文件就绪 | cache 目录 | OSS `media/misc/word_clips/samples/{series}/…`、`media/reading/{pkg}/…` | 随批次 |
| S3 打标 | 上传成功 | OSS rel + 元数据 | `video_classified_catalog.json` 条目（事实层） | 随批次 |
| S4 字幕 | 每日 02:00 | 待补条目 | `subtitle_langs`/`en_status`/`zh_status` 回写 | 每日 |
| S5 建单 | 每次上传后 + 每日 03:00 | OSS 盘点 + catalog | 新版 `video_classified_catalog.json` | 每日 |
| S6 发布 | S5 通过门禁 | 新清单 | ECS `services/api/data/` + 服务重载 | 每日 |
| S7 派生 | 请求时 | 清单 + 用户画像 | 今日/英语学习/追更新/兴趣/推荐 五个视图 | 实时 |
| S8 观测 | 每日 07:00 | 清单 + 播放日志 | 供给看板、告警 | 每日 |
| S9 治理 | 每月 1 日 | OSS 用量、播放日志 | 冷热分层、下架清单 | 每月 |

## 2. 各阶段执行细节

### S0 精选（先白名单，后下载）

白名单一条最少写清五件事：URL、归属（`series_id` 或 `package_id` 二选一，或都不填表示散片）、期望 `topic_tags`（≤3）、目标 `level`、`license_status`。

- `license_status` 只允许 `cleared` / `review`；`review` 允许入库但不进正式播放流。
- 散片必须带 `topic_tags`，否则无法进兴趣与推荐，入库即废条。
- 白名单落到 `tools/word_clips/data/whitelist*.json`，与现有 `curate_bob_volka_sets.py` 的格式一致。

### S1 拉片

```bash
python3 tools/word_clips/run_curation_pipeline.py --allow-download   # 先跑不带 --allow-upload
```

- 幂等：本地已存在且大小一致直接跳过。
- 失败重试 2 次（指数退避）；仍失败则写入 `cache/failures.json`，进入人工队列，不阻塞同批其他条目。
- B 站风控：Cookie 过期即停批并告警，不做静默重试。

### S2 上传 OSS

```bash
python3 tools/word_clips/upload_whitelist_oss.py \
  --whitelist tools/word_clips/data/whitelist_xxx.json \
  --skip-existing
```

- 目录约定：系列 `media/misc/word_clips/samples/{series}/`，课程包 `media/reading/{package}/{ep}/video.mp4`。
- 幂等键 = `video_rel`；已存在即跳过，`--force` 仅在替换坏文件时使用。
- 上传后校验：HEAD 拿 `Content-Length`，与本地比对，不一致视为失败。
- 产物：`upload_manifest.json`（rel、bytes、etag），作为 S3 的输入。

### S3 打标（唯一写入事实层的地方）

字段固定为：`skill_tag`×1、`topic_tags`×1–3、`series_id` 或 `package_id`、`episode`、`level`、`subtitle_langs`、`license_status`、`video_rel`、`size_bytes`、`duration_sec`。

- 自动判断优先：`level` 用语速 + 超纲词占比；`skill_tag` 用「有对话场景→`oral_scene`、有讲解→`listening_explain`、有跟读素材→`shadowing`」的规则，规则不命中再走模型。
- 置信度 <0.7 的条目进人工审核队列（`tools/word_clips/data/review_queue.json`），审核通过才把 `license_status` 从 `review` 改 `cleared`。
- `column_id` 一律不写；历史 B 站条目可保留可空字段 `legacy_column_hint`。

### S3 落地命令（2026-12-06）

```bash
python3 tools/video/daily_video_ingest.py --self-check   # 规则自检，不联网
python3 tools/video/daily_video_ingest.py --dry-run      # 只看计划
python3 tools/video/daily_video_ingest.py                # 转写 → 判别 → 出补丁
python3 tools/video/daily_video_ingest.py --merge-into services/api/data/video_classified_catalog.json
```

- 计划文件：`tools/video/data/daily_plan.json`，`items` 为空表示当天不入库。
- 字幕走 `.agents/skills/video-transcribe`（平台轨 → 自动轨 → 本机 Whisper）；缺字幕不阻塞。
- 判别只用字幕信号：语速、平均句长、短句占比、疑问句占比、讲解用语、题材词表。
- 置信度 < 0.7 进 `tools/video/data/review_queue.json`，人工改 `license_status` 后重跑。
- 画面类条目（声明 `needs_visual=true`）才走 `video-keyframes`；口播/访谈不抽帧。

当前阶段（未商用）**只人工触发**，不装 cron：`deploy/cron/acquireenglish-video.cron` 仅作将来上线时的参考模板（02:10 判别、03:00 建单+断言、03:10 发布、07:00 看板）。

### S4 补字幕（异步，无门禁）

优先级：平台轨（CC/官方）→ 本机 5060 Ti WhisperX → ECS 译制补中文 → 抽检。

- 单次批量上限按机器负载设（建议 20 条/晚），避免队列积压。
- 只回写字幕相关字段，不动 `catalog_ready`。
- 连续 3 天积压超过 100 条时告警（说明转录产能不足）。

### S5 重建清单 + 硬断言

```bash
python3 tools/word_clips/build_classified_video_catalog.py
python3 tools/video/video_pipeline_status.py --strict    # 断言失败返回非 0，阻断发布
```

`--strict` 检查项：

1. 每条内容恰好 1 个 `skill_tag`
2. `topic_tags` 不超过 3 个
3. `series_id` 非空的内容不出现在兴趣供给
4. `license_status` 只能是 `cleared` / `review`

任何一条失败 → 不发布，保留上一版清单，告警并给出失败条目 id。

### S6 发布

- 上传新清单到 ECS `services/api/data/video_classified_catalog.json`，写 `generated_at` 与 `taxonomy_version`。
- 服务重载：`systemctl restart acquireenglish-api`（清单为启动时加载）。
- 版本化：ECS 上保留最近 3 版（`*.json.bak.{ts}`），异常时回滚上一版。
- 发布后自检：调一次 `/api/content/video/...` 列表接口，确认条数与会话可用。

### S7 派生视图（App 侧不写分类逻辑）

API 读时计算，规则来自 `video_taxonomy.json.derive_rules`：

| 视图 | 规则 | 排序要点 |
|---|---|---|
| 今日 | 运营位 + 复习到期位 | 时效、新鲜度 |
| 英语学习 | `package_id != null` 且 `cleared` | 课程顺序、进度 |
| 追更新 | `series_id != null` | 更新时间、追更进度 |
| 兴趣 | `series_id == null` + `topic_tags ∩ 用户订阅` | 完播、收藏 |
| 推荐 | `series_id == null`，排除 7 天内已推 | 完播30/跟读30/回访20/收藏10/新鲜度10 |

三条硬约束：兴趣与推荐**只出散片**；水平是**硬过滤**（±1 档，C1 只进「挑战」）；同一条 7 天内不重复进推荐。

App 侧 `video_home_taxonomy.dart` 改为消费 API 下发的频道配置，本地不再硬编码栏目顺序。

### S8 观测

每日跑 `video_pipeline_status.py`，看四组数：

- 供给：每个兴趣类的有效条数，`<20` 标 `draft`（该兴趣不上线），`20–29` 标 `thin`（上线但补货优先），`≥30` 标 `ok`
- 水平：各档条数是否覆盖 ±1 档可看
- 字幕：缺口条数与积压天数
- 容量：OSS 占用与近 7 日增速，超过阈值提前预警（见 §4）

### S9 治理

- 30 天无播放的整包/系列转低频存储；90 天无播放进归档（可再拉回）
- 每月核对一次授权到期；到期未续的直接改 `review` 并从正式播放流摘除
- 每季度删一次无授权残留与演示片（`teach_*`、`mvp_sample`）

## 3. 当前基线（2026-12-06 实测）

`video_pipeline_status.py` 跑出来的真实状态：

| 指标 | 数值 | 含义 |
|---|---|---|
| 清单条目 | 172 | OSS 上 `.mp4` 全覆盖 |
| 可播（`cleared`） | 172 | 见 2026-12-06 授权全量通过；其中 8 条演示片按 `demo_only` 排除，实际可播 164 |
| 待审（`review`） | 0 | 原 see_talk 100 / walk 6 / minecraft 2 / 演示 8 均已 cleared |
| 散片（可进兴趣/推荐） | **0** | 兴趣频道目前无货 |
| 缺字幕 | 116 | 不阻塞播放，阻塞跟读 |
| 水平覆盖 | A1 20 / A2 33 / B1 3 | 无 zero / B2 / C1 |
| 能力覆盖 | `oral_scene` 53 / `story_retell` 3 | 5 个 `skill_tag` 只用了 2 个 |
| OSS 占用 | 11.49 GB / 656.5 分钟 | 单条约 34 MB（540p 口径） |

结论（2026-12-06 授权通过后）：**追更新与英语学习可用（164 条），兴趣与推荐仍为空——所有内容都属于系列或课程包，没有可进兴趣/推荐的散片**；水平和能力覆盖依旧偏窄。 自动化工作流下一步的优先级应由这四行决定，而不是按栏目数量铺。

## 4. 容量与成本边界

按 540p ≈ 2.0 MB/分钟、单条 17 分钟 ≈ 34 MB：

| 规模 | 条数 | 存储 | 备注 |
|---|---|---|---|
| P0 | ~210 | ~7 GB | 补齐 7 个兴趣类各 30 条 + 追更新 |
| P1 | ~700 | ~23 GB | 兴趣全展开 + 课程包转正 |
| P2 | ~1400 | ~47 GB | 全量铺开 |

存储费可忽略（约 0.12 元/GB/月）；**成本主体是外网流量**——60MB/次播放，1,000 DAU 约 2.7 TB/月，OSS 直连约 2,700 元/月，走 CDN 可压到约 540 元/月。因此上传阶段就固定 540p 单码率、HLS 分片、不存 720p 母版到公开前缀。

## 5. 幂等、失败与回滚

- 所有阶段以「对象是否已存在且校验一致」为幂等判据，重跑不产生重复条目。
- 失败分三类：可重试（网络、限流）、需人工（授权未定、打标低置信）、硬失败（文件损坏、断言不通过）。前两类不阻断整批，第三类阻断发布。
- 回滚只回清单，不回媒体：清单保留 3 版，媒体按 `video_rel` 覆盖需显式 `--force`。

## 6. 与现有文档的关系

- 本文只定义**流程与时序**；栏目口径见 `video-channel-architecture-prd.md`，字段与技能分工见 `skill-driven-video-oss-ingest-prd.md`。
- 旧 `video-column-collections-plan.md`（351 格 × 5 槽）降级为**供给配额排期表**，`generate_column_collections_plan.py` 冻结新 `column_id` 产出，计划 JSON 标 `deprecated_readonly`。
- 本文不改任何现有数据文件，落地时按 §2 逐阶段替换脚本入口即可。
