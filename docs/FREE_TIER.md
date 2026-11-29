# 免费体验与产品承诺

收费边界以 `docs/product/linked-acquisition-prd.md` 第 16 节为准：只有一种 **高级会员**。  
下面是永久免费种子，不是「每个模块一张年卡」。

首批上架：视频 / 阅读 / 考试各约 **5** 份永久免费入门资源（`FREE_PREVIEW_COUNT = 5`）。  
数据源：`services/api/data/free_trial_seeds.json` · `GET /api/commerce/free-trial-seeds`。  
App 判定：`videoResourceIsFree` / `readingResourceIsFree`（`content_access.dart`）。

## 什么免费、什么要高级会员

| 资源 | 免费 | 高级会员 |
|------|------|----------|
| 视频 | 下表 5 条 B 站种子（有声）。可查词、上下句、变速、单句循环、收藏、单句跟读 | 种子以外的视频，含自己导入的片子。播放器里的磨耳朵、听写、尚雯婕学习法、LS100 |
| 阅读 | 下表 5 篇入门短文，纯文字，没有朗读、点词发音、跟读 | 其余文章和自己导入的书，以及全部阅读声音 |
| 零基础课 | `oral_core_9000`、`american_ipa_20`、`british_ipa_bbc`、`phonics_nessy` 继续免费。课内磨耳朵示范音不是播放器磨耳朵 | — |
| 词书 | 考纲词书浏览、下载、FSRS 不限张数 | 《情景记忆》放进 FSRS。收藏和回看原句仍免费 |
| 自己导入的文件 | 不能靠导入绕过免费清单 | 可导入、可播放、可阅读。会员到期后文件还在，只是不能继续播放或阅读 |

已在免费清单里的视频和文章保持免费，不事后改成会员内容。

## 免费视频种子

| id | 标题 |
|----|------|
| `bilibili:BV1fV4y1p7Ex` | 48个地道音标口型对照 |
| `bilibili:BV12L4y1B7D2` | Sounds American · 美式音标（试看第1P） |
| `bilibili:BV1CS4y1v7sQ` | 英语核心口语句型（试看第1课） |
| `bilibili:BV1MN4dewEQZ` | 英语播客初级版 · 磨耳朵（试看第1P） |
| `bilibili:BV1phynYEEBx` | 老友记影子跟读（试看第1P） |

链接里带 `p=` 时，只有种子页免费；同一 BV 的其他分 P 是会员内容。

## 免费阅读种子

| id | 标题 |
|----|------|
| `starter-first-morning` | A Quiet Morning |
| `starter-small-cafe` | The Small Cafe |
| `starter-new-route` | A Different Way Home |
| `starter-rainy-afternoon` | A Rainy Afternoon |
| `starter-library-corner` | The Library Corner |

## 产品承诺

| 承诺 | 说明 |
|------|------|
| 足够免费可学 | 视频、阅读、考试各始终保留约 5 份永久免费入门内容 |
| 书架不改价 | 已加入书架 / 课库的免费资源不会突然变为付费 |
| 完整小路径 | 免费视频能走完查词、单句循环和单句跟读；免费文章能走完无声阅读和查词 |
| 个人文件 | 导入位可以保留；播放和阅读导入文件需要高级会员，到期不删文件 |

## 学习路径（免费资源）

- **视频**：字幕 → 查词 → 单句循环 → 单句跟读  
- **阅读**：读一章 → 查词（文字释义）→ 收藏难词。没有声音  
- **考试**：入门题 → 解析 → 错题本  

音视频一律走 ECS（`/media/{namespace}/…`），不打进 APK。

## 实现要点

- App：`kModuleFreePreviewCount`、`isFreeReadingPreviewDocId`、`isFreeTrialBilibiliBvid`、`content_access.dart`  
- 列表角标：`AccessTierBadge`（免费 / 会员）  
- 拦截文案：`showAdvancedMembershipGate`。不提示用户填写厂商密钥，也不写「请购买视频模块」  
- API：`FREE_TIER_PROMISES`。旧模块年卡 SKU 仍在，到期前权益不降；新产品是高级会员  
- 阅读入门文：`GET /api/reading/starter`（5 篇短文）  
