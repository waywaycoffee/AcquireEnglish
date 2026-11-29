# Upstream: EchoFlow (formerly nce-flow)

- Repository: https://github.com/luzhenhua/nce-flow → redirects / mirrors **luzhenhua/echo-flow**
- Online: https://echoflow.zhenhua.lu
- License: MIT（见 `upstream/LICENSE`）

## Clone（本机，勿提交大音频）

上游当前**不内置** NCE1–4 课文/音频，改为用户自带 mp3+lrc（IndexedDB）。仍建议只做浅克隆，且 **不要**把任何上游音频打进 `apps/mobile/assets`。

```powershell
cd D:\AcquireEnglish
git clone --depth 1 https://github.com/luzhenhua/nce-flow.git tools\nce_flow\upstream
# 或：git clone --depth 1 https://github.com/luzhenhua/echo-flow.git tools\nce_flow\upstream
```

`tools/nce_flow/upstream/` 已加入 `.gitignore`。

## 我们抽什么

AcquireEnglish 使用的可嵌入内核在 [`player/`](player/)：

| 能力 | 来源灵感 | 本仓库实现 |
|------|----------|------------|
| 句点击点读 + 高亮跟随 | `assets/lesson.js` | `player/player.js` |
| EN / 英中 / 中 | `nce_lang_mode` | `langSeg` + `mode-*` |
| 倍速 / 单句循环 | lesson dock | dock 控件 |
| 跟读入口 | shadow mode | Bridge `requestShadow` → App ASR |
| 数据 | 本地 LRC+mp3 | **外部 manifest**（API / TTS pack） |

**不要**与 [`tools/tapbook/`](../tapbook/) 混用：tapbook = PDF 画布词框点读；nce = 句子文本时间轴点读。
