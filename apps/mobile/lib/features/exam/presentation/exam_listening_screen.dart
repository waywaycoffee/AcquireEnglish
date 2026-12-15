import 'package:flutter/material.dart';

import '../../membership/presentation/module_gate.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'exam_module_panel.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Listening skill hub — matches exam v2 skill frame.
class ExamListeningScreen extends StatelessWidget {
  const ExamListeningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleGate(
      moduleCode: 'exam',
      title: '考试模块',
      softBrowse: true,
      child: Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          title: const Text('听力专项'),
          backgroundColor: AppDesignTokens.softWhite,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
        ),
        body: const ExamModulePanel(
          skill: 'listening',
          title: '听力专项',
          blurb: '官方听力脚本与选择题；可导入真题或按考纲生成短听力稿。',
          practiceRoute: '/exam/session?skill=listening',
          importRoute: '/discover',
          importLabel: '导入真题',
          generateCount: 6,
        ),
      ),
    );
  }
}
