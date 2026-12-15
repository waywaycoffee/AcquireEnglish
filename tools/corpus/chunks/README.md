# 语块生产与发布

在仓库根目录执行。正常运行 `tools/corpus/ingest_libraries.py` 后自动重建本机审核队列和预览。它不会联网调用模型或上传词书。单独重跑用 `python3 tools/corpus/chunk_factory.py build`。只挖候选可将 build 换成 scan。

## 输入和审核

- sources.json 是来源白名单。只接受指定 ID 的自建句型表，或来源登记为 low 且逐句为 reviewed 的 corpus JSONL。来源风险等级是内部筛选标识，添加新来源前需核实使用范围。项目已有字幕、绘本等通过语料导入器转为统一格式后再接入。
- 默认目录为 ~/.acquireenglish/chunk-factory，可用 --work 改写。evidence.sqlite3 记录原文、来源引用和字符范围，仅供本地查证。queue.jsonl 保留候选样本。pending.csv 和 pending.jsonl 是待审列表。stats.json 记录本次运行数量。不要提交这些运行产物。
- 按规范化整句去重。扫描 2 到 6 个词的连续组合和部分代词分离式，按不同文本数排序，至少 3 条或来自句型表。频次不代表教学价值。pending 按英文写法去重，新增义项可沿用同一写法并使用新 ID。已审核的英文写法不再重复排队，新语境可从 evidence 查询。
- 可选的 ECS 命令为 `python3 tools/corpus/chunk_factory.py draft --limit 5`。使用服务端 Python 环境与现有 llm_env，仅发送候选表达，每次最多请求指定数量，按模型、提示和短语缓存到 drafts。模型只生成草稿。不要把 API 密钥带到手机或命令行。
- 编辑 reviewed.jsonl，每行一个独立 JSON。拒绝残片用 rejected 和 reason。合格卡要求 approved、审核者、稳定 ID、短语、中文义项、场景、情境、含一对方括号的原创例句和迁移问题。仅支持家庭、校园、出行。当前发布格式要求挖空内是标准连续词组，分离式可作证据。勿复制原句。AI 草稿没有直接发布权限。
- 预览用 `preview/chunk_studio_v1.json`。预览不允许缺失旧 ID 或换绑词头。若编辑时发生错误，先修复源记录，勿把上次预览当作新版本。版本为紧凑 UTF-8 words 数组的 SHA-256，保留字段顺序。使用本地接口时可通过 `python3 tools/corpus/chunk_factory.py publish --target services/api/data/syllabus` 写到词书目录，旧版本备份到 history。该命令只写文件，后续全量部署会同步该目录，故未获批准的版本必须留在 preview。
- 正式服仅本次 24 个义项获准。后续每批逐项复核、对照正式服已有卡号与差异、再次取得发布批准。只同步审核过的文件。GET /api/syllabus/books/chunk_studio_v1 核对版本与内容，GET /api/syllabus/catalog?kind=pattern 核对条数。手机在语块情景课右上角点更新，失败保留当前版本。

## 验证

```sh
PYTHONPATH=services/api services/api/.venv/bin/python -m unittest tools.corpus.test_chunk_factory
python3 tools/corpus/chunk_factory.py build
cd apps/mobile
flutter test --no-pub --dart-define=CHUNK_PREVIEW="$HOME/.acquireenglish/chunk-factory/preview/chunk_studio_v1.json" test/chunk_library_test.dart test/chunk_course_test.dart test/chunk_studio_test.dart
```

## 300 义项本地预览

在仓库根目录运行 `python3 -m tools.corpus.chunk_preview`。产物在 `~/.acquireenglish/chunk-factory/review300/`，与发布目录隔离。原始批次在 batch300.psv，每行依次为场景、中文义项、英文情境、含一对方括号的例句和迁移问题，使用竖线分隔。每条必须来自候选队列，不能复用已审核词头。当前批次每个词头仅接收一个新义项，重排不变更 ID。

打开 review.html 查看 246 条草稿。批注保存在当前浏览器，关闭前可导出带版本标识的 JSON 意见。导出不代表授权上线。版本变化后应重新核对修改过的内容，保留审核记录。获得正式发布批准后，按审核结果把核准行写入 reviewed.jsonl，沿用草稿 ID（移除快照自动添加的 ext. 前缀），再按正常流程校验和发布。不要复制 draft.json 到服务目录。

预览测试按 30 个内置、24 个已发布和 246 个新增义项核对。本地命令如下。

