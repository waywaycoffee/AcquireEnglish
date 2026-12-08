# 值得借鉴的改进计划

日期：2026-12-09  
依据：[competitor-static-rea.md](./competitor-static-rea.md)（以这份静态报告为准）、[PRD.md](./PRD.md) 里和口语课、视频学习有关的章节。  
本文只规划产品行为。不改 App 代码，不提交，不打 APK。

## 一句话目标

看完一集，用这集字幕做一段约 5 分钟的短口语，并带走本集单词卡；口语课从一份一周计划来，按我们自己定的节拍上完。会话门口和硬字幕向导留到后面。

## 现状

### 已有能力

导入、播放、跟读、补字幕、口语课都在，缺的是把它们接成闭环。

| 能力 | 落点 |
| --- | --- |
| YouTube / B 站 / 本地 / 网盘导入 | `apps/mobile/lib/features/import_course/presentation/course_import_entry.dart`（`CourseImportActionButtons`） |
| 双语播放、句末暂停 | `apps/mobile/lib/features/player/presentation/pad_portrait_player_screen.dart`、`pad_landscape_player_screen.dart` |
| 单句循环、AB 循环、整段循环 | `apps/mobile/lib/features/player/presentation/widgets/study_loop_sheet.dart` 的 `StudyLoopMode`（`off` / `sentence` / `ab` / `full`）。竖屏、横屏播放器都接了这套设置 |
| 跟读 / 配音 | `apps/mobile/lib/features/player/presentation/shadowing_practice_screen.dart`，从播放器「跟读」进入，不占用字幕列表 |
| 发音评分对话框 | `apps/mobile/lib/features/player/presentation/widgets/pronunciation_assessment_dialog.dart`。跟读页、引导课都会打开它 |
| ASR 补字幕 | `asr_subtitle_service.dart`、`asr_subtitle_job.dart`、`asr_subtitle_cache.dart`、`local_whisper_asr.dart`、`hardsub_asr_repair.dart` |
| 硬字幕 OCR 采样 | `ocr_subtitle_sampler.dart` 用 ML Kit 扫画面下方一条带（默认 `bottomBandRatio = 0.48`）。模型包在 `local_ocr_models.dart`。流水线阶段在 `bilingual_subtitle_helpers.dart` |
| 用户可拖的字幕带 | `widgets/hardsub_mosaic_cover.dart` 的 `HardsubMosaicBand`。现在用来**挡住**烧录字幕，不是向导里的「这就是字幕带，开始识别」 |
| 行笔记、生词、本集单词卡 | 播放器里 `_lineNotesByStartMs`；列表在 `widgets/player_subtitle_list.dart`。单词卡是 `domain/episode_word_cards.dart` 的 `buildEpisodeWordCards`，展示在 `widgets/study_word_cards_tab.dart` |
| 播放页里的口语 | `pad_portrait_player_screen.dart` 的 `_openOralCoach`：暂停视频，底部弹出 `StudyOralCoachTab`，情景是 `video_line`（当前句及邻近字幕） |
| 口语入口 | `oral_hub_screen.dart`：数字人陪练、核心口语 9000 句、双人口语、音素示范。没有「本周计划」 |
| 情景种子 | `domain/learning_scenario.dart`：`freechat`、`video_line`、`exam_interview` 等，同一份列表 |
| 引导课步骤（另一套节拍） | `domain/tutor_lesson_steps.dart`：开场 → 讲解示范 → 跟读 → 替换 → 场景对话 → 小结。`guided_lesson_layer.dart` 另有讲解 / 提问 / 反馈状态，脚本来自 `/api/learn-loop/lessons/basic` |
| 播放页学习条 | `widgets/study_plan_bar.dart`：看懂 → 精读 → 输出 → 复习。这是看视频时的条，不是一周计划 |
| 入学已有的画像 | `onboarding/domain/onboarding_profile.dart`：兴趣（旅行、影视、职场等）、年龄段、学习焦点。没有「答完就生成一周口语计划」 |
| 今日基础课 | `services/api/app/routers/learn_loop.py` 的 `GET /api/learn-loop/lessons/basic/today`。按材料和日期取一节，不是一周计划 |
| LiveKit 全双工 | `digital_human/data/livekit_oral_client.dart`，由 `StudyOralCoachTab` 调用。产品默认仍是按住说话；全双工有开关 |
| 聊天里的计时和报告 | `StudyOralCoachTab` 里 `_sessionBudget` 固定 3 分钟；结束时 `_showRoundSummary` 在**同一个聊天页**上弹出「本轮练习报告」 |

