import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../daily_path/presentation/today_plan_materials.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/domain/content_access.dart';
import '../../membership/domain/module_access.dart';
import '../../membership/presentation/member_access_actions.dart';
import '../../membership/presentation/premium_gate.dart';
import '../../../router/rail_branch_stack.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../player/presentation/player_mock_state.dart';
import '../../player/presentation/player_subtitle_loader.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../data/reading_catalog.dart';
import '../data/reading_fingerprint.dart';
import 'reading_catalog_download.dart';
import '../data/reading_gloss.dart';
import '../data/reading_ingest.dart';
import '../data/reading_netdisk_import.dart';
import '../data/reading_pdf_import.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_slice_splitter.dart';
import 'reading_home_categories_view.dart';
import 'reading_book_prep_provider.dart';
import 'reading_cold_start.dart';
import 'reading_cover_provider.dart';
import 'reading_library_provider.dart';
import 'reading_netdisk_import_sheet.dart';
import 'reading_netdisk_shelf_provider.dart';
import 'reading_vocab_lists_sheet.dart';

/// Sidebar **阅读** hub: sole primary path is [ReadingHomeCategoriesView]
/// (分类横滑封面墙). Wood shelf UI is cancelled — do not reintroduce it here.
class ReadingHubScreen extends ConsumerStatefulWidget {
  const ReadingHubScreen({super.key, this.selectForStudy = false});

  /// When true, tapping a book adds it to today's reading plan.
  final bool selectForStudy;

  @override
  ConsumerState<ReadingHubScreen> createState() => _ReadingHubScreenState();
}

