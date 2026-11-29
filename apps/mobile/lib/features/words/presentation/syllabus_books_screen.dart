import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/presentation/syllabus_overlap_dialog.dart';
import '../../exam/domain/exam_fsrs.dart';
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
import 'word_book_cover.dart';
import 'word_book_library_theme.dart';

class SyllabusBooksScreen extends ConsumerStatefulWidget {
  const SyllabusBooksScreen({super.key, this.initialKind = SyllabusBookKind.word, this.selectForStudy = false});

  final SyllabusBookKind initialKind;
  final bool selectForStudy;

  @override
  ConsumerState<SyllabusBooksScreen> createState() => _SyllabusBooksScreenState();
}

class _SyllabusBooksScreenState extends ConsumerState<SyllabusBooksScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  ServerSyllabusCatalog? _catalog;
  bool _catalogLoading = false;
  String? _catalogError;
  String? _downloadingId;
  int _catalogRequestVersion = 0;
  late final TextEditingController _browseQuery;
  bool _paintReady = false;
  List<List<_BrowseEntry>>? _entryBuckets;
  int _entryBucketStamp = 0;
  String _entryBucketQuery = '';
  String? _entryBucketDownload;
  int _entryBucketCatalog = 0;
  Map<String, String>? _coverById;
  int _coverCatalogId = 0;

  SyllabusBookCategory get _category =>
      SyllabusBookCategory.tabs[_tabController.index];

  SyllabusBookKind get _importKind => _category.importKind;

  @override
  void initState() {
    super.initState();
    final SyllabusBookCategory initial =
        SyllabusBookCategory.fromInitialKind(widget.initialKind);
    _tabController = TabController(
      length: SyllabusBookCategory.tabs.length,
      vsync: this,
      initialIndex: SyllabusBookCategory.tabs.indexOf(initial),
    );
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
    _tabController.dispose();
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

  Future<void> _openCloudBook(ServerSyllabusCatalogItem item) async {
    final SyllabusBook? local = ref.read(syllabusBooksProvider).bookById(item.id);
    if (local != null) {
      await _startBook(local);
      return;
    }
    await _downloadCloudBook(item);
  }

  int _localBookStamp(SyllabusBooksState local) {
    int stamp = local.all.length;
    for (final SyllabusBook book in local.all) {
      stamp = Object.hash(stamp, book.id);
    }
    return stamp;
  }

  List<_BrowseEntry> _browseEntriesFor(
    SyllabusBookCategory category,
    SyllabusBooksState local,
  ) {
    final int catalogId = identityHashCode(_catalog);
    final String queryText = _browseQuery.text;
    final int stamp = _localBookStamp(local);
    if (_entryBuckets == null ||
        _entryBucketCatalog != catalogId ||
        _entryBucketQuery != queryText ||
        _entryBucketDownload != _downloadingId ||
        _entryBucketStamp != stamp) {
      _entryBucketCatalog = catalogId;
      _entryBucketQuery = queryText;
      _entryBucketDownload = _downloadingId;
      _entryBucketStamp = stamp;
      _entryBuckets = _buildEntryBuckets(local);
    }
    return _entryBuckets![category.index];
  }

  List<List<_BrowseEntry>> _buildEntryBuckets(SyllabusBooksState local) {
    final List<List<_BrowseEntry>> buckets = List<List<_BrowseEntry>>.generate(
      SyllabusBookCategory.tabs.length,
      (_) => <_BrowseEntry>[],
      growable: false,
    );
    final Set<String> localIds = <String>{
      for (final SyllabusBook book in local.all) book.id,
    };
    final String query = _browseQuery.text.trim().toLowerCase();
    final List<String> tokens = query
        .split(RegExp(r'\s+'))
        .where((String token) => token.isNotEmpty)
        .toList();
    bool matches(String haystack) {
      if (tokens.isEmpty) return true;
      final String hay = haystack.toLowerCase();
      for (final String token in tokens) {
        if (!hay.contains(token)) return false;
      }
      return true;
    }

    final List<ServerSyllabusCatalogItem> cloud =
        _catalog?.items ?? const <ServerSyllabusCatalogItem>[];
    for (final ServerSyllabusCatalogItem item in cloud) {
      final SyllabusBookCategory bucket = classifySyllabusBookCategory(
        title: item.title,
        examTag: item.examTag,
        kind: item.kind,
      );
      final bool downloaded = localIds.contains(item.id);
      final bool busy = _downloadingId == item.id;
      final String tag =
          item.examTag.isNotEmpty ? item.examTag : item.kind.labelCn;
      final String subtitle = downloaded
          ? '$tag · 已在书架'
          : '$tag · ${item.wordCount} ${item.unitLabel}';
      if (!matches('$item.title $subtitle')) continue;
      buckets[bucket.index].add(
        _BrowseEntry(
          title: item.title,
          subtitle: subtitle,
          badge: tag,
          coverUrl: item.coverUrl,
          busy: busy,
          onTap: () => unawaited(_openCloudBook(item)),
        ),
      );
    }
    for (final List<_BrowseEntry> entries in buckets) {
      entries.sort(
        (_BrowseEntry a, _BrowseEntry b) => a.title.compareTo(b.title),
      );
    }
    if (!widget.selectForStudy) {
      for (final LilinjiCategory cat in kLilinjiCategories) {
        if (kLilinjiCloudMirroredPaths.contains(cat.path)) continue;
        final SyllabusBookCategory bucket = classifySyllabusBookCategory(
          title: cat.title,
          examTag: cat.tag,
          path: cat.path,
        );
        final String subtitle = '${cat.tag} · 打开书架';
        if (!matches('${cat.title} $subtitle')) continue;
        buckets[bucket.index].add(
          _BrowseEntry(
            title: cat.title,
            subtitle: subtitle,
            badge: cat.tag,
            busy: false,
            onTap: () {
              context.push(
                '/words/syllabus/catalog?path=${Uri.encodeComponent(cat.path)}',
              );
            },
          ),
        );
      }
    }
    return buckets;
  }

  Map<String, String> _coverUrls() {
    final int catalogId = identityHashCode(_catalog);
    final Map<String, String>? cached = _coverById;
    if (cached != null && _coverCatalogId == catalogId) return cached;
    final Map<String, String> next = <String, String>{
      for (final ServerSyllabusCatalogItem item
          in _catalog?.items ?? const <ServerSyllabusCatalogItem>[])
        if (item.coverUrl.isNotEmpty) item.id: item.coverUrl,
    };
    _coverCatalogId = catalogId;
    _coverById = next;
    return next;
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
              onPressed: () => Navigator.pop(
                ctx,
                (title: title.text.trim(), glossWithAi: false),
              ),
              child: const Text('仅导入单词'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              (title: title.text.trim(), glossWithAi: offerAi),
            ),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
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
      ref, context, book, openSession: !widget.selectForStudy,
    );
    if (widget.selectForStudy && mounted && overlap != null) context.pop(book.title);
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
    final List<SyllabusBook> raw = state.all;
    final List<SyllabusBook> matched = examProfile.hasExamTarget
        ? filterSyllabusForExam(raw, examProfile.family)
        : raw;
    final List<SyllabusBook> unordered =
        matched.isEmpty && examProfile.hasExamTarget ? raw : matched;
    final List<SyllabusBook> books = <SyllabusBook>[
      ...unordered.where((SyllabusBook b) => isSceneMemoryBookId(b.id)),
      ...unordered.where((SyllabusBook b) => !isSceneMemoryBookId(b.id)),
    ];
    final String examHint = examProfile.hasExamTarget
        ? (matched.isEmpty
            ? '考试目标「${examProfile.family!.label}」：暂无匹配标签，先显示全部。'
            : '已按考试目标筛选「${examProfile.family!.label}」')
        : '';

    return PadScaffold(
      currentDestination: AppNavDestination.words,
      showContinueLearning: false,
      showNavigation: !widget.selectForStudy,
      backgroundColor: theme.canvas,
      body: SafeArea(
        bottom: false,
        child: !state.ready
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                widget.selectForStudy ? '选择今日词书' : '词书',
                                style: TextStyle(
                                  fontFamily: 'serif',
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2,
                                  color: theme.title,
                                ),
                              ),
                              Text(
                                widget.selectForStudy
                                    ? '点「选这本」设为当前词书'
                                    : examHint.isNotEmpty
                                    ? examHint
                                    : '封面朝外 · 选一本开始背',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.subtitle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!widget.selectForStudy) IconButton(
                          tooltip: '云端书库',
                          onPressed: () => context.push(
                            '/words/syllabus/cloud?tab=${Uri.encodeComponent(_importKind.storageName)}',
                          ),
                          icon: Icon(
                            Icons.cloud_download_outlined,
                            color: theme.accent,
                          ),
                        ),
                        IconButton(
                          tooltip: '导入',
                          onPressed: () => unawaited(_import(context)),
                          icon: Icon(
                            Icons.upload_file_rounded,
                            color: theme.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                    child: Text(
                      '开源分类 · 书架浏览',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.title,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 96,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: kLilinjiCategories.length.clamp(0, 10),
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (BuildContext context, int i) {
                        final LilinjiCategory cat = kLilinjiCategories[i];
                        return Material(
                          color: theme.card,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => context.push(
                              '/words/syllabus/catalog?path=${Uri.encodeComponent(cat.path)}',
                            ),
                            child: Container(
                              width: 132,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.wood.withValues(alpha: 0.8),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    cat.tag,
                                    style: TextStyle(
                                      color: theme.accent,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    cat.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.title,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                    child: Text(
                      '我的书架',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.title,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: _MyShelf(
                      theme: theme,
                      selectForStudy: widget.selectForStudy,
                      books: books,
                      state: state,
                      coverById: _coverUrls(),
                      emptyLabel: '本地暂无词书，从下方挑一本',
                      onOpen: (SyllabusBook book) =>
                          unawaited(_startBook(book)),
                      onStart: (SyllabusBook book) =>
                          unawaited(_startBook(book)),
                      onDelete: (SyllabusBook book) =>
                          unawaited(_confirmDelete(book)),
                    ),
                  ),
                  Material(
                    color: theme.canvas,
                    child: TabBar(
                      controller: _tabController,
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelColor: theme.accent,
                      unselectedLabelColor: theme.subtitle,
                      indicatorColor: theme.accent,
                      labelStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      tabs: <Tab>[
                        for (final SyllabusBookCategory cat
                            in SyllabusBookCategory.tabs)
                          Tab(text: cat.label),
                      ],
                    ),
                  ),
                  if (_catalogError != null &&
                      (_catalog?.items.isNotEmpty ?? false))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: TextButton(
                        onPressed: () =>
                            unawaited(_loadCatalog(refresh: true)),
                        child: Text(
                          '部分书库加载失败，点此重试',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.subtitle,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: TextField(
                      controller: _browseQuery,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: theme.title, fontSize: 14),
                      cursorColor: theme.accent,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '搜索词书，如 人教版 七年级',
                        hintStyle: TextStyle(
                          color: theme.subtitle,
                          fontSize: 13,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: theme.subtitle,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: theme.card,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _catalogLoading && _catalog == null
                        ? const Center(child: CircularProgressIndicator())
                        : _catalog == null && _catalogError != null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Text(
                                        _catalogError!,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: theme.title,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: theme.accent,
                                          foregroundColor: theme.onAccent,
                                        ),
                                        onPressed: () => unawaited(
                                          _loadCatalog(refresh: true),
                                        ),
                                        child: const Text('重试'),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : TabBarView(
                                controller: _tabController,
                                children: <Widget>[
                                  for (final SyllabusBookCategory cat
                                      in SyllabusBookCategory.tabs)
                                    _CategoryBookList(
                                      theme: theme,
                                      emptyLabel: _browseQuery.text.trim().isEmpty
                                          ? '本分类暂无词书'
                                          : '没有匹配的词书',
                                      entries: _browseEntriesFor(cat, state),
                                    ),
                                ],
                              ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _CategoryBookList extends StatelessWidget {
  const _CategoryBookList({
    required this.theme,
    required this.entries,
    this.emptyLabel = '本分类暂无词书',
  });

  final WordBookLibraryTheme theme;
  final List<_BrowseEntry> entries;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Text(
          emptyLabel,
          style: TextStyle(fontSize: 13, color: theme.subtitle),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      itemCount: entries.length,
      cacheExtent: 320,
      addAutomaticKeepAlives: false,
      addRepaintBoundaries: true,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        return _BrowseRow(theme: theme, entry: entries[index]);
      },
    );
  }
}

class _BrowseEntry {
  const _BrowseEntry({
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onTap,
    this.badge = '',
    this.coverUrl = '',
  });

  final String title;
  final String subtitle;
  final String badge;
  final String coverUrl;
  final bool busy;
  final VoidCallback onTap;
}

class _BrowseRow extends StatelessWidget {
  const _BrowseRow({required this.theme, required this.entry});

  final WordBookLibraryTheme theme;
  final _BrowseEntry entry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: entry.busy ? null : entry.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          child: Row(
            children: <Widget>[
              WordBookCover(
                title: entry.title,
                badge: entry.badge,
                coverUrl: entry.coverUrl,
                width: 42,
                height: 64,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.title,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: theme.subtitle),
                    ),
                  ],
                ),
              ),
              if (entry.busy)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.accent,
                  ),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  color: theme.subtitle,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyShelf extends StatelessWidget {
  const _MyShelf({
    required this.theme,
    required this.selectForStudy,
    required this.books,
    required this.state,
    required this.coverById,
    required this.emptyLabel,
    required this.onOpen,
    required this.onStart,
    required this.onDelete,
  });

  final WordBookLibraryTheme theme;
  final bool selectForStudy;
  final List<SyllabusBook> books;
  final SyllabusBooksState state;
  final Map<String, String> coverById;
  final String emptyLabel;
  final ValueChanged<SyllabusBook> onOpen;
  final ValueChanged<SyllabusBook> onStart;
  final ValueChanged<SyllabusBook> onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: theme.wood,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            constraints: const BoxConstraints(minHeight: 168),
            decoration: BoxDecoration(
              color: theme.woodInner,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
            child: books.isEmpty
                ? Center(
                    child: Text(
                      emptyLabel,
                      style: TextStyle(color: theme.chip, fontSize: 13),
                    ),
                  )
                : SizedBox(
                    height: 196,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: books.length,
                      cacheExtent: 200,
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: true,
                      separatorBuilder: (_, __) => const SizedBox(width: 14),
                      itemBuilder: (BuildContext context, int i) {
                        final SyllabusBook book = books[i];
                        return _ShelfBook(
                          book: book,
                          coverUrl: coverById[book.id] ?? book.coverUrl,
                          selectForStudy:
                              selectForStudy && !isSceneMemoryBookId(book.id),
                          learned: state.learnedCount(book.id),
                          active: state.activeBookId == book.id,
                          onOpen: () => onOpen(book),
                          onStart: () => onStart(book),
                          onDelete: book.builtin || isSceneMemoryBookId(book.id)
                              ? null
                              : () => onDelete(book),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Text(
            books.isEmpty
                ? '书架空着 · 从下方挑一本下载'
                : selectForStudy
                    ? '${books.length} 本'
                    : '${books.length} 本 · 《情景记忆》点封面浏览 · 其它点封面开始背',
            style: TextStyle(color: theme.chip, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _ShelfBook extends StatelessWidget {
  const _ShelfBook({
    required this.book,
    required this.coverUrl,
    required this.selectForStudy,
    required this.learned,
    required this.active,
    required this.onOpen,
    required this.onStart,
    this.onDelete,
  });

  final SyllabusBook book;
  final String coverUrl;
  final bool selectForStudy;
  final int learned;
  final bool active;
  final VoidCallback onOpen;
  final VoidCallback onStart;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final int remaining = (book.wordCount - learned).clamp(0, book.wordCount);
    final int pct = book.wordCount == 0
        ? 0
        : ((learned / book.wordCount) * 100).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        WordBookCover(
          title: book.title,
          badge: book.examTag.isEmpty ? 'WORD' : book.examTag,
          coverUrl: coverUrl,
          progressLabel: book.wordCount == 0 ? '' : '$pct%',
          selected: active,
          onTap: onOpen,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 86,
          child: FilledButton(
            onPressed: onStart,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF2E6DA),
              foregroundColor: const Color(0xFF3A2212),
              padding: const EdgeInsets.symmetric(vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            child: Text(selectForStudy ? '选这本' : remaining == 0 ? '再背' : '背词'),
          ),
        ),
        if (onDelete != null)
          IconButton(
            tooltip: '删除',
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: Color(0xFFE6CFAE),
            ),
          ),
      ],
    );
  }
}
