# OpenList 网盘美剧 → App「美剧学英语」接入计划

> 日期：2026-12-06  
> 状态：**可执行方案** · Pilot **DH + Friends** 高光已 ingest（DH 5/5 双语；Friends 5/5 video-only；softsub 待 5060 Ti SSH）· 见 `ai_teacher_content_ops_playbook.md` §11  

> 约束：V1.3 源站播 + OSS softsub；密钥只在 ECS；`unique_media`；口语/可跟读优先；NeonClipping **defer**（见 `tools/video/out/neonclipping_meiju_plan.md`）；并行 CEFR audit **只读不改**

---

## 0. 一句话结论

**整季留在你的网盘（经 OpenList 流式播）；OSS 只存 EN+ZH softsub（+封面）；学习面以「短高光窗 / 对话场景」进 Drama hub + shadowing，不以整集灌兴趣矩阵。** 仓库已有绝望主妇试点链路，扩库 = 盘点路径 → 注册剧集 → 抽/译字幕 → 写 highlight 窗 → App 剧场入口 → 先跑 1 部。

---

## 1. 现状地图：网盘 / OpenList → 播放 → 学习面

### 1.1 片源与播放

| 层 | 路径 / 路由 | 做什么 |
|---|---|---|
| OpenList 客户端 | `services/api/app/services/openlist_client.py` | `fs_get` / list；签发上游直链 |
| 用户绑定网盘 | `user_netdisk_bindings` · `models.py`；`/api/netdisk/*` | 百度/夸克等自有盘挂载（无分享链导入） |
| 流式播放 | `GET /api/netdisk/play/{import_id}`（`routers/netdisk.py`） | 验签 → 302 到 OpenList/`raw_url`（已迁 OSS 的发布集会优先 OSS） |
| 导入 UI | `apps/mobile/.../netdisk_import_sheet.dart` | 检查 `openlist_configured` → 绑定 → 选路径导入为 `netdisk-series-*` |
| 片源徽章 | `video_source_badge.dart` | `oss \| bilibili \| youtube \| openlist` |
| 兴趣散片入库 | `tools/video/ingest_video.py add --source openlist` | 事实层 catalog 行；**非整季** |
| PRD 口径 | `docs/product/skill-driven-video-oss-ingest-prd.md` §0.1 | 网盘：**OpenList 播 + OSS 只字幕** |

### 1.2 Softsub（EN+ZH）

| 层 | 路径 | 做什么 |
|---|---|---|
| App 解析 | `apps/mobile/.../softsub_resolver.dart` | 同目录侧车 / OSS / API 拉 EN·ZH |
| 挂字幕入库 | `ingest_video.py attach-subs --push-oss` | 本地 SRT → ECS → OSS |
| 确认后批量 | `auto-pipeline` / `backfill-subs`（`README_INGEST.md`） | 软字幕 → ECS DeepSeek 互译 → OSS → reanalyze |
| 剧集高光切窗 | `scripts/ingest_drama_highlight_clips.py` | OpenList 读 mkv+侧车 SRT → 切短 clip + 切片字幕 → OSS `course/{slug}/hl/` |

### 1.3 美剧 / 学习面（App）

| 面 | 入口 | 数据 |
|---|---|---|
| **剧场（主入口，复用）** | Library → `DramaHubScreen` | 策展 `kDramaCatalog`（`drama_catalog.dart`）+ 用户导入 `netdisk-series-*` + 公开发布课 |
| **高光短课** | 同 hub；`drama_highlights_provider` → `/api/drama/highlights?series=` | `drama_highlights.json` → OSS 短窗；`drama_highlights_course_builder.dart` 并入 catalog |
| **跟读 / 影子** | 播放器 `StudyModeTab.shadowing`（landscape/portrait player） | 依赖可用 EN softsub（+可选 SOE 走 ECS） |
| **兴趣 film** | 兴趣矩阵 `topic=film`（`ingest_video` / classified catalog） | **仅短片 / 已切学英语片**；`series_id != null` **不进**兴趣（PRD） |
| **词卡影视窗** | word_clips / wordcard PRD | 字幕检索 5–10s；不存整片 |
| **公开授权剧** | `published_netdisk_series` + `published_series.py` | 运营批准后全员可见；仍可 OpenList 兜底 |

