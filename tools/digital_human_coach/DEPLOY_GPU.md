# 5060 Ti / GPU 工作站部署 LiveKit Agent

## Qwen Audio Realtime 云端语音

仅在 ECS 上运行的 Agent 进程启用云端模式。由 ECS 环境注入对应地域和业务空间的
`DASHSCOPE_API_KEY`，不要将密钥复制到手机或个人工作站。Mia 试用实例的非密钥配置如下。

```dotenv
ORAL_REALTIME_PROVIDER=qwen
QWEN_REALTIME_MODEL=qwen3.8-omni-flash-realtime
QWEN_REALTIME_URL=wss://<业务空间ID>.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime
QWEN_REALTIME_VOICE=<经试听确认的兼容音色ID>
QWEN_OMNI_VAD=semantic_vad
QWEN_OMNI_TRANSCRIBE=1
```

替换两个占位符并重启试用实例。音色按实例配置，未校验其他老师前只接 Mia。
这个入口转发 LiveKit 音频，不上传摄像头画面。手机仍需单独启用实时入口。
在百炼同一连接中打开转写可接收孩子的最终原话。设为 `0` 可关掉转写，
此时依赖原话的字幕和学习记录会缺少孩子这一侧。转写可能有误，不能直接判错。

先用 `semantic_vad` 对照孩子停顿、主动接话、咳嗽和外放回声。若 Yes 和 No 等短答
经常被忽略，可在对照实例试 `semantic_vad_ec`，同时记录误打断率。两种模式均由
百炼判定发言轮次。详见[实时调用指南](https://help.aliyun.com/zh/model-studio/realtime)
和[会话参数](https://help.aliyun.com/zh/model-studio/client-events)。

未指定模型的原 Qwen 配置仍用 `qwen-audio-3.1-realtime-flash` 和 `smart_turn_v2`。
删除 `ORAL_REALTIME_PROVIDER` 并重启可恢复原先使用 Silero VAD 的分段链路。

生产 API 与 oral_coach 已在 ECS：

- API：`https://acquireenglish.curlhairai.com`
- oral_coach：`https://acquireenglish.curlhairai.com/coach`

本机（5060 Ti）跑 **LiveKit Agent worker** + **LiveTalking 数字人**（`:8010`）。  
经 **Tailscale** 穿透：本机 `100.115.252.55`（MagicDNS `5060ti.tailc30b42.ts.net`）。  
ECS oral_coach 的 `LIVETALKING_URL` 应设为 `http://100.115.252.55:8010`（ECS 已在同一 tailnet）。  
App「LiveTalking / 数字人地址」填同一地址；手机也需登录 Tailscale。

## 语音优先上线

先更新 Agent，再分发新版 App。新版 App 等待 Agent 的 `coach.ready`，
旧 Agent 缺少此消息时会回到按住说话。用 `coach.turn` 确认识别已提交，
用 `coach.text` 显示回复。本轮评分和学习记录写入在后台执行。

先在关闭 GPU 数字人、口型和后台生成任务的情况下测实时语音。
用 `nvidia-smi --query-gpu=name,memory.total,memory.used,utilization.gpu --format=csv`
记录实际显存版本、空闲显存和峰值负载。测试单路语音、语音叠加字幕生成、
两路语音三个场景，记录首段音频延迟、响应超时和显存峰值。
语音稳定后才评估本地全双工模型，先以单路测试。播客脚本和检索可独立在
CPU 或云端执行，音频产物按项目规则通过 ECS 提供。

## 1. 拉取仓库

```bash
git clone git@github.com:waywaycoffee/AcquireEnglish.git
# 或 HTTPS: https://github.com/waywaycoffee/AcquireEnglish.git
cd AcquireEnglish/tools/digital_human_coach
./scripts/setup_gpu_agent.sh
```

要求：Python **3.11 或 3.12**（避开 3.14）、能访问外网。默认 LLM 用 **DeepSeek**（不用 OpenAI），**不必先装 CUDA**；以后本地 WhisperX 再开 GPU。

## 2. 填 `.env`

```bash
cp -n .env.example .env
$EDITOR .env
```

必填：

| 变量 | 来源 |
|------|------|
| `LIVEKIT_URL` | LiveKit Cloud → Project → Keys（`wss://…`） |
| `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` | 同上 |
| `DEEPSEEK_API_KEY` | [platform.deepseek.com](https://platform.deepseek.com/api_keys)（默认 LLM，**不用 OpenAI**） |

语音（二选一，都不用 OpenAI）：

| 方案 | 变量 | 说明 |
|------|------|------|
| Edge TTS（默认） | `TTS_PROVIDER=auto` + 本机 `ffmpeg` | 免费；听写 STT 仍建议配 Deepgram |
| Deepgram | `DEEPGRAM_API_KEY` | 注册送额度，STT+TTS 一把钥匙 |

可保持默认：

- `LLM_PROVIDER=deepseek`
- `ORAL_COACH_URL=https://acquireenglish.curlhairai.com/coach`
- `LEARNING_API_URL=https://acquireenglish.curlhairai.com/api/learning`

## 3. 同步 LiveKit 到 API 服务器

在 ECS `/opt/acquireenglish/services/api/.env` 写入**同一套**三件套，然后：

```bash
systemctl restart acquireenglish-api
curl -fsS https://acquireenglish.curlhairai.com/api/livekit/status
# → {"configured":"true"}
```

## 4. 启动 Agent

```bash
./scripts/run_agent.sh
```

保持该进程在线。Cloud 控制台应能看到 worker `acquire-oral-coach`。

### Windows 本机持久化（推荐）

```powershell
# 前台一次启动
powershell -File tools/digital_human_coach/scripts/run_agent.ps1

# 注册登录/开机自启 + 崩溃自动重启（计划任务）
powershell -ExecutionPolicy Bypass -File tools/digital_human_coach/scripts/install_agent_autostart.ps1
Start-ScheduledTask -TaskName AcquireEnglish-LiveKit-Agent
```

### Linux systemd（可选）

仓库提供 `deploy/acquireenglish-livekit-agent.service`（工作目录 `/opt/acquireenglish/tools/digital_human_coach`）。在已有 venv + `.env` 的机器上：

```bash
sudo cp deploy/acquireenglish-livekit-agent.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now acquireenglish-livekit-agent
```

## 5. App（数字人画面 = LiveTalking，不是 LiveKit 视频）

1. 登录生产账号；手机加入 **同一 Tailscale**  
2. 设置 → LiveTalking / 数字人地址 = `http://5060ti.tailc30b42.ts.net:8010`（或 IP `100.115.252.55`）  
3. 口语陪练管线地址保持 `https://acquireenglish.curlhairai.com/coach`  
4. GPU 箱先跑 LiveTalking（`tools/livetalking/run_livetalking.ps1`）  
5. 陪练 Tab → **连接数字人** → 应出现外教画面；说话回合走口型播报  

详见 `tools/livetalking/APP_CONNECT.md`。LiveKit Agent 负责全双工语音评分，与画面是两条链路。

## 架构速记

```
App ──JWT──▶ API /api/livekit/token
App ──wss──▶ LiveKit Cloud
Agent(本机) ──同房间── VAD / LLM / TTS
         └──HTTP──▶ /coach（发音）+ /api/learning
```

## 可选：本机 oral_coach + GPU ASR

仅当你要本机 WhisperX 时：

```bash
cd ../oral_coach
./bootstrap.sh
# .env: ASR_PROVIDER=whisperx  WHISPERX_MODEL=small.en
./run_server.sh
# 再把 Agent .env 的 ORAL_COACH_URL 改成 http://127.0.0.1:8770
```
