import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/learn_loop_client.dart';

/// Exam / stage goal picker (PRD §8.5). Targets are not auto-inferred.
class LearningGoalScreen extends ConsumerStatefulWidget {
  const LearningGoalScreen({super.key});

  @override
  ConsumerState<LearningGoalScreen> createState() => _LearningGoalScreenState();
}

class _LearningGoalScreenState extends ConsumerState<LearningGoalScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _catalog = const <Map<String, dynamic>>[];
  String _selected = '';
  bool _confirmed = false;
  bool _saving = false;

  LearnLoopClient _client() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final LearnLoopClient client = _client();
      final List<Map<String, dynamic>> catalog = await client.goalCatalog();
      final Map<String, dynamic> mine = await client.myGoal();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _selected = '${mine['goal_code'] ?? ''}'.trim();
        _confirmed = mine['confirmed'] == true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '请先登录后再设定学习目标。';
      });
    }
  }

  Future<void> _save() async {
    if (_selected.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await _client().setGoal(goalCode: _selected);
      if (!mounted) return;
      setState(() {
        _confirmed = true;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('学习目标已确认，将用于选材难度（不自动改目标）')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存失败，请稍后重试')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('学习目标'),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppDesignTokens.textSecondary),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  children: <Widget>[
                    Text(
                      '选择考试或阶段目标后，系统用它映射雷达目标层；不会根据成绩自动改目标。',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (_confirmed && _selected.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        '当前已确认：$_selected',
                        style: const TextStyle(
                          color: AppDesignTokens.brandGreen,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ..._catalog.map((Map<String, dynamic> row) {
                      final String code = '${row['code'] ?? ''}';
                      final String title = '${row['title'] ?? code}';
                      final bool selected = code == _selected;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: AppDesignTokens.appWhite,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() => _selected = code),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? AppDesignTokens.brandGreen
                                      : AppDesignTokens.borderGray,
                                  width: selected ? 1.6 : 1,
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: TextStyle(
                                        color: AppDesignTokens.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      color: AppDesignTokens.brandGreen,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _selected.isEmpty || _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppDesignTokens.brandGreen,
                        foregroundColor: AppDesignTokens.onAccent,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: Text(_saving ? '保存中…' : '确认目标'),
                    ),
                  ],
                ),
    );
  }
}
