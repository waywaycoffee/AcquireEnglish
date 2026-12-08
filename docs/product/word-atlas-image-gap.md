# 词光词库插画缺口盘点（高考核心 4208 词）

统计时间：2026-12-07。数据源：`services/api/data/syllabus/{word_atlas,gaokao_core}.json`，
图片可用性为对 `https://acquireenglish.curlhairai.com/media/misc/word_atlas/img/{word}.webp` 的实测 HEAD 结果。

## 结论

| 口径 | 数量 |
| --- | --- |
| 高考核心词表 | 4208 |
| 已有词光插画（实测 200） | 2595 |
| 无插画 | 1613 |
| 其中可通过词形归并复用已有图（laughing→laugh、worked→work 等） | 470 |
| 需要新画 | 1143 |

词光原始词库共 7298 词，与高考词表重合 2595 个，重合部分**全部有图**（无 404）。
缺口全部来自高考词表里词光未收录的词。

## 缺口的构成

- 词形变化：`laughing / worked / known / felt / given / kept / caught / meant / fell / broke / paid / lying` 等，
  客户端 `atlasLemmaVariants` 会自动回退到原形图，**不需要单独出图**（本表 470 个归入此类）。
- 专有名词与称呼：`jesus / sam / michael / george / david / joe / charlie / mike / tom / york / daddy / mrs` 等。
- 语气词与口语缩写：`ooh / ya / eh / mm / shh / aah / yep / ow / yo` 等，约 180 个短词。
- 实词缺口：剩余约 900 个名词/动词/形容词，是本轮 Seedream 出图的主体。

## 出图方案

- 模型：`doubao-seedream-5-0-flash-260915`，1K 出图 → 居中裁方 → 512×512 WebP（q82），与既有图规格一致。
- 风格：复古绘本扁平插画、暖米白底、赭红/橄榄绿/奶油黄配色，画面内不出现任何文字。
- 落地路径：OSS `media/misc/word_atlas/img/{word}.webp`；客户端按 lemma 直接拼该地址，上传即生效，无需改 JSON 或发版。
- 脚本：`tools/media/gen_atlas_images.py`（支持断点续跑，日志 `/opt/acquireenglish/atlas_gen_log.jsonl`）。
- 成本：1143 张 × ¥0.12 ≈ **¥137**；ECS 上并发 6 实测约 2.8 s/张，全量约 50–60 分钟。

明细见 `services/api/data/syllabus/word_atlas_image_gap.csv`（word / gloss / topic / status）。
