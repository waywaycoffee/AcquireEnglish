# Mia 实时语音试验

在可信的 ECS 环境中从 `tools/digital_human_coach` 启动，使用 Python 3.11 以上版本和 aiohttp。进程从环境读取已有的 `DASHSCOPE_API_KEY` 和百炼工作空间的 `QWEN_REALTIME_URL`。分别将 `QWEN_REALTIME_MODEL` 和 `QWEN_REALTIME_VOICE` 设为 `qwen3.8-omni-flash-realtime` 和 `Jennifer`。分离部署时将 `MIA_TRIAL_PORTRAIT` 指向 Mia 的半身肖像，并将仓库的 `shared` 目录加入 Python 搜索路径。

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
