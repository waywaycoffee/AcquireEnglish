# 试题产线

两条独立的产线，共用同一份题库文件 `shared/data/seeds/exam_questions.seed.jsonl`。

## 1. 试题工厂（从自有语料造题）

`exam_factory.py`：词图语料 → 规则构题 → 硬质检 → 模型写解析 → 入库。

```bash
python tools/exam/exam_factory.py --root . --dry-run
python tools/exam/exam_factory.py --limit 300 --llm-options --explain --to-seed
```

答案由语料事实决定（例句里真实定位到的词），模型只挑干扰项和写解析，出错不会改答案。

## 2. 试卷生产线（从百度网盘收题）

`exam_pipeline.py`：OpenList 挂载的网盘目录 → 发现新试卷 → 下载/OCR/拆卷 → 质量闸门 → 入库 → 日报。

```bash
cp tools/exam/pipeline.example.json tools/exam/pipeline.json   # 填 roots
python tools/exam/exam_pipeline.py --config tools/exam/pipeline.json --dry-run
python tools/exam/exam_pipeline.py --config tools/exam/pipeline.json --to-seed
```

- 幂等：同一份 PDF 只处理一次，失败最多重试 3 次；状态在 `state_db`（sqlite）。
- 质量闸门：写作题 / 无答案 / 选项不足两个的不入库。
- 题目按题干去重，跨批次也不会重复入库。

### 配置字段

| 字段 | 说明 |
|---|---|
| `roots[].path` | OpenList 内的目录，如 `/ae-u44-baidu/孩子教育/英语试卷` |
| `roots[].max_depth` | 递归深度 |
| `roots[].max_entries` | 单次扫描条目上限，超过会报错要求缩小范围（默认 4000） |
| `roots[].name_filter` | 文件名正则，只要匹配的 PDF，如 `试卷|真题|KET` |
| `daily_paper_limit` | 每次最多处理几份 |
| `allow_ocr` | 扫描件是否走 Qwen-VL OCR |
| `decompose` | 是否用 DeepSeek 拆卷 |

### 每日调度

- ECS（Linux/systemd）：`exam-pipeline.service` + `exam-pipeline.timer`，每天 03:20。
- Windows（7900XTX 那台）：`install_pipeline_windows.ps1`，注册同名计划任务。

两者都要求 `.env` 里有 OpenList、OSS、DashScope、DeepSeek 的凭据；脚本会自己加载
`services/api/.env`，不需要手工 export。

### 网易云盘侧的运行前提

- 网盘必须在 OpenList 里挂好（当前挂载点 `/ae-u44-baidu`，driver = BaiduNetdisk）。
- 只访问自己账号的目录，不支持分享链接。
- 百度网盘有频控，`daily_paper_limit` 不要开太大，建议 10–20。
