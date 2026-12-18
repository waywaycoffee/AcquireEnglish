import '../../shared/presentation/learning_motion.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/presentation/syllabus_overlap_dialog.dart';
import '../../exam/domain/exam_profile.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/lilinji_catalog.dart';
import '../data/lilinji_xlsx_parser.dart';
import '../domain/aewb_book.dart';
import '../domain/server_syllabus_catalog.dart';
import '../domain/syllabus_book.dart';
import '../domain/syllabus_book_category.dart';
import 'aewb_import_sheet.dart';
import 'syllabus_book_browse_screen.dart';
import 'syllabus_books_provider.dart';
import 'vocab_book_picker_model.dart';
import 'widgets/goal_shelves_widgets.dart';
import 'word_book_library_theme.dart';

class SyllabusBooksScreen extends ConsumerStatefulWidget {
  const SyllabusBooksScreen({
    super.key,
    this.initialKind = SyllabusBookKind.word,
    this.selectForStudy = false,
  });

  final SyllabusBookKind initialKind;
  final bool selectForStudy;

  @override
  ConsumerState<SyllabusBooksScreen> createState() =>
      _SyllabusBooksScreenState();
}

/// Pill order after 「为你推荐」 (original scheme C — horizontal pills, no rail).
const List<SyllabusBookCategory> _kPillOrder = <SyllabusBookCategory>[
  SyllabusBookCategory.college,
  SyllabusBookCategory.senior,
  SyllabusBookCategory.junior,
  SyllabusBookCategory.primary,
  SyllabusBookCategory.intlExam,
  SyllabusBookCategory.abroad,
  SyllabusBookCategory.original,
  SyllabusBookCategory.career,
  SyllabusBookCategory.pattern,
  SyllabusBookCategory.phonics,
];

/// Books previewed per shelf on 「为你推荐」 before 「全部 N 本」.
const int _kRecommendPreview = 12;

class _SyllabusBooksScreenState extends ConsumerState<SyllabusBooksScreen> {
  ServerSyllabusCatalog? _catalog;
  bool _catalogLoading = false;
  String? _catalogError;
  String? _downloadingId;
  int _catalogRequestVersion = 0;
  late final TextEditingController _browseQuery;
  bool _paintReady = false;
  bool _searchOpen = false;

  /// 0 = 为你推荐, 1.. = [_kPillOrder].
  int _pill = 0;
  final Set<String> _expandedGroups = <String>{};

  SyllabusBookCategory? get _category =>
      _pill == 0 ? null : _kPillOrder[_pill - 1];

  SyllabusBookKind get _importKind =>
      _category?.importKind ?? widget.initialKind;

  static String _pillLabel(SyllabusBookCategory c) => switch (c) {
    SyllabusBookCategory.original => '原版',
    SyllabusBookCategory.intlExam => '国际测评',
    _ => c.label,
  };