一集播完时，竖屏在 `pad_portrait_player_screen.dart` 里若是整段或 AB 循环就重播，否则 `_stopVideo()`。横屏在 `pad_landscape_player_screen.dart` 里直接停。没有结束页，也不会用整集字幕打开短口语或单词卡。

循环是播放器上的一种模式，不是某一行字幕自己的开关。`StudyLoopMode.sentence` 会循环当前句，字幕列表只是高亮正在循环的行。

### 缺的闭环

1. 视频结束之后，没有一页把「用这集字幕开口」和「本集单词卡」摆在一起。口语现在是播放中途的底部弹层，话题是当前句，不是整集。
2. 口语课没有一份计划。入口是四张独立卡片；`TutorLessonStep`、引导课状态、播放页「看懂/精读/输出/复习」各走各的，没有「问卷 → 一周 → 同一节拍」。
3. 时间到和报告都画在聊天页里面。自由聊和正式课共用那 3 分钟。考试口语只是情景种子 `exam_interview`；笔试在 `exam/presentation/exam_select_screen.dart`，和口语引擎分开，这是对的，本期不要并成一个页面。
4. 硬字幕没有「画出字幕带 → 认出行 → 行笔记和生词」的向导。OCR 按固定下沿比例采样；马赛克带只负责遮挡。

### 明确不做

- 积分、VIP 墙、打卡排行。已有会员额度（`membership/domain/oral_explore_entitlements.dart`）保持原样，不拿它当课的门口。
- 儿童口语模式。入学里的年龄段继续只给内容分架用，不做成另一套儿童产品。
- 同声传译、磁力 / BT、NAS、转码服务。导入仍只保留现在的 YouTube、B 站、本地、网盘。
- 3D 高斯溅射模型不打进 APK。数字人继续用现有 `CoachAvatarStage` / 脸部格子，不引入 ply 模型。
- 不拆加固包，不拷对方源码、类名、资源名。
- 云端密钥只在 ECS。新的出题、计划、评分都走已有登录后的 `/api/*`。不要求用户在设置里填 DeepSeek、百炼或腾讯云密钥。PRD §9 里「用户自备 Key」和这条冲突，实现时以 ECS 代理为准。
- 新界面用 `AppDesignTokens`（`softWhite` 底、`appWhite` 卡片）。底部弹层和对话框的 `backgroundColor` 用 `AppDesignTokens.appWhite`。深色为默认，浅色同一套颜色也要可读。

## 阶段 1 — 一集看完再开口

依赖：无。直接用现有字幕、口语 Tab 和单词卡。

这是我们自己的结束行为：播完停在一页上，提供两件事。灵格清单里结束页、学习页、角色扮演排在一起，谁打开谁没有调用证据，这里不照搬那些类名，也不假设对方真的这样跳。

### 用户看到什么

竖屏或横屏把一集放到结尾（且不是整段循环、AB 循环在重播）时，视频停下，盖上一张结束页：

- 标题是这一集的课名 / 集名。
- 主按钮：「用这集练 5 分钟」。打开短口语，角色扮演，材料是这一集字幕，不是当前一句。
- 次按钮：「本集单词卡」。打开这一集已经能生成的单词卡，点卡片能跳回那一句。
- 第三个动作只是「重播」或「返回」，不把用户关在结束页里。

短口语大约 5 分钟后停。停的时候仍用现在的聊天内小结即可；把报告搬到聊天页外面是阶段 3 的事。

### 改哪些现有表面

- `pad_portrait_player_screen.dart`、`pad_landscape_player_screen.dart` 里 `player.stream.completed` 的监听：在「停视频」之后打开结束页。整段循环和已设好的 AB 循环保持现在的重播。
- 短口语仍是 `StudyOralCoachTab`。结束页传入本集字幕摘录（有长度上限）和 `episodeId`。在 `learning_scenario.dart` 增加我们自己的情景（例如围绕本集人物和情节说话），不要新做一套聊天页。
- 这 5 分钟只作为这次入口的时长参数。不要改掉 `StudyOralCoachTab` 里现成的 3 分钟 `_sessionBudget`，否则播放中途打开的口语和自由聊会一起变长。
- 单词卡仍调用 `buildEpisodeWordCards`，展示仍用 `StudyWordCardsTab`。结束页只负责打开它。

