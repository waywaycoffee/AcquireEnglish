# AI 伴学五面：grill-me × teach 速查

通用技能安装与斜杠调用见 [agent-skills-usage.md](./agent-skills-usage.md)。本文只覆盖五大产品面——**先 grill 对齐决策，再 teach 沉淀教案**；不要一上来写完整功能实现。

## 硬约束（每轮都贴）

- 密钥只在广州 ECS `services/api/.env`；App 走 `/api/*` 代理。禁止引导正式用户填 DeepSeek / 百炼 / 腾讯 SOE。
- 音视频只走 OSS / API（`misc` / `reading` / `oral` / `course`…），禁止打进 APK。
- UI：暗色优先 + `AppDesignTokens`；Sheet/Dialog 用 `appWhite`，不要 `Colors.white`。
- `grill-me` / `teach` 均为 `disable-model-invocation: true`，必须显式 `/grill-me` 或 `/teach`。

## 路径与调用

| Skill | 路径 | 调用 |
|-------|------|------|
| grill-me | `.agents/skills/grill-me/` | `/grill-me`（内部转 `grilling`） |
| grilling | `.agents/skills/grilling/` | `/grilling` |
| teach | `.agents/skills/teach/` | `/teach <主题>` |

`teach` 会在**运行时当前目录**写 `MISSION.md` / `lessons/` 等。五面工作区建议：

```text
docs/skills/workshops/{companion-reading|photo-chat|video-watch|oral-course|word-tutor}/
```

## 何时用哪个

| 时机 | 用 |
|------|----|
| 产品边界、MVP、入口、与现有代码关系、失败态、配额、媒体/密钥路径未定 | **grill-me** |
| 决策已对齐，要可复用小课 / 讲解脚本 / 跟读句 / 纠错话术 | **teach** |
| 拍照句式已定、只调难度/源 | 直接用 `docs/skills/photo-learning-coach/`，不必再 grill |

## 功能 × grill-me × teach × 示例提示词

| 功能 | 现有锚点 | grill-me 用途 | teach 用途 | 粘贴提示词 |
|------|----------|---------------|------------|------------|
| 1. 数字人 AI 伴读（绘本 + 小说） | `tap_picture_book_reader_screen.dart`、`reading_reader_screen.dart`、`guided_lesson_layer.dart`、`study_oral_coach_tab.dart` | 绘本 vs 小说流程是否同一套；「伴读课」vs「随时问」；讲解→跟读→提问节拍；是否复用 GuidedLesson；配额/登录 | 一页/一章：词义、句型、跟读目标句、提问模板、纠错一句 | 见下 §1 |
| 2. AI 拍照识物（万物可聊） | `ai_tutor_photo_chat_screen.dart`、`/api/learning/scene-recognize`、`photo-learning-coach`、`course=数字人识物` | 识别→开聊→收藏→FSRS；与伴读课大厅关系；危险场景策略；VL 只走 ECS | 按物体族（动植物/交通/日常）出 BBC/Bob/Volka 三源小课 + ASK 反馈环 | 见下 §2 |
| 3. AI 视频陪看 | `pad_portrait_player_screen.dart`、`study_oral_coach_tab`、社区/导入片、`word_clips` | 暂停讲解 vs 旁白；跟读插队；字幕语言；片源授权；媒体 namespace | 按「一句对白」做微课：释义、文化点、跟读、一句替换表达 | 见下 §3 |
| 4. AI 口语课程生成 | `grammar_level`、`peer_oral_practice_screen`、`authorized_channel_course_builder`、`/api/pronunciation/*` | 生成单元结构（目标→示范→跟读→自由说）；难度；SOE 必经 ECS；生成内容存哪 | 一个技能一课（连读/弱读/语调）；例句可进剧场或口语教练 | 见下 §4 |
| 5. AI 单词陪学 | `word_clip_*`、`favorite_word_book_screen`、`docs/WORD_CLIP_MEDIA.md`、`/api/words/clips/*` | 词卡 vs 短片 vs 数字人讲解优先级；`cleared` 版权门；锁屏复习 | 一词一课：音形义 + 1 条 cleared 片例句 + 跟读提示 | 见下 §5 |

### §1 伴读

```text
/grill-me
产品：数字人 AI 伴读（绘本 + 长文/小说）。
现有：绘本 reader 的「伴读课·讲解→跟读→提问」、小说 reader 的「随时问伴读」、GuidedLessonLayer、StudyOralCoachTab。
请审问并对齐：绘本与小说是否共用同一会话状态机；MVP 只做绘本还是两边都做；讲解音频/口型媒体走 OSS 哪一 namespace；失败态禁止引导填密钥。
暗色 UI。先不要写实现。
```