  void _selectPill(int index) {
    setState(() {
      _pill = index;
      _expandedGroups.clear();
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialKind != SyllabusBookKind.word) {
      final int at = _kPillOrder.indexOf(
        SyllabusBookCategory.fromInitialKind(widget.initialKind),
      );
      if (at >= 0) _pill = at + 1;
    }
    _browseQuery = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
      unawaited(_loadCatalog());
    });
  }

  @override
  void dispose() {
    _browseQuery.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog({bool refresh = false}) async {
    final int version = ++_catalogRequestVersion;
    setState(() {
      _catalogLoading = true;
      _catalogError = null;
    });
    try {
      final ServerSyllabusCatalog catalog = await ref
          .read(acquireApiClientProvider)
          .fetchSyllabusCatalog(refresh: refresh);
      if (!mounted || version != _catalogRequestVersion) return;
      setState(() {
        _catalog = catalog;
        _catalogLoading = false;
      });
    } catch (e) {
      if (!mounted || version != _catalogRequestVersion) return;
      debugPrint('加载书库失败：$e');
      setState(() {
        _catalogLoading = false;
        _catalogError = '书库暂时不可用，请稍后重试';
      });
    }
  }

  Future<void> _downloadCloudBook(ServerSyllabusCatalogItem item) async {
    setState(() => _downloadingId = item.id);
    try {
      final SyllabusBook book = await ref
          .read(acquireApiClientProvider)
          .downloadSyllabusBook(item.id);
      final SyllabusBook saved = await ref
          .read(syllabusBooksProvider.notifier)
          .saveImportedBook(book.copyWith(builtin: false));
      if (!mounted) return;
      if (widget.selectForStudy) {
        await _startBook(saved);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已下载到本地「${book.title}」· ${book.wordCount} ${item.unitLabel}',
          ),
          action: SnackBarAction(
            label: '开始背',
            onPressed: () => startSyllabusBookSession(ref, context, saved),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('下载失败：$e')));
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  List<VocabPickerEntry> _allEntries(SyllabusBooksState state) {
    return buildVocabPickerEntries(
      cloud: _catalog?.items ?? const <ServerSyllabusCatalogItem>[],
      local: state.all,
      activeBookId: state.activeBookId,
      learnedCount: state.learnedCount,
      downloadingId: _downloadingId,
      folders: widget.selectForStudy
          ? const <VocabPickerFolder>[]
          : <VocabPickerFolder>[
              for (final LilinjiCategory cat in kLilinjiCategories)
                if (!kLilinjiCloudMirroredPaths.contains(cat.path))
                  VocabPickerFolder(
                    path: cat.path,
                    title: cat.title,
                    tag: cat.tag,
                  ),
            ],
    );
  }

  /// Pills with at least one book (plus the selected one).
  List<SyllabusBookCategory> _visiblePills(List<VocabPickerEntry> all) {
    return <SyllabusBookCategory>[
      for (final SyllabusBookCategory c in _kPillOrder)
        if (c == _category || all.any((VocabPickerEntry e) => e.category == c))
          c,
    ];
  }

  List<VocabPickerGroup> _groupsFor(
    List<VocabPickerEntry> all,
    List<SyllabusBookCategory> pills,
  ) {
    final String query = _browseQuery.text.trim();
    if (query.isNotEmpty) {
      return groupVocabPickerByCategory(filterVocabPickerEntries(all, query));
    }
    final SyllabusBookCategory? cat = _category;
    if (cat != null) {
      return groupVocabPickerCategory(
        all.where((VocabPickerEntry e) => e.category == cat).toList(),
      );
    }
    // 为你推荐: one preview shelf per category (active book's category first).
    VocabPickerEntry? active;
    for (final VocabPickerEntry e in all) {
      if (e.active && !e.isFolder) active = e;
    }
    final SyllabusBookCategory first =
        active?.category ??
        (pills.isNotEmpty ? pills.first : SyllabusBookCategory.college);
    final List<SyllabusBookCategory> order = <SyllabusBookCategory>[
      if (pills.contains(first)) first,
      for (final SyllabusBookCategory c in pills)
        if (c != first) c,
    ];
    return <VocabPickerGroup>[
      for (final SyllabusBookCategory c in order)
        VocabPickerGroup(
          title: c == first && active != null ? '适合你 · ${c.label}' : c.label,
          entries: all
              .where((VocabPickerEntry e) => e.category == c)
              .toList(growable: false),
        ),
    ];
  }

  Future<void> _onCardTap(
    VocabPickerEntry entry,
    SyllabusBooksState state,
  ) async {
    final String? path = entry.folderPath;
    if (path != null) {
      await context.push(
        '/words/syllabus/catalog?path=${Uri.encodeComponent(path)}',
      );
      return;
    }
    final SyllabusBook? local = state.bookById(entry.id);
    if (local != null) {
      await _startBook(local);
      return;
    }
    for (final ServerSyllabusCatalogItem item
        in _catalog?.items ?? const <ServerSyllabusCatalogItem>[]) {
      if (item.id == entry.id) {
        await _downloadCloudBook(item);
        return;
      }
    }
  }

  Future<void> _onCardLongPress(
    VocabPickerEntry entry,
    SyllabusBooksState state,
  ) async {
    if (!entry.deletable) return;
    final SyllabusBook? local = state.bookById(entry.id);
    if (local != null) await _confirmDelete(local);
  }

  Future<void> _import(BuildContext context) async {
    final AewbImportMode? mode = await showAewbImportSheet(context);
    if (mode == null || !context.mounted) return;
    switch (mode) {
      case AewbImportMode.aewb:
        await _importAewb(context);
      case AewbImportMode.list:
        await _importWordList(context);
      case AewbImportMode.script:
        await _importScript(context);
    }
  }

  Future<void> _importAewb(BuildContext context) async {
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'aewb', extensions: <String>['aewb', 'json']),
      ],
      confirmButtonText: '导入爱快词书',
    );
    if (file == null || !context.mounted) return;
    final String? raw = await _readTextFile(context, file);
    if (raw == null || !context.mounted) return;
    await _saveAewbText(context, raw);
  }

  Future<void> _saveAewbText(BuildContext context, String raw) async {
    final SyllabusBook book;
    try {
      book = parseAewb(raw);
    } on AewbException catch (error) {
      _snack(context, error.message);
      return;
    }
    if (!context.mounted) return;
    final ({String title, bool glossWithAi})? decision = await _askTitle(
      context,
      heading: '导入爱快词书',
      label: '词书名称',
      suggested: book.title,
      note: book.sourceNote.isEmpty
          ? '${book.wordCount} 条'
          : '${book.wordCount} 条 · ${book.sourceNote}',
      priceNote: book.marketplace.hasListPrice
          ? '标价 ¥${(book.marketplace.priceCents / 100).toStringAsFixed(2)} 只是创作者信息，当前不单本收费。'
          : '',
    );
    if (decision == null || !context.mounted) return;
    final String id = book.id.isEmpty
        ? 'import_${DateTime.now().millisecondsSinceEpoch}_${book.wordCount}'
        : book.id;
    final SyllabusBook saved = await ref
        .read(syllabusBooksProvider.notifier)
        .saveImportedBook(
          book.copyWith(
            id: id,
            title: decision.title.isEmpty ? book.title : decision.title,
          ),
        );
    if (!context.mounted) return;
    await _startBook(saved);
  }

  Future<void> _importWordList(BuildContext context) async {
    final SyllabusBookKind kind = _importKind;
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'word lists',
          extensions: <String>['txt', 'csv', 'tsv', 'xlsx', 'xls'],
        ),
      ],
      confirmButtonText: switch (kind) {
        SyllabusBookKind.pattern => '导入句型',
        SyllabusBookKind.foundation => '导入音标/拼读',
        SyllabusBookKind.word => '导入词表',
      },
    );
    if (file == null || !context.mounted) return;
    final String lower = file.name.toLowerCase();
    if (lower.endsWith('.xlsx') || lower.endsWith('.xls')) {
      final Uint8List? bytes = await _readBytes(context, file);
      if (bytes == null || !context.mounted) return;
      final List<SyllabusWord> words = parseLilinjiXlsx(bytes);
      await _saveWordList(
        context,
        words: words,
        suggested: importTitleFromFileName(file.name),
        kind: kind,
        emptyMessage: '未从表格识别到单词',
      );
      return;
    }
    final String? raw = await _readTextFile(context, file);
    if (raw == null || !context.mounted) return;
    if (raw.trimLeft().startsWith('{') && raw.contains('"aewb"')) {
      await _saveAewbText(context, raw);
      return;
    }
    final List<SyllabusWord> words = parseSyllabusImport(
      raw,
      allowPhrases:
          kind == SyllabusBookKind.pattern ||
          kind == SyllabusBookKind.foundation,
    );
    await _saveWordList(
      context,
      words: words,
      suggested: importTitleFromFileName(file.name),
      kind: kind,
      emptyMessage: switch (kind) {
        SyllabusBookKind.pattern => '未识别到有效句型（每行一句型，或 pattern,释义）',
        SyllabusBookKind.foundation => '未识别到有效条目（每行一词/音标，或 item,释义）',
        SyllabusBookKind.word => '未识别到有效单词（每行一词，或 word,释义）',
      },
    );
  }

  Future<void> _importScript(BuildContext context) async {
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'transcript',
          extensions: <String>['txt', 'srt', 'vtt', 'ass'],
        ),
      ],
      confirmButtonText: '提取单词',
    );
    if (file == null || !context.mounted) return;
    final String? raw = await _readTextFile(context, file, capChars: 1000000);
    if (raw == null || !context.mounted) return;
    final bool truncated = raw.length >= 1000000;
    final List<SyllabusWord> extracted = wordsFromTranscript(raw);
    if (extracted.isEmpty) {
      _snack(context, '未从台词里识别到英文单词');
      return;
    }
    if (!context.mounted) return;
    final ({String title, bool glossWithAi})? decision = await _askTitle(
      context,
      heading: '从台词做成词书',
      label: '词书名称',
      suggested: importTitleFromFileName(file.name).isEmpty
          ? '台词词书'
          : importTitleFromFileName(file.name),
      note:
          '已提取 ${extracted.length} 个词。没有释义的词会显示「暂无释义」。'
          '${truncated ? ' 只读取了开头约 100 万字。' : ''}',
      offerAi: true,
    );
    if (decision == null || !context.mounted) return;
    List<SyllabusWord> words = extracted;
    String sourceType = 'transcript';
    String disclaimer = '由台词提取。请只使用你有权使用的文本。';
    if (decision.glossWithAi) {
      try {
        final String excerpt = raw.length > kAewbAiExcerptChars
            ? raw.substring(0, kAewbAiExcerptChars)
            : raw;
        final AewbVocabDraft draft = await ref
            .read(acquireApiClientProvider)
            .vocabFromText(text: excerpt, title: decision.title);
        if (draft.words.isNotEmpty) {
          words = draft.words;
          if (draft.usedAi) sourceType = 'ai';
          if (draft.message.isNotEmpty) disclaimer = draft.message;
        }
      } catch (_) {
        disclaimer = '释义服务暂未完成，已导入本机提取的单词。';
      }
    }
    if (!context.mounted) return;
    final String title = decision.title.isEmpty ? '台词词书' : decision.title;
    final SyllabusBook saved = await ref
        .read(syllabusBooksProvider.notifier)
        .saveImportedBook(
          SyllabusBook(
            id: 'import_${DateTime.now().millisecondsSinceEpoch}_${words.length}',
            title: title,
            examTag: 'IMPORT',
            disclaimer: disclaimer,
            words: words,
            builtin: false,
            sourceType: sourceType,
            sourceNote: '台词或字幕',
          ),
        );
    if (!context.mounted) return;
    await _startBook(saved);
  }

  Future<void> _saveWordList(
    BuildContext context, {
    required List<SyllabusWord> words,
    required String suggested,
    required SyllabusBookKind kind,
    required String emptyMessage,
  }) async {
    if (words.isEmpty) {
      _snack(context, emptyMessage);
      return;
    }
    if (!context.mounted) return;
    final String fallback = switch (kind) {
      SyllabusBookKind.pattern => '导入句型书',
      SyllabusBookKind.foundation => '导入零基础书',
      SyllabusBookKind.word => '导入词书',
    };
    final ({String title, bool glossWithAi})? decision = await _askTitle(
      context,
      heading: switch (kind) {
        SyllabusBookKind.pattern => '命名句型书',
        SyllabusBookKind.foundation => '命名零基础书',
        SyllabusBookKind.word => '命名词书',
      },
      label: switch (kind) {
        SyllabusBookKind.pattern => '句型书名称',
        SyllabusBookKind.foundation => '零基础书名称',
        SyllabusBookKind.word => '词书名称',
      },
      suggested: suggested.isEmpty ? fallback : suggested,
      note: '${words.length} 条',
    );
    if (decision == null || !context.mounted) return;
    final SyllabusBook saved = await ref
        .read(syllabusBooksProvider.notifier)
        .saveImportedBook(
          SyllabusBook(
            id: 'import_${DateTime.now().millisecondsSinceEpoch}_${words.length}',
            title: decision.title.isEmpty ? fallback : decision.title,
            examTag: switch (kind) {
              SyllabusBookKind.pattern => 'PATTERN',
              SyllabusBookKind.foundation => 'FOUNDATION',
              SyllabusBookKind.word => 'IMPORT',
            },
            disclaimer: switch (kind) {
              SyllabusBookKind.pattern => '用户导入句型表。',
              SyllabusBookKind.foundation => '用户导入零基础音标/拼读表。',
              SyllabusBookKind.word => '用户导入词表。',
            },
            words: words,
            builtin: false,
            kind: kind,
            sourceType: 'import',
          ),
        );
    if (!context.mounted) return;
    await _startBook(saved);
  }

  Future<({String title, bool glossWithAi})?> _askTitle(
    BuildContext context, {
    required String heading,
    required String label,
    required String suggested,
    String note = '',
    String priceNote = '',
    bool offerAi = false,
  }) async {
    final TextEditingController title = TextEditingController(text: suggested);
    final ({String title, bool glossWithAi})? decision =
        await showDialog<({String title, bool glossWithAi})>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            backgroundColor: AppDesignTokens.appWhite,
            title: Text(
              heading,
              style: TextStyle(color: AppDesignTokens.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  controller: title,
                  autofocus: true,
                  style: TextStyle(color: AppDesignTokens.textPrimary),
                  decoration: InputDecoration(labelText: label),
                ),
                if (note.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    note,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
                if (priceNote.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    priceNote,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              if (offerAi)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, (
                    title: title.text.trim(),
                    glossWithAi: false,
                  )),
                  child: const Text('仅导入单词'),
                ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, (
                  title: title.text.trim(),
                  glossWithAi: offerAi,
                )),
                child: Text(offerAi ? 'AI 补释义' : '导入'),
              ),
            ],
          ),
        );
    title.dispose();
    return decision;
  }

  Future<Uint8List?> _readBytes(BuildContext context, XFile file) async {
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      _snack(context, '文件过大');
      return null;
    }
    return bytes;
  }

  Future<String?> _readTextFile(
    BuildContext context,
    XFile file, {
    int capChars = 1000000,
  }) async {
    final Uint8List? bytes = await _readBytes(context, file);
    if (bytes == null) return null;
    String text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    if (text.length > capChars) text = text.substring(0, capChars);
    return text;
  }

  void _snack(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Cover tap = start memorizing this book immediately (new learn).
  Future<void> _startBook(SyllabusBook book) async {
    if (isSceneMemoryBookId(book.id)) {
      // Browse only — never replace the chosen system book as active.
      if (!context.mounted) return;
      await context.push(syllabusBookBrowseRoute(book.id));
      return;
    }
    final overlap = await startSyllabusBookSession(
      ref,
      context,
      book,
      openSession: !widget.selectForStudy,
    );
    if (widget.selectForStudy && mounted && overlap != null)
      context.pop(book.title);
  }

  Future<void> _confirmDelete(SyllabusBook book) async {
    if (isSceneMemoryBookId(book.id)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('《情景记忆》由收藏词自动维护，取消收藏即可减少词条')),
      );
      return;
    }
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(book.isPatternBook ? '删除句型书' : '删除词书'),
        content: Text('确定从本地书架移除「${book.title}」？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(syllabusBooksProvider.notifier).deleteImported(book.id);
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return const TabSwitchPlaceholder(
        destination: AppNavDestination.words,
        title: '课程',
      );
    }
    final WordBookLibraryTheme theme = WordBookLibraryTheme.of(context);
    final SyllabusBooksState state = ref.watch(syllabusBooksProvider);
    final ExamProfile examProfile = ref.watch(examProfileProvider);
    final List<VocabPickerEntry> all = state.ready
        ? _allEntries(state)
        : const <VocabPickerEntry>[];
    VocabPickerEntry? active;
    for (final VocabPickerEntry e in all) {
      if (e.active && !e.isFolder) {
        active = e;
        break;
      }
    }
    final bool searching = _browseQuery.text.trim().isNotEmpty;
    final List<SyllabusBookCategory> pills = _visiblePills(all);
    final List<VocabPickerGroup> groups = _groupsFor(all, pills);
    final SyllabusBookCategory? cat = _category;
    final int pillSelected = cat == null ? 0 : pills.indexOf(cat) + 1;

    return PadScaffold(
      currentDestination: AppNavDestination.words,
      showContinueLearning: false,
      showNavigation: !widget.selectForStudy,
      backgroundColor: theme.canvas,
      body: SafeArea(
        bottom: false,
        child: !state.ready
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                key: const ValueKey<String>('vocab-picker-shelves'),
                padding: const EdgeInsets.only(bottom: 36),
                children: <Widget>[
                  _buildHeader(theme),
                  if (_searchOpen || searching) _buildSearch(theme, searching),
                  GoalHero(
                    theme: theme,
                    active: active,
                    goalLabel: examProfile.family?.label ?? '',
                    selectForStudy: widget.selectForStudy,
                    onContinue: active == null
                        ? null
                        : () {
                            final SyllabusBook? book = state.bookById(
                              active!.id,
                            );
                            if (book != null) unawaited(_startBook(book));
                          },
                  ),
                  if (!searching) ...<Widget>[
                    GoalPills(
                      theme: theme,
                      labels: <String>[
                        '为你推荐',
                        for (final SyllabusBookCategory c in pills)
                          _pillLabel(c),
                      ],
                      selected: pillSelected,
                      onSelect: (int i) => _selectPill(
                        i == 0 ? 0 : _kPillOrder.indexOf(pills[i - 1]) + 1,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  ..._buildShelves(theme, state, groups, searching: searching),
                ],
              ),
      ),
    );
  }

  Widget _buildHeader(WordBookLibraryTheme theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => context.pop(),
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 20,
              color: theme.accent,
            ),
          ),
          Expanded(
            child: LearningHero(
              tag: 'study-wordbook-title',
              child: Text(
                widget.selectForStudy ? '选择今日词书' : '我的词书',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                  color: theme.title,
                ),
              ),
            ),
          ),
          if (!widget.selectForStudy) ...<Widget>[
            _HeaderAction(
              theme: theme,
              tooltip: '词表',
              icon: Icons.list_alt_rounded,
              onTap: () {
                final String id = ref.read(syllabusBooksProvider).activeBookId;
                if (id.isEmpty) {
                  _snack(context, '先选定一本正在学的词书');
                  return;
                }
                context.push(syllabusBookBrowseRoute(id));
              },
            ),
            const SizedBox(width: 8),
          ],
          _HeaderAction(
            theme: theme,
            tooltip: '搜索',
            icon: Icons.search_rounded,
            onTap: () => setState(() {
              _searchOpen = !_searchOpen;
              if (!_searchOpen) _browseQuery.clear();
            }),
          ),
          if (!widget.selectForStudy) ...<Widget>[
            const SizedBox(width: 8),
            _HeaderAction(
              theme: theme,
              tooltip: '云端书库',
              icon: Icons.cloud_download_outlined,
              onTap: () => context.push(
                '/words/syllabus/cloud?tab=${Uri.encodeComponent(_importKind.storageName)}',
              ),
            ),
          ],
          const SizedBox(width: 8),
          _HeaderAction(
            theme: theme,
            tooltip: '导入',
            icon: Icons.add_rounded,
            onTap: () => unawaited(_import(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch(WordBookLibraryTheme theme, bool searching) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: TextField(
        key: const ValueKey<String>('vocab-picker-search'),
        controller: _browseQuery,
        autofocus: true,
        onChanged: (_) => setState(_expandedGroups.clear),
        style: TextStyle(color: theme.title, fontSize: 14),
        cursorColor: theme.accent,
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜索词书，如 四级 / 人教版',
          hintStyle: TextStyle(color: theme.subtitle, fontSize: 13),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: theme.subtitle,
            size: 20,
          ),
          suffixIcon: searching
              ? IconButton(
                  tooltip: '清除',
                  icon: Icon(Icons.close_rounded, color: theme.subtitle),
                  onPressed: () => setState(_browseQuery.clear),
                )
              : null,
          filled: true,
          fillColor: theme.card,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: border(theme.wood),
          enabledBorder: border(theme.wood),
          focusedBorder: border(theme.accent),
        ),
      ),
    );
  }

  List<Widget> _buildShelves(
    WordBookLibraryTheme theme,
    SyllabusBooksState state,
    List<VocabPickerGroup> groups, {
    required bool searching,
  }) {
    final bool catalogEmpty = _catalog == null;
    final bool recommend = _category == null && !searching;
    final Widget? banner = _catalogLoading && catalogEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        : _catalogError != null
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    catalogEmpty ? _catalogError! : '部分书库加载失败',
                    style: TextStyle(fontSize: 12, color: theme.subtitle),
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(_loadCatalog(refresh: true)),
                  child: Text('重试', style: TextStyle(color: theme.accent)),
                ),
              ],
            ),
          )
        : null;
    final String emptyText = searching
        ? '没有匹配的词书'
        : _category == null
        ? '书架还空着，点上方分类挑一本下载'
        : '本分类暂无词书';

    return <Widget>[
      ?banner,
      if (groups.isEmpty && !(_catalogLoading && catalogEmpty))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 36),
          child: Center(
            child: Text(
              emptyText,
              style: TextStyle(fontSize: 13, color: theme.subtitle),
            ),
          ),
        ),
      for (final VocabPickerGroup g in groups)
        _shelf(theme, state, g, recommend: recommend),
    ];
  }

  Widget _shelf(
    WordBookLibraryTheme theme,
    SyllabusBooksState state,
    VocabPickerGroup g, {
    required bool recommend,
  }) {
    // 「为你推荐」: preview a category; 「全部 N 本」 jumps to its pill.
    final SyllabusBookCategory? target = recommend && g.entries.isNotEmpty
        ? g.entries.first.category
        : null;
    final VocabPickerGroup shown =
        target != null && g.entries.length > _kRecommendPreview
        ? VocabPickerGroup(
            title: g.title,
            entries: g.entries.take(_kRecommendPreview).toList(),
          )
        : g;
    return GoalShelf(
      key: ValueKey<String>('vocab-shelf-${g.title}'),
      theme: theme,
      group: shown,
      totalCount: target == null ? null : g.entries.length,
      onSeeAll: target == null
          ? null
          : () => _selectPill(_kPillOrder.indexOf(target) + 1),
      expanded: _expandedGroups.contains(g.title),
      onToggleExpand: () => setState(() {
        if (!_expandedGroups.add(g.title)) _expandedGroups.remove(g.title);
      }),
      onTap: (VocabPickerEntry e) => unawaited(_onCardTap(e, state)),
      onLongPress: (VocabPickerEntry e) =>
          unawaited(_onCardLongPress(e, state)),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.theme,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final WordBookLibraryTheme theme;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: theme.card,
        shape: CircleBorder(side: BorderSide(color: theme.wood)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: theme.title, size: 22),
          ),
        ),
      ),
    );
  }
}