### 不改什么

- 不重做单句循环、AB 循环、跟读页、ASR / OCR。
- 不改 `course_import_entry.dart`。
- 不在结束页做讲解、发音重试、小测。那是阶段 2 的课节。
- 不新增播放器 Activity，不复制对方的结束页类名。

### 完成标准

1. 有字幕的一集正常播到结尾，竖屏和横屏都出现结束页，视频不再继续放。
2. 打开整段循环或 AB 循环时播完仍按现在的规则重播，不出现结束页。
3. 「用这集练 5 分钟」能开口，外教用的是这一集的句子，而不是只拿当前一行。约 5 分钟后会话停住。
4. 「本集单词卡」列出的词来自 `buildEpisodeWordCards`，点一张卡能回到对应字幕时间。
5. 没有字幕的一集：结束页说明暂时不能开口，不假装生成了角色或单词。

### 第一期最小切片

只做上面的结束页、一个本集情景、以及现成单词卡。角色扮演用现有按住说话。不在这一刀里改 LiveKit 进房，也不做一周计划。

## 阶段 2 — 口语课从一份计划来

依赖：阶段 1。课节里的讲解使用阶段 1 已经能稳定拿到的本集字幕。没有视频材料的日子，用现有 `/api/learn-loop/lessons/basic` 的脚本文字，不另做字幕源。

节拍是我们自己定的，写在产品里按这个顺序走：**讲解（字幕跟时间轴）→ 开口 → 发音重试 → 小测**。Midoo 能对上的是讲解、音频、弹幕、重播这些 Part 名称，以及 Quiz、Drill 这种课型标签；「讲解 → 练习 → 小测 → 音频」的切换顺序没有被证明。实现时不要把那个顺序写成对方已经如此，也不要照搬 `PlanTemplate*` 的类名。

自由聊单独计时。考试口语和面试口语是同一口语引擎上的两种情景，不是另一个 App，也不是 `exam_select_screen.dart` 那套笔试。

### 用户看到什么

1. 口语入口（`oral_hub_screen.dart`）多一张「本周口语」。没有计划时，先做一张短问卷：水平、目标（从现有兴趣里收窄，例如旅行、职场、日常、影视）。答完看到 7 天，每天一行：材料名 + 「开始」。
2. 点进某一天，只走四步，步与步之间有明确的「下一步」，不能跳过发音重试直接算上完：
   - **讲解**：有视频就显示 1～3 行字幕和它的起止时间，并可从播放器听这一小段；没有视频就显示基础课脚本里的目标句。
   - **开口**：就这几句跟老师说，仍用 `StudyOralCoachTab` 或跟读页里已有的开口，二选一，最小切片只用一个。
   - **发音重试**：用现有评分对话框。低于该句已有的通过分（引导课问题上的 `passScore`，缺省按现有 80）时，再练一次同一句，然后进入小测。不无限重试。
   - **小测**：有字幕就用 `StudyPracticeTab` 出少量填空 / 选择；只有脚本就用引导课里已有的 `DhQuestion` 选择题。最小切片一天只用其中一条。
3. 「自由聊」仍从数字人陪练进，计时和课节分开。到点只结束自由聊，不清掉本周计划。
4. 「考试口语」「面试口语」是计划或陪练里的模式：换 `learning_scenario.dart` 里的目标和提示词，界面仍是同一个陪练。笔试选择页不动。

### 改哪些现有表面

- `oral_hub_screen.dart`：增加本周计划入口。卡片样式跟现有 `_OralEntryCard` 一样，走 `AppDesignTokens`。
- 问卷字段复用 `onboarding_profile.dart` 的兴趣和已有水平，不新做一套注册流程。
- 七天计划第一期可以只存在本机。要多设备同步时，挂到已有 `GET /api/learn-loop/lessons/basic/today` 的材料约定上，按天取一节。不新开计划微服务，也不照搬对方的 `/app/v4/plan/generate`。
- 课节编排是薄的一层：按顺序打开现有讲解材料、开口、评分对话框、小测。不替换 `TutorLessonStep` 的六个枚举；那套「每天一节课」继续给已选材料的正式课用。新节拍只服务「本周计划」这一条入口。
- `StudyOralCoachTab`：当情景是 `freechat` 时使用自己的计时，与计划课节的时长分开。阶段 2 仍可以把到点提示留在聊天页里。

### 不改什么

