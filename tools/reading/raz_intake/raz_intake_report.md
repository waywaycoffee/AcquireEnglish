# RAZ 点读版清单清洗报告

- 数据源：`provider=baidu`，`全部文件/分级阅读/RAZ_PDF点读版`（OpenList 挂载为 `/ae-u44-baidu/分级阅读/RAZ_PDF点读版`）
- 清洗脚本：`tools/reading/raz_clean.py`（v4）
- 产物：`raz_manifest.csv`（入库清单）、`raz_tts_books.csv`（走 TTS 的 68 本）、`raz_inventory.json`（全量原始记录）、`raz_summary.json`（汇总）
- 生成时间：2026-12-04

## 一、结果

| 项 | 数量 |
| --- | --- |
| 原始 PDF（级别目录直接子文件） | 1299 |
| **可入库绘本** | **1285** |
| 其中音频为 PDF 内嵌点读 | 1217 |
| 其中音频需 TTS 合成（原为「无点读」版） | 68 |
| 体积合计 | 9397 MB（约 9.2 GB） |
| 剔除：同级别重复 | 14 |
| 剔除：非 PDF（5 个 rar，均在 F） | 5 |
| 级别目录下配套子目录（全书音频、教师手册等） | 17 个目录，不入绘本清单 |

### 各级别可入库数量（括号内为走 TTS 数）

| 级别 | 本 | 级别 | 本 | 级别 | 本 |
| --- | --- | --- | --- | --- | --- |
| AA | 96（13） | J | 41 | S | 25 |
| A | 97（20） | K | 40 | T | 23 |
| B | 90（12） | L | 41 | U | 35 |
| C | 90（10） | M | 39 | V | 36 |
| D | 47（7） | N | 39 | W | 37 |
| E | 44（6） | O | 43 | X | 25 |
| F | 83 | P | 39 | Y | 34 |
| G | 39 | Q | 43 | Z | 34 |
| H | 40 | R | 47 | | |
| I | 38 | | | | |

## 二、清洗规则

1. **只取级别目录的直接子文件**为绘本。`00全书连读音频…`、`00赠送教师手册…` 等子目录是配套资源，记录在 `raz_aux.json`，不进绘本清单。
2. **「无点读 / 非点读 / 无音频」文件入库**，`audio_source=tts`，导入时跳过 PDF 音频提取，直接文字层 + TTS。
3. **后缀 `_wksh`（worksheet）、`_lp`（lesson plan）视为配套**，不进绘本清单。
4. **同名去重**：精确匹配 + 0.94 相似度（能抓住 `Carlos Count Kittens` / `Counts Kittens` 这类源文件错字），优先保留点读版，其次保留体积大的。
5. **`book_id = raz-{level}-{slug}`**，例 `raz-a-bedtime-counting`。
6. **跨级别同名保留**：139 本与其它级别同名（如 `Police Officers` 出现在 E/H/K），RAZ 存在同题不同级别不同文本，标记 `cross_level_dup`，导入时按内容指纹二次判定。
7. **43 本标题为粘连词**（O/P/Q 级 `raz_lo02_whales_clr` 之类），标记 `title_needs_pdf`，导入时用 PDF 首页文字层取真实书名替换。

## 三、导入流程

1. 按级别 A → Z 分批（每批约 100 本）：下载 → 抽页面图 → 判断音频来源 → 生成 `book.json` → 上传 OSS。
   - `audio_source=pdf_embedded`：先尝试解析 Sound/RichMedia 注释取内嵌音频，失败回退 TTS。
   - `audio_source=tts`：直接走文字层 + TTS，不解析音频注释。
2. `book.json` 字段：`series=RAZ`、`raz_level`、`book_id`、`audio_source`、`title`（PDF 校正后）、`has_quiz`。
3. 绘本完成后解压 27 个 `*.rar`（`RAZ_非点读版全套/RAZ QUIZ（worksheet和lesson plan打包）`），OCR 成题绑定 `book_id`。
4. 分级页数量从 manifest 聚合，前端不硬编码级别。

## 四、字段说明（raz_manifest.csv）

| 字段 | 含义 |
| --- | --- |
| `book_id` | 入库主键，`raz-{level}-{slug}` |
| `level` | RAZ 级别（AA、A…Z） |
| `title` | 清洗后书名（`title_needs_pdf` 的待 PDF 校正） |
| `slug` | 小写连字符 slug |
| `audio_source` | `pdf_embedded` / `tts` |
| `source_rel` / `source_path` | 网盘相对路径与完整路径 |
| `size_kb` | 文件体积 |
| `flags` | `cross_level_dup` / `color_edition` / `leveling` / `merged_similar` / `title_needs_pdf` / `no_tts_source` |
| `merged_from` | 被合并掉的同义文件名 |