### 1.4 已跑通的样板（务必对齐）

| 样板 | 说明 |
|---|---|
| `desperate-housewives` | OpenList S01 路径硬编码在 `ingest_drama_highlight_clips.py`（`_DH_S01_BASE`）；人工窗在 `services/api/data/drama_highlights.json`；App 剧场有卡片别名匹配 |
| Friends 等 | `kDramaCatalog` 已有元数据海报；**整季播放靠用户网盘导入匹配别名**；兴趣侧已有 B 站学英语短片（勿再下整季） |

```
网盘剧集目录
    │ OpenList mount
    ▼
ECS OpenList ──fs_get──► /api/netdisk/play ──302──► 端上播放器
    │                         │
    │ 侧车/内嵌 EN(+ZH) SRT    │ softsub_resolver
    ▼                         ▼
OSS softsub (+ 可选 hl 短 clip)   跟读 / 双语字幕
    │
    ├─ drama_highlights.json → /api/drama/highlights → Drama hub 短课
    ├─ series 整集 → netdisk-series / published（追更新·剧场）
    └─ 短窗 loose（无 series_id）→ ingest_video → 兴趣 film（慎用、控量）
```

---

## 2. 推荐端到端架构（他们的网盘美剧库）

1. **Cataloging（剧集身份）**  
   - 每部剧：`series_id` / `series_slug`（如 `friends`）、`season`/`episode`、`license_status`（自有盘学习用标 `cleared` 仅当确为自有授权；公网分发必须另审）。  
   - **整集事实层带 `series_id`** → 只进剧场 / 追更新 / 导入课，**禁止**进兴趣矩阵（`unique_media` + PRD）。  
   - 兴趣 film 只收：**已切短窗** 或站外已有学英语短片（B 站等），且无 `series_id`。

2. **播放**  
   - 默认：OpenList 流式（`/api/netdisk/play`）；不把整季 mp4 镜像进 OSS/APK。  
   - 例外：`drama_highlights` 短窗（约 1–3 min）可切到 OSS `course/{slug}/hl/`，便于稳定跟读与离线友好。

3. **Softsub EN+ZH**  
   - 优先：网盘侧车（`.eng.srt` / `.srt` / `.zh.srt`）或内嵌轨抽取。  
   - 缺 ZH：ECS DeepSeek 译制（`backfill-subs` / `ecs_deepseek_translate_srt.py`），密钥不出 ECS。  
   - 双侧都缺：本机 5060 Ti WhisperX → EN，再 DeepSeek → ZH；**不**把 ASR 密钥塞进 App。

4. **学习窗（优先于整集倾倒）**  
   - 人工/字幕 cue 定义 `start_ms`/`end_ms` → 扩展 `drama_highlights.json` → `ingest_drama_highlight_clips.py --skip-existing`。  
   - NeonClipping **不**作主剪辑（已 defer）；若日后只取 Dialogue 候选窗，仍须映射进上述 manifest。

5. **CEFR / 受众**  
   - 有 **EN softsub** 后：`ingest_video.py skill-analyze`（或 `run_skill_ingest.py`）→ `level` / `skill_tag`（偏 `shadowing` / `oral_scene`）/ ages。  
   - 与并行 CEFR audit：**只读**共享 catalog；本计划不改 audit 产物。

6. **App UX**  
   - **不新开一级「美剧学英语」Tab**；强化现有 **剧场**（`DramaHubScreen`）：海报（`kDramaCatalog`）→ 导入解锁整集 **或** 直接播 highlights 短课 → 播放器跟读。  
   - 兴趣 film：少量「美剧学英语短片」作引流，不替代剧场。

7. **版权红线**  
   - 不把版权整季下进 git / APK / 默认 OSS。  
   - 公网 `published_netdisk_series` 须运营授权；用户自盘学习走绑定导入。

---

## 3. 分阶段行动（可勾选）

### Phase 0 — Inventory 网盘（用户 + 一次人工）

