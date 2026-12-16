# RX 7900 XTX 单句库字幕实机测试

2026-12-17，Windows 实机。RX 7900 XTX 24 GB，Windows 显卡驱动 32.0.32029.2010，Vulkan 驱动报告 26.11.2。whisper.cpp 日志确认每个工作进程都选择了 Radeon 的 Vulkan0 后端。

## 样本与计时

从《英语核心口语句型9000句》（`oral_core_9000`，`BV1CS4y1v7sQ`）前 10 课各截一段，共 279.4 秒。逐段来源与时间窗见 [样本指标](subtitle-7900xtx-samples.csv)。对照使用同课现有英文 SRT，共 706 个英文词。已有字幕来自库内，未逐字人工校订，词错误率表示与该参考字幕的差异。

每路使用独立的常驻本地推理进程。表中的批耗时包含请求、解码与写出，剔除下载、抽音和模型启动。显存峰值使用 Windows GPU Adapter Memory 的 DedicatedUsage，包含桌面与其他进程的显存。

| 模型 | 并发 | 成功数 | 批耗时 | 对参考词错误率 |
| --- | ---: | ---: | ---: | ---: |
| Base.en | 1 | 10/10 | 1.65 秒 | 4.67% |
| Base.en | 2 | 10/10 | 0.76 秒 | 4.67% |
| Base.en | 4 | 10/10 | 0.50 秒 | 4.67% |
| Base.en | 8 | 10/10 | 0.38 秒 | 4.67% |
| Base.en，10 段连续重复 100 轮 | 8 | 1000/1000 | 34.95 秒 | 4.67% |
| Large-v3-turbo Q5_0 | 1 | 10/10 | 2.29 秒 | 51.42% |
| Large-v3-turbo Q5_0 | 4 | 10/10 | 0.91 秒 | 51.42% |
| Large-v3-turbo Q5_0 | 8 | 10/10 | 0.89 秒 | 51.42% |
| Large-v3-turbo Q5_0，10 段重复 3 次 | 12 | 30/30 | 3.46 秒 | 51.42% |

Base.en 共 33 次词编辑。以 SRT 句段内的线性估算词时间对齐，8 路 Base.en 每段匹配词绝对偏差中位数的中位数为 0.37 秒。该指标是自动对照值，未替代逐句音频边界复核。所有批次输出的 SRT 均未发现时间段重叠或结束时间早于开始时间。

Base.en 测试期间显存峰值 6.67 GiB，Turbo 测试期间为 14.38 GiB。8 路 Base.en 的千次连续测试耗时约 35 秒，还需要完整课程队列的长时稳定性验证。此次样本优先采用 8 路 Base.en，Turbo 的更高显存占用伴随更慢的吞吐和更大的字幕差异。24 GB 容量尚未压满，正式字幕尚未覆盖或发布。

## 复跑

使用 [Windows Vulkan 试用构建 v1.8.6](https://github.com/p3k22/whisper-vulkan-win-x64/releases/tag/v1.8.6-vulkan)，归档 SHA-256 为 `b8209762a460ff3485d301624f0b8b554962498e55fa10669c0dc2c30afec178`。模型文件来自 [whisper.cpp 模型仓库](https://huggingface.co/ggerganov/whisper.cpp)。按样本表截取音轨，转换为 16 kHz 单声道 PCM WAV。用以下命令验证一路，增加并发时为各进程分配独立回环端口，每个端口同时处理一个请求。

```powershell
.\whisper-server.exe -m ggml-base.en.bin --host 127.0.0.1 --port 18200 -t 4 -l en
```

```powershell
curl.exe -fSs -F "file=@01.wav" -F "response_format=srt" -F "temperature=0" -F "temperature_inc=0" http://127.0.0.1:18200/inference -o 01.srt
```
