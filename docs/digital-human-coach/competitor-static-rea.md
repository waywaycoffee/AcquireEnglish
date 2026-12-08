# 竞品静态逆向报告

日期：2026-12-09
范围：已安装的小鹦看看、灵格 AI 英语、Hi Echo、Midoo，以及本机上的 TapTap 客户端安装包。工具是 REA（rea-agents）加 jadx-headless-mcp 0.8.0。只做静态分析：没有运行应用、没有抓包、没有解加固载荷、没有提取密钥。

结论先行：四款英语产品里，能对上方法体的只有 Midoo。小鹦看看、灵格、Hi Echo 的业务代码都在加固壳里，学习步骤来自清单类名和原生库名，没有方法调用顺序。TapTap 安装包是商店客户端，不是《塔塔冒险队》。

AcquireEnglish 已有导入（YouTube / B 站 / 本地 / 网盘）、双语播放、单句循环、AB 循环、跟读、OCR/ASR 补字幕、LiveKit 全双工口语课。缺的是视频和口语之间的闭环，不是这些原始能力。

## 小鹦看看

- 包名 `com.pollykann`，版本 4.4.6（versionCode 168）。启动页 `com.xiaoying.kankan.ui.activity.WelcomeActivity`。
- JADX `class_count` 14001。Application 是百度加固壳 `com.sagittarius.v6.StubApplication`，包内有 `libbaiduprotect.so` 和 `assets/baiduprotect*.jar`。已加载的类主要是第三方库和壳类。搜索 `Ocr`、`PlayerActivity`、`xiaoying`、`kankan`、`SingleLoop`、`AiGenerate`、`AiSubtitle` 都是 0 条。`inspect-android-class` 查 `PlayerActivity` 返回类不存在。
- 业务类名只在清单里。没有方法级调用关系。

清单能确定的结构：

- 播放：`PlayerActivity`、`PlayerService`（action `com.pollykann.PlayerService`）、`VideoProxySeivice`、`VideoTranscodeService`、`DownloadService`。原生库是 `libmpv.so`、FFmpeg 一套和 `libplayer.so`。
- 硬字幕 OCR 向导页，名称本身是步骤，页与页之间的跳转没有调用证据：`OcrGuideActivity` → `OcrTaskCreateActivity` → `OcrSelectVideoFrameActivity` → `OcrMarkBakedSubtitlesActivity` → `OcrSelectSubtitleAreaActivity` → `OcrLanguageSelectActivity` → `OcrTaskListActivity`。旁边有 `OcrService`。设备上的 OCR 库是 `libmlkit_google_ocr_pipeline.so`，带中文、日文、韩文、拉丁文 ML Kit 模型。这只说明识别能力在包里，不能证明向导的每一步都调用了 `OcrService`。
- 字幕设置与播放器并列登记：`PlayerSetActivity`、`SubtitleSetActivity`、`SingleLoopSetActivity`、`SubtitleLineVisibleSetActivity`、`SubtitleTextSizeSetActivity`、`SubtitlePositionSetActivity`。看不出单句循环如何接到某一行字幕。
- AI 字幕是另一组页面：`AiGenerateSubTitleActivity`、`AiSubtitleTaskListActivity`、`AISubtitlePreviewActivity`。生成请求走 `OcrService`、`libvosk.so`、`libmsc.so` 还是服务器，DEX 里看不到。`assets/subtitle_export_preview.html` 标题是 Subtitle Preview。
- 导入：`LocalFolderActivity`、百度网盘、阿里云盘、`NasFilesActivity`、`YoutubeVideoActivity`、`OpenWebVideoActivity`、`ImportExtraResourcesActivity`、磁力 / BT（`libtorrent4j.so`）。`assets/Import_url_ui.html` 标题是 Import External Video。这些页面如何把文件交给 `PlayerActivity`，没有调用边。
- 看完后的产物页：`MyNotesActivity`、`EditNoteActivity`、`SubTitleNoteListActivity`、`NewWordActivity`。清单里没有从播放进入口语课的类。

值得借：

1. 硬字幕是一条独立向导：选帧、标记、选区、语言、任务、预览，旁边有设备端 ML Kit OCR。
2. 单句循环、字幕行可见、字号和位置各自有设置页，循环是字幕行上的设置。
3. 导入拆成网盘、NAS、YouTube、网页、本地和磁力，旁边有转码、代理和下载服务。磁力、NAS 和转码不必作为第一期。

看不到：任何业务方法的调用顺序；AI 生成字幕实际打到哪个服务；单句循环如何跟播放进度绑定。

