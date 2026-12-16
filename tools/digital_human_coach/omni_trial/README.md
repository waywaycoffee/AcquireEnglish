# Mia 实时语音试验

在可信的 ECS 环境中从 `tools/digital_human_coach` 启动，使用 Python 3.11 以上版本和 aiohttp。进程从环境读取已有的 `DASHSCOPE_API_KEY` 和百炼工作空间的 `QWEN_REALTIME_URL`。分别将 `QWEN_REALTIME_MODEL` 和 `QWEN_REALTIME_VOICE` 设为 `qwen3.8-omni-flash-realtime` 和 `Jennifer`。将仓库的 `shared` 目录加入 Python 搜索路径，方便记录云端用量。

## Android 手机实时通话

在 ECS 设置单个获准体验的账户 ID `MIA_TRIAL_USER_ID`，以单进程方式运行 `python -m omni_trial.mobile`。仅在 App 对应的 HTTPS 站点引入 `mobile.nginx.conf`，后端监听 `127.0.0.1:18780`，通过本机 API 的 `/api/auth/me` 验证登录身份。手机只发送 App 的登录凭据。请勿把模型密钥放到客户端。一个进程只允许同时一通，每通最多 5 分钟，累计最多 30 分钟。这个限制随进程重启重置，试用结束应停服务并撤下对应代理。

按项目规则使用正式签名的 arm64 体验包。

```sh
EXTRA_ARGS="--dart-define=APP_UPDATE_OFF=true --dart-define=MIA_PHONE_TRIAL=true" bash scripts/dev/apk_build_queue.sh
```

### 咖啡店点单对照

更新 ECS 试用服务后，用启用了 `MIA_PHONE_TRIAL` 的 Android 包打开「说说 → 咖啡店点单」。同一位体验者分别关闭和打开「耐心等我说完」，交替先后顺序。两次都用同一份点单任务，找词时停一下，并在店员说话时插话一次。记录店员抢话次数、插话后停声耗时、提示次数，以及是否完成点单并在第二轮独立说出订单。两次通话各最多 90 秒。

在小米手机打开「说说 → Mia 实时通话」。进入页面时不开麦，点「接通 Mia」开始通话。普通模式用语义断句，打开「耐心等我说完」后允许更长停顿。该入口只用于试用，不改变普通伴读的音色或课程。

1. 确认 Mia 先用英文问好。开场需先发送一条请求问候的文本再发 `response.create`，单发后者会被模型拒绝。手机扬声器有声音时，嘴型随实际播放进度变化。
2. 自然接话，中间停一秒再说完。检查麦克风音量、听说状态和双方字幕。字幕用于核对，不触发第二次回复。
3. 在 Mia 回答中途直接换话题，检查旧声音立即停止，下一轮有回复。静音时应停止上传。挂断或切到后台后检查录音释放，再拨后应能听到新的问候。
4. 代理只输出数字计数和错误类别，不输出通话内容。用量库的 `first_audio_ms` 从云端语音结束事件算到第一段云端音频，不含等待断句和手机播放时间。缺失的用量应保留为未知。

## 浏览器独立试验

分离部署浏览器页面时将 `MIA_TRIAL_PORTRAIT` 指向 Mia 的半身肖像。

```sh
python -m unittest omni_trial.test_server learning.tests.test_qwen_omni_session
python -m omni_trial.server
```

服务仅监听 ECS 回环地址，浏览器通过私有隧道访问。在有权限的电脑上运行以下命令，其中 `my-ecs` 为已配置的 SSH 别名。

```sh
ssh -NT -o ExitOnForwardFailure=yes -L 127.0.0.1:18778:127.0.0.1:18778 my-ecs
```

在浏览器直接打开 `http://127.0.0.1:18778/`。点击接通并允许麦克风后，先说一句英文。试验使用静态肖像和云端音色，不开启摄像头。普通模式使用默认语义断句，勾选「耐心等我说完」后改用 `semantic_vad_ec`，静音等待时间为 2100 毫秒。切到后台或挂断会停止麦克风。试验页不保存录音和字幕，云端用量写入已有的计费记录。

每次最多 5 分钟，一次只接通一位，单个服务进程累计最多 15 分钟。服务只适用于可信主机。试验结束后停止隧道和服务，避免将回环端口映射到公网。该试验独立于 App 的默认伴读与生产音色。
