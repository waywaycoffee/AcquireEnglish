# 百度网盘英语资料整理

用百度网盘客户端把有权使用的英语资料同步或下载到本机，再运行：

```sh
python3 -m pip install 'pymupdf>=1.24,<2'
python3 tools/netdisk/english_materials.py \
  "/你的本地网盘目录/英语资料" "$HOME/EnglishMaterialReview" --count 10
```

建议使用现有 API 虚拟环境或另建虚拟环境。输出目录应独立于源目录，包含原卷答案和资料文本，请保持私有。脚本不登录网盘，也不会发布资料或改动项目的正式数据。

- `manifest.jsonl` 记录资料类别、源路径和待处理问题。文件名或目录名包含「试卷」「真题」等关键词的 PDF 进入试卷流程。漫画和绘本 PDF 提取文字层，图片素材只登记。
- `corpus.jsonl` 按 PDF 页保存阅读及漫画语料。图像扫描页和图片对白需要 OCR。
- `questions.jsonl` 汇总结构化试题，`practice.html` 从可判分的客观题中随机抽题，`--seed` 可复现。
- `papers/` 为每套已拆卷资料生成离线答题页，提供原卷链接、选择题判分、解析和主观题作答栏。答题页刷新后会清空作答。

把现有拆卷工具的输出保存为原卷旁的同名 `试卷名.questions.jsonl`，每行一题。先核对原卷题号、答案和选项。需要人工审核的题保留 `needs_review: true`，它们可以作答但不会自动判分或进入随机练习。脚本只为已录入的题生成答题栏，未拆出的题仍需回看原 PDF。

```json
{"q_no":1,"stem":"Which word is a fruit?","options":[{"key":"A","text":"Apple"},{"key":"B","text":"Chair"}],"answer":"A","analysis":"Apple 是水果。"}
```

仓库已有的 [试卷拆解工具](../exam_bank/decompose_exam.py) 也能生成该格式。扫描卷 OCR、开放式写作评分和实时 AI 交流仍需接入现有服务。

将 IELTS Academic Reading 官方样题合集放在源目录的 `IELTS/` 下。脚本会自动拆出该合集的单选、判断和句尾配对题，只有整组题号和官方答案一一对应时才写入题库。其他版式和扫描件保留待复核记录。`papers.jsonl` 是本地试卷库索引，记录每份原卷的路径、题数、处理状态及待处理问题。状态 `partial` 表示答题页只覆盖已成功拆出的题组。

## 夜间批量拆卷

扫描卷没有文字层时，用 macOS 自带 Vision 在本地逐页 OCR，再按选项结构整理题目：

```sh
services/api/.venv/bin/python tools/netdisk/night_ingest.py \
  "/Volumes/HIKVISION/AcquireEnglish/英语资料" \
  "/Volumes/HIKVISION/AcquireEnglish/处理结果" \
  --job "/Volumes/HIKVISION/AcquireEnglish/处理结果/夜间拆题-当天日期" \
  --until 08:00 --interval 10
```

- 每份试卷的拆题结果存为原卷旁同名 `.questions.jsonl`，来源目录新增试卷会在下一轮自动补跑。
- 中断后重跑会跳过已识别的页和已有结果；日志与报告写在 `--job` 目录（`ingest.log`、`report.json`）。
- 扫描卷会按每份卷的“考试时间：xx 分钟”和“专项突破提优卷”标题切分成多份试卷，答题页按卷分节，`试卷库.html` 里有可跳转的分卷目录。
- 括号二选一填空（如“（sweep/cook）”）会转成 A/B 两选项题；其余填空、判断、连线题仍需看原卷。
- 雅思官方样题按答案页核对后入库，可自动判分；扫描卷题目一律 `needs_review`，只能对照参考答案自查，不参与随机抽题。
- 拼版扫描页（一页 3 栏 / 4 栏拼成多页书页）先按竖向空白缝隙切栏，再逐栏 300dpi OCR，避免相邻页面文字串到同一行。
- 书末【听力答案】【笔试答案】页按卷名切块，作为“本卷参考答案（扫描件识别）”挂到答题页每卷标题下；OCR 噪声未核对的答案不会写进 `answer`，所以扫描卷仍标 `needs_review`。
- 输出目录的 `试卷库.html` 是索引页，`papers/` 是每份试卷的离线答题页。

守护进程放在 `~/.acquireenglish/night-ingest/runner.sh`，用 `nohup bash ~/.acquireenglish/night-ingest/runner.sh &` 启动；崩溃会自动重启，到 08:00 自行收尾。

不要改用 LaunchAgent：launchd 拉起的进程没有外置卷访问权限，访问 `/Volumes/HIKVISION` 会直接报 `Operation not permitted`（`launchctl submit` 实测复现），plist 版本已停用。

### 批量复核

已有试题文件可用以下命令批量复核，并重建试卷库：

```sh
services/api/.venv/bin/python tools/netdisk/review_batch.py <源目录> <处理结果目录>
```

已核准题目独立保存在原卷旁的 `.verified-answers.jsonl`，绑定原卷 SHA-256。
重新拆卷时，只恢复分卷、大题、题号、题干、选项和阅读材料完全一致的唯一题目。
原卷文件或已核准答案发生冲突时，停止该卷处理。扫描卷仅对明确编号且题数、选项、
答案完整一致的笔试单选组开启自动判分。其余题保留待复核原因。
雅思文字层样卷继续由各题型解析器匹配官方答案。

详细工作记录见 [docs/NETDISK_EXAM_INGEST.md](../../docs/NETDISK_EXAM_INGEST.md)。