## 灵格 AI 英语

- 包名 `com.android.lingoq`，版本 2.2.9（versionCode 73）。启动 `SplashActivity`。
- JADX `class_count` 为 6。Application 是 `com.stub.StubApp`，同 DEX 里还有 `com.tianyu.util.DtcLoader`，assets 里有 `libjiagu_a64.so`。六个类是 `R`、`StubApp`、`Configuration`、`DtcLoader`、`com.tianyu.util.a`、`DebugProbesKt`。停止了方法级追踪，没有解载荷。

清单上的产品形状是闪屏 → 视频 → 看完后的学习、角色扮演和单词：

- 视频：`VideoListActivity`、`VideoPlayerActivity`、`VideoPlayerActivityPad`、`VideoPlayerActivityPadAudio`、`VideoSubtitlesActivity`、`VideoSelectSubtitlesActivity`、`VideoPlayFinishActivity`、`VideoStudyActivity`，以及 `MediaPlaybackForegroundService`。
- 角色扮演：`RoleplayStartActivity`、`RolePlayFinishActivity`、`FinishRolePlayListActivity`。
- 单词和复习：`DeckDetailActivity`、`VocabularyListActivity`、`LearnWordActivity`、`LearnDoneActivity`、`HomeStudyedTranscriptListActivity`、`WinningCalendarActivity`。另有 `EnglishTestActivity`、百度网盘、投屏、合集。
- 腾讯 ASR 只能确定组件名：`com.tencent.cloud.qcloudasrsdk.recorder.service.QCloudAudioMp3RecoderService`，旁边有 `liblamemp3.so`、`libmp3lame.so`。它用在跟读、角色扮演还是别的录音步，没有调用点。口语评分方向另有 `libskegn.so`、`libspeechengine.so`，同样没有调用点。视频解码是 FFmpeg。网盘是百度 SDK。

「一集结束后进入 VideoStudy 和 Roleplay」以及「字幕变成角色扮演和单词卡」都只是这些类被登记在同一个包里。看不到谁打开谁。

值得借：

1. 看完一集在清单里是独立的 `VideoPlayFinishActivity`，旁边紧挨 `VideoStudyActivity` 和角色扮演三页。这是「视频结束再进入口语」的页面划分。
2. 字幕页、学习页、单词卡、已学文稿列表放在同一套界面名里。
3. 录音（腾讯云 ASR 的 Mp3 Recorder 服务）和评分库（`libskegn.so`）是两套原生依赖。

看不到：结束页是否真的打开学习和角色扮演；字幕如何变成角色或单词卡；腾讯 ASR 用在哪一步。

## Hi Echo

- 包名 `com.youdao.dict.feature_speaker`，版本 4.0.6（versionCode 2026110300）。启动页 `com.youdao.runner.activity.SpeakerLaunchActivity`。minSdk 24，targetSdk 34。
- 清单组件 247 个：191 个 Activity、26 个 Service、17 个 Receiver、13 个 Provider。
- `classes.dex` 约 66KB，JADX `class_count` 为 31。手机上只有 base.apk，没有 split。Application 是网易加固壳 `com.netease.nis.wrapper.MyApplication`。`search-android-classes com` 命中 29 个类，全部是壳。`agentchat`、`livekit`、`CaptionManager` 搜索都是 0 条。
- 壳的启动只记到这一层：`attachBaseContext` 在真正的 Application 出现之前加载壳的 native 库；`onCreate` 在造出 `newApp` 之后调用它的 `onCreate`；`InstrumentationProxy.callActivityOnCreate` 把清单里的 Activity 接进替换后的类加载器。载荷文件是 `assets/nedata.db`（约 26MB，不是 SQLite），对应 `libnedat.so`。没有解这个包。

清单和原生库能确定的会话结构：

