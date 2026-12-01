import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../sync/data/acquire_api_client.dart';
import 'tap_picture_book_reader_screen.dart';

class TapPictureBookShelfScreen extends ConsumerStatefulWidget {
  const TapPictureBookShelfScreen({this.asModule = false, super.key});

  final bool asModule;

  @override
  ConsumerState<TapPictureBookShelfScreen> createState() =>
      _TapPictureBookShelfScreenState();
}

class _TapPictureBookShelfScreenState
    extends ConsumerState<TapPictureBookShelfScreen> {
  List<Map<String, dynamic>> _books = const <Map<String, dynamic>>[];
  String? _error;
  bool _loading = true;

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
      final List<Map<String, dynamic>> rows = await ref
          .read(acquireApiClientProvider)
          .listReadingTapbooks();
      if (!mounted) return;
      setState(() {
        _books = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  void _open(String bookId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TapPictureBookReaderScreen(bookId: bookId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.asModule) {
      return PadScaffold(
        currentDestination: AppNavDestination.tapReading,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: '互动点读',
          description: '绘本跟读 · 字幕卡拉OK · 双语朗读',
          leading: padSidebarRevealLeading(ref),
        ),
        body: _buildBody(),
      );
    }
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          '互动点读绘本',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
      );
    }
    if (_books.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '暂无点读绘本。请在本机用 tools/reading/tapbook_* 脚本入库后刷新。',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }
    final Map<String, List<Map<String, dynamic>>> groups =
        <String, List<Map<String, dynamic>>>{};
    for (final Map<String, dynamic> book in _books) {
      final String series = (book['series'] as String?)?.trim() ?? '';
      final String label = switch (series) {
        'oxford-reading-tree' => '牛津树',
        'heinemann' => '海尼曼',
        'raz' => 'RAZ',
        'book-dash' => 'Book Dash',
        '' => '其他绘本',
        _ => series,
      };
      (groups[label] ??= <Map<String, dynamic>>[]).add(book);
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double gap = 12;
        final double availableWidth = constraints.maxWidth - 32;
        final int columns = availableWidth >= 840
            ? 3
            : (availableWidth >= 510 ? 2 : 1);
        final double tileWidth =
            (availableWidth - gap * (columns - 1)) / columns;
        return RefreshIndicator(
          color: AppDesignTokens.brandGreen,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              for (final MapEntry<String, List<Map<String, dynamic>>> group
                  in groups.entries) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    group.key,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: <Widget>[
                    for (final Map<String, dynamic> book in group.value)
                      SizedBox(width: tileWidth, child: _buildBook(book)),
                  ],
                ),
                const SizedBox(height: 24),
              ],
              Text(
                '已入库 ${_books.length} 本 · 下拉刷新',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBook(Map<String, dynamic> row) {
    final String bookId = '${row['book_id'] ?? ''}'.trim();
    final String title = '${row['title'] ?? bookId}'.trim();
    final String cover = '${row['cover_url'] ?? ''}'.trim();
    final String level = '${row['level'] ?? ''}'.trim();
    final int pages = (row['page_count'] as num?)?.toInt() ?? 0;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: bookId.isEmpty ? null : () => _open(bookId),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: cover.isNotEmpty
                    ? Image.network(
                        cover,
                        width: 64,
                        height: 84,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 64,
                        height: 84,
                        color: AppDesignTokens.borderGray,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      <String>[
                        if (level.isNotEmpty) level,
                        if (pages > 0) '$pages 页',
                        '字幕卡拉OK',
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.touch_app_outlined,
                color: AppDesignTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
