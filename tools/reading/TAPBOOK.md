# TapBook 点读绘本（5060 Ti 本机构建 → ECS）

> **边界**：TapBook = **绘本页 + Edge TTS `wordTimings` 字幕卡拉OK**（主交互）。课文/短文的**句子文本点读**走独立内核 [NCE_PLAYER.md](../NCE_PLAYER.md)（EchoFlow / nce-flow），二者并存、勿合并成一个巨型模块。

上游仓库已 vendored 到 [`tools/tapbook/`](../tapbook/)（[chaogevision/tapbook](https://github.com/chaogevision/tapbook)，**PolyForm Noncommercial**）。AcquireEnglish 不内嵌 TapBook Web 阅读器，而是：

1. 在本机用 TapBook 脚本/Agent Skill 把 **PDF → 页面图 + OCR 词框 + Edge TTS 音频 + `wordTimings`**；
2. 用下方脚本整理为 `media/reading/tapbooks/{book_id}/`；
3. ECS API `/api/reading/tapbooks` 下发带绝对 URL 的 `book.json`；
4. App：**阅读 → 更多 → 互动点读绘本**（`/reading/tapbooks`）→ 原生 Flutter 阅读器卡拉OK字幕。
>
> App 主路径：整页/整句朗读 + 底部字幕按音频时钟高亮。OCR 画布词框点读为**可选次要**模式（阅读器「点词」开关），不再作为默认 UX。

音视频 **不进 APK**，走 OSS/ECS 公共媒体路径（与 K12 教材相同约定）。

## 本机依赖（Windows / 5060 Ti）

```powershell
cd D:\AcquireEnglish

# 一次性：Poppler + Tesseract（PDF 渲染 + OCR）
# choco install poppler tesseract  # 或从官网安装并加入 PATH

python -m venv tools\tapbook\.venv-tapbook
tools\tapbook\.venv-tapbook\Scripts\pip install -r tools\tapbook\requirements.txt
tools\tapbook\.venv-tapbook\Scripts\python -c "from importlib.metadata import version; print(version('edge-tts'))"
# 期望：7.3.1
```

完整「分析主题 + 译句 + 构 book.json」步骤见上游 [`tools/tapbook/SKILL.md`](../tapbook/SKILL.md) 与 [`README.md`](../tapbook/README.md)。

### 快速验收集成（免 PDF，用官方样例）

```powershell
Expand-Archive -Force tools\tapbook\examples\monsters-on-wheels-interactive.zip `
  tools\tapbook\.work\monsters

tools\tapbook\.venv-tapbook\Scripts\python tools\tapbook\scripts\validate_book.py `
  --book-json tools\tapbook\.work\monsters\book.json `
  --root tools\tapbook\.work\monsters

python tools\reading\tapbook_package_export.py tools\tapbook\.work\monsters
# 输出：services\api\media\reading\tapbooks\tap-monsters-on-wheels\

python tools\reading\tapbook_upload_to_ecs.py `
  services\api\media\reading\tapbooks\tap-monsters-on-wheels
```

本地 API 调试：把 export 目录留在 `services/api/media/reading/tapbooks/`，并在同目录写 `catalog.json`（upload 脚本会在 ECS 上合并；本机可手抄 `manifest.ae.json` 里的 `catalog_entry`）。

## PDF → 新绘本（生产）

1. **渲染与 OCR**：`tools/tapbook/scripts/render_pdf.py`（需 Poppler + Tesseract）。
2. **补全书稿**：按 SKILL 填 `book.json`（词框、句子范围、中文释义等）。
3. **TTS**：`tools/tapbook/scripts/generate_audio.py`（Edge TTS，本机出 MP3）。
4. **校验 + 静态包**：`validate_book.py` → `package_book.py`。
5. **入库 AcquireEnglish**：`tapbook_package_export.py` → `tapbook_upload_to_ecs.py`。

可选：后续可增加与 `tools/reading/tts_worker.py` 同类的 **本机队列 worker**，由 ECS 触发构建任务并回写 `media/reading/tapbooks/`（当前垂直切片为手动/脚本入库）。

## ECS 布局

```text
media/reading/tapbooks/
  catalog.json
  tap-{slug}/
    book.json
    manifest.ae.json
    cover.jpg
    assets/page-001.jpg
    audio/words/en/*.mp3
    audio/pages/...
```

## App 入口

| 入口 | 路径 |
|------|------|
| 阅读书架「更多」 | **互动点读绘本** |
| 深链 | `/reading/tapbooks` |
| 单本 API | `GET /api/reading/tapbooks/{book_id}` |

### 伴读入口（Companion）

绘本页上的「随时问 / 素材精讲」走**伴读**（material-bound），不是私教口语课：

- 规范：`material_type=tapbook`，页文案或卡拉OK 词句作 `excerpt` / `passage`
- 会话：`/ai-tutor/session?…&type=tapbook&companion=ask_anytime` → ECS `POST /api/learn-loop/tutor/ask`
- 产品 PRD：[`../teacher_loop/teacher_loop.md`](../teacher_loop/teacher_loop.md)

## 书架为何只有一本？

App 列表 = ECS `media/reading/tapbooks/catalog.json` **并** 自动发现同目录下带 `book.json` 的文件夹。

**Book Dash 快上**（CC BY）：`python3 tools/reading/bookdash_batch_tapbooks.py` 从 GitHub `bookdash-books` 的 markdown + 页图批量生成卡拉OK包并上传 ECS（跳过 PDF/OCR/人工审）。清单见 `bookdash_intake/candidates.json`。缺 GitHub 正文的书需另找源。

要精品接入更多绘本：对每本授权 PDF 走上方「PDF → 新绘本」管线，再 `tapbook_upload_to_ecs.py`；上传会合并进 `catalog.json`，App 下拉刷新即可。勿把未授权教材 PDF 直接公共入库。

## 许可说明

- **TapBook 软件**（脚本、阅读器资产）：PolyForm Noncommercial — 见 [`tools/tapbook/LICENSE`](../tapbook/LICENSE)。
- **绘本正文与插图**：版权归原出版社/作者；运营入库前需自行确认授权（K12/商业绘本勿进公共目录）。
- 示例 *Monsters on Wheels* 仅供管线演示，见 [`examples/SAMPLE-CONTENT-NOTICE.txt`](../tapbook/examples/SAMPLE-CONTENT-NOTICE.txt)。

## Gitignore

不提交：`tools/tapbook/.work/`、`tools/tapbook/.venv-tapbook/`、大体积 `services/api/media/reading/tapbooks/**` 构建产物。
## 100 天英语科普阅读（2026-12 已入库）

源：用户百度网盘 `小初高/100天英语科普阅读`，PDF 203 页（封面/目录/说明 + 100 天 × 2 页），
音频目录另有 100 条，本批改用 Edge TTS 生成英文旁白与近似词级时间轴。

```bash
# ECS 上从 API 目录执行（需 DASHSCOPE / DeepSeek / OSS 环境）
cd /opt/acquireenglish/services/api
PYTHONPATH=. .venv/bin/python /tmp/import_science_100.py \
  --pdf /tmp/100days.pdf --start 1 --end 3
```

100 本已全部生成并上传 OSS：`tap-science-day-001` … `100`。每本两页：Science Reader（英文旁白 + 近似词级时间轴 + 中文译文）与 Practice Page（静音）。

书架按 6 个 `series` 分栏：自然与天气、植物与生长、人体与健康、动物与生命、交通与日常科学、环境与生态。分类由 DeepSeek 按标题统一归类，写入 `book.json.category` 与 `catalog.json.series`；其他既有绘本的 catalog 条目会保留。

```bash
# 全量（断点续跑：改 --start）
PYTHONPATH=. .venv/bin/python /tmp/import_science_100.py --pdf /tmp/100days.pdf --start 1 --end 100

# 重新按标题归类并刷新 catalog
PYTHONPATH=. .venv/bin/python tools/reading/reclassify_science_100.py
```

OCR 只取正文段落，不做题目自动作答；网络抖动导致的单日失败会记录并继续，跑完后按 `FAIL` 行补跑。
