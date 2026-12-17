# 爱快英语语料工厂

后台使用独立的 SQLite 数据库，放在 ECS 的 `/opt/acquireenglish/private-corpus-v1`。未开放公网端口，不重启正式 API。Mac 使用已有的 `ecs-ts` SSH 身份访问。模型密钥始终由 ECS 的 `app.services.llm_env` 解析。生产库和待审库分开，工厂不写正式词书、学生记录或 FSRS。

## 工作台

Mac 上双击“启动语料工厂.command”，浏览器会打开仅监听本机的临时工作台。需连接 ECS 专用网络。窗口关闭后可重新启动。不要转发带访问令牌的地址。也可在项目根目录执行 `python3 -m tools.corpus.factory.console`。不联网时打开“首批10个义项.html”查看试产时的只读快照。

1. 在“查找义项”输入英文，根据释义选择义项。已存在的任务会返回原编号，重复点击不会重复生成。
2. 在“生产队列”筛选状态、展开卡片、检查参考答案。付费调用关闭时，排队不会扣费。修订稿需重新复核。审核批准仅允许导出。
3. 在“随文练习”填入有使用权的例句和译文。例句可以写成 `Please [pick] it [up] before lunch.`。无括号时自动扫描连续短语并保留歧义。只生成练习文本，听读题须由播放器另取已授权录音。不要输入学生身份信息。
4. 生成的例句等级为估计。人工重点检查多义、分离式、中文地道程度和年龄适宜性。只能将已通过模型复核且人工批准的 JSON 导出给内审人员。上线仍需另外审核和授权。

## 程序调用

从项目根目录使用 Python 3.11 或更高版本。下列操作不调用付费模型。

```python
from tools.corpus.factory.client import call

hits = call("search", phrase="pick up")
matches = call(
    "analyze", english="We can take turns feeding the cat.", zh="我们可以轮流喂猫。"
)
drills = call(
    "exercises",
    phrase="pick up",
    line="Please [pick] it [up] before lunch.",
    zh="午饭前请把它捡起来。",
)
stats = call("stats")
```

- `search` 支持精准和前缀检索。无释义的本地候选需使用 `define` 提交 phrase、英文 definition，返回稳定义项编号。候选不等于已审核内容。
- `generate` 接受 1 至 100 个 senses 编号，原子入队。根据版本、义项和释义计算任务编号。不会单独产生模型请求。
- `list` 可按 status 筛选，after 为上页末尾 cursor。每页最多 100 个。`get` 与 `history` 接受任务 id。后者仅供后台查阅，可能含未审核的模型原始输出。
- `repair` 接受 id 和完整 lesson，只允许修订异常或已退回的任务。lesson 包含 gloss、pattern、tip、question 以及 8 个带 scene、level、line、zh 的 examples。line 使用英文方括号标记目标，覆盖至少 3 个场景和 2 个等级。
- `decide` 接受 id、decision 和 note。decision 为 approved、rejected 或 rewrite。`export` 按 ids 导出整批已批准数据。附带词源许可说明时请同时保留随附的三份许可文件。

工作台也提供 POST /api，JSON 参数为 op 与上述参数，使用本机临时 Bearer 令牌。内网模块可直接导入 `rpc.dispatch(db, request)`，不允许把写入或管理权限暴露给学生端。只读统计示例：

```sh
echo '{"op":"stats"}' | python3 -m tools.corpus.factory.client
```

## 有限额的自动生产

仅后台操作员在获得新批次授权后才能调用 `tools.corpus.factory.producer.produce(senses, batch=唯一批次名, max_calls=请求上限)`。该函数执行入队、生成、规则检查、独立请求复核、返工、自动停用。默认不运行。接口要求每批显式设置总次数，最多 100 个义项，每个任务最多三轮写作与复核。重新送审使用新的批次名。不要用定时器循环创建新额度。

每次外部调用前先在事务中扣减。超时、格式错误和重写也占次数。次数上限不是金额上限。生成和复核使用同一配置的模型，分别请求。语义、自然度、实用性和教学价值都须达到 90 分，且 safe 为 true、issues 为空。失败可按反馈返工，安全异常或反复失败进入 exception，网络异常进入 deferred，额度耗尽时保留进度。进程锁防止两个收费批次同时运行。中断后下一批在独占锁下恢复阶段，不恢复旧授权。

## 部署和检查