- 不改播放器循环、跟读录音、ASR、OCR。
- 不把 `study_plan_bar.dart` 的「看懂 / 精读 / 输出 / 复习」改成这四步。那条留在看视频时。
- 不改笔试模块 `features/exam/`。
- 不引入自动开麦或端侧 VAD 模型。开口继续按住说话；全双工仍只走现有开关。
- 不在这一阶段把报告或「时间到」搬出聊天页。

### 完成标准

1. 未答问卷时，口语入口进的是问卷；答完能看到 7 天，关掉重进仍然在。
2. 任意一天从讲解走到小测，顺序固定为上面四步；中途离开再进来，停在未完成的那一步。
3. 讲解步能看到字幕（或脚本句）和对应时间；开口步能说出声音并留下一轮记录；评分不够时同一句会再出现一次评分对话框；小测能判对错。
4. 自由聊的剩余时间和计划课节的剩余时间互不影响。把自由聊用到点，不影响当天课节的进度。
5. 考试口语和面试口语都能打开，且都进 `StudyOralCoachTab`（或同一引导课层），只是目标和开场不同。笔试页的路由和选项保持原样。

### 第一期最小切片

问卷 + 本机 7 天列表 + 一天四步走通一条材料（优先：阶段 1 那一集的字幕）。自由聊只把计时从课节里拆开。考试 / 面试先各加一个情景提示，不另做报告页。不做计划生成轮询，不做弹幕，不做任务地图。

## 阶段 3 — 对话的门口和出口（后续）

依赖：阶段 2。先有一份会结束的口语会话，再把「时间到」和「报告」从聊天页拿出去。没有阶段 2 的课节，这一阶段没有可离开的会话。

Hi Echo 清单里进房委托页、时长用尽页、报告离开页是分开登记的。静态结果看不到谁调用谁，也看不到分数是每轮还是结束时才请求。下面是我们要做的页面划分，不是把那些类名搬过来。

### 用户看到什么

- **门口**：从计划或自由聊点进去，先到一页很短的准备页，再进入现在的聊天。准备时若老师还在接通，播放一段几秒的短视频，而不是只转圈。
- **出口**：时间到，或用户主动结束，先离开聊天，再在外面的一页看到报告（开口次数、发音、待复习）。聊天页本身不再叠「本轮练习报告」对话框。
- **任务地图**（可做可不做）：一周以上的路线用我们自己的网页，放在 WebView 里。每日课节仍然是现在的原生四步，不把课节画进网页。

### 改哪些现有表面

- `StudyOralCoachTab._showRoundSummary`：对话框改成结束后的独立一页，并由调用方在聊天路由之外打开。顺手把这份小结里硬编码的浅色字改成 `AppDesignTokens`。
- 计时到点的处理留在 Tab 里计算，但到点后 `pop` 聊天，再打开出口页。
- 准备页放在进入 `StudyOralCoachTab` / `GuidedLessonLayer` 之前。接通仍用 `livekit_oral_client.dart` 的现有 token，不改房间协议。
- 短视频上传到 OSS 的 `oral` 命名空间，App 经现有媒体清单拿 URL 再播。文件不放进 `apps/mobile/assets`，不打进 APK。

### 不改什么

- 不重做 LiveKit 房间、评分接口、数字人形象。
- 不做同声传译，不增加第二条语音识别栈。
- 不把笔试报告并进这页。口语报告只覆盖口语会话。
- 任务地图没有内容时可以不做网页，不影响门口和出口。

### 完成标准

1. 计划课和自由聊都是：准备页 → 聊天 → 聊天关闭 → 报告页。报告页上能看见这一轮的开口次数。
2. 在聊天页里找不到「本轮练习报告」对话框。
3. 断开网络或 token 失败时，准备页给出「请稍后重试」，不播放损坏的视频，也不卡在转圈里。
4. 准备视频的 URL 来自 API / OSS，安装包里没有这段 mp4。

## 阶段 4 — 硬字幕向导（后续）

依赖：阶段 1 的行笔记和单词卡已经能从字幕行打开。不依赖阶段 3。因为它要改同一套播放器，所以排在第一期闭环之后，避免和结束页抢一次改动。

小鹦看看的 OCR 页名像一条向导，但页和页之间没有调用证据，也不能证明每一步都进了 `OcrService`。向导顺序按我们自己的四步来：**画出字幕带 → 用现有 OCR 采样 → 核对行 → 进入已有的行笔记和生词**。

