# 剑桥题库开发交接 · 2026-12-18

本次停在样本准备阶段。先完成独立验收，再批量入库。分支 `codex/cambridge-question-bank-handoff`，应用入口在「学学 → 剑桥英语 → 级别 → 备考中心」。请先读项目 AGENTS.md。只处理本任务的文件，保留 Windows 工作区其他改动。不要将项目密钥、签名、原卷或临时数据提交到仓库或发送给聊天服务。

## 现有成果与断点

- 已有 3,202 条词汇与复习模块。移动端代码见 `apps/mobile/lib/features/cambridge/`。本分支有 47 个 Part 的教学提示、专项、分卷计时、退出续答、错题复练、作文反馈和口语录音转写。记录保存在本机，正确率不等于官方成绩。未验证 Flutter 构建、真机、录音与云端批改。
- `tools/cambridge/papers.py` 内有 16 套手工映射，KET 6、PET 6、FCE 4，共 58 份分卷、1,000 道客观题。每个 Part 关联原卷页和答案数组，部分口语为改编。PET 样卷口语图片借用 KET 场景，须另校对。当前没有完整的逐题题干、裁图坐标、全库数据库或自动拆题流水线。
- OSS 复查时 `media/exam/cambridge/papers/v1/` 共 230 个对象，仅有 `fce.json`。4 套 FCE 的第一张题页与第一段录音经 App 地址抽查成功。KET 发布日志到 ket4 后中断，PET 未发布。按对象哈希回读续传，不从日志推断发布成功。索引缺失时 App 无法打开对应级别套卷。
- Windows 工作区的 `.tmp/cambridge/inventory.json` 是 OpenList 盘点快照，结构为 [文件列表, 错误列表]，文件行是 [相对路径, 字节数]。5,393 项约 73.68 GB，其中 PDF 972、MP3 3,302。含重复件、视频、课程及压缩包，不能折算成题数。快照不随 Git 同步。补扫请用服务端 `services/api/app/services/openlist_client.py`，范围限 KET/PET/FCE。另有本地 E 盘 cambridge_exams 资料。
- 仅限授权机器查看 ECS 暂存目录 `/tmp/ae-samples-y7sjkw5i`（样卷、inventory.json、38.pdf）及 `/var/tmp/ae-samples-y7sjkw5i`（39、2264、2329 的 PDF 和 2308、2364 的 .part）。可能因重启失效。编号是当次快照从 0 开始的下标。38 是 FCE 标准版 1，39 为标准版 2，2264 与 2329 是 KET 标准版和校园版 1。先核验长度、内容和来源。下载进程已停止。ECS 约 3.5 GiB RAM，曾出现超时和发布进程中断，原因未确认。优先在开发机离线处理，避免在生产机并发加载整本 PDF。不要修改线上全局配置。

## 续做顺序

1. 在 `tools/question_bank/` 独立实现样本、解析与验证。题型顺序对齐 `cambridge_catalog.dart`。KET 为读写 7、听力 5、口语 2。PET 为阅读 6、写作 2、听力 4、口语 4。FCE 为阅读与语言运用 7、写作 2、听力 4、口语 4。共 14 + 16 + 17。以 `definition('ket')`、`definition('pet')`、`definition('fce')` 为候选，不能用解析结果本身充当独立预期值。
2. 逐项对照原始 PDF 和答案表，记录来源摘要、卷号、Part、题号、页码及区域、共用材料、题干选项、接受的答案变体、音轨区间、主观题要求和校对结果。补录跨页材料、PET 讨论图等缺项。按题型验证页图、顺序、音频、答案对齐和异常拒绝。需 47/47 通过且留存验收记录，再进入批量阶段。
3. 按路径和内容摘要去重。电子 PDF 提取文本，扫描页 OCR。以小批、流式下载、断点续传处理。先拆 Test 和 Part 再拆题。分离答案与听力原文，按题号配对。缺少材料、重复、错位和低置信度进入复核队列。其他文件记录用途或跳过原因，逐项对账。只处理获授权的资料，不复制外部非商用项目代码。
4. 设计可重复执行的数据库迁移与导入，保留来源、题组、题目、答案、媒体和审校状态。服务端发布仅已验收的内容，OSS 对象逐个回读，最后更新索引。新旧索引兼容，避免覆盖线上已验证卷。现有 `papers.py` 的命令行入口会发布三个级别，不要当作只读测试。需 API 运行环境、PyMuPDF、ffprobe 及已授权的服务端 OSS 配置。音视频不打入 APK。
5. 在 Mac 上验证。若索引尚未全部发布，只验证 FCE。全部就绪后去掉 `--levels fce`，并在 Flutter 测试前设置 `CAMBRIDGE_TEST_DIR` 指向三份 JSON 的绝对目录。验证提交、超时、错题、题图、音频播放与登录后的主观题反馈。按项目规则提交并推送。未经测试不要合并至主分支。

```sh
python3 -B -m unittest tools.cambridge.test_vocabulary tools.cambridge.test_papers
python3 tools/cambridge/verify_papers.py --levels fce --all-sets --output .tmp/cambridge/check
# 三级索引全部下载后才启用下一行
# export CAMBRIDGE_TEST_DIR="$PWD/.tmp/cambridge/check"
cd apps/mobile
flutter pub get
flutter analyze lib/features/cambridge test/features/cambridge
flutter test test/features/cambridge
```

交接时上述 Python 单测 5 项通过，Dart 仅完成格式化。Windows 未找到 Flutter SDK，ADB 未列出设备。验收报告需分别统计发现文件、已解析、去重、缺失、入库、发布和可访问数量。