```sh
PYTHONPATH=services/api services/api/.venv/bin/python -m unittest tools.corpus.test_chunk_factory tools.corpus.test_chunk_preview
cd apps/mobile
flutter test --no-pub --dart-define=CHUNK_PREVIEW="$HOME/.acquireenglish/chunk-factory/review300/draft.json" test/chunk_library_test.dart
```

## 后台候选词典（不进入客户端）

在仓库根目录运行一次 `python3 tools/corpus/chunk_factory.py import-wordnet`，或加 `--xml /path/to/english-wordnet-2026.xml.gz` 离线安装。使用 [2026 版 GWA XML](https://en-word.net/static/english-wordnet-2026.xml.gz)，校验压缩文件 SHA-256、版本、许可、记录总数和外键后原子替换。可用 `--verify-csv /path/to/FreeChunks-OEWN2026.zip` 复核先前两张 CSV 的拼写、词性、动词义项数和同义词集。默认使用 ~/.acquireenglish/chunk-factory，其他工作目录需要独立初始化。没有安装索引时保留原有提取方式。

后续 build 与既有语料导入命令自动读取同一工作目录内的索引，不联网。只保留由 2 至 5 个小写英文字母单词组成的表达，按完全相同的写法合并。38,350 个候选、41,803 条词义、31,110 个同义词集。一个表达可以具有多个词性。原始名称、许可和修改说明见 SQLite 的 metadata 表及随附的 LICENSE-OEWN.md、WNDB_License.txt，复制或转交数据时应保留。

- wordnet.sqlite3 中 candidate 存标准拼写，sense 保存唯一义项 ID，synset 保存英文定义和语义类别，member 保存同义词集成员（包括单词）。lexical_senses 是关联视图。
- wordnet-candidates.csv 是这批候选的完整清单，不按审核状态删行。wordnet-senses.csv 逐义项列出释义和同组表达。两者仅供内部使用。
- queue.jsonl 合并全部来源，同一写法只排一次。词典入选不会增加使用次数。count 仅指本地去重文本匹配数（含句型表），不表示真实英语使用频率或命中具体词义。无匹配时不伪造例句。词典词头中的动词提示用于同频排序，技术术语可能仍需淘汰。
- 仅词典支持的候选在 approved 记录中还必须有 lexical_sense，值取该表达的具体 sense_id。AI 草稿只接收候选表达，编辑应核定语义并原创例句。词典匹配不产生审核决定，不代表可以发布原始数据。不要向 App 提供数据库、原始释义、来源标记或内部队列。公开快照仅输出既有教学字段。

内部查证示例：

```sql
SELECT l.sense_id,l.pos,l.definition,group_concat(m.lemma,' | ') AS alternatives
FROM lexical_senses l LEFT JOIN member m
 ON m.synset_id=l.synset_id AND m.lemma<>l.phrase
WHERE l.phrase='pick up' GROUP BY l.sense_id;
```

## 自动出稿、独立审核与返工

运行 `python3 -m tools.corpus.auto_chunks ~/Documents/DejaChunk-20261215/Practice3000/bank.csv --limit 10 --workers 2`。输入为后端候选清单，按英文和义项编号查本地 wordnet-senses.csv。只传候选表达、公开释义、中文提示和生成草稿。模型调用通过 SSH 在 ECS 内存中执行，使用服务端配置，不部署新服务。一次任务最多三稿，每稿最多生成、审核、复查各一次。上限按词条计，模型按调用计费。使用 --limit 0 可离线重建报告。

- 输出在 ~/.acquireenglish/chunk-factory/auto/。按来源和提示版本缓存每条结果，重跑跳过已完成记录。提示变更会重新出稿。中断后重跑保留已落盘记录。
- 硬规则检查挖空、来源义项、长度、场景和格式。模型分开请求，使用同一模型，评分仅作筛选参考。四项均达 90、无问题且安全才进入 candidate.jsonl。语义与自然度均达 90、其余达 85 且无问题的临界项可另行盲审，仍须全部达 90。重复内容进入异常。
- review.html 供人工抽查。exception.jsonl 记录异常和返工，deferred.jsonl 记录网络故障。索引只覆盖本次输入清单，旧记录保留在 records 下。生成内容不写 reviewed.jsonl、正式词书或手机资源。发布另行确认。
- sample.html 每个异常类别抽一条，完整记录在 review.html。抽样不改变任何条目的状态。