1. 先按上级 chunks/README.md 建立已登记候选。运行 `python3 -m tools.corpus.factory.catalog` 生成 JSONL。只包含候选编号、表达、公开释义、源、频次和同义词集。不得上传第三方参考数据库、私人例句或未经筛选的原文。
2. 将 catalog.jsonl、许可文件、engine.py、rpc.py 和 worker.py 放到独立目录，权限 0700。后台通过 `engine.connect`、`initialize`、`seed` 导入。已有编号不会覆盖。数据库使用 WAL，做一致性备份请使用 SQLite backup API。试产脚本不属于常规部署入口。
3. 使用服务端 Python 环境和已配置的 PYTHONPATH。数据源为 Open English Wordnet 2026（CC BY 4.0，基于 Princeton WordNet）和本项目筛选出的本地候选。词源信息保留在后台，许可见 LICENSE-OEWN.md、WNDB_License.txt 和 wordnet-license.txt。
4. 本地测试运行 `python3 -m unittest tools.corpus.factory.test_engine tools.corpus.factory.test_rpc`，使用临时数据库和模拟提供方，不产生外部费用。

## 费用和内审卡片

打开 budget.html 可离线调整用量假设。费率来自 [DeepSeek 官方定价](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)，2026-12-16 核对。每个义项用量须合计所有轮次。服务端私有目录运行 `python3 report.py` 可查看每批 Flash 实际记录到的 Token 与对应的价格区间。缺少用量或其他模型单独计数，不能将其费用当作零。用量缺少缓存拆分时按未命中估算。以厂商账单为准。历史 trial-20261216 没有 Token 记录。仅工厂将旧 deepseek-chat 映射到 deepseek-flash，关闭思考。未改变正式 API 配置。

在仓库根目录用 `python3 -m tools.corpus.factory.preview /tmp/review.json 任务ID` 生成独立内审快照，可追加更多任务 ID。仅接受已人工批准卡片。每个义项取首条符合移动端约束的校园、家庭或出行连续挖空例句，其他例句保留在工厂。遇到不支持的卡片整批报错。内审包不合并已有线上数据，不能替换正式词书。正式客户端拒绝此包。后续发布前仍需合并全量词书、处理与内置义项的重复并完成模块验收。

## 7900 XTX 本地模式

在 Mac 上双击“启动本地试产.command”，输入可信内网或 Tailscale IPv4，选择 Ollama 已安装的本地模型。留空语块可做 JSON 及显存探测。输入语块后按释义选择，最多 6 次写作与审核调用。不要向公网开放端口。若已有 SSH 转发至远端 Ollama，可使用本机回环地址。模型占用显存不能证明具体显卡型号，双卡主机请在主机确认 GPU。建议先用单个义项校验输出。

程序调用可用 `python3 -m tools.corpus.factory.gpu --host "$GPU_IP" --model "$LOCAL_MODEL" --max-calls 12 "$SENSE_1" "$SENSE_2"`。不传义项只检查连接。每批实际发出请求前另有一次不含语料的本地探测。模型主机只接收提示、候选义项和返工所需草稿。Mac 保持在线，通过 SSH 将结果回传私有 ECS。单并发，模型不可用或未检测到显存时停止，不改用 DeepSeek。中断任务可再次提交相同义项。正式发布仍需单独批准。

## 豆包工作桌面版

Mac 文件交接目录为 `~/Documents/爱快英语语料工厂/豆包工作`。本批为 100 项，每份 10 项。只允许豆包读取生产规范、任务、回执及返工反馈，写入交稿。无需提供云端密钥、学生记录或参考例句。派单由豆包工作会话发起，收件程序不操作桌面、不购买额度、不调用模型。会话停止后，继续同一任务即可。可发送以下指令：

> 只在本地 ~/Documents/爱快英语语料工厂/豆包工作 工作。先读生产规范.md，优先修复返工文件，跳过有回执的编号，按序逐张原创未交任务。每张立刻保存到交稿目录，按编号命名，每批末检查反馈。不调用外部服务，不修改程序、任务、回执或反馈。完成本批后停止。

