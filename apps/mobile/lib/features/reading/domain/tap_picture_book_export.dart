import 'dart:convert';

import 'book_lesson_plan.dart';
import 'tap_picture_book.dart';

/// Export kinds for 绘本点读 (no subtitle / SRT / VTT / TXT-subtitle path).
enum TapPictureBookExportKind {
  book,
  knowledge,
  quiz,
}

extension TapPictureBookExportKindX on TapPictureBookExportKind {
  String get label => switch (this) {
        TapPictureBookExportKind.book => '导出绘本',
        TapPictureBookExportKind.knowledge => '导出知识点',
        TapPictureBookExportKind.quiz => '导出题目',
      };

  String get subtitle => switch (this) {
        TapPictureBookExportKind.book => '整本插画说明 + 双语正文 · PDF',
        TapPictureBookExportKind.knowledge => '词汇 · 句型 · 页码索引 · PDF / TXT',
        TapPictureBookExportKind.quiz => '阅读理解与词汇题 · PDF / JSON',
      };
}

class TapBookKnowledgePoint {
  const TapBookKnowledgePoint({
    required this.pageIndex,
    required this.word,
    required this.meaningZh,
    required this.sentenceEn,
    required this.sentenceZh,
  });

  final int pageIndex;
  final String word;
  final String meaningZh;
  final String sentenceEn;
  final String sentenceZh;
}

class TapBookQuizItem {
  const TapBookQuizItem({
    required this.id,
    required this.kind,
    required this.prompt,
    required this.options,
    required this.answerIndex,
    this.evidence,
    required this.pageIndex,
  });

  final String id;
  final String kind;
  final String prompt;
  final List<String> options;
  final int answerIndex;
  final String? evidence;
  final int pageIndex;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind,
        'prompt': prompt,
        'options': options,
        'answerIndex': answerIndex,
        if (evidence != null) 'evidence': evidence,
        'pageIndex': pageIndex,
      };
}

/// Client-side export builders from an already-loaded [TapPictureBookMedia].
class TapPictureBookExportBuilder {
  TapPictureBookExportBuilder._();

  static List<TapBookKnowledgePoint> knowledgePoints(TapPictureBookMedia book) {
    final List<TapBookKnowledgePoint> out = <TapBookKnowledgePoint>[];
    final Set<String> seen = <String>{};
    for (final TapPicturePage page in book.pages) {
      final String sentenceEn = page.enText.trim();
      final String sentenceZh = page.zhText.trim();
      if (page.words.isNotEmpty) {
        for (final TapPictureWord w in page.words) {
          final String word = w.text.trim();
          if (word.isEmpty) continue;
          final String key = word.toLowerCase();
          if (!seen.add(key)) continue;
          out.add(
            TapBookKnowledgePoint(
              pageIndex: page.index,
              word: word,
              meaningZh: w.meaningZh.trim(),
              sentenceEn: sentenceEn,
              sentenceZh: sentenceZh,
            ),
          );
        }
      } else if (sentenceEn.isNotEmpty) {
        out.add(
          TapBookKnowledgePoint(
            pageIndex: page.index,
            word: '',
            meaningZh: '',
            sentenceEn: sentenceEn,
            sentenceZh: sentenceZh,
          ),
        );
      }
    }
    return out;
  }

  static String knowledgeText(TapPictureBookMedia book) {
    final StringBuffer buf = StringBuffer()
      ..writeln('爱快英语 · 绘本知识点')
      ..writeln(book.title)
      ..writeln('级别：${book.level}')
      ..writeln('');
    final course = book.preparedCourse;
    if (course != null) {
      // Share the source plan only, never the child's turns, scores or weak words.
      final BookLessonPlan plan = course.build(
        minutes: 20, variation: 0, reviewWords: const <String>[],
      );
      final List<String> goals = course.goals(chineseTeacher: true);
      final List<String> english = course.goals(chineseTeacher: false);
      buf.writeln('01   本课目标');
      for (int i = 0; i < goals.length; i++) {
        buf..writeln(goals[i])..writeln(english[i]);
      }
      buf..writeln(course.keywords.join('  ·  '))
         ..writeln()
         ..writeln('02   看图读故事')
         ..writeln('先提问，给孩子时间想。卡住时只给一个提示，再一起读原句。');
      for (final BookPrompt s in plan.scenes) {
        final LessonTeaching t = s.teaching!;
        buf..writeln()
           ..writeln('第 ${s.pageIndex + 1} 页  ·  ${s.word}')
           ..writeln(t.questionZh)..writeln(s.question)
           ..writeln('提示   ${t.hintZh}')..writeln(s.hint)
           ..writeln('原句   ${s.sentence}')
           ..writeln(t.explanation.zh)..writeln(t.explanation.en)
           ..writeln('追问   ${t.followUp.zh}')..writeln(t.followUp.en);
      }
      buf..writeln()
         ..writeln('03   课后复述')
         ..writeln(plan.reflection!.zh)..writeln(plan.reflection!.en)
         ..writeln('让孩子自己选一个词说一句话，再翻到对应页核对。');
      return buf.toString().trimRight();
    }
    final List<TapBookKnowledgePoint> points = knowledgePoints(book);
    for (final TapBookKnowledgePoint p in points) {
      buf.writeln('— 第 ${p.pageIndex} 页 —');
      if (p.word.isNotEmpty) {
        buf.writeln(
          p.meaningZh.isEmpty ? '词汇：${p.word}' : '词汇：${p.word} · ${p.meaningZh}',
        );
      }
      if (p.sentenceEn.isNotEmpty) {
        buf.writeln('句型：${p.sentenceEn}');
      }
      if (p.sentenceZh.isNotEmpty) {
        buf.writeln('译文：${p.sentenceZh}');
      }
      buf.writeln('');
    }
    return buf.toString().trimRight();
  }