```text
/teach 绘本伴读：一页三拍（讲解→跟读→提问）
工作区：docs/skills/workshops/companion-reading/
学员：小学高年级–初中，A1–A2。每课绑定一页图+一句跟读目标句；输出可进 GuidedLesson 的讲解稿与 ASK。
```

### §2 拍照识物

```text
/grill-me
产品：AI 拍照识物（万物可聊）。
现有：scene-recognize（ECS）、photo-learning-coach 三行输出、数字人识物课、收藏进 FSRS（photo_tutor: / 数字人识物）。
对齐：自由聊 vs 结构化「互动识词课」入口；一次最多物体数；危险场景中断策略；VL/TTS 密钥只 ECS。
先不要实现。
```

```text
/teach 拍照识物：交通工具族（入门→初中）
工作区：docs/skills/workshops/photo-chat/
严格遵循 docs/skills/photo-learning-coach/ 的 EN/ZH/ASK 与安全边界；产出可复用 reference 与 2 节 HTML 小课。
```

### §3 视频陪看

```text
/grill-me
产品：AI 视频陪看。
现有：竖屏播放器、数字人整集主题口语、word_clips 例句短片、导入片缓存走服务端。
对齐：陪看是「暂停弹讲解」还是「旁路数字人」；跟读是否插队 SOE；字幕中英；未授权片如何降级；媒体永不进 APK。
先对齐 MVP，不写代码。
```

```text
/teach 视频陪看微课：一句对白的释义+跟读+替换表达
工作区：docs/skills/workshops/video-watch/
假设片源已 cleared；每课一句，附时间戳字段占位；可映射到 word_clip 或口语教练。
```

### §4 口语课程生成

```text
/grill-me
产品：AI 口语课程生成（从主题/水平生成可练单元）。
现有：grammar_level 闯关包、peer oral、authorized channel course builder、/api/pronunciation（SOE on ECS）。
对齐：生成物是「静态课包 JSON」还是「会话即时生成」；评分维度；与语法闯关是否共用 pack 格式；生成调用 DeepSeek 仅 ECS。
先定边界。
```

```text
/teach 口语微课：连读 linking（A2）
工作区：docs/skills/workshops/oral-course/
每课一个可跟读句 + 错音反馈文案模板（用户可见文案勿提密钥）；引用高信任发音资源进 RESOURCES.md。
```

### §5 单词陪学

```text
/grill-me
产品：AI 单词陪学。
现有：word_clips 检索/播放、收藏词书、锁屏词片、OSS misc/word_clips、license cleared 门禁。
对齐：无 AI 时优先播 clip 还是数字人讲解；无 cleared 片时的降级；生成例句是否落库；与拍照识物收藏词是否合并复习队列。
先审问。
```

```text
/teach 单词陪学：高频动词 get（多义）
工作区：docs/skills/workshops/word-tutor/
一词最多 3 义项；每义 1 例句；标明可挂 word_clip 的字段；版权默认 pending_rights 除非已 cleared。
```

## 推荐首轮顺序

1. **数字人 AI 伴读** — 绘本/小说已有入口，决策树最短，定「伴读状态机」可辐射其他面。  
2. **AI 拍照识物** — 教练 skill + API 已在，grill 清产品入口即可开 teach。  
3. **AI 单词陪学** — 依赖版权与 clip 供给，宜早定降级策略。  
4. **AI 口语课程生成** — 与 grammar_level / SOE 耦合深，适合伴读形态稳定后再 grill。  
5. **AI 视频陪看** — 授权与交互最重，放最后；语料可先用 `/video-transcribe`。

单次会话建议：**只 grill 一个面** → 用户确认共享理解 → 另开对话 `/teach` 建对应 workshop。

## Agent 行为清单

用户说「用 grill-me / teach 做伴读|识物|陪看|口语课|单词陪学」时：

1. 读本文件对应行 + 上表锚点代码（事实自查，勿问用户可查之事）。  
2. grill：按 `grilling` 一轮抛出整个 frontier（题号 + 推荐答案）；未确认前不写功能代码。  
3. teach：先确认/写入 `MISSION.md`，工作区放在 `docs/skills/workshops/...`，产出短 HTML 课 + reference。  
4. 不把密钥、媒体打进 App；用户可见错误用「评测服务暂未开通 / 请先登录 / 请稍后重试」。