- 进入：启动页之后有隐私、引导、登录。主页有 `SpeakerHomeActivity` 和 `SpeakerHomeV4Activity`。进 v4 对话要经过 `SpeakerAgentV4EntryDelegateActivity`，再进 `SpeakerAgentChatActivity`。旧对话页仍在清单里。
- 声音通道：清单有 `io.livekit.android.room.track.screencapture.ScreenCaptureService`，`liblkjingle_peerconnection_so.so` 里有 livekit 和 WebRTC peerconnection。房间怎么建、token 从哪来、麦轨是否全双工，在加固载荷里。
- 同时还有三条语音栈：百度 `com.baidu.speech.VoiceRecognitionService` 加 `libBaiduSpeechSDK.so`；有道 `com.youdao.ydasr.recorder`（更像字幕或同传采系统声）；讯飞 SparkChain 的 `libSparkChain.so` 带 WebSocket。v4 对话用哪一条，壳里判不定。
- 端上打断材料：`libNeteaseVad.so`、`assets/model_vad/vad.res`，以及动画名 `speaker_anim_asr_wave`、`speaker_anim_auto_long_asr`。谁在 LiveKit 麦上做 barge-in，代码不在这份 DEX 里。
- 离开：`SpeakerAgentTimeExhaustedActivity`（时长用尽）、`SpeakerAgentReportExitDelegateActivity`（离开对话时转去报告）、`SpeakerReportListActivity` / `SpeakerReportDetailActivity`、`SpeakerE2EReportActivity`。雅思另有 `SpeakerOfficialIeltsReportActivity`。打分是每一轮还是整段结束之后，静态结果看不出来。
- 模式是并列的独立界面：`SpeakerTeachModeActivity`、`SpeakerSceneActivity`、`SpeakerChooseRoleActivity`、`SpeakerCharacterSettingActivity`，以及雅思、面试、儿童模式。
- 任务地图是 `SpeakerTaskMapWebViewActivity`（`taskmap.hybrid`），界面是 WebView。每日课、个人课、考试是另一组原生页：`SpeakerLearnDailyCourseActivity`、`SpeakerLearnPersonalCourseActivity`、`SpeakerTakeExamActivity`。字幕是 `CaptionManagerService` 加字幕主页。
- 等待和欢迎是包内视频：`speaker_echo_waiting.mp4`、`speaker_echo_welcome.mp4`。

值得借：

1. 对话有门口和出口。进房是 `SpeakerAgentV4EntryDelegateActivity`，时间到和去看报告在聊天页外面。
2. 任务计划是网页，每日课和考试是原生页。自由聊、教学、情景、角色、人设、雅思、面试各是一级页面。
3. 对方在准备时播一段包内视频，而不只是转圈。

看不到：`SpeakerAgentChatActivity` 以及评分、打断、进房、任务绑定的方法体；口语课到底用 LiveKit 音轨、百度识别还是 SparkChain；分数是每轮推送还是整段结束才请求；每日课是否打开同一次 LiveKit 房间。

## Midoo

- 包名 `com.midoo.ai`，应用名 Midoo学英语，版本 1.5.26（versionCode 223）。
- JADX `class_count` 12557。不是加固壳。Application 是 `com.midoo.ai.ChinaApplication`，唯一业务 Activity 是 `com.midoo.ai.MainActivity`。`com.midoo.ai` 下只有 5 个类：`ChinaApplication`、`MainActivity`、`R`、`WXEntryActivity`、`WXPayEntryActivity`。`MainActivity` 的方法是 Flutter 宿主生命周期：`configureFlutterEngine`、`getFlutterShellArgs`、`onCreate`、`onNewIntent`、`onActivityResult`、`onDestroy`，其余是混淆后的 `a`–`j`。
- 业务在 `lib/arm64-v8a/libapp.so`（约 25MB，Dart AOT）。下面标「符号」的是这个 so 里的可读字符串，标「资源」的是 APK 路径。没有反编译 Dart 方法体。

能对上的符号和资源：

