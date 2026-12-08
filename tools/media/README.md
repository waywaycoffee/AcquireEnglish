# OSS 视频归一化规则

所有进入 OSS 的教学视频统一为 **H.264 + AAC、≤540p、≤900kbps、faststart**。
原因：抓取自 YouTube 的原始片源多为 AV1（av01）720p，多数安卓机没有 AV1 硬解，
只能软解，表现为掉帧、发热、音画不同步（用户侧就是"卡"）。AV1 也不利于低端机的
边下边播。

## 工具

- `oss_normalize.py` — 上传前调用：`normalize_for_upload(path)` 合规则原样返回，
  不合规转成 H.264 临时文件；`cleanup_normalized()` 清理临时文件。
- `normalize_oss_videos.py` — 存量批处理：扫描 catalog 里所有 `source_type=oss` 的
  片源，按需转码、原件备份到 `_originals/`、覆盖上传、回写 `size_bytes`。
  进度存 `services/api/data/video_transcode_progress.json`，可断点续跑。
  顺序：bob/volka 口播课 → see_talk 系列 → 儿歌 → 其余。
- `scan_oss_videos.py` — 只读体检：编码、分辨率、码率、faststart，输出 JSON。

## 已接入的上传点

- `tools/subtitle/ingest_local_media.py`（自托管儿歌/视频入库）
- `tools/word_clips/upload_samples_oss.py`（口播样例批量上传）
- `services/api/app/routers/content_media.py` `POST /content/media/upload`
  （客户端直传，服务端 ffmpeg 内联转码；ffmpeg 缺失时原样保存）

新增上传链路时，务必在上传前调用 `normalize_for_upload`（或服务端
`_normalize_upload_video`），不要直接把源文件 put 到 OSS。

## 环境变量（可选）

`OSS_NORMALIZE_MAX_HEIGHT`（默认 540）、`OSS_NORMALIZE_MAX_KBPS`（900）、
`OSS_NORMALIZE_CRF`（24）、`OSS_NORMALIZE_MAXRATE`（800k）、
`OSS_NORMALIZE_AUDIO_KBPS`（96k）。
