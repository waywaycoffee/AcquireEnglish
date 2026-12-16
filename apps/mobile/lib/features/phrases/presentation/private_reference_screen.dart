import 'package:flutter/material.dart';
import '../data/private_reference.dart';
import '../../shared/presentation/learning_palette.dart';

class ReferenceLink extends StatefulWidget {
  const ReferenceLink({super.key});
  @override
  State<ReferenceLink> createState() => _ReferenceLinkState();
}

class _ReferenceLinkState extends State<ReferenceLink> {
  late final path = referenceFile();
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: path,
    builder: (context, s) {
      final file = s.data;
      if (file == null) return const SizedBox.shrink();
      return ListTile(
        leading: Icon(
          Icons.auto_stories_outlined,
          color: LearningPalette.accent,
        ),
        title: const Text('本机语块库'),
        subtitle: const Text('查义项、场景例句、关联表达和小词'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => ReferenceScreen(path: file)),
        ),
      );
    },
  );
}

class ReferenceScreen extends StatefulWidget {
  const ReferenceScreen({
    required this.path,
    this.section = 'cards',
    this.item,
    super.key,
  });
  final String path, section;
  final Entry? item;
  @override
  State<ReferenceScreen> createState() => _ReferenceScreenState();
}

class _ReferenceScreenState extends State<ReferenceScreen> {
  late String section = widget.section;
  String query = '';
  int offset = 0;
  late Future<List<Entry>> data = load();
  Future<List<Entry>> load() => queryReference(
    widget.path,
    section,
    widget.item?['id'] as String? ?? query,
    offset,
  );
  void refresh([int index = 0]) {
    setState(() {
      offset = index;
      data = load();
    });
  }

  void open(Entry row) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ReferenceScreen(
        path: widget.path,
        section: section == 'particles' ? 'particle' : 'details',
        item: row,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final browsing = widget.item == null;
    final detail = section == 'details';
    return Scaffold(
      backgroundColor: LearningPalette.canvas,
      appBar: AppBar(
        leading: const BackButton(),
        backgroundColor: LearningPalette.canvas,
        title: Text(widget.item?['word'] as String? ?? '本机语块库'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (browsing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        enabled: section == 'cards',
                        onSubmitted: (v) {
                          query = v.trim().toLowerCase();
                          refresh();
                        },
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: '输入英文、中文或卡号搜索',
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor: LearningPalette.panel,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        section = section == 'cards' ? 'particles' : 'cards';
                        refresh();
                      },
                      child: Text(section == 'cards' ? '小词索引' : '返回词库'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: FutureBuilder<List<Entry>>(
                future: data,
                builder: (context, s) {
                  if (s.hasError)
                    return Center(
                      child: TextButton(
                        onPressed: () => refresh(offset),
                        child: const Text('读取失败，点击重试'),
                      ),
                    );
                  if (s.connectionState != ConnectionState.done)
                    return const Center(child: CircularProgressIndicator());
                  final rows = s.data!;
                  if (rows.isEmpty && !detail && offset == 0)
                    return const Center(child: Text('暂无匹配的义项'));
                  final more =
                      !detail && section != 'particles' && rows.length > 40;
                  return ListView(
                    key: ValueKey((section, query, offset)),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (detail) ...[
                        Text(
                          widget.item!['chinese'] as String,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: LearningPalette.ink,
                          ),
                        ),
                        Text(widget.item!['english'] as String? ?? ''),
                        SelectableText(
                          "卡号 · ${widget.item!['id'].toString().substring(4, 16)}",
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (!rows.any((row) => row['type'] == 'example'))
                          const Text('本义项的例句正在校对'),
                        const SizedBox(height: 14),
                      ],
                      for (final row in rows.take(more ? 40 : rows.length))
                        _tile(row),
                      if (more || offset > 0)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: offset == 0
                                  ? null
                                  : () => refresh(offset - 40),
                              child: const Text('上一页'),
                            ),
                            Text('第 ${offset ~/ 40 + 1} 页'),
                            TextButton(
                              onPressed: more
                                  ? () => refresh(offset + 40)
                                  : null,
                              child: const Text('下一页'),
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(Entry r) {
    final tag = r['type'] == 'tag', example = r['type'] == 'example';
    final title = tag
        ? '使用场景'
        : example
        ? "${['recall', 'indirect'].contains(r['method']) ? '问答练习 · ' : '例句 · '}${r['english']}"
        : r['word'];
    final subtitle =
        (tag
                ? [r['scene'], r['pattern'], r['cn_trap']]
                : [r['chinese'], r['angle'], r['groupName'], r['note']])
            .whereType<String>()
            .where((v) => v.trim().isNotEmpty && v != '[]')
            .join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          title: Text(
            '${r['type'] == 'link' ? '关联表达 · ' : ''}$title',
            style: TextStyle(
              color: LearningPalette.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(color: LearningPalette.muted),
          ),
          onTap: tag || example ? null : () => open(r),
          trailing: tag || example ? null : const Icon(Icons.chevron_right),
        ),
      ),
    );
  }
}
