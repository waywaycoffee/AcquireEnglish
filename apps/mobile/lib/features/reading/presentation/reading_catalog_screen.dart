import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../membership/domain/content_access.dart';
import '../../membership/domain/module_access.dart';
import '../../membership/presentation/access_tier_badge.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/reading_catalog.dart';
import '../domain/reading_doc.dart';
import 'reading_catalog_download.dart';
import 'reading_catalog_provider.dart';
import 'reading_library_provider.dart';

class ReadingCatalogScreen extends ConsumerStatefulWidget {
  const ReadingCatalogScreen({
    super.key,
    this.initialKind,
    this.initialPath,
    this.openStarters = false,
  });

  /// Open this source immediately (from the reading home columns).
  final ReadingCatalogKind? initialKind;

  /// After the source root loads, open the folder with this path.
  final String? initialPath;

  /// Open the free starter list instead of the source index.
  final bool openStarters;

  @override
  ConsumerState<ReadingCatalogScreen> createState() =>
      _ReadingCatalogScreenState();
}

class _ReadingCatalogScreenState extends ConsumerState<ReadingCatalogScreen> {
  ReadingCatalogSource? _source;
  final List<({String path, String title})> _stack =
      <({String path, String title})>[];
  List<ReadingCatalogEntry>? _entries;
  bool _loading = false;
  String? _error;
  String? _downloadingId;

