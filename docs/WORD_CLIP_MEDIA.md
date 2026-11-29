# 单词卡影视语境片段 · 媒体上传

App **禁止**把教学短片打进 APK。片段二进制只放 OSS / ECS `media_cache`，检索接口返回可播放 `video_url`。

## 对象键约定

| 用途 | 相对路径（相对 `media_cache_dir`） | OSS key（默认前缀 `media`） |
|---|---|---|
| MVP 占位样例 | `misc/word_clips/mvp_sample.mp4` | `media/misc/word_clips/mvp_sample.mp4` |
| 正式教学短片 | `misc/word_clips/{video_id}.mp4` | `media/misc/word_clips/{video_id}.mp4` |

命名空间走 `misc`（已在 `content_media.ALLOWED_NAMESPACES`）。SQLite 索引 `media/word_clips/index.sqlite3` 只留 ECS，不上 OSS。

种子 `video_url` 存**相对路径**（或空）；`search_clip` 运行时经 `content_media.public_url` / OSS 签名拼绝对 URL。

## 当前 MVP

仓库探测结果（2026-03）：OSS / ECS 上**没有**既有 `teach_*` 教学片；`course/` 仅有字幕 SRT，`foundation/` 无 mp4。

因此种子暂指向占位样例 `misc/word_clips/mvp_sample.mp4`（约 12s 静音纯色），保证播放器可流式打开。正式素材到位后按下方步骤替换。

## 上传正式短片并改种子

1. 准备 5–30s H.264/AAC `.mp4`（勿放进 `apps/mobile/assets`）。
2. 上传到 OSS（在 API 机，已配置 `OSS_*`）：

```bash
cd /opt/acquireenglish/services/api
.venv/bin/python - <<'PY'
from pathlib import Path
from app.services import oss_storage, content_media

rel = "misc/word_clips/teach_apple_01.mp4"
local = Path("/tmp/teach_apple_01.mp4")
# 可选：保留 ECS 缓存供 /media/ 回退
cache = content_media.media_cache_root() / rel
cache.parent.mkdir(parents=True, exist_ok=True)
cache.write_bytes(local.read_bytes())
key = oss_storage.put_file(rel, local, content_type="video/mp4")
print("oss_key", key)
print("url", oss_storage.public_url_for_relative(rel))
PY
```

或走已有上传 API（登录后）：

```bash
curl -X POST "$API/api/content/media/upload" \
  -H "Authorization: Bearer $TOKEN" \
  -F namespace=misc \
  -F book_id=word_clips \
  -F key=teach_apple_01 \
  -F "file=@/path/to/teach_apple_01.mp4;type=video/mp4"
```

3. 改 `services/api/app/services/word_clip_store.py` 里对应种子的 `video_url` 为相对路径，例如：

```python
"video_url": "misc/word_clips/teach_apple_01.mp4",
"start_ts": 5.0,
"end_ts": 11.0,
```

`_upsert_seeds` 会在下次检索时刷新索引行（无需删库）。

4. 重启 API 并抽查：

```bash
systemctl restart acquireenglish-api
curl -sS 'http://127.0.0.1:5200/api/words/clips/search?word=apple' | jq '.clip.video_url'
```

期望：`video_url` 非空且可 Range 播放；客户端空 URL 时走静态字幕降级（不转圈卡死、不计入 FSRS）。

## 空 URL 降级

种子或检索结果 `video_url` 为空时，Flutter 直接展示静态语境面板（`videocam_off` + 说明文案），不创建 `media_kit` 播放器、无悬空 spinner。
