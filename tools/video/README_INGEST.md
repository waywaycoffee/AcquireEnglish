# 视频入库工具 `ingest_video.py`

V1.3 口径：**视频在 B 站 / 网盘 / YouTube 播；OSS 只存外挂字幕（+封面）**。

这是兴趣/推荐散片入库的**专用入口**，不要再手改 `video_classified_catalog.json` 里的 B 站行。

## 技能工作流（硬顺序）

对齐 `docs/product/skill-driven-video-oss-ingest-prd.md`：**先分析 → 确认清单 → 再补字幕**。

| 步 | 命令 / Skill | 产出 |
|---|---|---|
| A 软字幕/转写 | 本地/shared softsub →（可选）`video-transcribe`/`fetch_transcript.py` | EN 文本信号 |
| B 判别 | `daily_video_ingest.classify()` | `skill_tag` / `topic_tags` / CEFR / confidence |
| C 门禁 | confidence&lt;0.7 → review；非英语 → drop | keep / review / drop |
| D 写回 | `--write-catalog` | `video_classified_catalog.json` 事实层 |
| E 确认 | 人工看 `tools/video/out/skill_confirm_list_*.md` | 拍板后再补字幕 |
| F 补字幕 | `attach-subs --push-oss`（**须显式确认**；本步默认不做） | OSS `.en.srt`/`.zh.srt` |

```bash
# 技能分析（默认只用本地/已缓存软字幕；不上传 OSS、不译制）
python3 tools/video/ingest_video.py skill-analyze --prefer-short --write-catalog
# 等价：
python3 tools/video/run_skill_ingest.py --prefer-short --write-catalog

# 确认清单路径
open tools/video/out/skill_confirm_list_$(date +%F).md

# 确认 keep 之后才补字幕（示例）
python3 tools/video/ingest_video.py attach-subs --id loose-bili-… --en en.srt --zh zh.srt --push-oss
```

VEA：**不做**镜头美学/主选片。缺英文字幕的行进 `review`，不阻塞可播源入库。

## 常用命令

```bash
# 看兴趣 × 级别缺口
python3 tools/video/ingest_video.py gaps

# 从旧栏目计划里的 BVID 候选，按缺口贪心填矩阵（每格默认 ≥2）
python3 tools/video/ingest_video.py fill-from-plan
python3 tools/video/ingest_video.py fill-from-plan --dry-run

# 手工加一条（B 站 / 网盘 openlist / YouTube / 自有 OSS）
python3 tools/video/ingest_video.py add \
  --source bilibili --id BV1xxx \
  --topic travel --level A1 \
  --title 'Airport English'

# 挂上中英字幕（本地文件可 --push-oss 经 ECS 上传）— 技能确认后再跑
python3 tools/video/ingest_video.py attach-subs \
  --id loose-bili-travel-BV1xxx \
  --en /path/en.srt --zh /path/zh.srt --push-oss

# 同步清单到广州 ECS
python3 tools/video/ingest_video.py sync-ecs

# 流水线体检
python3 tools/video/ingest_video.py status
python3 tools/video/ingest_video.py self-check
```

## 入库原则

1. 只写事实层：`source_type` / `external_id` / `topic_tags` / `level` / `skill_tag` / 字幕路径  
2. 同一片源（同一 BV / `video_rel`）全清单只出现一次；系列/课程占用的媒体不进兴趣  
3. 字幕软优先：有平台软字幕就用，缺了再 ASR；`attach-subs` 负责落库 + 可选 OSS  
4. `catalog_ready` = 授权 cleared + 可播源（不要求整片在 OSS）
5. **分析先于补字幕**：`skill-analyze` 出 keep/review/drop，用户确认后再 `--push-oss`
