import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/cambridge_words.dart';

const _starter = {
  'ket': {
    'entrance': '入口',
    'available': '有空的',
    'afterwards': '后来',
    'ticket': '票',
    'journey': '旅程',
    'exhibition': '展览',
    'platform': '站台',
    'invitation': '邀请',
  },
  'pet': {
    'fortnight': '两周',
    'ambition': '志向',
    'grateful': '感激的',
    'destination': '目的地',
    'fare': '车费',
    'arrival': '到达',
    'suitable': '合适的',
    'volunteer': '志愿者',
  },
  'fce': {
    'impression': '印象',
    'accustomed': '习惯的',
    'performance': '表现',
    'consultation': '咨询',
    'noticeable': '明显的',
    'criticism': '批评',
    'perspective': '观点',
    'reluctant': '不情愿的',
  },
};

class CambridgeWordsScreen extends StatefulWidget {
  const CambridgeWordsScreen({
    super.key,
    required this.level,
    required this.base,
    this.onSpelling,
    this.progressKey,
    this.limit = 10,
    this.excluded = const <String>{},
  });
  final String level, base;
  final void Function(String, bool)? onSpelling;
  final String? progressKey;
  final int limit;
  final Set<String> excluded;
  @override
  State<CambridgeWordsScreen> createState() => _WordsState();
}

