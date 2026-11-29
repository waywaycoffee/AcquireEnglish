# 句子点读（nce-flow / EchoFlow 内核）

与 [TapBook 绘本点读](../tools/reading/TAPBOOK.md) **并存、勿混模块**：

| | **nce-player** | **tapbook** |
|--|----------------|-------------|
| 内容 | 课文 / 短文句子 | PDF 绘本页 |
| 点读单位 | 句子（文本列表） | 词框（画布坐标） |
| 实现 | H5 WebView + JS Bridge | 原生 Flutter 阅读器 |
| API | `/api/reading/nce-player/*` | `/api/reading/tapbooks/*` |

上游：[`tools/nce_flow/UPSTREAM.md`](../tools/nce_flow/UPSTREAM.md)（MIT EchoFlow）。  
可嵌入播放器权威源：[`tools/nce_flow/player/`](../tools/nce_flow/player/) → 同步到 `apps/mobile/assets/webview/nce_player/`（仅 HTML/CSS/JS，**无音视频**）。

---

## Manifest schema（`schemaVersion: 1`）

```json
{
  "schemaVersion": 1,
  "lessonId": "demo-nce-hello",
  "title": "Demo · Hello sentences",
  "subtitle": "可选副标题",
  "mode": "segments",
  "audioUrl": "",
  "langMode": "bi",
  "initialIndex": 0,
  "highlightWords": ["morning"],
  "sentences": [
    {
      "id": "0",
      "en": "Good morning.",
      "cn": "早上好。",
      "start": 0,
      "end": 1.2,
      "audioUrl": "https://oss.example/media/reading/tts/….mp3"
    }
  ]
}
```

### 字段

| 字段 | 说明 |
|------|------|
| `mode` | `timeline`：整课一个 `audioUrl`，句用 `start`/`end`（秒）；`segments`：每句自有 `audioUrl`（TTS pack） |
| `audioUrl` | timeline 模式必填；须为 OSS/`MEDIA_PUBLIC_BASE` 可访问 URL，**不进 git/APK** |
| `sentences[].en` / `cn` | 英文 / 中文 |
| `sentences[].start` / `end` | timeline 时间轴；segments 可填 0 |
| `sentences[].audioUrl` | segments 分句音频 |
| `highlightWords` | App 注入词库高亮（Bridge / applyConfig） |

### TTS pack → nce

`GET /api/reading/speech/pack?doc_id=&voice=&page_index=` 的 `sentences[{text,audio_url,ready}]`  
由 `GET /api/reading/nce-player/manifest` 适配为 `mode=segments`。

若 pack 尚未就绪：先走现有 `/api/reading/speech/pregen`，再取 manifest。

---

## API

| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/api/reading/nce-player/demo` | 演示课 manifest（可匿名，便于冒烟） |
| GET | `/api/reading/nce-player/manifest?doc_id=&voice=&page_index=` | 登录；从 TTS pack 生成 |
| GET | `/api/reading/nce-player/static/{path}` | 托管 player 静态文件（浏览器调试） |

### Demo 音频（勿进 APK）

仓库内 `demo-lesson.json` **不写死** OSS URL（签名链会过期）。ECS 在响应时按序解析：

1. `sentences[].audioRel` 或约定路径 `reading/nce-demo/{lessonId}/{id}.mp3`
2. 否则按句文 + `voice=longanfengyue` 查 reading TTS 内容寻址缓存 `reading/tts/…`

本机（5060 Ti）生成并上传：

```powershell
D:\AcquireEnglish\tools\qwen3_tts\.venv\Scripts\python.exe `
  tools\nce_flow\generate_demo_audio.py
```

需要 SSH `acquireenglish` 与 ECS 上已配置的 `OSS_*`。上传后 `/api/reading/nce-player/demo` 的 `audioReadyCount` 应为句数，`audioSource=oss`。

无媒体时：`audioUrl` 仍为空，H5 回退 Web Speech；App 会提示一次「系统朗读」。

---

## JS Bridge

### H5 → App（`AcquireNceHost.postMessage`）

JSON：`{ "type": "...", ... }`

| type | 含义 |
|------|------|
| `ready` | 播放器就绪 |
| `progress` | 进度 / 模式变化 |
| `sentenceComplete` | 一句播完 |
| `lessonComplete` | 全文播完 |
| `requestShadow` | 请求跟读（App 调现有录音/ASR） |
| `favorite` | 收藏（预留） |
| `error` | 错误 |

### App → H5（`window.AcquireNcePlayer`）

| 方法 | 含义 |
|------|------|
| `applyConfig({ theme, langMode, rate, loopSingle, highlightWords, vocabWords, initialIndex, manifest })` | 注入配置 |
| `loadManifest(obj)` | 加载课文 |
| `seekTo(i)` / `play()` / `pause()` | 控制 |
| `getState()` | 当前状态 |

---

## 静态托管 / 本地调试

### 本地

```powershell
cd D:\AcquireEnglish\tools\nce_flow\player
python -m http.server 8765
# http://127.0.0.1:8765/?demo=1
```

App 默认 `loadFlutterAsset('assets/webview/nce_player/index.html')`。

### OSS 静态站（可选）

将 `tools/nce_flow/player/**` 上传到例如：

`oss://{bucket}/{oss_key_prefix}/misc/nce-player/`

WebView 也可加载 `OSS_PUBLIC_BASE/.../nce-player/index.html?manifest=<urlencoded api url>`。  
**禁止**把 mp3/mp4 放进该目录的 git/APK 副本。

同步 assets：

```powershell
powershell -File tools\nce_flow\sync_to_assets.ps1
```

---

## App 入口

- 路由：`/reading/nce-player`
- 阅读书架「更多」→ **句子点读**
- 跟读：H5 `requestShadow` → Flutter `showPronunciationAssessmentDialog`（现有腾讯 SOE / 本机 ASR 链路，密钥在 ECS）