class _ReadingHubScreenState extends ConsumerState<ReadingHubScreen> {
  int _filter = 0;
  String? _downloadingId;
  String _searchQuery = '';
  bool _paintReady = false;
  Widget? _cachedRail;
  int? _railSig;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
      // Warm ECDICT + frequency lexicon before the user opens a book.
      unawaited(ref.read(offlineWordDictionaryProvider).ensureLoaded());
      unawaited(ref.read(readingFrequencyLexiconProvider.future));
      unawaited(_syncNetdiskShelf());
    });
  }

  Future<void> _syncNetdiskShelf() async {
    try {
      final NetdiskImportOutcome? outcome = await ref
          .read(readingNetdiskShelfProvider.notifier)
          .syncWatched();
      if (!mounted || outcome == null || outcome.imported <= 0) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已从百度网盘自动导入 ${outcome.imported} 本')),
      );
    } catch (_) {}
  }

  Future<void> _addDocToTodayPlan(ReadingDoc doc) async {
    final String message = await addReadingToTodayPlan(
      account: ref.read(studyAccountProvider),
      item: journeyActivity(
        title: doc.displayTitle,
        route: '/reading/${Uri.encodeComponent(doc.id)}',
      ),
    );
    if (!mounted || message.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showBookActions(BuildContext context, ReadingDoc doc) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(
                doc.displayTitle,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                <String>[
                  if (widget.selectForStudy) '点下方加入今日计划' else '选择操作',
                  if (doc.lexileLabel.isNotEmpty) doc.lexileLabel,
                ].join(' · '),
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_check_rounded),
              title: const Text('加入今日计划'),
              onTap: () => Navigator.pop(sheetContext, 'today'),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('打开阅读'),
              onTap: () => Navigator.pop(sheetContext, 'open'),
            ),
            if (!doc.builtin)
              ListTile(
                leading: Icon(
                  Icons.delete_outline,
                  color: AppDesignTokens.dangerText,
                ),
                title: Text(
                  '从我的书移除',
                  style: TextStyle(color: AppDesignTokens.dangerText),
                ),
                onTap: () => Navigator.pop(sheetContext, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'today':
        await _addDocToTodayPlan(doc);
      case 'open':
        await _openBook(context, doc);
      case 'remove':
        await _confirmRemove(context, doc);
    }
  }

  Future<void> _confirmRemove(BuildContext context, ReadingDoc doc) async {
    if (doc.builtin) return;
    final bool? remove = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: Text('删除「${doc.displayTitle}」？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (remove == true) {
      await ref.read(readingLibraryProvider.notifier).removeDoc(doc.id);
    }
  }

  List<ReadingDoc> _filteredBooks(ReadingLibraryState state) {
    final String query = _searchQuery.trim().toLowerCase();
    // Personal books only (no bundled A1 demo builtins).
    return <ReadingDoc>[
      ...state.userDocs.reversed,
    ].where((ReadingDoc doc) {
      final double percent = state.progressFor(doc.id)?.percent ?? 0;
      final bool filterOk = _filter == 0 ||
          (_filter == 1 && percent > 0 && percent < 1) ||
          (_filter == 2 && percent >= 1);
      if (!filterOk) return false;
      if (query.isEmpty) return true;
      return doc.displayTitle.toLowerCase().contains(query) ||
          doc.title.toLowerCase().contains(query) ||
          doc.level.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  Future<void> _promptSearch() async {
    final TextEditingController controller = TextEditingController(
      text: _searchQuery,
    );
    final String? next = await showDialog<String>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '搜索阅读',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: AppDesignTokens.textPrimary),
          decoration: InputDecoration(
            hintText: '书名 / 级别',
            hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          onSubmitted: (String value) => Navigator.pop(dialog, value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialog, ''),
            child: const Text('清空'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, controller.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || next == null) return;
    setState(() => _searchQuery = next.trim());
  }

  Future<void> _showMoreActions() async {
    final ReadingVocabLists lists = ref.read(readingVocabListsProvider);
    final String? action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.file_upload_outlined),
              title: const Text('导入本地文件'),
              onTap: () => Navigator.pop(sheetContext, 'import'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('百度网盘导入'),
              onTap: () => Navigator.pop(sheetContext, 'netdisk'),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('在线书库'),
              onTap: () => Navigator.pop(sheetContext, 'catalog'),
            ),
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('K12 教材'),
              onTap: () => Navigator.pop(sheetContext, 'textbooks'),
            ),
            ListTile(
              leading: const Icon(Icons.touch_app_outlined),
              title: const Text('互动点读绘本'),
              onTap: () => Navigator.pop(sheetContext, 'tapbooks'),
            ),
            ListTile(
              leading: const Icon(Icons.subtitles_outlined),
              title: const Text('句子点读'),
              subtitle: const Text('课文短文 · nce 内核（与绘本并存）'),
              onTap: () => Navigator.pop(sheetContext, 'ncePlayer'),
            ),
            ListTile(
              leading: const Icon(Icons.collections_bookmark_outlined),
              title: const Text('我的教材课'),
              onTap: () => Navigator.pop(sheetContext, 'materials'),
            ),
            ListTile(
              leading: const Icon(Icons.movie_filter_outlined),
              title: const Text('从视频生成短文'),
              onTap: () => Navigator.pop(sheetContext, 'video'),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_check_rounded),
              title: Text(
                lists.knownCount + lists.focusCount > 0
                    ? '黑白名单（${lists.knownCount + lists.focusCount}）'
                    : '黑白名单',
              ),
              onTap: () => Navigator.pop(sheetContext, 'vocab'),
            ),
            const Divider(height: 1),
            ListTile(
              title: Text(
                _filter == 0
                    ? '筛选：全部'
                    : (_filter == 1 ? '筛选：在读' : '筛选：已读'),
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
              trailing: TextButton(
                onPressed: () => Navigator.pop(
                  sheetContext,
                  'filter${(_filter + 1) % 3}',
                ),
                child: const Text('切换'),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'import':
        unawaited(_importFile(context, ref));
      case 'netdisk':
        unawaited(showReadingNetdiskImportSheet(context, ref));
      case 'catalog':
        unawaited(context.push('/reading/catalog'));
      case 'textbooks':
        unawaited(context.push('/reading/textbooks'));
      case 'tapbooks':
        unawaited(context.push('/reading/tapbooks'));
      case 'ncePlayer':
        unawaited(context.push('/reading/nce-player?demo=1'));
      case 'materials':
        unawaited(context.push('/material-courses'));
      case 'video':
        unawaited(_generateFromVideo(context, ref));
      case 'vocab':
        unawaited(showReadingVocabListsSheet(context, ref));
      case 'filter0':
        setState(() => _filter = 0);
      case 'filter1':
        setState(() => _filter = 1);
      case 'filter2':
        setState(() => _filter = 2);
    }
  }

  Future<void> _openCatalogEntry(
    ReadingCatalogKind kind,
    ReadingCatalogEntry entry,
  ) async {
    if (entry.kind == ReadingCatalogEntryKind.folder ||
        entry.kind == ReadingCatalogEntryKind.external) {
      final String path = entry.path.trim();
      final String target = path.isEmpty
          ? '/reading/catalog?source=${kind.name}'
          : '/reading/catalog?source=${kind.name}&path=${Uri.encodeComponent(path)}';
      unawaited(context.push(target));
      return;
    }
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    final ReadingDoc? existing =
        library.docById(entry.id) ?? library.docById(entry.stableDocId);
    if (existing != null && existing.hasBody) {
      await _openBook(context, existing);
      return;
    }
    final String docId =
        entry.stableDocId.isNotEmpty ? entry.stableDocId : entry.id;
    final bool freeEntry = readingResourceIsFree(docId: docId);
    final bool unlocked =
        freeEntry || await resolveModuleUnlocked(ref, 'reading');
    if (!unlocked) {
      if (mounted) {
        await showModulePaywall(context, moduleCode: 'reading');
      }
      return;
    }
    setState(() => _downloadingId = entry.id);
    try {
      final ReadingDoc doc = await downloadReadingCatalogEntry(
        ref,
        kind: kind,
        entry: entry,
      );
      await ref
          .read(readingLibraryProvider.notifier)
          .addDoc(doc, checkQuota: false);
      if (!mounted) return;
      await _openBook(context, doc);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('下载失败：$error')));
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _openBook(BuildContext context, ReadingDoc doc) async {
    // Always open the reader on first tap. Long-novel TTS prep continues
    // inside the reader; awaiting it here freezes Oz when the API is slow.
    if (!context.mounted) return;
    final bool free = readingResourceIsFree(
      docId: doc.id,
      sourceType: doc.sourceType.name,
      sourceLabel: doc.sourceLabel,
    );
    if (!free) {
      final bool allowed = await ensureMemberModule(
        ref,
        context,
        moduleCode: 'reading',
        kind: PremiumGateKind.reading,
      );
      if (!allowed || !context.mounted) return;
    }
    final String id = Uri.encodeComponent(doc.id);
    final String location = isReadingSeriesCandidate(doc)
        ? '/reading/$id?full=1'
        : '/reading/$id';
    unawaited(context.push(location));
  }

  Future<void> _importFile(BuildContext context, WidgetRef ref) async {
    final bool allowed = await ensureMemberModule(
      ref,
      context,
      moduleCode: 'reading',
      kind: PremiumGateKind.reading,
    );
    if (!allowed || !context.mounted) return;
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'reading', extensions: kReadingImportExtensions),
      ],
      confirmButtonText: '导入读物',
    );
    if (file == null) return;

    final ValueNotifier<String> progress = ValueNotifier<String>('正在解析…');
    if (context.mounted) {
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (BuildContext ctx) {
            return PopScope(
              canPop: false,
              child: AlertDialog(
                content: ValueListenableBuilder<String>(
                  valueListenable: progress,
                  builder: (_, String message, __) {
                    return Row(
                      children: <Widget>[
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: Text(message)),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      );
    }

    try {
      final Uint8List bytes = await file.readAsBytes();
      final String lower = file.name.toLowerCase();
      final String text;
      String sourceNote = '';
      if (bytes.lengthInBytes > kReadingImportMaxBytes) {
        throw StateError(
          '文档超过 ${kReadingImportMaxBytes ~/ (1024 * 1024)}MB 上限',
        );
      }
      if (lower.endsWith('.pdf')) {
        final ReadingPdfImportResult pdf = await importPdfForReading(
          bytes: bytes,
          filename: file.name,
          api: ref.read(acquireApiClientProvider),
          isLoggedIn: ref.read(authSessionProvider).isLoggedIn,
          onProgress: (int page, int total, String message) {
            progress.value = message;
          },
        );
        text = pdf.text;
        sourceNote = switch (pdf.source) {
          'shared_ocr' => '（云端 OCR）',
          'local_ocr' => '（本机 OCR）',
          _ => '',
        };
      } else {
        text = await parseReadingImport(bytes, filename: file.name);
      }
      if (text.trim().isEmpty) {
        throw StateError('未能从文件中提取正文');
      }

      FingerprintCacheSearchResult? fp;
      if (ref.read(authSessionProvider).isLoggedIn && text.trim().length >= 80) {
        progress.value = '正在检索同源解析资产…';
        final String sourceType = lower.endsWith('.epub')
            ? 'epub'
            : lower.endsWith('.srt')
            ? 'srt'
            : 'pdf_text';
        fp = await ref.read(acquireApiClientProvider).searchFingerprintCache(
              cleanedText: text,
              sourceType: sourceType,
              fileName: file.name,
              fileType: lower.contains('.')
                  ? lower.split('.').last
                  : 'pdf',
            );
      }

      // Hit (or user confirms degraded candidate): open cached course package.
      if (fp != null && fp.hit && fp.assetId.isNotEmpty) {
        final List<ReadingDoc> reused = readingDocsFromFingerprintAsset(
          result: fp,
          fallbackText: text,
          fileName: file.name,
        );
        if (reused.isNotEmpty) {
          final List<ReadingDoc> saved = await ref
              .read(readingLibraryProvider.notifier)
              .addDocs(reused);
          if (!context.mounted) return;
          Navigator.of(context, rootNavigator: true).pop();
          final ReadingDoc open = saved.isNotEmpty ? saved.first : reused.first;
          final String note = fp.message.trim().isNotEmpty
              ? fp.message.trim()
              : '已复用云端课程结构';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '已复用「${open.courseTitle.isNotEmpty ? open.courseTitle : open.title}」'
                '· ${saved.length} 课$sourceNote · $note',
              ),
            ),
          );
          if (readingDocNeedsCloudPrep(open)) {
            ref.invalidate(readingBookPrepProvider(open.id));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('长篇已加入云端 AI 队列，处理完后可在阅读首页打开'),
              ),
            );
          } else {
            unawaited(
              context.push('/reading/${Uri.encodeComponent(open.id)}'),
            );
          }
          return;
        }
      }

      // Degraded: offer first candidate confirm-bind before falling back.
      if (fp != null &&
          fp.degraded &&
          fp.candidates.isNotEmpty &&
          context.mounted) {
        final FingerprintCacheSearchResult degraded = fp;
        progress.value = '发现疑似同源教材，等待确认…';
        final bool? bind = await showDialog<bool>(
          context: context,
          builder: (BuildContext ctx) {
            return AlertDialog(
              title: const Text('疑似命中缓存'),
              content: Text(
                degraded.message.trim().isNotEmpty
                    ? degraded.message
                    : '向量库暂不可用，仅有 SimHash 疑似结果。是否确认复用候选课程？',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('仍导入原文'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('确认复用'),
                ),
              ],
            );
          },
        );
        if (bind == true) {
          progress.value = '正在绑定缓存课程…';
          final FingerprintCacheSearchResult? bound = await ref
              .read(acquireApiClientProvider)
              .confirmFingerprintBind(
                assetId: degraded.candidates.first,
                uploadTaskId: degraded.uploadTaskId,
                assetTitle: titleFromFilename(file.name),
              );
          if (bound != null && bound.hit) {
            final List<ReadingDoc> reused = readingDocsFromFingerprintAsset(
              result: bound,
              fallbackText: text,
              fileName: file.name,
            );
            if (reused.isNotEmpty) {
              final List<ReadingDoc> saved = await ref
                  .read(readingLibraryProvider.notifier)
                  .addDocs(reused);
              if (!context.mounted) return;
              Navigator.of(context, rootNavigator: true).pop();
              final ReadingDoc open =
                  saved.isNotEmpty ? saved.first : reused.first;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    '已确认复用「${open.title}」· ${saved.length} 课$sourceNote',
                  ),
                ),
              );
              if (readingDocNeedsCloudPrep(open)) {
                ref.invalidate(readingBookPrepProvider(open.id));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('长篇已加入云端 AI 队列，处理完后可在阅读首页打开'),
                  ),
                );
              } else {
                unawaited(
                  context.push('/reading/${Uri.encodeComponent(open.id)}'),
                );
              }
              return;
            }
          }
        }
      }

      final ReadingDoc doc = ReadingDoc(
        id: 'import_${DateTime.now().millisecondsSinceEpoch}',
        title: titleFromFilename(file.name),
        sourceType: ReadingSourceType.import,
        plainText: text,
        createdAt: DateTime.now(),
        sourceLabel: fp != null && !fp.hit ? '解析排队中' : '',
      );
      await ref.read(readingLibraryProvider.notifier).addDoc(doc);
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      String fingerprintNote = '';
      if (fp != null) {
        if (fp.hit) {
          fingerprintNote = ' · ${fp.message.isNotEmpty ? fp.message : '已复用'}';
        } else if (fp.uploadTaskId.isNotEmpty) {
          fingerprintNote = ' · 已加入 GPU 解析队列';
          unawaited(
            _pollFingerprintTaskAndNotify(
              context,
              ref,
              taskId: fp.uploadTaskId,
              fileName: file.name,
              fallbackText: text,
            ),
          );
        } else if (fp.message.trim().isNotEmpty) {
          fingerprintNote = ' · ${fp.message}';
        }
      }

      if (readingDocNeedsCloudPrep(doc)) {
        ref.invalidate(readingBookPrepProvider(doc.id));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已导入「${doc.displayTitle}」· 约 ${doc.wordCount} 词'
              ' · 正在云端 AI 处理，完成后可打开$sourceNote$fingerprintNote',
            ),
          ),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已导入「${doc.displayTitle}」· 约 ${doc.wordCount} 词$sourceNote$fingerprintNote',
          ),
        ),
      );
      unawaited(context.push('/reading/${Uri.encodeComponent(doc.id)}'));
    } catch (e) {
      if (context.mounted) {
        unawaited(Navigator.of(context, rootNavigator: true).maybePop());
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导入失败：$e')));
      }
    } finally {
      progress.dispose();
    }
  }

  Future<void> _pollFingerprintTaskAndNotify(
    BuildContext context,
    WidgetRef ref, {
    required String taskId,
    required String fileName,
    required String fallbackText,
  }) async {
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final FingerprintUploadTaskStatus? status = await api.pollFingerprintUploadTask(
      taskId,
      timeout: const Duration(seconds: 120),
      interval: const Duration(seconds: 3),
    );
    if (!context.mounted || status == null) return;

    if (status.status == 'failed') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status.failReason.trim().isNotEmpty
                ? '云端解析失败：${status.failReason}'
                : '云端解析失败，可稍后重试导入',
          ),
        ),
      );
      return;
    }
    if (!status.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('云端解析仍在进行（${status.status}），可稍后在阅读库查看'),
        ),
      );
      return;
    }

    Map<String, dynamic>? asset;
    // Prefer asset via user course list when register finished.
    final List<Map<String, dynamic>> courses = await api.listMyFingerprintCourses();
    String assetId = '';
    for (final Map<String, dynamic> c in courses) {
      if ('${c['id']}' == status.userCourseAssetId ||
          '${c['source_upload_id']}' == taskId) {
        assetId = '${c['asset_cache_id'] ?? ''}';
        break;
      }
    }
    if (assetId.isNotEmpty) {
      asset = await api.getFingerprintAsset(assetId);
    }
    if (asset == null) return;

    final FingerprintCacheSearchResult synthesized =
        FingerprintCacheSearchResult.fromJson(<String, dynamic>{
      'hit': true,
      'message': '云端解析完成，已写入课程包',
      'asset_id': assetId,
      'upload_task_id': taskId,
      'asset': asset,
      'user_course_asset': <String, dynamic>{
        'id': status.userCourseAssetId,
      },
    });
    final List<ReadingDoc> docs = readingDocsFromFingerprintAsset(
      result: synthesized,
      fallbackText: fallbackText,
      fileName: fileName,
    );
    if (docs.isEmpty || !context.mounted) return;
    final List<ReadingDoc> saved =
        await ref.read(readingLibraryProvider.notifier).addDocs(docs);
    if (!context.mounted) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '云端解析完成：已加入 ${saved.length} 课（原导入仍保留）',
        ),
        action: saved.isEmpty
            ? null
            : SnackBarAction(
                label: '打开',
                onPressed: () {
                  unawaited(
                    context.push(
                      '/reading/${Uri.encodeComponent(saved.first.id)}',
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _generateFromVideo(BuildContext context, WidgetRef ref) async {
    final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
    final List<({LibraryCourseData course, LibraryEpisodeItem episode})>
    candidates = <({LibraryCourseData course, LibraryEpisodeItem episode})>[
      for (final LibraryCourseData course in courses)
        for (final LibraryEpisodeItem episode in course.episodes)
          if ((episode.enSubtitleAsset ?? '').trim().isNotEmpty)
            (course: course, episode: episode),
    ];
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没有带英文字幕的课集，请先在学习页导入课程')));
      return;
    }
    final ({LibraryCourseData course, LibraryEpisodeItem episode})? picked =
        await showModalBottomSheet<
          ({LibraryCourseData course, LibraryEpisodeItem episode})
        >(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (BuildContext ctx) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.7,
                child: ListView.builder(
                  itemCount: candidates.length,
                  itemBuilder: (BuildContext context, int index) {
                    final ({
                      LibraryCourseData course,
                      LibraryEpisodeItem episode,
                    })
                    item = candidates[index];
                    return ListTile(
                      title: Text(item.course.title),
                      subtitle: Text(item.episode.title),
                      onTap: () => Navigator.pop(ctx, item),
                    );
                  },
                ),
              ),
            );
          },
        );
    if (picked == null || !context.mounted) return;
    try {
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const Center(child: CircularProgressIndicator()),
        ),
      );
      final String path = picked.episode.enSubtitleAsset!.trim();
      final List<PlayerSubtitleLine> lines = await loadSubtitleLines(path);
      final List<ReadingDoc> docs = splitSubtitlesIntoReadingDocs(
        lines: lines,
        courseId: picked.course.id,
        episodeId: picked.episode.id,
        courseTitle: picked.course.title,
        episodeTitle: picked.episode.title,
      );
      final List<ReadingDoc> saved = await ref
          .read(readingLibraryProvider.notifier)
          .addDocs(docs);
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!context.mounted) return;
      if (saved.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('字幕几乎没有英文内容，未生成短文')));
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已生成 ${saved.length} 篇短文')));
      unawaited(
        context.push('/reading/${Uri.encodeComponent(saved.first.id)}'),
      );
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('生成失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return const TabSwitchPlaceholder(
        destination: AppNavDestination.reading,
        title: '阅读',
      );
    }
    ref.watch(readingCoverSyncProvider);
    ref.watch(readingColdStartProvider);
    final ReadingLibraryState state = ref.watch(readingLibraryProvider);
    ref.watch(readingNetdiskShelfProvider);
    final bool railActive = RailBranchActive.of(context);
    final int railSig = Object.hash(
      identityHashCode(state),
      _filter,
      _downloadingId,
      _searchQuery,
      widget.selectForStudy,
    );
    if (_cachedRail != null && (!railActive || railSig == _railSig)) {
      return _cachedRail!;
    }
    _railSig = railSig;
    final List<ReadingDoc> books = _filteredBooks(state);

    final Widget built = PadScaffold(
      currentDestination: AppNavDestination.reading,
      showContinueLearning: false,
      body: !state.ready
          ? Center(
              child: CircularProgressIndicator(
                color: AppDesignTokens.brandGreenDark,
              ),
            )
          : ReadingHomeCategoriesView(
              books: books,
              progress: state.progress,
              selectForStudy: widget.selectForStudy,
              downloadingId: _downloadingId,
              onOpenBook: (ReadingDoc doc) {
                if (widget.selectForStudy) {
                  unawaited(_addDocToTodayPlan(doc));
                  return;
                }
                unawaited(_openBook(context, doc));
              },
              onLongPressBook: (ReadingDoc doc) {
                unawaited(_showBookActions(context, doc));
              },
              onOpenCatalog: (ReadingCatalogKind kind, ReadingCatalogEntry entry) {
                unawaited(_openCatalogEntry(kind, entry));
              },
              onImport: () => unawaited(_importFile(context, ref)),
              onSearch: () => unawaited(_promptSearch()),
              onMoreActions: () => unawaited(_showMoreActions()),
            ),
    );
    _cachedRail = built;
    return built;
  }
}


