import 'dart:convert';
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
  late final practice = queryReference(
    widget.path,
    'practice',
    widget.item!['id'] as String,
    0,
  );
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
                        FutureBuilder<List<Entry>>(
                          future: practice,
                          builder: (context, snap) {
                            final row = snap.data?.firstOrNull;
                            if (row == null) return const SizedBox.shrink();
                            return FilledButton.icon(
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('语境填空'),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => ReferencePractice(row: row),
                                ),
                              ),
                            );
                          },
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

class ReferencePractice extends StatefulWidget {
  const ReferencePractice({super.key, required this.row});
  final Entry row;

  @override
  State<ReferencePractice> createState() => _ReferencePracticeState();
}

class _ReferencePracticeState extends State<ReferencePractice> {
  late final answers = (jsonDecode(widget.row['answers'] as String) as List)
      .cast<String>();
  late final inputs = List.generate(
    answers.length,
    (_) => TextEditingController(),
  );
  bool checked = false;
  bool reveal = false;
  String clean(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');
  bool matches(int i) => clean(inputs[i].text) == clean(answers[i]);
  @override
  void dispose() {
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.row['prompt'] as String;
    final correct = checked && inputs.asMap().keys.every(matches);
    var n = 0;
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: const Text('语境填空')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            Text(prompt, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(widget.row['hint'] as String),
            for (var i = 0; i < inputs.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: TextField(
                  controller: inputs[i],
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: '第 ${i + 1} 空',
                    errorText: checked && !matches(i)
                        ? '和参考答案不同，再想想词形或搭配'
                        : null,
                    suffixIcon: checked && matches(i)
                        ? const Icon(Icons.check_circle)
                        : null,
                  ),
                  onChanged: (_) => setState(() {
                    checked = false;
                    reveal = false;
                  }),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => setState(() => checked = true),
              child: const Text('核对答案'),
            ),
            TextButton(
              onPressed: () => setState(() => reveal = !reveal),
              child: Text(reveal ? '收起答案' : '查看参考答案'),
            ),
            if (correct) const Text('全部答对了！'),
            if (correct || reveal)
              Text(
                prompt.replaceAllMapped('____', (_) => answers[n++]),
                style: Theme.of(context).textTheme.titleMedium,
              ),
          ],
        ),
      ),
    );
  }
}
