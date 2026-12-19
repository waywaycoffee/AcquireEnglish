import 'package:flutter/material.dart';

import '../digital_human/presentation/oral_session_flow.dart';
import '../shared/presentation/pad/app_design_tokens.dart';
import 'line_lesson_catalog.dart';

/// 说说里的表达课：先看普通说法，再开口说更自然的那句。
class ExpressionCourseScreen extends StatefulWidget {
  const ExpressionCourseScreen({super.key});

  @override
  State<ExpressionCourseScreen> createState() => _ExpressionCourseScreenState();
}

class _ExpressionCourseScreenState extends State<ExpressionCourseScreen> {
  @override
  void initState() {
    super.initState();
    LineLessonCatalog.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<LineExpression> rows = LineLessonCatalog.current.expressions;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('表达'),
      ),
      body: rows.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) {
                final LineExpression row = rows[index];
                return Material(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                    title: Text(
                      row.plain,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      row.upgraded,
                      style: TextStyle(color: AppDesignTokens.textSecondary),
                    ),
                    trailing: const Icon(Icons.mic_none_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _ExpressionLessonPage(row: row),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _ExpressionLessonPage extends StatefulWidget {
  const _ExpressionLessonPage({required this.row});

  final LineExpression row;

  @override
  State<_ExpressionLessonPage> createState() => _ExpressionLessonPageState();
}

class _ExpressionLessonPageState extends State<_ExpressionLessonPage> {
  final TextEditingController _answer = TextEditingController();
  bool _showTarget = false;
  bool? _correct;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final LineExpression row = widget.row;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('表达'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: <Widget>[
          Text(
            '普通说法',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            row.plain,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            row.plainZh,
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          const SizedBox(height: 16),
          Text(
            row.tip,
            style: TextStyle(color: AppDesignTokens.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 16),
          Text(
            '先写成更自然的说法',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _answer,
            style: TextStyle(color: AppDesignTokens.textPrimary),
            decoration: InputDecoration(
              hintText: '写出你要说的句子',
              filled: true,
              fillColor: AppDesignTokens.appWhite,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => setState(() {
              _correct = LineLessonCatalog.answersMatch(
                _answer.text,
                row.upgraded,
              );
              _showTarget = true;
            }),
            child: const Text('看对不对'),
          ),
          if (_correct != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _correct! ? '这句可以开口了。' : '还不一样。',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (_showTarget) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              '更自然的说法',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              row.upgraded,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              row.upgradedZh,
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ],
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => openOralSession(
              context,
              OralSessionRequest(
                title: '表达',
                subtitle: row.upgraded,
                material:
                    '普通说法：${row.plain}\n请改成更自然的说法并说出来：${row.upgraded}\n${row.tip}',
                hasTranscript: true,
                guidedLesson: true,
              ),
            ),
            icon: const Icon(Icons.mic_none_rounded),
            label: const Text('跟外教说这句'),
          ),
        ],
      ),
    );
  }
}
