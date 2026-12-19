import 'package:flutter/material.dart';

import '../shared/presentation/pad/app_design_tokens.dart';
import 'line_lesson_catalog.dart';
import 'line_lesson_sheet.dart';

/// 学学里的关键句型练习：不依赖当前正在看的句子。
class PatternPracticeScreen extends StatefulWidget {
  const PatternPracticeScreen({super.key});

  @override
  State<PatternPracticeScreen> createState() => _PatternPracticeScreenState();
}

class _PatternPracticeScreenState extends State<PatternPracticeScreen> {
  @override
  void initState() {
    super.initState();
    LineLessonCatalog.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<LinePattern> patterns = LineLessonCatalog.current.patterns;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('关键句型'),
      ),
      body: patterns.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: patterns.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) {
                final LinePattern pattern = patterns[index];
                return Material(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                    title: Text(
                      pattern.name,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      '${pattern.level} · ${pattern.example}',
                      style: TextStyle(color: AppDesignTokens.textSecondary),
                    ),
                    trailing: const Icon(Icons.edit_note_rounded),
                    onTap: () => showLineLesson(context, pattern.example),
                  ),
                );
              },
            ),
    );
  }
}
