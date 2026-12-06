# 视频入库工具 `ingest_video.py`

V1.3 口径：**视频在 B 站 / 网盘 / YouTube 播；OSS 只存外挂字幕（+封面）**。

这是兴趣/推荐散片入库的**专用入口**，不要再手改 `video_classified_catalog.json` 里的 B 站行。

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

# 挂上中英字幕（本地文件可 --push-oss 经 ECS 上传）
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