单句循环和 AB 循环已经能用，不重做。缺的只是「循环是某一行字幕上的设置」。

### 用户看到什么

硬字幕课（画面里有字、没有可点的软字幕）上，用户可以打开向导：

1. 在画面上拖出字幕带。手势和现在的马赛克带相同，但这一步的结果是「识别这一条」，不是只把字遮住。
2. 沿这条带做现有的抽帧 OCR，列出认出的行和时间。
3. 用户改错字之后，这些行进入现在的字幕列表。
4. 从某一行写下笔记，或把词收进本集单词卡。这两件事用现成的 `_lineNotesByStartMs` 和 `buildEpisodeWordCards`。

字幕行上增加一个循环开关：打开后只循环这一行的起止时间。播放器里原有的「循环模式」表仍可切单句、AB、整段；行开关只负责把单句循环钉在被点的那一行。

### 改哪些现有表面

- 向导入口加在硬字幕空状态上（播放器里已有「画面内已有字幕，请先语音识别」这类文案的位置）。
- 选区复用 `HardsubMosaicBand` 的拖动，把得到的上下沿传给 `OcrSubtitleSampler`，替换写死的 `bottomBandRatio`。识别引擎仍是现有 ML Kit 采样，不新做 OCR 服务。
- 行循环开关加在 `player_subtitle_list.dart` 的行上，写入现有 `StudyLoopSettings` 的单句模式，并用该行的 `startMs` / `endMs`。`study_loop_sheet.dart` 的 AB 与整段逻辑不动。

### 不改什么

- 不重写 `StudyLoopMode`，不改 AB 循环的打点方式，不改跟读页。
- 不把磁力、NAS、转码、代理下载加进导入。
- 软字幕已经能点的课，不强迫走这条向导。ASR 补字幕（`asr_subtitle_service.dart`）仍是「没有可跟读词级时间」时的另一条路，向导不替换它。

### 完成标准

1. 硬字幕样本上，用户拖一条带后能得到带时间的字幕行，并出现在现有字幕列表里。
2. 这些行可以写笔记、可以收进单词卡，数据跟播放中途写笔记是同一份。
3. 点某一行的循环后，播放头只在该行起止之间重复；关掉行循环后，行为回到打开向导之前。
4. 已有软字幕的一集，单句循环和 AB 循环跟改动前一致。

## 第一期只做这些

第一期 = 阶段 1 的最小切片 + 阶段 2 的最小切片。

- 阶段 1：结束页、约 5 分钟的本集短口语、现成单词卡。
- 阶段 2：短问卷、本机一周、一天四步（讲解 → 开口 → 发音重试一次 → 小测）、自由聊单独计时、考试口语和面试口语只是同一陪练的两种情景。
- 阶段 3、阶段 4 标成后续，第一期不改聊天外的报告页，不改 OCR 向导，不加行上的循环开关。

## 风险

这些结论只说明「清单或符号长什么样」。实现时不要当成已经看过的交互。

| 材料 | 只证明了什么 | 不要当成事实 |
| --- | --- | --- |
| 灵格清单 | 结束、学习、角色扮演、单词这些类名在同一个包里 | 播完一定会打开学习或角色扮演；字幕会变成角色或单词卡 |
| 小鹦看看清单 | OCR、单句循环、字幕设置各自有页面名；包里有 ML Kit | 向导逐步调用了识别服务；单句循环绑在某一行上；循环如何跟播放进度联动 |
| Hi Echo 清单 | 进房、时间用尽、报告、任务地图网页、包内等待视频是分开的组件名 | 聊天页真的会跳到那些页；每日课和考试共用一个 LiveKit 房间；分数在每轮推送还是结束才请求；准备时一定在播那两段 mp4 |
| Midoo 符号 | 问卷、计划接口、同一模板上的讲解 / 音频 / 弹幕 / 重播，以及 Quiz、Drill 标签、发音重试组件、自由聊单独的秒数 | Part 的切换顺序就是「讲解 → 练习 → 小测 → 音频」；角色名对应哪个 3D 模型 |
| TapTap 包 | 商店客户端，不是英语产品 | 不进入本期 |

另外：报告没有运行这四款 App，也没有抓请求。我们的四步节拍、结束页两个按钮、准备页短视频，都是 AcquireEnglish 的选择。若以后要对照对方真实顺序，按 [capture-playbook.md](./capture-playbook.md) 单独补观测，不在这一期里做。
