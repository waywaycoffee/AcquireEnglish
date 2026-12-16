# 绘本伴读用量

## 一堂课会调用哪些服务

- 普通预览不调用识图。正式进入伴读时，App 可以只读查询服务器已备好的看图教案。预览阶段不合成新页的开场白。正式进入一页时仍可能需要合成老师的开场白。
- 点击「看图聊」、询问当前画面、主动进入无可用文字的单页伴读时，App 才请求分析。服务端先复用缓存，缺少可用结果时受下方云端识图预算限制。线上识图按图片内容、提示词版本和模型共享结果，一次分析覆盖同一张图的左右两面。
- 课程进度、选择题、常见求助和跨书复习计划由 App 处理。需要开放回答时，当前绘本短答配置使用一次 DeepSeek 请求，保留最近 8 条以内、总共最多 1,200 字符的历史，当前材料和当前发言单独传入。服务端生成限 160 个输出 token 和 7 秒，超时不自动改调第二个模型。此规则只用于已配置 deepseek-chat 的 tapbook 短答。
- 语音合成按老师、音色、语言、文本区分音频。相同请求在同一个语音服务进程中共享进行中的合成，成功后复用文件。识别孩子的录音仍会产生独立的语音识别用量。

## RAZ 整本教案

在 ECS 的 `services/api` 目录使用现有虚拟环境。先处理可读取的正文，再按需要选书补 OCR。新到书或修订书在导入流程完成后重复运行发布命令，已命中的教案会跳过。

```bash
.venv/bin/python -B -m app.services.tapbook_course --report /tmp/raz-preview.jsonl
nice -n 17 .venv/bin/python -B -m app.services.tapbook_course --publish --report /tmp/raz-course.jsonl
OMP_THREAD_LIMIT=1 nice -n 17 .venv/bin/python -B -m app.services.tapbook_course \
  --ocr --publish --book raz-f-a-clown-face --book raz-k-barack-obama \
  --report /tmp/raz-ocr.jsonl
```

- 不带 `--publish` 只预览，指定 `--ocr` 仍会读取本地或 OSS 图片并缓存识别结果。整本编课只使用文本规则，补字使用本地 Tesseract 英语包，无模型 token 支出。OSS 读取、CPU、课堂对话和语音各自计费。对大批缺字的书建议分批传入 `--book`。
- `--root` 可指定独立演练目录。线上从 `{media_cache_dir}/.tapbook-courses` 读取原子写入的结果。正文、级别、页序、图片路径、源文件版本和规则版本参与缓存键。校验失败或缓存不存在时不下发 `prepared_course`。目录、原书、朗读时间轴和学生数据均不改写。
- 报告中的 `needs_text` 表示可靠正文不足，可离线补字。`needs_review` 表示无法提取至少两个独立教学页。`misaligned` 表示证据与页码不符。检查异常书后可用 `--force` 强制重编。变更课程规则时递增 `tapbook_course._REVISION`，变更 OCR 算法时同时递增 `tapbook_course_ocr._VERSION`。
- 详情接口随书下发已备课程，书架接口不附带课件。学生打开书不触发服务器识图或编课。数据形态和课程实例见[整本课程说明](product/raz-companion-playbook.md)。

## 分级看图教案

已通过复核的画面描述可离线生成教案。程序从描述中提取有明确依据的颜色、物品、数量、动作或位置，按同一事实准备三档英语提问、提示、二选一、示范句、完整句练习、知识拓展和开放追问。无法建立明确对应关系时跳过该题。部分描述可能漏掉画面细节，自动筛选仍不能保证识图完全准确。

| 绘本级别 | 默认档位 | 练习重点 |
|---|---|---|
| RAZ AA–D | starter | 指认画面、回答单词、补全短句 |
| RAZ E–J | builder | 使用完整句，理解句子里的词序 |
| RAZ K 及以上 | explorer | 解释、比较、联想与迁移 |

手机根据绘本级别和近期求助记录选档。频繁需要提示时降低一档。双页有多道合适题目时优先复习已到期的目标词。只记录目标词和学习表现，不把原始发言写入这份学习记忆。明确答错、提示后完成和独立答对分开记录，同一课的同一练习重试不重复记账。

- 在「整本伴读」的新故事场景中，最多穿插一次「看图热身」。先用简短回答描述画面，再尝试说完整句。结束后回到原来的故事问题，也可以随时点「回到故事」。热身不会替孩子完成主课问题或计入小测分数。
- 「和外教一起读」可以直接用本页教案开场。「看图聊」支持切换画面左右两侧。孩子讲自己生活中的事情、插问词义或给出暂时无法核对的回答时，转到开放对话，避免按图判错。
- 自动查询使用经过身份验证的 `POST /api/reading/tapbooks/{book_id}/prepared`，只传从 0 起算的 `page_index`。没有缓存时不会调用识图或文字模型来生成教案。进入有文字的页面最多等 350 毫秒，超时后走正文，迟到的结果只供后续使用。语音转写和老师朗读仍走原有服务。
- 服务器按已验证的观察内容、左右位置、识图版本和教案版本保存教案。新增插图会随离线识图任务准备。若更新教案规则，需要递增 `tapbook_lesson.VERSION` 并重新处理已有观察。补教案只读既有文字缓存，不会触发显卡推理或云识图。

在 ECS 的 `services/api` 目录补齐已有缓存，可使用下面的低优先级命令。若内存或磁盘压力较高，程序会以 75 退出，稍后重复执行即可跳过已完成的内容。创建 `{media_cache_dir}/.tapbook-vision/lessons.pause` 可以暂停本次补齐。

```bash
systemd-run --wait --pipe --collect --working-directory="$PWD" \
  --property=Nice=18 --property=IOSchedulingClass=idle --property=CPUQuota=22% \
  --property=MemoryHigh=224M --property=MemoryMax=280M \
  "$PWD/.venv/bin/python" -B -u -m app.services.tapbook_prepared --backfill
```

输出中的 `checked` 统计检查的缓存文件，`created` 统计新建的画面练习组，`reused` 统计可复用的练习组，`unsupported` 表示缺少明确证据。双页可能生成两组练习，同一组内容可以跨书复用。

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