- 入学：符号 `register_v8_flow_page.dart`、`register_part1_questionnaire_page.dart`、`register_part1_profile_question_page.dart`、`register_part2_questionnaire_page.dart`，以及 `nativeLanguage`。资源能对上母语、水平（just_starting、simple_words、everyday_situations）、行业、目标（workplace_communication、study_abroad、travel）、爱好。没有单独的「专业」资源名或符号。
- 计划：路径 `/app/v3/plan/generate`、`/app/v4/plan/generate`、`/app/v4/plan/generate_status`。符号 `prefetchGeneratePlanV3`、`_pollGeneratePlanV4Task`、`_resolveGeneratePlanV4PollInterval`、`_handleGeneratePlanV4Success`，以及 `register_plan_prefetch_coordinator.dart`、`experience_plan_generate_repository.dart`。轮询函数的内部顺序没有反编译。
- 课节集中在 `plan_template_screen.dart`。Part 符号：`PlanTemplateExplainPart`、`PlanTemplateExplainSyncPart`、`PlanTemplateAudioPart`、`PlanTemplateCoursePart`、`PlanTemplateBarragePart`、`PlanTemplateFlowPart`、`PlanTemplateReplayPart`。课型字符串：`lessonTypeExplain`、`lessonTypeDrill`、`lessonTypeQuiz`、`lessonTypeRolePlay`。讲解侧有 `_syncExplainSubtitleByTimeline`、`toggleExplainPlayback`、`explainer_subtitle_repository.dart`，以及 `/app/v1/lesson/explain`、`/app/v1/lesson/explainer/info`。音频侧是 `_playQuestionIfNeeded`、`playCurrentQuestionPrompt`。小测是 `lessonTypeQuiz` 和 `/app/v5/lesson/quiz/info`，没有 `PlanTemplateQuiz` 这个 Part。练习侧没有 `lessonTypePractice`；能对上的是 `isPracticeNode`、`onPracticeNode`、`pronunciation_practice_widget.dart`。「讲解 → 练习 → 小测 → 音频」四步顺序没有被证明。能确定的是：讲解、音频、弹幕、重播是同一模板的 Part，Quiz 和 Drill 是课型标签。
- 发音重试：`PronunciationTryAgainWidget`、`pronunciation_try_again_widget.dart`、`pronunciation_scoring_policy.dart`、`pronunciation_assessment_repository.dart`、`course_pronunciation_auto_mic_controller.dart`。VAD 资源 `assets/flutter_assets/assets/models/silero_vad.onnx`，符号 `silero_vad_model_resolver.dart`、`sherpa_silero_voice_activity_engine.dart`，原生库 `libsherpa-onnx-*.so` 和 `libonnxruntime.so`。`SherpaOnnxSpeakerEmbedding*` 是 so 里的 C API 符号；包内唯一的 onnx 是 Silero VAD，没有找到说话人嵌入模型文件。
- 自由聊是另一条功能：`free_talk_screen.dart`、`free_talk_repository.dart`、`scene_talk_stream_provider.dart`、`scene_talk_bonus_seconds`、`scene_talk_used_seconds`。API `/app/v1/free_talk/message`、`/app/v3/free_talk/role/list`。
- 3D 头像要分开看。14 个角色名（bella、claire、ella、eva、himeka、lubicchi、meliya、michael、olivia、ryo、simon、stella、vincent）在 `assets/flutter_assets/assets/freetalk_role/<名字>/`，内容是封面、name 图和 mp4。9 个 3D 模型在 `assets/flutter_assets/assets/model/<uuid>/`，其中有 `sd.ply.gz`、`shape.pb`、`idle.pb`、`fallback.pb`、`metadata.json`。`metadata.json` 里 `models.gs.resource.type` 是 `ply`，`xrResource.type` 是 `gz`。原生库 `libflame_3dgs.so`、`libflame_core.so`、`libavatar_core.so`。`libapp.so` 里没有角色名和 uuid 的对应。9 个模型和 14 个自由聊角色数量不一致。

值得借：

1. 问卷、计划生成（v3 预取、v4 轮询）和同一套 `plan_template` 课节连在一起，口语课从计划来。
2. 讲解 Part 用 `_syncExplainSubtitleByTimeline` 把字幕跟时间轴放在课节里，旁边有音频提问、弹幕和重播。视频理解和开口在同一个模板屏幕。
3. 发音有独立的 TryAgain 组件，并和 Sherpa/Silero 自动开麦写在同一课节功能下。自由聊再用 `scene_talk_bonus_seconds` 单独计时。

看不到：Part 的真实切换顺序；角色名与 ply 模型的对应；说话人嵌入模型文件；`MainActivity` 以外的业务方法体。

## TapTap 客户端

本机文件 `taptap_2.96.18-rel.104200_organic.apk` 是 TapTap 商店客户端，不是《塔塔冒险队》。桌面名称和包内资源都是 TapTap，dex 和 `resources.arsc` 里没有「塔塔冒险队」。

- 包名 `com.taptap`，版本 `2.96.18-rel#104200`，versionCode `296181042`。minSdk 21，targetSdk 31，compile 34。
- 启动页 `com.play.taptap.ui.SplashAct`（MAIN / LAUNCHER，singleTop）。Application `com.play.taptap.application.AppGlobal`，继承 `com.taptap.infra.base.core.TapApp`。
- APK 约 33MB，8 个 dex，REA 数到 35708 个类、6250 个资源。构建信息：Kotlin 2.0.21，Gradle 8.11.1，JDK 17。ABI 以 arm64-v8a 为主。
- 没有 `libunity`、`libil2cpp`、Cocos、Unreal、Flutter 或 React Native 主引擎。视频是 AndroidX Media3，图片是 Fresco，本地存储是 MMKV 和 Room，网页容器是腾讯 X5。`com.u3d.webglhost` 只是 Unity WebGL 小游戏宿主的元数据。

