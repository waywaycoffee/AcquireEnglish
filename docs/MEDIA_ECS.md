# 音视频：OSS（主）/ ECS 缓存 与按需播放

## 原则

| 允许 | 禁止 |
|---|---|
| 阿里云 OSS 保存 `.mp3` / `.mp4` / PDF 等（主存储） | 打进 `apps/mobile/assets` |
| ECS `{media_cache_dir}` 作迁移期本地缓存 | 第三方音视频原文件随包分发 |
| App 经 manifest/lookup 拿 URL 后流式播放 | 把 Magic/GitHub 的 mp3 拷进工程 |
| 文本 JSON/TXT/CSV/EPUB 按需下载到本地缓存 | 把 `*.sqlite3` 任务库上传到 OSS |

## 个人网盘课程的私有 OSS 副本

剑桥原课沿用个人课表中的 `/api/netdisk/play/{import_id}`。接口先校验播放签名、有效期和导入记录的归属。已迁移的课返回临时 OSS 播放地址，最长两小时，且不晚于课表链接到期。未迁移的课继续走现有路径。

- 使用 `app.services.private_netdisk.object_key(row, sha256)` 生成对象键。私有对象单独存放在 `private/netdisk/v1/` 下，使用私有读写权限，禁止覆盖同名对象。保留原网盘导入记录，无需登记到公开课表。
- 切换前回读对象比对整片 SHA-256，检查匿名 GET 被拒绝、签名 Range 请求的首段、中段和尾段与原片一致。所有检查通过后，再将 `import_fingerprint(row)` 到原片 SHA-256 的映射并入 `private_netdisk.index_path()` 返回的 JSON 文件。
- 索引位于媒体目录同级的 `.private-netdisk/verified.json`。仅服务账号可读写，备份时保留它。更新时在同一目录写临时文件后原子替换。多实例共用同一份索引。不要写入账号信息、网盘路径或签名地址。
- 回退时只移除对应映射。下一次播放请求就会重新解析网盘原件，学习记录和原片均保留。已经发出的临时地址在到期前仍可能有效。

## 首页技能模块（秒播）

官方技能课（国际音标 / 美式音标 / 自然拼读 / 核心口语9000句）的视频与字幕落在：

```
media/course/{series_id}/{nn}/video.mp4
media/course/{series_id}/{nn}/en.srt
media/course/{series_id}/{nn}/zh.srt
```

App 打开单集时：

1. HEAD 探测 ECS `video.mp4` → 有则 **HTTP Range 流式秒播**（不下载整集）
2. 同步 GET ECS `en.srt` / `zh.srt` 进内存解析（小文件，无本机落盘）
3. ECS 缺视频时回退 B 站 **流式**播放（仍不「先下后学」）

运维：

```bash
# 从 shared_bilibili_subtitles 物化字幕到 course/
PYTHONPATH=/opt/acquireenglish/services/api \
  /opt/acquireenglish/services/api/.venv/bin/python \
  /opt/acquireenglish/tools/course_media/materialize_skill_subs_from_shared.py

# 本机 5060 Ti 镜像视频后再 scp 到 ECS（见 tools/course_media/mirror_skill_videos.py）
```

## 磁盘布局

```
{media_cache_dir}/
  foundation/{book_id}/{key}.mp3|.mp4
  reading/{pack_id}/{doc_or_slug}.mp3|.mp4
  reading/textbooks/{book_id}/book.pdf|book.json|audio/*.mp3  # K12 有声教材（本地点选上传）
  oral/...
  course/...
  misc/...
  misc/word_clips/{video_id}.mp4              # 单词卡教学短片（见 docs/WORD_CLIP_MEDIA.md）
  exam/{family_id}/{sha256[:2]}/{sha256}.ext   # 社区真题资料
  imports/{import_id}/study.m4a   # 外链课缓存，服务端生成
```


公开基址：`MEDIA_PUBLIC_BASE`（默认 `https://acquireenglish.curlhairai.com`）。  
启用 OSS 后，manifest 里的播放 URL 优先用 `OSS_PUBLIC_BASE`（或 `https://{bucket}.{endpoint}/…`）。

## 迁到阿里云 OSS

1. 控制台创建 Bucket（建议与 ECS 同区域，如 `oss-cn-guangzhou`），容量按套餐（如 500GB）。
2. 建 RAM 用户，授予该 Bucket 的 `oss:PutObject` / `GetObject` / `ListObjects` / `DeleteObject`（勿用短信专用 AK）。
3. Bucket 读权限：公共读，或私有 + CDN 回源；把对外 HTTPS 基址写入 `OSS_PUBLIC_BASE`。
4. 在 API 机 `services/api/.env` 配置：

```bash
OSS_ENABLED=1
OSS_ACCESS_KEY_ID=...
OSS_ACCESS_KEY_SECRET=...
OSS_ENDPOINT=oss-cn-guangzhou.aliyuncs.com
# Same-region ECS Put/Get/HEAD — Aliyun VPC internal (no public egress fee).
# App / signed playback URLs ALWAYS use OSS_ENDPOINT + OSS_PUBLIC_BASE (never -internal).
OSS_INTERNAL_ENDPOINT=oss-cn-guangzhou-internal.aliyuncs.com
OSS_REGION=cn-guangzhou
OSS_BUCKET=your-bucket
OSS_KEY_PREFIX=media
OSS_PUBLIC_BASE=https://your-bucket.oss-cn-guangzhou.aliyuncs.com
OSS_PUBLIC_READ=0
OSS_SIGNED_URL_TTL_SECONDS=21600
OSS_KEEP_LOCAL_CACHE=1
```

