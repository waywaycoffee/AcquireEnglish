import 'package:flutter/material.dart';

import '../../data/local_agreement_check.dart';

/// 输入框下的即时提示：只做本地主谓一致，不计分、不改答案。
/// 权威判定仍在服务端提交时完成，这里的作用是"别等交卷才发现主谓不一致"。
class AgreementHint extends StatelessWidget {
  const AgreementHint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final List<AgreementIssue> issues = AgreementChecker.check(text);
    if (issues.isEmpty) return const SizedBox.shrink();
    final AgreementIssue issue = issues.first;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.tips_and_updates_outlined,
              size: 15, color: Color(0xFFFFC53D)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '“${issue.word}” → ${issue.suggestion}：${issue.message}',
              style: const TextStyle(
                  color: Color(0xFFFFD77A), fontSize: 12, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
