# 数字人用量与费用

管理员登录[后台](https://acquireenglish.curlhairai.com/admin/)，在「Token / 损益 → 数字人费用」选择日期或近 7、30、90 天。下载的明细可以离线打开，支持按老师、来源、模型和匿名课次查看，也能按当前筛选导出 CSV。离线文件包含下载范围内的全部脱敏记录，界面筛选只改变显示。大于五万条时缩小日期范围或在服务器上用命令行导出。

## 三种数据分开核对

- 用量来自服务商的调用回执。普通口语、话题生成、部分朗读、语音识别、绘本伴读和可选的 Qwen 实时会话分别计数。带有同一模型和请求 ID 的重复回执仅记一次。没有 ID 时按收到的回执计数。中断的实时回复仍会计入已返回的用量。没有最终事件的断线调用可能缺失。未启用的服务不会产生记录。
- 目录价估算按每次调用的模型和费率分别保存，单位为十亿分之一元。音频 Token 是总 Token 的子集。DeepSeek 缓存命中是输入量的子集。历史多轮输入以每轮回执为准。ASR 秒数和 TTS 字符不会换算成 Token。没有平台时长而能推断音频时长时，标记本地估算。没有价格、缺分项或缺回执的记录需要核对，合计仅加已计价项目。判停到首音指服务端收到判停事件至收到首段音频的间隔，不含设备采集与播放。
- 实扣金额来自已结算且确认属于数字人业务的日账单。免费额度、折扣、抵扣、退款和缺失回执都可能导致两列不同。不能将估算与实扣相加，也不要和后台全平台损益重复汇总。老师或课程的估算仅覆盖可关联的调用。单独朗读、未提供老师 ID 的服务等会归入未标注项。实扣不按孩子或老师拆分。

## 导入实扣

在服务商处按数字人专用业务空间或专用 API Key ID 筛选，剔除其他业务和未结算金额。将每个北京时间日期、平台、模型的全部收费项合成一行，使用人民币，最多 9 位小数。模型名和平台名照抄用量表，例如 `dashscope`、`deepseek`。若同账号混用且无法区分，请保留待核对。参见[百炼账单管理](https://help.aliyun.com/zh/model-studio/bill-query-and-cost-management)。

用页面的「实扣模板」或 [CSV 模板](bills-template.csv)，按 `day,provider,model,paid_cny` 四列填入日期（YYYY-MM-DD）、平台代号、模型名和实扣人民币金额。保存为 UTF-8 CSV，在「导入实扣」选择文件并确认。不要上传账号、密钥或完整平台明细。重复导入同一日汇总不会叠加。一个文件包含重复键、格式异常或与已有记录冲突时会整批取消。零表示已核实的零扣费。确需更正时先备份，再在服务器用命令行加 `--replace`。

## 服务与数据

三端需使用同一台主机的持久存储。同一系统账号默认写入 `~/.local/state/acquireenglish/coach-costs.sqlite3`。跨系统账号可用 `AE_COACH_COST_DB` 指定双方有权限的私有路径，设为 `off` 可停用采集。不同主机的账本需分别导出，勿把 SQLite 放在网络共享盘并发写入。部署 API 时同步 shared 和 tools/coach_costs。单独部署 LiveKit worker 时也需同步仓库 shared/digital_human_usage.py，建议在 ECS 运行。实时教师可用 `QWEN_REALTIME_TEACHER=mia` 明确实例所属老师。

按终端回执记账，不存原始对话、音频、画面、账号、密钥或房间名。标识符仅保留摘要。入账失败不会重试付费请求。应监控日志中的 `Coach usage write failed`。新账本不回填历史数据，不改原会员余额和课时。报表接口仅允许管理员访问。

```sh
python3 tools/coach_costs/coach_costs.py --days 30 --out ~/coach-costs.html
python3 tools/coach_costs/coach_costs.py --day 2026-12-16 --bills ~/confirmed-daily.csv --out ~/coach-costs.html
python3 -B -m unittest tools.coach_costs.test_meter tools.coach_costs.test_report
```

## 价格依据

费率快照为 2026-12-16，默认按百炼北京区。可设置 `AE_COACH_COST_REGION=ap-southeast-1`，实时入口按业务空间地址选区。DeepSeek 按北京时间工作日峰谷时段估算，`AE_COACH_HOLIDAYS` 可按逗号分隔列出法定节假日日期。旧模型别名、第三方代理、Deepgram 等没有可靠费率的情况不套用其他模型单价。模型升级时应核对[百炼价格](https://help.aliyun.com/zh/model-studio/model-pricing)、[实时输入与输出计费](https://help.aliyun.com/zh/model-studio/realtime)和 [DeepSeek 价格](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)，更新 shared/digital_human_usage.py 中的费率和版本。历史估算保持写入时的价格。