- [ ] 确认网盘类型：百度 / 夸克 / 阿里 / 115（OpenList driver 已支持这些名）。  
- [ ] 确认 ECS 上 `OPENLIST_BASE_URL` + `OPENLIST_ADMIN_PASSWORD` 已通（App 导入页 `openlist_configured`）。  
- [ ] 导出目录树（剧名 / 季 / 集 / 是否有 `.eng.srt` `.srt`）：**路径布局样例**发给自动化，**不要**拷贝媒体进仓库。  
- [ ] 选定 **pilot 1 部**（建议：已有别名的 `friends` / `modern-family`，或继续扩 `desperate-housewives` 窗）。

**产出**：一份「剧 → OpenList 绝对路径 → 字幕有无」表（可放本机笔记；勿 commit 版权片）。

### Phase 1 — Register OpenList sources

- [ ] 用户在 App：绑定网盘 → 导入 pilot 剧根目录 → 生成 `netdisk-series-*`（剧场匹配 `matchAliases`）。  
- [ ] 若要对全员开放：走 `published_netdisk_series` 审批（运营），仍保持 OpenList 播为主。  
- [ ] 可选：对**单集短学习窗**（非整集）  
  ```bash
  python3 tools/video/ingest_video.py add \
    --source openlist --id '<path-hash-or-stable-id>' \
    --topic film --level A2 \
    --title 'Friends S01E01 — coffee shop (90s)' \
    --license cleared \
    --notes 'highlight window only; series stays on openlist'
  ```  
  整集**不要** `add` 进兴趣；用剧场 series 身份。

### Phase 2 — Subs（EN+ZH → OSS）

- [ ] 有侧车：从 OpenList 拉 SRT（ingest 脚本或临时 ECS 拉取）→  
  `ingest_video.py attach-subs --id … --en en.srt --zh zh.srt --push-oss`  
  或高光管线内切片字幕（已有）。  
- [ ] 仅有 EN：`backfill-subs` / DeepSeek 出 ZH。  
- [ ] 皆无：本机 WhisperX（5060 Ti）→ EN → ECS 译 ZH → OSS。  
- [ ] 验证 App：`softsub_resolver` 起播即出双语。

### Phase 3 — Highlights（短学习窗）

- [x] Pilot 10 窗写入 `drama_highlights.json`（DH 5 + Friends 5）。  
- [x] `ingest_drama_highlight_clips.py` 已参数化 series layout / `--allow-missing-subs`。  
- [x] ECS ingest 2026-12-06：DH 5/5 video+EN+ZH；Friends 5/5 video（无 softsub）。  
- [x] `GET /api/drama/highlights?series=` 返回 5+5；`oss-redirect` 允许 `course/*/hl/`。  
- [ ] Friends WhisperX→DeepSeek softsub（5060 Ti SSH 恢复后）。  
- [ ] App 剧场 upsert / 跟读冒烟（Friends 需 EN softsub）。

### Phase 4 — App entry（无新 Tab）

- [ ] `kDramaCatalog`：pilot 已有则只核别名；新剧加一条元数据 + OSS 封面（`/media/misc/drama-covers/`，不进 APK）。  
- [ ] Drama hub：用户可见「海报 → 高光短课可学 / 导入后解锁整集」。  
- [ ] 播放器默认引导 **跟读**（已有 shadowing tab）；不改交互大框架。  
- [ ] 兴趣 film：最多挂 1–2 条短窗引流；遵守 `unique_media` 与「有 series_id 不进兴趣」。

### Phase 5 — Pilot 1 show（验收）

| 验收项 | 标准 |
|---|---|
| 播 | OpenList 流式或 hl OSS 短窗可播，无 APK 内嵌视频 |
| 字 | EN+ZH softsub 可切换，跟读句级可用 |
| 剧场 | 海报匹配导入系列或 highlights course 出现 |
| 兴趣 | 未把整季灌进 film 矩阵 |
| 密钥 | 无端上腾讯/DeepSeek 密钥提示 |

建议 pilot 顺序：**(A) 扩绝望主妇窗**（路径已通）或 **(B) Friends：用户导入整季 + 3 个人工高光窗**（catalog 已有卡片）。