  @override
  void initState() {
    super.initState();
    if (widget.openStarters) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_openStarters());
      });
      return;
    }
    final ReadingCatalogKind? kind = widget.initialKind;
    if (kind == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_openInitial(kind, widget.initialPath));
    });
  }

  Future<void> _openInitial(ReadingCatalogKind kind, String? path) async {
    ReadingCatalogSource? source;
    for (final ReadingCatalogSource item in kReadingCatalogSources) {
      if (item.kind == kind) {
        source = item;
        break;
      }
    }
    if (source == null || !source.listedInMemberCatalog) return;
    await _openSource(source);
    final String wanted = (path ?? '').trim();
    if (wanted.isEmpty || !mounted) return;
    final List<ReadingCatalogEntry> entries =
        _entries ?? const <ReadingCatalogEntry>[];
    for (final ReadingCatalogEntry entry in entries) {
      if (entry.path == wanted &&
          entry.kind == ReadingCatalogEntryKind.folder) {
        await _openFolder(entry);
        return;
      }
    }
  }

  bool _showingStarters = false;

  Future<void> _openStarters() async {
    setState(() {
      _showingStarters = true;
      _source = null;
      _stack.clear();
      _loading = true;
      _error = null;
      _entries = null;
    });
    try {
      final List<ReadingCatalogEntry> entries = await ref
          .read(readingCatalogClientProvider)
          .listStarterEntries();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _openSource(ReadingCatalogSource source) async {
    _showingStarters = false;
    if (!source.downloadable) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '「${source.title}」仅外链浏览；可在浏览器下载 EPUB/TXT 后，用阅读页「导入」加入书架。',
            ),
          ),
        );
      }
      final String? url = source.externalUrl;
      if (url != null) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
      return;
    }
    _source = source;
    _stack.clear();
    setState(() {
      _loading = true;
      _error = null;
      _entries = null;
    });
    try {
      final List<ReadingCatalogEntry> entries = await ref
          .read(readingCatalogClientProvider)
          .listRoot(source.kind);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _openFolder(ReadingCatalogEntry folder) async {
    final ReadingCatalogSource? source = _source;
    if (source == null) return;
    _stack.add((path: folder.path, title: folder.title));
    setState(() {
      _loading = true;
      _error = null;
      _entries = null;
    });
    try {
      final List<ReadingCatalogEntry> entries = await ref
          .read(readingCatalogClientProvider)
          .listPath(kind: source.kind, path: folder.path);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  void _pop() {
    if (_showingStarters) {
      _showingStarters = false;
      _entries = null;
      _error = null;
      setState(() {});
      return;
    }
    if (_source == null) {
      context.pop();
      return;
    }
    if (_stack.isEmpty) {
      _source = null;
      _entries = null;
      _error = null;
      setState(() {});
      return;
    }
    _stack.removeLast();
    if (_stack.isEmpty) {
      unawaited(_openSource(_source!));
    } else {
      unawaited(
        _openFolder(
          ReadingCatalogEntry(
            id: 'tmp',
            title: _stack.last.title,
            kind: ReadingCatalogEntryKind.folder,
            path: _stack.last.path,
          ),
        ),
      );
    }
  }

  Future<void> _importCefrCsv() async {
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'csv', extensions: <String>['csv']),
      ],
      confirmButtonText: '导入 CEFR CSV',
    );
    if (file == null) return;
    try {
      final Uint8List bytes = await file.readAsBytes();
      final int n = await ref
          .read(readingCatalogClientProvider)
          .importCefrCsv(bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已缓存 $n 篇 CEFR 短文')));
      if (_source?.kind == ReadingCatalogKind.cefr) {
        unawaited(_openSource(_source!));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导入失败：$e')));
    }
  }

  ResourceAccessTier _entryTier(ReadingCatalogEntry entry) {
    if (_showingStarters) return ResourceAccessTier.free;
    if (entry.kind == ReadingCatalogEntryKind.folder) {
      return ResourceAccessTier.member;
    }
    final String docId =
        entry.stableDocId.isNotEmpty ? entry.stableDocId : entry.id;
    return readingResourceTier(docId: docId);
  }

  Future<void> _download(ReadingCatalogEntry entry) async {
    final ReadingCatalogSource? source = _source;
    if (_downloadingId != null) return;
    if (source == null && !_showingStarters) return;
    if (entry.kind == ReadingCatalogEntryKind.folder) {
      await _openFolder(entry);
      return;
    }
    if (entry.kind == ReadingCatalogEntryKind.external &&
        entry.externalUrl != null) {
      await launchUrl(
        Uri.parse(entry.externalUrl!),
        mode: LaunchMode.externalApplication,
      );
      return;
    }
    final bool freeEntry =
        isFreeReadingPreviewDocId(entry.stableDocId) ||
        isFreeReadingPreviewDocId(entry.id);
    if (!freeEntry && !_showingStarters) {
      final bool unlocked = await resolveModuleUnlocked(ref, 'reading');
      if (!unlocked) {
        if (mounted) {
          await showModulePaywall(context, moduleCode: 'reading');
        }
        return;
      }
    }
    setState(() => _downloadingId = entry.id);
    try {
      final ReadingCatalogKind kind = _showingStarters
          ? ReadingCatalogKind.onestop
          : source!.kind;
      final ReadingDoc doc = await downloadReadingCatalogEntry(
        ref,
        kind: kind,
        entry: entry,
      );
      await ref
          .read(readingLibraryProvider.notifier)
          .addDoc(doc, checkQuota: false);
      if (!mounted) return;
      final bool needsPrep =
          doc.wordCount >= 12000 && doc.plainText.trim().length >= 20000;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            needsPrep
                ? '已加入我的书「${doc.displayTitle}」· ${doc.wordCount} 词 · 云端 AI 处理中，完成后打开'
                : '已加入我的书「${doc.displayTitle}」· ${doc.wordCount} 词',
          ),
          action: needsPrep
              ? SnackBarAction(
                  label: '回阅读',
                  onPressed: () => context.go('/reading'),
                )
              : SnackBarAction(
                  label: '阅读',
                  onPressed: () {
                    context.push('/reading/${Uri.encodeComponent(doc.id)}');
                  },
                ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final String message = '$e';
      if (message.contains('请先登录')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            action: SnackBarAction(
              label: '去登录',
              onPressed: () => context.push('/auth/login'),
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('下载失败：$message')));
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Widget _buildEntryList() {
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: _entries!.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (BuildContext context, int index) {
        final ReadingCatalogEntry entry = _entries![index];
        final bool busy = _downloadingId == entry.id;
        final bool folder = entry.kind == ReadingCatalogEntryKind.folder;
        return Material(
          color: AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppDesignTokens.borderGray),
            ),
            leading: Icon(
              folder
                  ? Icons.folder_outlined
                  : entry.kind == ReadingCatalogEntryKind.ebook
                  ? Icons.menu_book_outlined
                  : Icons.article_outlined,
              color: AppDesignTokens.brandGreenDark,
            ),
            title: Row(
              children: <Widget>[
                AccessTierBadge(
                  tier: _entryTier(entry),
                  compact: true,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.displayTitle,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            subtitle: Text(
              <String>[
                if (entry.level.isNotEmpty) entry.level,
                if (entry.lexileLabel.isNotEmpty) entry.lexileLabel,
                if (entry.subtitle.isNotEmpty &&
                    entry.kind == ReadingCatalogEntryKind.folder)
                  entry.subtitle,
                if (entry.subtitle.isNotEmpty &&
                    entry.kind != ReadingCatalogEntryKind.folder &&
                    entry.kind != ReadingCatalogEntryKind.article)
                  entry.subtitle,
                if (entry.kind == ReadingCatalogEntryKind.article &&
                    entry.subtitle.isNotEmpty &&
                    entry.subtitle.length > 60)
                  '${entry.subtitle.substring(0, 60)}…',
                if (entry.kind == ReadingCatalogEntryKind.article &&
                    entry.subtitle.isNotEmpty &&
                    entry.subtitle.length <= 60)
                  entry.subtitle,
              ].join(' · '),
            ),
            trailing: folder
                ? const Icon(Icons.chevron_right_rounded)
                : busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: () => unawaited(_download(entry)),
                    child: const Text('下载'),
                  ),
            onTap: busy ? null : () => unawaited(_download(entry)),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool atRoot = _source == null && !_showingStarters;
    final ReadingCatalogClient client = ref.watch(readingCatalogClientProvider);
    return PadScaffold(
      currentDestination: AppNavDestination.reading,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: _showingStarters
            ? '免费入门短文'
            : atRoot
            ? '在线书库'
            : (_stack.isEmpty ? _source!.title : _stack.last.title),
        description: _showingStarters
            ? '免费文章 · 纯文字，没有朗读和点词发音'
            : atRoot
            ? '名著主库（中国著作权过滤）· 分级新闻 · 已授权源 · 外链不入库'
            : _source!.licenseNote,
        leading: PadBackButton(onPressed: _pop),
        actions: <Widget>[
          if (_source?.kind == ReadingCatalogKind.cefr)
            TextButton(
              onPressed: () => unawaited(_importCefrCsv()),
              child: Text('导入 CSV（${client.cachedCefrCount()}）'),
            ),
          if (_source?.externalUrl != null)
            IconButton(
              tooltip: '打开来源网站',
              onPressed: () => unawaited(
                launchUrl(
                  Uri.parse(_source!.externalUrl!),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              icon: const Icon(Icons.open_in_new_rounded),
            ),
        ],
      ),
      body: _showingStarters
          ? (_loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(child: Text(_error!, textAlign: TextAlign.center))
              : (_entries == null || _entries!.isEmpty)
              ? const Center(child: Text('暂无入门短文'))
              : _buildEntryList())
          : atRoot
          ? ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: kMemberReadingCatalogSources.length + 2,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return Text(
                    'Standard Ebooks 作名著主库（已过滤中国保护期）；OneStop 作分级新闻静态库；Readseasy / ClickBook 仅外链。',
                    style: TextStyle(
                      height: 1.45,
                      color: AppDesignTokens.textSecondary,
                    ),
                  );
                }
                if (index == 1) {
                  return Material(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(16),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(16),
                        ),
                        side: BorderSide(color: AppDesignTokens.borderGray),
                      ),
                      leading: Icon(
                        Icons.school_outlined,
                        color: AppDesignTokens.brandGreenDark,
                      ),
                      title: Text(
                        '免费入门短文',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '5 篇免费文章 · 纯文字阅读 · 没有声音',
                        style: TextStyle(color: AppDesignTokens.textSecondary),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_openStarters()),
                    ),
                  );
                }
                final List<ReadingCatalogSource> sources =
                    kMemberReadingCatalogSources;
                final ReadingCatalogSource source = sources[index - 2];
                return Material(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                    title: Text(
                      source.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    subtitle: Text('${source.subtitle}\n${source.licenseNote}'),
                    isThreeLine: true,
                    trailing: Icon(
                      source.downloadable
                          ? Icons.chevron_right_rounded
                          : Icons.open_in_new_rounded,
                    ),
                    onTap: () => unawaited(_openSource(source)),
                  ),
                );
              },
            )
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        if (_stack.isEmpty) {
                          unawaited(_openSource(_source!));
                        } else {
                          unawaited(
                            _openFolder(
                              ReadingCatalogEntry(
                                id: 'tmp',
                                title: _stack.last.title,
                                kind: ReadingCatalogEntryKind.folder,
                                path: _stack.last.path,
                              ),
                            ),
                          );
                        }
                      },
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : (_entries == null || _entries!.isEmpty)
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _source?.kind == ReadingCatalogKind.cefr
                      ? '请先点右上角「导入 CSV」，从 Kaggle 下载 cefr_leveled_texts.csv。'
                      : '此分类暂无条目',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _buildEntryList(),
    );
  }
}