  static List<TapBookQuizItem> quizItems(
    TapPictureBookMedia book, {
    int maxItems = 12,
  }) {
    final course = book.preparedCourse;
    if (course != null) {
      final BookLessonPlan plan = course.build(
        minutes: 20, variation: 0, reviewWords: const <String>[],
      );
      return <TapBookQuizItem>[
        for (final BookCheck check in plan.checks.take(maxItems))
          TapBookQuizItem(
            id: 'reading-${check.pageIndex + 1}-${check.word}',
            kind: 'book_evidence',
            prompt: '第 ${check.pageIndex + 1} 页  ${check.questionZh}  ${check.question}',
            options: check.options,
            answerIndex: check.correctIndex,
            pageIndex: check.pageIndex + 1,
            evidence: check.evidence,
          ),
      ];
    }
    final List<TapBookQuizItem> items = <TapBookQuizItem>[];
    final List<TapBookKnowledgePoint> vocab = knowledgePoints(book)
        .where((TapBookKnowledgePoint p) => p.word.isNotEmpty)
        .toList(growable: false);
    final List<String> meanings = vocab
        .map((TapBookKnowledgePoint p) => p.meaningZh)
        .where((String m) => m.isNotEmpty)
        .toList(growable: false);

    for (int i = 0; i < vocab.length && items.length < maxItems; i++) {
      final TapBookKnowledgePoint p = vocab[i];
      if (p.meaningZh.isEmpty || meanings.length < 2) continue;
      final List<String> pool = <String>{
        p.meaningZh,
        ...meanings.where((String m) => m != p.meaningZh),
      }.toList(growable: false);
      final List<String> options = _rotateTake(pool, start: i, take: 4);
      final int answer = options.indexOf(p.meaningZh);
      if (answer < 0) continue;
      items.add(
        TapBookQuizItem(
          id: 'vocab-${p.pageIndex}-${p.word.toLowerCase()}',
          kind: 'vocab_meaning',
          prompt: '「${p.word}」在本绘本中最接近的意思是？',
          options: options,
          answerIndex: answer,
          pageIndex: p.pageIndex,
        ),
      );
    }

    for (int pi = 0; pi < book.pages.length; pi++) {
      if (items.length >= maxItems) break;
      final TapPicturePage page = book.pages[pi];
      final String en = page.enText.trim();
      final String zh = page.zhText.trim();
      if (en.isEmpty || zh.isEmpty) continue;
      final List<String> distractors = book.pages
          .where((TapPicturePage o) => o.index != page.index)
          .map((TapPicturePage o) => o.zhText.trim())
          .where((String t) => t.isNotEmpty && t != zh)
          .take(3)
          .toList(growable: false);
      if (distractors.isEmpty) continue;
      final List<String> options =
          _rotateTake(<String>[zh, ...distractors], start: pi, take: 4);
      final int answer = options.indexOf(zh);
      items.add(
        TapBookQuizItem(
          id: 'comp-${page.index}',
          kind: 'sentence_zh',
          prompt: '选择正确译文：\n$en',
          options: options,
          answerIndex: answer < 0 ? 0 : answer,
          pageIndex: page.index,
        ),
      );
    }
    return items;
  }

  static String quizJson(TapPictureBookMedia book) {
    final List<TapBookQuizItem> items = quizItems(book);
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'bookId': book.bookId,
      'title': book.title,
      'level': book.level,
      'kind': 'tapbook_quiz',
      'questions': items.map((TapBookQuizItem q) => q.toJson()).toList(),
    });
  }

  static String bookBodyText(TapPictureBookMedia book) {
    final StringBuffer buf = StringBuffer()
      ..writeln('爱快英语 · 绘本正文')
      ..writeln(book.title)
      ..writeln('级别：${book.level}')
      ..writeln('');
    for (final TapPicturePage page in book.pages) {
      buf.writeln('— 第 ${page.index} 页 —');
      if (page.enText.trim().isNotEmpty) {
        buf.writeln(page.enText.trim());
      }
      if (page.zhText.trim().isNotEmpty) {
        buf.writeln(page.zhText.trim());
      }
      if (page.imageUrl.trim().isNotEmpty) {
        buf.writeln('[插画] ${page.imageUrl.trim()}');
      }
      buf.writeln('');
    }
    return buf.toString().trimRight();
  }

  /// Stable option ordering (no Random) so exports/tests stay deterministic.
  static List<String> _rotateTake(
    List<String> source, {
    required int start,
    required int take,
  }) {
    if (source.isEmpty) return const <String>[];
    final List<String> rotated = <String>[
      for (int i = 0; i < source.length; i++)
        source[(start + i) % source.length],
    ];
    final Set<String> seen = <String>{};
    final List<String> out = <String>[];
    for (final String s in rotated) {
      if (!seen.add(s)) continue;
      out.add(s);
      if (out.length >= take) break;
    }
    return out;
  }
}
