# 绘本伴读用量

## 一堂课会调用哪些服务

- 打开有文字的绘本、预览和翻页时，App 只查询本地已有的看图结果。预览阶段不合成新页的开场白。正式进入一页时仍可能需要合成老师的开场白。
- 点击「看图聊」、询问当前画面、主动进入无可用文字的单页伴读时，App 才请求分析。服务端先复用缓存，缺少可用结果时受下方云端识图预算限制。线上识图按图片内容、提示词版本和模型共享结果，一次分析覆盖同一张图的左右两面。
- 课程进度、选择题、常见求助和跨书复习计划由 App 处理。需要开放回答时，当前绘本短答配置使用一次 DeepSeek 请求，保留最近 8 条以内、总共最多 1,200 字符的历史，当前材料和当前发言单独传入。服务端生成限 160 个输出 token 和 7 秒，超时不自动改调第二个模型。此规则只用于已配置 deepseek-chat 的 tapbook 短答。
- 语音合成按老师、音色、语言、文本区分音频。相同请求在同一个语音服务进程中共享进行中的合成，成功后复用文件。识别孩子的录音仍会产生独立的语音识别用量。

## 用自己的显卡提前识图

RAZ 批处理与线上课堂共用一份图片缓存。后台只通过已验证主机密钥的 SSH 会话向私有显卡主机发送缩略图、任务编号和固定提示词。Windows 上的 llama-server 仅监听本机，处理图片不需要云模型密钥。批量推理会消耗自己的显卡、电力、磁盘和内网流量。

- 服务器按原图内容去重，优先复用已成功的线上结果，其次读取当前版本的离线结果。相同插图可跨书、跨老师、跨账号复用。替换原图后会按新内容重新识别。离线模型名称会记录在结果里，升级离线模型不会替换已通过的旧结果。
- 空白页、明显稀疏的笔记页会跳过。清晰的双页按左右分别观察。候选内容经过字段检查、置信度门槛和同一模型的第二次看图复核。自动检查仍有可能出错。保存前再核对书页和原图，避免处理期间换图导致串页。
- 批处理从不调用云端识图。线上命中离线缓存时不预留识图额度。后台没找到可靠证据时不会把猜测交给老师，课堂发起看图请求若仍无缓存，可在每日限额内调用线上模型。要完全关闭新增云端识图花费，可将下文任一看图额度设为 0。语音和自由对话单独计量。

### 执行和检查

在已配置项目 SSH 别名的 Mac 上双击 [查看进度](../tools/reading/tapbook_vision_status.command)。目录位置包括重复图片和无可用画面的页。入库量只统计通过复核的不同图片。

服务器使用 `services/api` 的 Python 环境。显卡主机将 [本地推理脚本](../tools/reading/tapbook_gguf_worker.py)、`runner/llama-server.exe` 及 [Qwen3-VL-4B-Instruct-GGUF](https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF) 的 Q8_0 权重、F16 投影文件放在 `tapbook_precompute.py` 里配置的工作目录。启动时至少需要 7900 MiB 空闲显存，处理时低于 2000 MiB 会让出显卡。等待新任务超过 6 分钟自动退出。

以下是开发调试用的命令，在服务器的 `services/api` 目录运行。只查看范围时不要加 `--run`。预览会使用显卡，预览和正式批处理共用排他锁。

```bash
.venv/bin/python -m app.services.tapbook_precompute --prefix raz-
.venv/bin/python -m app.services.tapbook_precompute --book raz-aa-the-subway --page 4 --preview
.venv/bin/python -m app.services.tapbook_precompute --book raz-aa-the-subway --page 4 --retry-rejected --run
```

`--page` 从 0 开始，4 对应第 5 张图片。`--limit 0` 处理本次启动时的整个选定目录。新增绘本后重跑相同命令可补齐新图。默认只处理 RAZ。格式异常和没有足够依据的图片在相同任务版本下不会重复推理，指定 `--retry-rejected` 可复查。通信失败的图片会留待下一次重试。

正式服务器优先通过以下命令启动一次全量任务。先核对绘本所在磁盘，当前为 `/dev/vda3`。内存不足、磁盘等待过高或无法读取主机压力指标时，监控脚本只停止本次识图进程，交给 systemd 延后重试。任务不改动其他服务的内存或调度配置。

