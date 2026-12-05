# AcquireEnglish hook notes — book-to-skill

Upstream: [virgiliojr94/book-to-skill](https://github.com/virgiliojr94/book-to-skill)  
Install path (project): `.agents/skills/book-to-skill/`  
Project playbook: `docs/skills/BOOK_TO_SKILL_COMPANION.md`

## What we use

| Skill output | Use in AcquireEnglish? |
|---|---|
| `scripts/extract.py` → `full_text.txt` + `metadata.json` | **Yes** — text-only extract for 伴读教案 / 语料候选 |
| Generated `SKILL.md` + `chapters/` | **Yes** — teaching skill cards for Agent / 数字人讲解原则 |
| Glossary / patterns / cheatsheet | Optional for coach Agent reference |
| Mode 2 MCP remote search (`libgen-mcp`) | **No by default** — only local, rights-cleared copies |
| Shipping book media / PDF into APK | **Never** |

## Two product pipelines

### A) 数字人 AI 伴读（绘本 + 小说）

1. `/book-to-skill` extract (text mode) on an authorized EPUB/PDF/MD.
2. Agent turns chapters into **companion lesson plan** (shared layer: outline, follow-read picks, `discussion_questions` fact→opinion→transfer).
3. Optionally generate a project skill under `.agents/skills/<slug>/` for the coach Agent.
4. Audio / illustrations stay on OSS `reading` namespace; App never bundles media.

Adapter for draft JSON:

```bash
python tools/reading/book_to_skill_to_seeds.py \
  --workdir /tmp/book_skill_work-… \
  --mode companion \
  --title "The Wonderful Wizard of Oz" \
  --cefr A2 \
  -o /tmp/oz_companion_plan.json
```

### B) 语料库种子

| Target | Path |
|---|---|
| Reading corpus (text on OSS / ECS) | `--mode reading` → article draft JSON（段落 + 块建议） |
| `ik_corpus` / `corpus_sentences` 候选 | `--mode corpus` → draft JSONL（`bind_object` 待填） |
| word_clips | Prefer `.srt` + `tools/word_clips/srt_to_seeds.py`；本适配器 `--mode word_clips --srt …` 转调 |
| photo_learning | 有字幕时走 `tools/photo_learning/srt_to_corpus.py`；纯书本叙述句通常不适合识物 |

```bash
# 阅读稿草稿（文本，无音频）
python tools/reading/book_to_skill_to_seeds.py \
  --workdir /tmp/book_skill_work-… \
  --mode reading \
  --title "Aesop sample" \
  --cefr A2 \
  -o /tmp/aesop_reading_draft.json

# 主库句子候选（需人工/LLM 补 bind_object）
python tools/reading/book_to_skill_to_seeds.py \
  --text /tmp/book_skill_work-…/full_text.txt \
  --mode corpus \
  --cefr A2 \
  -o /tmp/aesop_corpus_candidates.jsonl

# 已有有声书对齐字幕 → word_clips
python tools/reading/book_to_skill_to_seeds.py \
  --mode word_clips \
  --srt /path/book.en.srt \
  --video-id audiobook_aesop_01 \
  --video-url misc/word_clips/samples/aesop_01.mp4 \
  -o media/word_clips/audiobook_seeds.jsonl
```

Default `license_status=pending_rights` on word_clips rows. Flip to `cleared` only for PD / in-house / written authorization.

## Invoke in Cursor

```text
/book-to-skill ~/Books/authorized/oz.epub oz-companion-coach
BOOK_TYPE=text。目的：数字人伴读教案技能（不是整书摘要）。
约束：只处理自有/公版副本；生成技能到 .agents/skills/oz-companion-coach/；
伴读产出对齐 docs/product/reading-companion-prd.md（读完再讨论，不打断心流）。
```

Then run the adapter above. Full paste-ready prompts: `docs/skills/BOOK_TO_SKILL_COMPANION.md`.

## Policy reminders

- Vendor keys stay on ECS; do not ask learners to paste DeepSeek / SOE keys.
- Media: OSS / API only — never `apps/mobile/assets`.
- Prefer `BOOK_TO_SKILL_SCOPE=project` so generated coach skills land under `.agents/skills/`.