运行 `python3 -m tools.corpus.factory.doubao --watch` 或双击「启动豆包收件.command」。每 15 秒扫描一次，100 张全部收齐后正常退出。关闭程序可暂停，重新运行会按私有回执续收。双击「豆包试产进度.html」查看已收卡片、译文和挖空练习，刷新更新。自动检查结构、目标短语、难度和场景覆盖、重复及来源标记。独立语义复核、人工批准及上线均另外执行。回执仅表示已进入待审库，交稿文件后续改动不会覆盖已收件。已入库的修改由工厂审核流程处理。

安装时将 engine.py 与 doubao_import.py 同步至 ECS 私有工厂目录。Mac 将 __init__.py、client.py、engine.py、doubao.py、doubao_import.py、doubao_view.py 放在工作台的 程序/factory/，启动脚本放在工作台根目录。首次由操作员调用 `doubao.prepare(rows)`，传入按教学顺序选好的 ECS seed 字典列表（至少 id、phrase、definition、origin）。私有映射与已收件保存在 `~/Library/Application Support/AcquireEnglish/Doubao`，不提供给豆包。换批前须同步归档该目录与工作台下的豆包工作目录，避免编号复用。

定向修订只用于已收、尚未独立审核的豆包草稿。由操作员明确指定需要重写的编号，向豆包要求仅修改对应交稿，核对修改后再运行 `python3 -m tools.corpus.factory.doubao_revise 058`（编号示例）。服务端对照上次回执中的草稿指纹、来源和待审状态，拒绝过期版本。旧稿保留在私有目录的「历史」及 ECS 事件表。普通收件程序没有替换权限。部署时将 doubao_revise.py 一并放在 程序/factory/。停止收件后可用 `python3 -m tools.corpus.factory.doubao` 刷新预览。

## hf1000 高频新批次

在上次 100 项之外，按本地 110,832 条去重英语语句统计。对连续 2–5 词的原词和词元分别匹配，同一句的同一表达只计一次。排除已有表达、儿童不适宜候选、无释义项，并在同一表达中选一个学习义项。频次衡量表达，不等于具体义项的使用频次或通用英语排名。只保存计数，原句不发给豆包。用以下命令复算本批证据。

```sh
python3 -m tools.corpus.factory.frequency --batch hf1000 "$HOME/Library/Application Support/AcquireEnglish/Private/syntax.jsonl"
```

批次用 `doubao.select_batch("hf1000")` 后再 `prepare(rows)`，独立任务与私有清单互不覆盖。Mac 工作台的 hf1000 下双击「千项收件.command」和「独立语义审核.command」可在重启后恢复。重复启动会被进程锁拦截。两者按批次运行，收件和独立审核各自达到全部数量就停止。豆包工作须在本地电脑任务中持续生成文件，收件程序不控制豆包界面。若豆包任务中断，在原对话发以下指令。

> 仅在 ~/Documents/爱快英语语料工厂/hf1000/豆包工作 内继续。读取生产规范，按任务/001.json 到 100.json 分组，逐组重读实际文件和 definition，优先处理返工，跳过已有回执和已交未退的文件。每张 8 例句，四位编号 0001 到 1000，原创写交稿，禁止模板拼句、外部调用、购买、发布和修改程序。全部收齐后停止。

审核程序每分钟等待 Tailscale 上唯一在线且 DNS 首段规范化为 7900xtx、rx7900xtx、amd7900xtx 或 amdrx7900xtx 的主机。默认 Ollama 11434，选本地 Qwen 7B–32B 候选中参数量最高者。仅支持可信机器，主机名和显存占用无法独立证明显卡型号。若名称不同或有指定模型，先停用等待进程，再用命令传入已核实的主机与模型。

```sh
python3 -m tools.corpus.factory.independent --batch hf1000 --watch --host "$GPU_IP" --model "$LOCAL_MODEL"
```

模型必须已安装，JSON 探测及显存检查通过才会读取本批草稿。没有云端回退。ECS 私有目录须部署 audit_receipt.py；程序依据草稿与英文释义指纹、来源、当前状态校验回执。审核通过只转人工复核，语义问题进入 rewrite，儿童安全风险转 exception。已有回执的稿件不会因重写交稿文件而被覆盖，需经工厂修订流程。私有目录的「独立审核」保存模型、显存、分数和原因。收件后刷新「豆包试产进度.html」查看进度。语义审核不会自动改稿或发布。断网时已推理的回执先存 .pending 文件，重试上传。

## 场景教学 Skill

[Windows 7900 XTX 主机交接、豆包工作生产规则、WorkBuddy 审核及自动返工](SCENE_7900.md)