### Phase 6 — 规模化（试点绿后再做）

- 路径映射表（多剧 OpenList base）。  
- 半自动「SRT 对话密度 → 候选窗」再人工确认（仍非 NeonClipping 主路径）。  
- `skill-analyze` 批跑 CEFR；与 audit 对齐但不抢写。  
- word_clips 从高光字幕抽词。

---

## 4. 用户须提供 vs 自动化已有

### 你必须提供

| 项 | 说明 |
|---|---|
| OpenList 是否已通 | ECS `OPENLIST_*`；App `/api/netdisk` 状态里 `openlist_configured` |
| 网盘类型 + 账号绑定 | 百度/夸克等；用户在 App 完成 OAuth/绑定 |
| 目录布局 | 例：`/mount/美剧/Friends/S01/S01E01.mkv` + `S01E01.eng.srt` |
| Pilot 剧名 | 先 1 部；优先 catalog 已有别名的 |
| 授权边界 | 仅自用学习 vs 要 `published` 给全员（后者需明确许可） |
| 高光窗偏好（可选） | 哪几集、日常对话/搞笑/慢语速 |

### 自动化 / 仓库已有（不必重造）

| 能力 | 命令 / 模块 |
|---|---|
| OpenList 播 | `/api/netdisk/play` + `OpenListClient` |
| 剧场 UI | `DramaHubScreen` + `kDramaCatalog` |
| 高光 ingest | `ingest_drama_highlight_clips.py` + `drama_highlights.json` + `/api/drama/highlights` |
| 散片/短窗登记 | `ingest_video.py add --source openlist` |
| Softsub 上云与译制 | `attach-subs` / `auto-pipeline` / `backfill-subs` |
| 技能/CEFR | `skill-analyze`（有 EN softsub 后） |
| 跟读 | 播放器 shadowing + ECS SOE |

---

## 5. 与 NeonClipping / CEFR audit 的边界

| 主题 | 本计划 |
|---|---|
| NeonClipping | **Defer** 主路径；见 `neonclipping_meiju_plan.md` |
| CEFR audit 产物 | **只读**；不改 `learning_value_cefr_audit.*` |
| 兴趣矩阵 top-up | 不把网盘整季当 film 填格 |

---

## 6. 风险与门禁

| 风险 | 缓解 |
|---|---|
| OpenList/百度直链不稳 | 短窗上 OSS；整集保留 OpenList + 本地缓存策略（现有 `netdisk_local_download`） |
| 无字幕剧 | 先跳过或本机 WhisperX；不阻塞剧场导入 |
| 版权投诉 | 默认私有导入；`published` 严审；OSS 不堆整季 |
| catalog 膨胀 / 重复 | `unique_media`；系列媒体不进兴趣 |
| 路径写死绝望主妇 | 扩剧前先做 `--openlist-base` 小改 |

---

## 7. 下一步（等人拍板）

1. 回复：**网盘类型**、**OpenList 是否已通**、**pilot 剧名**、**目录是否已有 EN/ZH 侧车**。  
2. Phase 0 盘点表齐后，按 Phase 1→3 跑通 1 部（优先扩现有 DH 或 Friends 三窗）。  
3. 仅当扩剧需要时，加 `ingest_drama_highlight_clips.py` 的 base-path 参数（小 glue）；**不**开新 App 模块。

---

## 已定调（内容策略锁）

**站外持续产出「靠谱 AI 伴读老师」短内容（教学讲解 + 短引用）→ 导流 App；网盘整季只作原料；精华短片上 B 站（主）/ 小红书（辅）；App 内播片必有伴学。**

可执行运营手册（persona、单集模板、pipeline、30 天节奏、版权/质量门、1 剧×5 片 pilot、non-goals）见：

→ [`tools/video/out/ai_teacher_content_ops_playbook.md`](./ai_teacher_content_ops_playbook.md)

本文件仍只管：**OpenList 原料 → softsub / highlights → App 剧场学习面**；站外成片与发布节奏以 playbook 为准。NeonClipping 主路径、整季上 OSS、flashcards 主线均为 **non-goals**（详见 playbook §8）。