```bash
cd /opt/acquireenglish/services/api
systemd-run --unit=ae-tapbook-raz-vl --working-directory="$PWD" \
  --property=Nice=18 --property=IOSchedulingClass=idle --property=IOWeight=10 \
  --property='IOReadBandwidthMax=/dev/vda3 6M' --property=OOMScoreAdjust=800 \
  --property=CPUQuota=22% --property=MemoryHigh=256M --property=MemoryMax=320M \
  --property=Restart=on-failure --property=RestartSec=300 \
  --property=StartLimitIntervalSec=1200 --property=StartLimitBurst=6 \
  --property=RestartPreventExitStatus=65 --property=RuntimeMaxSec=172800 \
  "$PWD/.venv/bin/python" -u scripts/guard_tapbook_batch.py
```

全量续跑按书页检查上次记录。如果原图、书页索引和绘本目录在处理后均未变化且结果仍然可用，就跳过原图读取。时间戳无法判断、图片更新或离线缓存损坏时重新检查。App 使用缓存时仍按原图哈希匹配。

生产单次任务名为 `ae-tapbook-raz-vl.service`。连接中断时由 systemd 每隔 5 分钟重试，连续 12 张格式异常以状态码 65 停止供检查。可通过 `journalctl -u ae-tapbook-raz-vl -n 20` 查看日志。在 `{media_cache_dir}/.tapbook-vision/` 创建 `precompute.pause` 可让任务处理完当前图片后退出。移除标记并重新启动任务即可续跑。关闭 Mac 不影响任务。重启服务器后需重新启动临时任务。

## 首次看图预算

在 ECS 的 services/api/.env 调整以下配置后重启 acquireenglish-api 即可。默认值按北京时间每天零点重置。

| 配置 | 默认值 | 统计范围 |
|---|---:|---|
| TAPBOOK_VISION_DAILY_PER_USER | 30 | 每个账号发起的新图分析次数 |
| TAPBOOK_VISION_DAILY_TOTAL | 1000 | 共用 API 数据库的所有账号发起的新图分析次数 |

任一配置设为 0 即进入只读缓存模式。达到上限或无法记账时，仍允许复用看图缓存、读正文和自由对话。新图调用前在用量表预留一次，模型超时也占次数，因为供应商可能已经收到请求。网络失败后同图冷却 60 秒，结果未通过可信度或格式筛选时冷却 15 分钟。新图预算不限制文字对话、TTS 或 ASR 的总费用。

## 核对用量

运营账本中 `reading_vision` 对应新图分析尝试，`reading_tutor` 对应获得有效用量数据的绘本短答。可在 PostgreSQL 运行以下查询，按北京时间看近 7 个自然日的汇总。只查询平台服务端写入的记录。

```sql
SELECT (created_at AT TIME ZONE 'Asia/Shanghai')::date AS day_cn,
       module, model, count(*) AS events,
       count(*) FILTER (WHERE note = 'reserved' OR note LIKE '%usage_unknown') AS unmeasured,
       sum(prompt_tokens) AS input_tokens, sum(completion_tokens) AS output_tokens
FROM api_usage_events
WHERE module IN ('reading_vision', 'reading_tutor')
  AND client_event_id IS NULL
  AND created_at >= (((now() AT TIME ZONE 'Asia/Shanghai')::date - 6)::timestamp
                     AT TIME ZONE 'Asia/Shanghai')
GROUP BY 1, 2, 3
ORDER BY 1 DESC, 2, 3;
```

`reserved` 表示已预留，尚未回填结果。`usage_unknown` 表示供应商用量缺失。文字模型没有返回有效用量的请求不会进入上面的文字统计。账本中的金额使用项目通用费率估算，有折扣、缓存折价或计量口径差异时以供应商账单为准。

语音服务的 `coach_tts` 日志记录进入合成器的次数、字符数和结果，包含共用该服务的其他功能。命中音频文件和等待另一请求的合成结果不会增加该计数。该计数不含识别用量，不能直接当作伴读专属账单。
