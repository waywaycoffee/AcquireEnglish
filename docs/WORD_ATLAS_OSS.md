# 情景插画词书 · OSS

爱快「情景插画词书」（`word_atlas*`）文本在 API `data/syllabus/`，插画/发音 blob 存阿里云 OSS：

| 项 | 值 |
|----|----|
| OSS key 前缀 | `media/misc/word_atlas/` |
| 插画 | `media/misc/word_atlas/img/{lemma}.webp` |
| 发音 | `media/misc/word_atlas/audio/{uk,us,ex}/…` |
| 词书 API | `/api/syllabus/books/word_atlas`（及 `_a1`…`_c2`） |
| App 播放基址 | `MEDIA_PUBLIC_BASE`（如 `https://acquireenglish.curlhairai.com/media/misc/word_atlas/…`） |

OSS 桶可为私有读；客户端优先走公开域名反代。迁移：

```bash
cd /opt/acquireenglish/services/api
.venv/bin/python scripts/migrate_media_to_oss.py --prefix misc/word_atlas/ --skip-existing
```

App 进入「背单词」时会自动下载 `word_atlas` 作为**配套插画库**（不改用户当前高考等激活词书）。
