# 换机无感同步（一期）

登录或前台恢复后，同一账号自动拉齐学习数据；音视频仍只走 ECS / 原链重下，不打进 APK。

## 触发

- 登录成功 / token 变化：`cloudCatalogSyncProvider` → `syncCloudCatalogAndFeed`
- App resume：`DailyFeedLifecycleHost` 使上述 provider 失效并等待
- 设置页「备份同步云端数据」：`syncCloudCatalogAndFeed(pushLocal: true)`
- 本地编辑阅读书架 / 词书 / 学习设置：idle 任务 `IdleJobKind.cloudSync`（push+pull）

## 域与冲突

| 域 | API | 策略 |
|----|-----|------|
| 视频进度 | `/api/progress` | `client_updated_at` LWW |
| 收藏词 / 短语 | `/api/vocab` `/api/phrases` | 行级 upsert |
| 学习偏好 | `/api/preferences` | 全量覆盖 |
| FSRS 复习 | `/api/review-backup` | revision CAS；409 先拉再合 |
| 阅读书架+进度+词表 | `/api/reading-backup` | revision CAS；文档按 id 并集；进度取较新 `lastOpenedAt` |
| 完整词书 | `/api/wordbook-backup` | revision CAS；按 word 合并，`updatedAtMs` LWW，occurrences 并集 |
| 学习设置 | `/api/app-settings-backup` | revision CAS；保留本机 `cloudApiBaseUrl` / LAN 地址 |
| 学习模块 | `/api/learning-modules/{kind}/progress` | revision CAS |
| 导入课 | `/api/imports` `/api/courses` | 原有 restore |

轻量修订号：`GET /api/sync/status` → `{ review, reading, wordbook, appSettings, learningModules }`。

## 大文档

阅读备份上限 16MB。超限时客户端剥离最大文档的 `plainText`/`segments`，保留元数据 + `contentHash`；有 hash 时可走 shared OCR / 重导入恢复正文。

## 一期不做

- 导入视频/音频文件本体再上传（B 站/网盘原链重下）
- 主题与纯设备 UI
- 口语 `learning.db` 全量迁移
- Desk/PK 临时房间态

## 森林存档与个人记录

- 登录、恢复前台、手动同步时读取 `/api/forest-backup`。本机森林变化后防抖 4 秒，网络失败按 10 秒至 5 分钟退避重试。设置页显示森林最近同步时间或失败提示。
- 森林存档沿用 `learning_module_progress` 表，独立使用 `forest` 键。每个账号在每台设备维护随机客户端 ID 和操作序号。发出前保存待确认操作，断网或进程结束后重发同一操作。服务端按账号和修订号更新，重复序号返回已保存结果。
- 第一次合并没有共同基线的旧存档时，余额取较大值。后续余额按本机相对上次确认的差额计算。已解锁伙伴与关卡取并集，星级与进化取最高值。若两个设备的支出合计超过余额，保留本地操作并提示冲突，需补足云端余额再同步。该存档仅供游戏使用，不用于会员或付费资产结算。
- 网页首页及小程序「我的」从 `/api/forest-backup/summary` 读取同账号森林摘要，不上传游戏状态。网页重新获得焦点、小程序重新进入页面时刷新。
- 设置备份新增考试档案、最多 500 条错题及 80 篇写作草稿。旧客户端省略字段时沿用云端原值。草稿按 ID 和编辑时间合并，删除与编辑冲突时保留编辑。学习模块按账号保存，离线完成记录合并后再推送。
- 新版客户端需配套部署 API。旧服务缺少接口时，森林存档保留在本机并提示重试。GitHub 推送不会代替生产部署。

### 换机验收

1. 设备 A 登录，获得糖果并通关，编辑一篇草稿，在设置中同步并确认时间更新。
2. 设备 B 登录相同账号，核对伙伴、星级、余额与草稿。网页与小程序核对摘要。
3. 断网后 A 消耗道具、B 获得奖励，分别恢复网络并重新同步。核对余额、重新启动后无重复发奖。
4. 在 B 切换其他账号，核对背包、草稿、模块进度及视频续播均未混入 A 的数据。