启动：

- `attachBaseContext` 里做 MMKV、主题和语言（`applyMMKVAndThemeAndLanguage`），并调用 `loadPluginStrategy()`。
- `AppGlobal.onCreate` 本身只调用父类，再把工作交给字段 `f24420f`。启动依赖接上 ARouter、`IUriConfig` 和 `com.taptap.startup.dependency.Startup`。
- `SplashAct.onCreate` 走页面框架 `com.taptap.infra.page`（`PageProxyActivity`）。若这次启动不是任务栈的根，而且意图是桌面图标的 MAIN/LAUNCHER，它会把自己关掉。正常路径用 ARouter 的 `IUpgradeHelper.injectRestartIntent` 塞入升级重启意图，按刘海屏调整窗口，再决定下一页：隐私弹窗已经出现过就进主流程，否则进 `SplashPageActivity`。下一页类名交给 `com.taptap.other.basic.impl.ui.home.main.HomePageActivity`。启动埋点名是 `taptap_start_splash`。

游戏怎么被拉起：

- 小游戏：`com.taptap.game.engine.launcher.GameEngineLauncherImpl`，方法包括 `startTapMiniGame`、离线缓存、分包预加载、`preloadLaunchResources`。实现落在 `com.taptap.game.launcher.engine.instant`。
- H5 和 SCE：清单里有 `com.taptap.h5game`、`com.taptap.scegame` 组件，基线 dex 里没有对应类，是后下载的插件。
- 云玩：Welink、腾讯 GameMatrix。
- 沙盒：`TapSandboxLoader`，VirtualApp 风格。清单预先放了上百个代理 Activity 和独立进程（`:p0`–`:p110`、`:instant_game`、`:h5_game`、`:sce_runtime`、`:downloader`、`:push` 等）。
- 内容接口以 protobuf 为主，包名 `com.taptap.protobuf.apis.clientapi`，分组包括搜索、信息流、评价、云玩、订单、支付、账号。HTTP 栈是 OkHttp + Retrofit。公开主机名：`api.taptapdada.com`、`tconfig.tapapis.cn`、`dispatch.taptap.cn`、图片 CDN `app-res.tapimg.com`。深链 scheme：`taptap`、`tapminigame`、`tbopen`、`gttaptap`。
- 底栏是本地 Lottie。我的游戏顶栏是 PageKit 本地 JSON（全部 / 本地 / 云玩 / 离线 / 已购 / 已预约）。
- 账号和支付只到库名：微信 OpenSDK、支付宝、QQ 互联。商店向沙盒里的游戏暴露登录、内购和防沉迷服务。增量更新走 `libtap-patch.so`。

对英语产品可参考的只有壳的做法：基线包只留启动和插件加载器；一种内容用多套运行时；页面槽位用本地 JSON 描述。远程配置和插件本体不在这个 APK 里。没有运行应用，也没有抓请求。

## 对 AcquireEnglish 的建议

按证据强度排序。前两条来自能读到符号的 Midoo 和清单形状一致的灵格；后面的来自清单，跳转未被证明。

1. 口语课从一份计划来。入学问卷产出一周计划，课节用同一个模板：讲解（字幕跟时间轴）、开口、发音重试、小测。自由聊单独计时。考试和面试是同一引擎的模式，不是另一套 App。
2. 一集视频结束后有一个结束页，再进入用这集字幕生成的短口语（角色扮演）和单词卡。灵格的清单把这三页排在一起；谁打开谁还没证明。
3. 对话有门口和出口。时间到和报告在聊天页外面。任务地图可以是网页。对方准备时播一段短视频。
4. 硬字幕用向导：用户画出字幕带，再进入行笔记和生词。单句循环已经有，不必重做。

不建议照搬：积分和 VIP 墙、打卡排行、儿童模式、同声传译、磁力 / BT、NAS 和转码作为第一期。3D 高斯溅射模型不要打进 APK。

## 证据边界

- 小鹦看看、灵格、Hi Echo 的业务方法体未解出。报告里的箭头只表示清单页面的名称顺序，不表示已证明的调用。
- Midoo 的课节顺序来自符号和 API 路径，不是控制流。
- TapTap 的插件包和远程配置不在基线 APK 里。
- 没有运行四款英语 App 的界面，也没有抓取真实请求。
