# OSS 缺字幕批量补齐 — 当前状态与交接

更新时间：2026-12-07 07:10（Windows GPU 机实测）

## 一、结论速览

- 清单 `services/api/data/video_classified_catalog.json` 里缺字幕的 116 条，构成：`see_talk 100` + `walk 6` + `minecraft-easy-english 2` + 演示片 8（`--min-bytes` 默认跳过）。
- `see_talk 100/100` 已完成：EN + ZH 双字幕全部落盘，失败 0，总耗时 15.0 分钟。
- `walk 6` + `minecraft 2` 已接手后台运行中（8 条，约 4.9GB，单条耗时随片长上升）。
- **尚未回写 OSS，也未回写清单字段**，这是下一步唯一的阻塞项。

## 二、性能关键点（重要，别再踩）

译制环节原来走 OpenAI 兼容端点，`ae-qwen3:8b` 默认开思考模式，12 条字幕要 3–5 分钟，思考 token 全部浪费；100 条因此跑了两小时只到 76。

改成 ollama 原生 `/api/chat` 并显式 `"think": false` 后：同一批 5 条实测 10.6 秒，译文质量正常。整条流水线从约 3 分钟/条降到约 50 秒/条（下载 30s + 转写 15s + 译制 4s）。

脚本里 `translate()` 已内置该改动，`_native_chat_url()` 会把 `…/v1` 自动折算成 `/api/chat`。

## 三、机器与路径

### Windows GPU 机（“周小东”，跑批主力）

- 仓库：`C:\Users\Administrator\acquireEnglish`
- Python：`tools\subtitle\.venv\Scripts\python.exe`（faster-whisper + ctranslate2 + 三个 CUDA 轮，CUDA 已验证可用）
- 产物目录：`tools\subtitle\cache\missing_subs\`
  - `<item-id>.mp4` / `<item-id>.en.srt` / `<item-id>.zh.srt`
  - `manifest.jsonl`：每完成一条追加一行（`id, video_rel, en_rel, zh_rel, cues, duration_sec, en_file, zh_file, finished_at`）
- 日志：`tools\subtitle\.backfill-see_talk.log`、`tools\subtitle\.backfill-walk-minecraft.log`
- 依赖轮子：`tools\subtitle\wheels\`（已 gitignore，换机需重下，脚本 `fetch_cuda_wheels.ps1` 支持断点续传）
- 硬件：RTX 5060 Ti 16GB；ffmpeg 走 winget 装好
- 本机 ollama：`127.0.0.1:11434`，可用模型 `ae-qwen3:8b-q5km`、`ae-qwen3:14b-q4km`（**没有** `qwen2.5:3b`，必须显式 `--llm-model`）

### 云主机（linux，本次同步目标）

- 仓库：`~/AcquireEnglish`（该机有本地未提交改动，pull 前先看 `git status`）
- 该机**不跑 ASR**（无 GPU）。它和 ECS `8.163.45.100` 是两回事：ECS 才有 OSS 凭据与 `services/api/.env`。
- 云主机上的价值是看代码 / 改文档 / 跑校验，不适合做转写。

### ECS

- `8.163.45.100`，媒体根 `/opt/acquireenglish/services/api/media`，venv `/opt/acquireenglish/services/api/.venv/bin/python`
- 签名脚本已部署：`/opt/acquireenglish/tools/subtitle/sign_oss_urls.py`
- 公开接口 `oss-redirect` 白名单不含 `reading/`，取 `reading/` 视频必须走上面的签名脚本

## 四、换机继续跑

任意 GPU 机器，装好依赖后：

```powershell
# 1) 看还差哪些（幂等：已有 EN 的条目自动跳过）
tools\subtitle\.venv\Scripts\python.exe tools\subtitle\backfill_oss_missing_subs.py --package see_talk,walk,minecraft-easy-english --dry-run

# 2) 连跑
tools\subtitle\.venv\Scripts\python.exe -u -X utf8 tools\subtitle\backfill_oss_missing_subs.py `
  --package see_talk,walk,minecraft-easy-english --llm-model ae-qwen3:8b-q5km
```

`--force` 重做、`--limit N` 限量、`--no-translate` 只要英文。

## 五、剩余待办（按顺序）

1. **把已完成的 100 条 SRT 推到 OSS**。仓库里的 `backfill_oss_missing_subs.py` 已带 `oss_auto_upload`（默认每条生成完自动推、`--no-push-oss` 可关），但本轮 100 条是用旧副本跑的，**没有触发自动上传**，需要补推一次：
   - 走 `push_srt_to_oss.py --mode stage` 在本地组树到 `tools\subtitle\cache\push_tree\` 并写 `rels.txt`，scp 到 ECS `.../media/` 与 `/tmp/srt_rels.txt`，再在 ECS 跑 `--mode push`（`oss_storage.put_file`，`content_type="text/plain; charset=utf-8"`）；
   - 或直接遍历 `manifest.jsonl`，逐行调 `oss_auto_upload.upload_from_manifest_row`。
2. **回写清单**：把 `manifest.jsonl` 的 `en_rel/zh_rel/cues/duration_sec` 灌回 `video_classified_catalog.json` 的 `subtitle_langs`、`en_status`、`zh_status`、`duration_sec`，重建分类清单，重启 `acquireenglish-api`。
3. **Bob/Volka 的 ZH**：EN 已有、ZH pending 53 条，本轮未排期。
4. `walk`(6) + `minecraft-easy-english`(2) 正在跑，单条 849MB 级别，下载占大头。

## 六、校验口径

- `see_talk` 已完成部分：`cache\missing_subs` 下 `*.en.srt` 与 `*.zh.srt` 数量一致（100/100），无“只有英文没中文”的孤儿条目。
- 单条抽检：中文 UTF-8 无 BOM、时间轴与英文逐条对齐、断句正常。
- 字幕**不是上架硬门禁**：`catalog_ready = mp4 + license cleared`，字幕只记 `subtitle_langs` / `en_status` / `zh_status`。
