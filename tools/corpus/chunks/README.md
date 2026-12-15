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
