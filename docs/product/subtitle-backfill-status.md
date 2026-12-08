# OSS 缺字幕批量补齐 — 当前状态与交接

更新时间：2026-12-07 15:30（Windows 机实测收尾）

## 一、结论速览

按 OSS 实际对象逐个 HEAD 校验（不是看清单字段），全库 398 条视频的真实情况：

| 分类 | 条目 | 承载方式 | 双语字幕 |
| --- | --- | --- | --- |
| 见 `see_talk` 系列 | 100 | OSS mp4 | 100/100 |
| `walk` | 6 | OSS mp4 | 6/6 |
| `bob` | 30 | OSS mp4 | 30/30 |
| `volka` | 22 | OSS mp4 | 22/22 |
| `minecraft-easy-english` | 2 | OSS mp4 | 2/2 |
| `desperate-housewives`（精华片） | 3 | OSS mp4 | 3/3 |
| 无包散片（youtube_songs 等） | 29 | OSS mp4 | 29/29 |
| B 站外链条目 | 198 | `playback_kind=resolve`，字幕在 `subtitles/bilibili/<BV>/` | 198/198 |
| **小计（正式内容）** | **390** | | **390/390** |
| `misc/word_clips` 演示占位片 | 8 | OSS mp4 | 0/8（按设计不做） |

- **正式内容 390/390 条 EN+ZH 双语齐备**：192 条 OSS 自托管视频走 `<stem>.en.srt` / `<stem>.zh.srt`；198 条 B 站条目走 `subtitles/bilibili/<BV>/en.srt` + `zh.srt`，全部存在的对象都逐条 HEAD 校验通过。
- 清单 `subtitle_langs` / `en_status` / `zh_status` 已与 OSS 事实一致（逐条重算后无差异，回写脚本报"更新条目 0"）。
- 剩下 8 条 `misc/word_clips/*.mp4`（`mvp_sample`、`teach_apple_01`、`teach_happy_01`、`teach_ielts_01`、`teach_pet_01`、`teach_school_01`、`teach_travel_01`、`teach_weekend_01`）在清单里标了 `demo_only: true`、`notes: 演示/占位小片…不进正式播放流与派生频道`，也就是**本来就不该进播放流**的 12 秒占位素材。关掉 VAD 后 whisper 仍只输出幻觉词 "You"，说明无有效人声。因此不做字幕是正确的，不需要为它开例外。


## 二、性能与坑（重要，别再踩）

### 1. 译制：必须关掉思考模式

`ae-qwen3:8b` 走 OpenAI 兼容端点时默认开思考模式，12 条字幕要 3–5 分钟，思考 token 全部浪费；100 条因此跑了两小时只到 76。

改走 ollama 原生 `/api/chat` 并显式 `"think": false` 后：同一批 5 条实测 10.6 秒。整条流水线从约 3 分钟/条降到约 50 秒/条。脚本里已内置（`native_chat_endpoint()` 会把 `…/v1` 折算成 `/api/chat`）。

补充（2026-12-07 下午）：`urllib` 请求本机 ollama 会偶发挂到超时（系统代理/WinINET 干扰），`translate()` 已改为优先用 `curl --data-binary` 发请求，urllib 只作回退；低温度（`temperature: 0`）能显著减少"自己编画面描写"的失控。

### 2. 下载：不要在 `Start-Process` 起的分离进程里跑

`Start-Process -WindowStyle Hidden` 拉起的 python/curl **拿不到网络**：TCP 连接建立后 0 字节、无超时、不报错，看起来就像"卡住"。同一条 OSS 签名 URL 在前台 curl 是 206、约 500KB/s。

- 现象：`.download` / `.part` 文件长时间 0 字节，`ReadTransferCount` 也是 0。
- 结论：批量任务要么放在**前台**跑，要么用工具的**后台任务**（`run_in_background`）跑，不要用 `Start-Process`。
- `download()` 已改成优先调 `curl`（`-C -` 断点续传 + `--retry 5` + `--speed-limit` 兜底），urllib 只作无 curl 时的回退。

### 3. 本机到 OSS 的带宽会塌，换机器/换路径更快

同一时间点：Windows 单流约 50KB/s（850MB 要数小时），Mac 单流约 3.5MB/s。**大文件优先换机下载**，或在 ECS 侧用 ffmpeg 只抽 16k 单声道音频（850MB → 5.7MB）再回传，ASR 只需要音频。

### 4. GPU 会掉卡

`nvidia-smi` 报 `GPU is lost. Reboot the system to recover this GPU` 后 CUDA 不可用、ollama 掉到 100% CPU。此时 ASR 用 `--device cpu --compute-type int8` 仍可用（2.5 分钟片子约 40 秒），译制则非常慢——批量中文改用 ECS 上的 DashScope（见下）。

### 5. 歌曲类 ASR 质量差

`videos/youtube_songs/*` 有音乐和演唱，whisper 会输出极短片段（2.5 分钟只出 1–5 条），偶尔还会进入单词循环（`scrub` 重复数百次）。`translate_srt_dashscope.py` 已加 `collapse_repeats()` 把这类循环截断并回写清理后的英文。


## 三、机器与路径

