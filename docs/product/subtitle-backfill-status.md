# OSS 缺字幕批量补齐 — 当前状态与交接

更新时间：2026-12-07 07:45（Windows GPU 机实测）

## 一、结论速览

按 OSS 实际对象逐个 HEAD 校验（不是看清单字段），三个包的真实情况：

| 包 | 条目 | mp4 | EN 字幕 | ZH 字幕 |
| --- | --- | --- | --- | --- |
| `see_talk` | 100 | 齐 | 100/100 | 100/100 |
| `walk` | 6 | 齐 | 6/6 | 6/6 |
| `minecraft-easy-english` | 2 | 齐 | **0/2** | **0/2** |

- `see_talk` 与 `walk` 的字幕**已经在 OSS 上**（由另一台机器的 `oss_auto_upload` 链路回写完成），本机生成的 100 条属于重复产物，不必再推。
- **真实缺口只剩 `minecraft-easy-english` 的 2 条**（01 = 849MB，03 = 471MB）。
- 清单 `video_classified_catalog.json` 把这两条标成了 `subtitle_langs {en, zh} / en_status ready`，**与 OSS 事实不符**，属于待修的脏数据。

## 二、性能与坑（重要，别再踩）

### 1. 译制：必须关掉思考模式

`ae-qwen3:8b` 走 OpenAI 兼容端点时默认开思考模式，12 条字幕要 3–5 分钟，思考 token 全部浪费；100 条因此跑了两小时只到 76。

改走 ollama 原生 `/api/chat` 并显式 `"think": false` 后：同一批 5 条实测 10.6 秒。整条流水线从约 3 分钟/条降到约 50 秒/条。脚本里已内置（`native_chat_endpoint()` 会把 `…/v1` 折算成 `/api/chat`）。

### 2. 下载：不要在 `Start-Process` 起的分离进程里跑

`Start-Process -WindowStyle Hidden` 拉起的 python/curl **拿不到网络**：TCP 连接建立后 0 字节、无超时、不报错，看起来就像"卡住"。同一条 OSS 签名 URL 在前台 curl 是 206、约 500KB/s。

- 现象：`.download` / `.part` 文件长时间 0 字节，`ReadTransferCount` 也是 0。
- 结论：批量任务要么放在**前台**跑，要么用工具的**后台任务**（`run_in_background`）跑，不要用 `Start-Process`。
- `download()` 已改成优先调 `curl`（`-C -` 断点续传 + `--retry 5` + `--speed-limit` 兜底），urllib 只作无 curl 时的回退。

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

## 四、换机继续跑

```powershell
# 1) 看还差哪些（幂等：已有 EN 的条目自动跳过）
tools\subtitle\.venv\Scripts\python.exe tools\subtitle\backfill_oss_missing_subs.py `
  --package see_talk,walk,minecraft-easy-english --dry-run

# 2) 跑（务必前台或工具后台任务，别用 Start-Process）
tools\subtitle\.venv\Scripts\python.exe -u -X utf8 tools\subtitle\backfill_oss_missing_subs.py `
  --package minecraft-easy-english --llm-model ae-qwen3:8b-q5km
```

清单字段与实际不符时，可用临时清单绕开筛选：`--catalog tools\subtitle\cache\catalog_minecraft_only.json`（把目标条目的 `subtitle_langs` 清空后另存）。

`--force` 重做、`--limit N` 限量、`--no-translate` 只要英文、`--no-push-oss` 不自动回写。

## 五、剩余待办

1. **补 `minecraft-easy-english` 2 条字幕**（唯一真实缺口），跑完脚本会自动 scp + `put_file` 回写 OSS。
2. **修清单脏数据**：把这 2 条的 `subtitle_langs` / `en_status` / `zh_status` 以 OSS 事实为准重算，重建分类清单并重启 `acquireenglish-api`。
3. **Bob/Volka 的 ZH**：EN 已有、ZH pending 53 条，本轮未排期。

## 六、校验口径

- 字幕**不是上架硬门禁**：`catalog_ready = mp4 + license cleared`，字幕只记 `subtitle_langs` / `en_status` / `zh_status`。
- 判断"有没有字幕"只认 OSS 对象，不认清单字段。
- 单条抽检：中文 UTF-8 无 BOM、时间轴与英文逐条对齐、断句正常。