class _WordsState extends State<CambridgeWordsScreen> {
  final client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  final input = TextEditingController();
  final due = <String, int>{};
  late final key = 'cambridge.words.v1.${widget.level}';
  late final dueKey = widget.progressKey ?? '$key.due';
  late List<CambridgeWord> words = _starter[widget.level]!.entries
      .map((e) => (word: e.key, meaning: e.value))
      .toList();
  SharedPreferences? prefs;
  String? digest;
  String status = '正在检查词包更新';
  bool syncing = true;
  List<CambridgeWord>? session;
  int index = 0;
  int? score;
  bool? correct;
  final missed = <CambridgeWord>[];
  int get now => DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    client.close(force: true);
    input.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      prefs = store;
      final record = store.getString(dueKey);
      if (record != null)
        due.addAll(
          (jsonDecode(record) as Map<String, dynamic>).cast<String, int>(),
        );
      final cached = store.getStringList(key);
      if (cached != null) {
        final pack = CambridgeWordPack.parse(
          widget.level,
          cached.first,
          utf8.encode(cached.last),
        );
        digest = pack.digest;
        words = pack.words;
      }
    } catch (_) {
      /* Ignore unreadable local cache and fetch a fresh copy. */
    }
    if (!mounted) return;
    setState(() => syncing = false);
    await sync();
  }

  Future<void> sync() async {
    setState(() {
      syncing = true;
      status = '正在检查词包更新';
    });
    try {
      final response = await client.get<Map<String, dynamic>>(
        '${widget.base}/index.json',
      );
      final hash = response.data![widget.level] as String;
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))
        throw const FormatException();
      if (hash != digest) {
        final file = await client.get<List<int>>(
          '${widget.base}/${widget.level}-$hash.json',
          options: Options(responseType: ResponseType.bytes),
        );
        final pack = CambridgeWordPack.parse(widget.level, hash, file.data!);
        if (!mounted) return;
        final saved = await prefs?.setStringList(key, [
          hash,
          utf8.decode(file.data!),
        ]);
        words = pack.words;
        if (saved != true) {
          status = '词包已加载，本次未能离线保存';
          return;
        }
        digest = pack.digest;
      }
      status = '已同步 · 离线可学';
    } catch (_) {
      status = digest == null ? '云端暂不可用 · 先练模考核心词' : '更新失败 · 使用已缓存词包';
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  void start(List<CambridgeWord> list) {
    setState(() {
      session = List.of(list);
      index = 0;
      score = null;
      correct = null;
      missed.clear();
      input.clear();
    });
  }

  void check() {
    if (correct != null) return;
    final item = session![index];
    final ok = spellingMatches(input.text, item.word);
    setState(() {
      correct = ok;
      if (ok) {
        score = score! + 1;
      } else {
        missed.add(item);
      }
      due[item.word] = ok ? now + const Duration(days: 1).inMilliseconds : 0;
    });
    if (input.text.trim().isNotEmpty) widget.onSpelling?.call(item.word, ok);
    saveProgress();
  }

  Future<void> saveProgress() async {
    try {
      if (await prefs?.setString(dueKey, jsonEncode(due)) == true) return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本次进度只在当前页面有效')));
  }

  @override
  Widget build(BuildContext context) {
    final batch = session;
    final available = words
        .where((w) => !widget.excluded.contains(w.word))
        .toList();
    final pending = practiceQueue(available, due, now);
    final queue = [
      ...pending,
      if (widget.onSpelling != null)
        ...available.where((w) => (due[w.word] ?? 0) > now),
    ].take(widget.limit).toList();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('${widget.level.toUpperCase()} · 词汇练习')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (batch == null) ...[
            Text('${words.length} 个词条', style: theme.textTheme.headlineMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(status),
              trailing: IconButton(
                tooltip: '更新词包',
                onPressed: syncing ? null : sync,
                icon: const Icon(Icons.refresh),
              ),
            ),
            if (syncing) const LinearProgressIndicator(),
            const SizedBox(height: 18),
            Text(
              '已练 ${words.where((w) => due.containsKey(w.word)).length} · 待复习 ${words.where((w) => due.containsKey(w.word) && due[w.word]! <= now).length}',
            ),
            Text('每组最多 ${widget.limit} 词，先看词卡，再默写。错词优先重练，跳过不计任务。'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: queue.isEmpty ? null : () => start(queue),
              child: Text(queue.isEmpty ? '今天已完成' : '开始学习 · ${queue.length} 词'),
            ),
            const Divider(height: 36),
            OutlinedButton(
              onPressed: () async {
                final list = words;
                final selected = await Navigator.of(context)
                    .push<CambridgeWord>(
                      MaterialPageRoute(
                        builder: (context) => Scaffold(
                          appBar: AppBar(title: const Text('全部词条')),
                          body: ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (context, i) => ListTile(
                              title: Text(list[i].word),
                              subtitle: Text(list[i].meaning),
                              onTap: () => Navigator.pop(context, list[i]),
                            ),
                          ),
                        ),
                      ),
                    );
                if (mounted && selected != null) start([selected]);
              },
              child: const Text('浏览全部词条'),
            ),
          ] else if (index == batch.length) ...[
            Text(
              '拼写答对 $score / ${batch.length}',
              style: theme.textTheme.headlineSmall,
            ),
            for (final item in missed)
              ListTile(title: Text(item.word), subtitle: Text(item.meaning)),
            if (missed.isNotEmpty)
              FilledButton(
                onPressed: () => start(missed),
                child: const Text('重练错词'),
              ),
            TextButton(
              onPressed: () => setState(() => session = null),
              child: const Text('返回词表'),
            ),
          ] else ...[
            LinearProgressIndicator(value: (index + 1) / batch.length),
            const SizedBox(height: 20),
            Text(
              '${score == null ? "认识新词" : "拼写自测"} · ${index + 1} / ${batch.length}',
            ),
            const SizedBox(height: 24),
            if (score == null)
              Text(batch[index].word, style: theme.textTheme.headlineLarge),
            Text(batch[index].meaning, style: theme.textTheme.titleLarge),
            const SizedBox(height: 24),
            if (score != null) ...[
              TextField(
                key: ValueKey(index),
                controller: input,
                readOnly: correct != null,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => check(),
                decoration: const InputDecoration(
                  labelText: '写出英文，留空可跳过',
                  border: OutlineInputBorder(),
                ),
              ),
              if (correct != null)
                Text(
                  correct! ? '回答正确' : '正确拼写 · ${batch[index].word}',
                  style: theme.textTheme.titleMedium,
                ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                if (score != null && correct == null) {
                  check();
                  return;
                }
                setState(() {
                  index++;
                  input.clear();
                  correct = null;
                  if (index == batch.length && score == null) {
                    batch.shuffle();
                    index = 0;
                    score = 0;
                  }
                });
              },
              child: Text(
                score != null && correct == null
                    ? '核对答案'
                    : index + 1 < batch.length
                    ? '下一个'
                    : score == null
                    ? '开始拼写'
                    : '查看结果',
              ),
            ),
            TextButton(
              onPressed: () => setState(() => session = null),
              child: const Text('结束本组'),
            ),
          ],
        ],
      ),
    );
  }
}