### Windows GPU 机（"周小东"，跑批主力）

- 仓库：`C:\Users\Administrator\acquireEnglish`
- Python：`tools\subtitle\.venv\Scripts\python.exe`（faster-whisper + ctranslate2 + 三个 CUDA 轮，CUDA 已验证）
- 产物：`tools\subtitle\cache\missing_subs\`（`<id>.mp4` / `.en.srt` / `.zh.srt` + `manifest.jsonl`）
- 依赖轮子：`tools\subtitle\wheels\`（已 gitignore，换机用 `fetch_cuda_wheels.ps1` 断点续传重下）
- 硬件：RTX 5060 Ti 16GB；本机 ollama `127.0.0.1:11434`，可用模型 `ae-qwen3:8b-q5km`、`ae-qwen3:14b-q4km`（**没有** `qwen2.5:3b`，必须显式 `--llm-model`）

### 云主机（linux，本机不跑 ASR）

- 仓库：`~/AcquireEnglish`，无 GPU，适合改代码/看文档/跑校验
- 与 ECS `8.163.45.100` 是两台：只有 ECS 有 OSS 凭据与 `services/api/.env`

### ECS

- 媒体根 `/opt/acquireenglish/services/api/media`，venv `/opt/acquireenglish/services/api/.venv/bin/python`
- 签名脚本：`/opt/acquireenglish/tools/subtitle/sign_oss_urls.py`
- 公开接口 `oss-redirect` 白名单不含 `reading/`，取 `reading/` 视频必须走签名脚本
- 校验 OSS 是否真有字幕：`oss_storage.object_exists("<rel>")`，**必须先加载 `.env`**（否则 `oss_configured()` 为 False，`object_exists` 一律返回 False，会误判成"全缺"）

## 四、换机继续跑（批量工具一览）

```powershell
# 全量看差多少（幂等：已有 EN 的条目自动跳过）
tools\subtitle\.venv\Scripts\python.exe tools\subtitle\backfill_oss_missing_subs.py --dry-run

# 指定包跑（务必前台或工具后台任务，别用 Start-Process）
tools\subtitle\.venv\Scripts\python.exe -u -X utf8 tools\subtitle\backfill_oss_missing_subs.py `
  --package minecraft-easy-english --llm-model ae-qwen3:8b-q5km

# GPU 掉卡时：只跑 ASR，用 CPU
tools\subtitle\.venv\Scripts\python.exe -u -X utf8 tools\subtitle\backfill_oss_missing_subs.py `
  --catalog tools\subtitle\cache\catalog_dh_only.json --rel-prefix course/desperate-housewives/ `
  --device cpu --compute-type int8 --no-translate
```

配套脚本：

- `make_pkg_catalog.py` / `make_misc_catalog.py`：按包名或无包条目生成临时清单（自动清空 `subtitle_langs`，绕开 `pick_items` 的跳过逻辑）。注意 `--package` 只认 `package_id`，只有 `series_id` 的条目要用 `--rel-prefix`。
- `translate_srt_only.py`：只把已有 EN SRT 译成 ZH（不碰 OSS/ECS）。
- `translate_srt_dashscope.py`（部署在 ECS）：用 `DASHSCOPE_API_KEY` 调 `qwen-plus` 批量译制并直接 `put_file` 回写 OSS；顺带做循环重复清理。ECS 上别名 `acquireenglish` 可用时最稳。
- `batch_translate_misc.py`（部署在 ECS）：扫清单里"有 EN 无 ZH"的条目批量译制。
- `build_mc03_zh.py`：minecraft 03 的人工校对中文字幕（117 条，时间轴取自 EN SRT）。
- `dl_parallel.ps1`：8 路分块并行下载（带宽塌时用）。

清单字段与实际不符时，可用临时清单绕开筛选：`--catalog tools\subtitle\cache\catalog_minecraft_only.json`。

`--force` 重做、`--limit N` 限量、`--no-translate` 只要英文、`--no-push-oss` 不自动回写。

## 五、剩余待办

1. **8 条 `misc/word_clips` 演示占位片**：清单已标 `demo_only: true`、不进入播放流与派生频道，12 秒无有效人声，**按设计不做字幕**。若要清理，应从清单里剔除而不是补字幕。
2. **歌曲类字幕质量**：`videos/youtube_songs` 的 20 条已补齐双语，但 ASR 只识别到零散片段，产品上是否展示需要产品侧决定（建议改为歌词人工校对或隐藏字幕开关）。
3. **本地重复产物**：`tools\subtitle\cache\missing_subs` 里 `see_talk` 100 条 + `walk` 6 条的 mp4/srt 是重复产物（OSS 已有），可清理约 1.65GB。
4. **Bob/Volka 的 ZH**：本轮已全部完成（30/30、22/22），此项关闭。


## 六、校验口径

- 字幕**不是上架硬门禁**：`catalog_ready = mp4 + license cleared`，字幕只记 `subtitle_langs` / `en_status` / `zh_status`。
- 判断"有没有字幕"只认 OSS 对象，不认清单字段。
- 单条抽检：中文 UTF-8 无 BOM、时间轴与英文逐条对齐、断句正常。
