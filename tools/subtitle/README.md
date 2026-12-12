# Subtitle fill tools（缺什么补什么）

导入课程后，App 按「缺英文 / 缺中文」入队补全。本目录**直接引入**两个开源项目作为桌面端 ASR 引擎：

| 项目 | 路径 | 用途 |
|------|------|------|
| [mateusz-kow/auto-subs](https://github.com/mateusz-kow/auto-subs) | `vendor/auto-subs` | 本地 Whisper → 按句切分 → SRT（补英文） |
| [giakinh0823/whisper-subtitle-generator](https://github.com/giakinh0823/whisper-subtitle-generator) | `vendor/whisper-subtitle-generator` | Whisper 批处理 / `write_srt` / 抽音（英文备用引擎） |

手机 APK **不能**跑 Python Whisper；移动端继续用 App 内 `whisper.cpp`（`LocalWhisperAsr`），规则相同：缺英 ASR、缺中 EN→ZH 机翻。

## 安装（macOS / Linux 开发机）

```bash
cd tools/subtitle
./bootstrap.sh
```

需要本机已安装 FFmpeg。

## CLI

```bash
.venv/bin/python fill_missing.py \
  --video /path/to/ep.mp4 \
  --out-dir /tmp/fill-out \
  --need-english \
  --model base.en
```

只缺中文时由 Flutter Worker 做 EN→ZH；本 CLI 在 `--need-chinese` 且已有 `--en-in` 时只校验/拷贝英文轨。

## OSS 课程字幕回填（默认自动上传）

```bash
# EN(+ZH) 生成后默认经 ECS 写入 OSS；不要本地残留
tools/subtitle/.venv312/bin/python tools/subtitle/backfill_oss_missing_subs.py \
  --package see_talk --device cpu --compute-type int8

# 仅译中文时同样默认推 OSS
tools/subtitle/.venv312/bin/python tools/subtitle/translate_en_srt_zh.py --backend ecs

# 补推已有 manifest
tools/subtitle/.venv312/bin/python tools/subtitle/push_srt_to_oss.py --mode auto
```

密钥只在 ECS；本机用 `--no-push-oss` 可关掉上传。

## 与 App 的衔接

`apps/mobile/.../external_subtitle_fill.dart` 会查找：

1. 环境变量 `ACQUIRE_SUBTITLE_TOOLS`
2. 仓库内 `tools/subtitle/fill_missing.py`（从当前工作目录向上搜）

找到且 `.venv` 可用时，导入补全 Worker **优先**走本 CLI；否则回退 on-device / 云端 ASR。

## 推荐课共享字幕（ECS）

在 API 机用官方 CC 播种到 Postgres `shared_bilibili_subtitles`（App 优先拉取，减少人人 ASR）：

```bash
cd /opt/acquireenglish/services/api
.venv/bin/python /opt/acquireenglish/tools/subtitle/seed_recommended_bilibili_subs.py --dry-run
.venv/bin/python /opt/acquireenglish/tools/subtitle/seed_recommended_bilibili_subs.py
.venv/bin/python /opt/acquireenglish/tools/subtitle/_ecs_shared_health_check.py
```

目录 `recommended_bilibili.json` 的 `seed_pages`（`all` / `1-3` / 列表）会被遵守。详见 `docs/PREGEN_CACHE.md`。