**启用内网 Endpoint 前先连通性检查**（同地域 ECS 才通；不通时务必留空 `OSS_INTERNAL_ENDPOINT`，否则上传/HEAD 会挂死）：

```bash
# 应在数秒内返回（403/404 也算通）；超时 = 内网不可达
curl -o /dev/null -w "%{http_code} %{time_connect}\n" --connect-timeout 3 \
  https://oss-cn-guangzhou-internal.aliyuncs.com/
# 广州生产机曾出现：公网 oss-cn-guangzhou 正常，但 -internal VIP（100.64/10）与
# 元数据 100.100.100.200 均超时 → 先别开内网，继续只用 OSS_ENDPOINT 公网。
```

5. 安装依赖并全量上传（约数 GB，可重复跑）：

```bash
cd /opt/acquireenglish/services/api
.venv/bin/pip install -q oss2
.venv/bin/python scripts/migrate_media_to_oss.py --dry-run
.venv/bin/python scripts/migrate_media_to_oss.py --skip-existing
systemctl restart acquireenglish-api
```

6. 抽查一条 URL（manifest / `OSS_PUBLIC_BASE/...`）能 Range 播放后，再把 `OSS_KEEP_LOCAL_CACHE=0`，并视情况清理 ECS 本地副本（`--delete-local-after` 仅在确认无误后使用）。

对象键：`media/{namespace}/…`（与本地相对路径一致）。任务库 `reading-tts-jobs.sqlite3` 等留在 ECS。

## API

- `GET /api/content/media/manifest?namespace=reading`
- `GET /api/content/media/lookup?namespace=reading&book_id=…&key=…`
- `POST /api/content/media/upload`（form: `namespace`, `book_id`, `key`, `file`）
- 社区真题：`GET/POST /api/community/exam-assets`（`exam` 命名空间，含文本/音视频）
- 兼容：`/api/foundation/media/*` → `namespace=foundation`
- 静态：`GET /media/{namespace}/…`

### Nginx `/media/` 必须指向 API 缓存目录

生产机 uvicorn 工作目录下的 `{media_cache_dir}` 通常是  
`/opt/acquireenglish/services/api/media/`。  
`location /media/` 的 `alias` 必须与此一致（见 `deploy/nginx/acquireenglish-media.conf`），  
不要指到空的 `/opt/acquireenglish/media/`，否则阅读/背词 TTS 会返回 200 URL 但播放 404。

## 上传示例

```bash
curl -X POST "$API/api/content/media/upload" \
  -H "Authorization: Bearer $ACQUIRE_API_TOKEN" \
  -F namespace=reading \
  -F book_id=magic \
  -F key=story-01 \
  -F file=@story-01.mp3
```

上传后 App 通过 `contentMediaManifest(namespace: 'reading')` 解析 `audio_url` / `video_url` 播放。

## 与阅读书库的关系

在线书库只拉取**文本**（OneStop / CEFR / Magic 文案 / Standard Ebooks EPUB）。配套朗读须运营上传到 `reading` 命名空间；客户端用 `readingContentMediaProvider` 查找，不从 GitHub 拉音频进包。

### K12 有声教材

本机 PDF + 同目录 MP3 经 `tools/k12_textbooks/` 打包上传到 `reading/textbooks/`。  
清单：`GET /api/reading/textbooks`；册次：`GET /api/reading/textbooks/{book_id}`。  
勿把整盘「教材」镜像进 ECS，只上传点选册次。详见该目录 README。

## 阅读页 TTS 预生成（手机不扛合成）

打开读物后，App 调用 `POST /api/reading/speech/pregen`，把**当前页**排队。5060 Ti worker（`tools/reading/tts_worker.py`，默认 **Qwen3-TTS**）逐句合成并上传 ECS；全站用户共享同一套 pack，勿在 API 上开启 `READING_ALLOW_ECS_TTS_DRAIN` 除非 GPU worker 停机。写入：

| 位置 | 用途 |
|---|---|
| `reading/tts/{voice}/{hash}.mp3` | 内容寻址共享缓存（全站复用） |
| `reading/packs/{doc}/{voice}/page-{n}.json` | 共享库：页→句→URL |
| `reading/personal/{user_id}/packs/...` | 个人库：该用户已就绪页指针 |

长篇小说 `book-pregen` **固定排队两套有感情音色**：女声 `longanfengyue`、男声 `longze_v3.1`，各自落到 `packs/{doc}/{voice}/`。`GET /api/reading/voices` 返回 `default_female` / `default_male` / `book_pair`。

下次打开同一页可直接播缓存 URL，避免手机端整本切句 + 现合成导致闪退。

## 教材发布权限

MEDIA_PUBLISHER_USER_IDS 默认值为 *，登录用户可以新增教材，同名冲突返回 409。配置 *,42 可额外允许账号 42 覆盖。只填数字 ID 时仅列出的账号可写，显式空字符串关闭教材写入。教材上传工具继续使用发布账号的 Bearer 令牌。未配置时，普通学习者的跟读和反馈上传仍可用，目录归属取自登录账号，文件名由服务器分配。公开教材清单排除 user_ 目录。清单过滤不能撤销已分享的文件地址。

通用设置备份不接收设备密钥、B 站会话和自定义服务地址。历史记录在读取时过滤，不批量删除数据库历史数据。独立的 B 站授权服务保持原逻辑。
