import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

Future<void> showTutorQuizSheet({
  required BuildContext context,
  required WidgetRef ref,
  required List<Map<String, dynamic>> items,
  String materialId = '',
}) async {
  if (items.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (BuildContext ctx) => _TutorQuizSheetBody(
      items: items,
      materialId: materialId,
    ),
  );
}

class _TutorQuizSheetBody extends ConsumerStatefulWidget {
  const _TutorQuizSheetBody({
    required this.items,
    this.materialId = '',
  });

  final List<Map<String, dynamic>> items;
  final String materialId;

  @override
  ConsumerState<_TutorQuizSheetBody> createState() => _TutorQuizSheetBodyState();
}

class _TutorQuizSheetBodyState extends ConsumerState<_TutorQuizSheetBody> {
  int _index = 0;
  final TextEditingController _answer = TextEditingController();
  bool _busy = false;
  int _correct = 0;

  LearnLoopClient _client() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  Map<String, dynamic> get _item =>
      Map<String, dynamic>.from(widget.items[_index.clamp(0, widget.items.length - 1)]);

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final String user = _answer.text.trim();
    final String key = '${_item['answer'] ?? ''}'.trim();
    if (user.isEmpty) return;
    final bool ok = _normalize(user) == _normalize(key);
    setState(() => _busy = true);
  final String itemId = '${_item['item_id'] ?? 'local_$_index'}';
    try {
      await _client().answerTutorQuiz(
        itemId: itemId,
        correct: ok,
        materialId: widget.materialId,
        lemma: key.isNotEmpty ? key : user,
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _correct += 1;
      _answer.clear();
      if (_index + 1 >= widget.items.length) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('小测完成：$_correct / ${widget.items.length}'),
          ),
        );
      } else {
        _index += 1;
      }
    });
  }

  String _normalize(String s) => s.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final String stem = '${_item['stem'] ?? ''}'.trim();
    final double pad = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 16, 18, 12 + pad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '伴学小测 ${_index + 1}/${widget.items.length}',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            stem,
            style: TextStyle(color: AppDesignTokens.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _answer,
            decoration: InputDecoration(
              hintText: '输入答案',
              filled: true,
              fillColor: AppDesignTokens.softWhite,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppDesignTokens.borderGray),
              ),
            ),
            onSubmitted: (_) => unawaited(_submit()),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : () => unawaited(_submit()),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.navAccent,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(_busy ? '提交中…' : '提交'),
          ),
        ],
      ),
    );
  }
}