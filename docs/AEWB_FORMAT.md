# 爱快词书 `.aewb`

AcquireEnglish Word Book，专属导入格式。扩展名 `.aewb`，内容是 UTF-8 JSON。`.json` 且 `"format": "aewb"` 同样可以导入。

创作者把游戏台词、兴趣主题词表做成这个文件，用户在 **词书** 页点导入即可放上书架。同一 `id` 再次导入会覆盖本地这本书。

媒体文件不要打进词书，也不要打进 APK。单词的读音仍走现有词库 / API。

## 最小文件

见 [samples/aewb/shrine.aewb](samples/aewb/shrine.aewb)。

```json
{
  "format": "aewb",
  "version": 1,
  "id": "sample_shrine",
  "title": "神庙",
  "kind": "word",
  "lang": "en",
  "source": {
    "type": "manual",
    "note": "示例词书。请只导入你有权使用的台词或词表。"
  },
  "commerce": {
    "bookId": "sample_shrine",
    "author": "acquireenglish",
    "license": "personal",
    "sku": "",
    "priceCents": 0,
    "currency": "CNY"
  },
  "words": [
    {
      "word": "shrine",
      "gloss": "神庙",
      "phonetic": "/ʃraɪn/",
      "example": "The shrine glows at night."
    }
  ]
}
```

`commerce` 请写在 `words` 前面。服务端书目扫描只读词表之前的字段，这样不用把整本词加载进目录。

## 字段

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `format` | 是 | 固定 `aewb` |
| `version` | 是 | 当前只接受 `1` |
| `id` | 否 | 字母、数字、`_`、`-`，最长 80。空则由 App 生成。不要用 `scene_memory` |
| `title` | 是 | 1–80 字 |
| `kind` | 否 | `word`（默认）、`pattern`、`foundation` |
| `lang` | 否 | 目前按英文词条处理，写 `en` |
| `source.type` | 否 | `manual`、`transcript`、`ai`、`creator`、`import` |
| `source.note` | 否 | 来源说明，最长 200。不要写盗版链接 |
| `words` | 是 | 1–8000 条 |
| `words[].word` | 是 | 英文词或短语，会转成小写并去重 |
| `words[].gloss` | 否 | 中文释义，最长 80 |
| `words[].phonetic` | 否 | 音标，最长 80。也接受 `ipa` |
| `words[].example` | 否 | 例句，最长 240 |
| `disclaimer` | 否 | 书架上的说明。空则由 App 补一句 |

仍可导入普通词表：`txt` / `csv` / `tsv` 为「每行一词」或 `word,释义`；Excel 沿用原来的词表列。这些不是 `.aewb`。

## 台词 → 词表

词书页选「台词或字幕」，读取用户自己的 `txt` / `srt` / `vtt` / `ass`（UTF-8，最多约 100 万字符）。

App 会：

1. 去掉序号、时间轴、说话人标签和字幕样式。
2. 抽出英文词形，去掉虚词，按出现次数保留最多 400 个。
3. 这是去重后的小写词形，不是词典词元还原。要词元和释义，请在 `.aewb` 里写好，或点「AI 补释义」。

请只使用你有权使用的台词或笔记。App 不会根据链接去抓网页或盗版剧本。只粘贴一个网址会被拒绝。

AI 补释义走已登录用户的 ECS 接口 `POST /api/wordbooks/vocab-from-text`。密钥只在 ECS 上。未开通或调用失败时，仍导入本机抽出的单词，释义留空，学习页会显示「暂无释义」。

## 日后词书市集（现在不收款）

`commerce` 是市集占位，不是订单。

| 字段 | 说明 |
| --- | --- |
| `bookId` | 与词书 `id` 相同即可 |
| `author` | 作者显示名 |
| `license` | 例如 `personal`。空则按 `personal` |
| `sku` | 日后商品编号，现在可留空 |
| `priceCents` | 人民币分。`0` 表示免费。大于 0 只是标价 |
| `currency` | `CNY` |

目录项在读到 `commerce` 时会多一个 `marketplace` 对象，并带 `purchasable: false`。App 保存这些字段，**不会**据此拉起支付。

词书学习仍随会员免费，不恢复已经下架的词书年卡或单词包。真正开卖时再接统一会员 / 市集，而不是按本文件直接扣款。
