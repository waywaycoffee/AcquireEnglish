# NCE / EchoFlow 句子点读内核（AcquireEnglish）

与 **TapBook PDF 绘本点读** 并存：

| | nce-flow 内核 | tapbook |
|--|---------------|---------|
| 场景 | 课文 / 短文 / 听力稿 | PDF 绘本 |
| 交互 | 句子列表 + 时间轴/分句音频 | 页面图 + 词框热点 |
| App 入口 | 阅读 → 更多 → **句子点读** | 阅读 → 更多 → **互动点读绘本** |
| 媒体 | OSS / API URL | OSS / API URL |

## 目录

```text
tools/nce_flow/
  UPSTREAM.md          # 上游 clone 说明
  player/              # 可嵌入 H5（权威源）
    index.html
    player.css
    player.js
    bridge.js
    samples/demo-lesson.json
  sync_to_assets.ps1   # 同步到 Flutter assets
apps/mobile/assets/webview/nce_player/   # APK 内嵌 HTML/JS（无音视频）
docs/NCE_PLAYER.md     # manifest / Bridge / OSS 托管
```

## 本地预览

```powershell
cd D:\AcquireEnglish\tools\nce_flow\player
python -m http.server 8765
# 浏览器打开 http://127.0.0.1:8765/?demo=1
```

同步到 App assets：

```powershell
powershell -File tools\nce_flow\sync_to_assets.ps1
```

## API（ECS）

- `GET /api/reading/nce-player/demo` — 演示 manifest（运行时填充 OSS `audioUrl`）
- `GET /api/reading/nce-player/manifest?doc_id=&voice=&page_index=` — 从 TTS pack 适配
- 静态：`GET /api/reading/nce-player/static/...`（可选浏览器调试）

### Demo 音频上传（本机 GPU）

```powershell
D:\AcquireEnglish\tools\qwen3_tts\.venv\Scripts\python.exe `
  tools\nce_flow\generate_demo_audio.py
```

写入 `media/reading/nce-demo/demo-nce-hello/*.mp3` + TTS 内容寻址缓存（经 ECS OSS）。**禁止**把 mp3 放进 `apps/mobile/assets`。

详见 [`docs/NCE_PLAYER.md`](../../docs/NCE_PLAYER.md)。
