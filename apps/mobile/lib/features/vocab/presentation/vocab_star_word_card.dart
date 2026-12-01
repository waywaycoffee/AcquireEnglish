import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_detail_screen.dart';

/// Open the signed-off rich word card (WordDetailDialog) for a star-map lemma.
///
/// Star taps used to push free-practice「揭晓释义」review chrome; browsing a star
/// should show the revealed 精讲｜例句/影视｜词根联想｜拼读 card instead.
Future<void> openVocabStarWordCard({
  required BuildContext context,
  required WidgetRef ref,
  required String rawWord,
  required SyllabusBook book,
}) async {
  final String lemma = normalizeLexeme(rawWord);
  if (lemma.isEmpty) return;

  try {
    SyllabusWord? syllabus;
    for (final SyllabusWord item in book.words) {
      if (normalizeLexeme(item.word) == lemma) {
        syllabus = item;
        break;
      }
    }

    await _ensureLookupEntry(
      ref: ref,
      lemma: lemma,
      syllabus: syllabus,
      bookTitle: book.title,
    );
    if (!context.mounted) return;

    final bool present = ref
        .read(wordBookProvider)
        .any((WordEntry e) => e.word == lemma);
    if (!present) {
      _showStarCardMessage(context, '暂时无法打开该词卡，请稍后重试。');
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => WordDetailDialog(word: lemma),
    );
  } catch (_) {
    if (!context.mounted) return;
    _showStarCardMessage(context, '打开词卡失败，请稍后重试。');
  }
}

void _showStarCardMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppDesignTokens.appWhite,
      ),
    );
}

List<VocabSense> _sensesFromGloss(String gloss) {
  final List<String> parts = gloss
      .split(RegExp('[；;、|/]+'))
      .map((String s) => s.trim())
      .where((String s) => s.isNotEmpty)
      .take(3)
      .toList(growable: false);
  if (parts.isEmpty) return const <VocabSense>[];
  return <VocabSense>[
    for (int i = 0; i < parts.length; i++)
      VocabSense(
        gloss: parts[i],
        isPrimary: i == 0,
        register: i == 0 ? '核心' : '核心·${i + 1}',
      ),
  ];
}

Future<void> _ensureLookupEntry({
  required WidgetRef ref,
  required String lemma,
  required SyllabusWord? syllabus,
  required String bookTitle,
}) async {
  final WordBookNotifier notifier = ref.read(wordBookProvider.notifier);
  final WordEntry? existing = ref
      .read(wordBookProvider)
      .where((WordEntry e) => e.word == lemma)
      .firstOrNull;
  if (existing != null) return;

  final String gloss = (syllabus?.gloss ?? '').trim();
  final List<VocabSense> senses = _sensesFromGloss(gloss);
  final String? cefr = (syllabus?.cefr ?? '').trim().isEmpty
      ? null
      : syllabus!.cefr.trim();
  final String? ipa = (syllabus?.ipa ?? '').trim().isEmpty
      ? null
      : syllabus!.ipa.trim();
  final String example = (syllabus?.example ?? '').trim();
  final String exampleZh = (syllabus?.exampleZh ?? '').trim();
  final String tag = bookTitle.trim();

  await notifier.upsertEntries(<WordEntry>[
    WordEntry(
      word: lemma,
      favorite: false,
      definitionCn: gloss.isEmpty ? null : gloss,
      phonetic: ipa,
      cefr: cefr,
      senses: senses,
      tags: tag.isEmpty ? const <String>[] : <String>[tag],
      aiExampleEn: example.isEmpty ? null : example,
      aiExampleCn: exampleZh.isEmpty ? null : exampleZh,
      occurrences: const <WordOccurrence>[],
    ),
  ]);
}
