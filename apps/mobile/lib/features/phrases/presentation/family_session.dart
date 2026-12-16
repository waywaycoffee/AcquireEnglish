import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';
import '../domain/teaching_skill.dart';

class FamilySession extends StatefulWidget {
  const FamilySession(this.skill, this.storageKey, this.talk, {super.key});
  final TeachingSkill skill;
  final String storageKey;
  final void Function(String) talk;
  @override
  State<FamilySession> createState() => _FamilySessionState();
}

class _FamilySessionState extends State<FamilySession> {
  int step = 0, level = 0;
  bool understood = false, repeated = false;
  String words = '', notes = '';
  bool saving = false;
  late final history =
      (jsonDecode(Hive.box<String>('prefs').get(widget.storageKey) ?? '[]')
              as List)
          .whereType<Map>()
          .toList();
  @override
  Widget build(BuildContext context) {
    final s = widget.skill, p = s.phases[step], l = s.phases[level];
    return Scaffold(
      appBar: AppBar(title: Text('亲子互动 · ${p.title}')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            s.guide.take(4).join('\n'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < 4; i++)
                ChoiceChip(
                  label: Text('L$i ${s.phases[i].goal}'),
                  selected: i == level,
                  onSelected: (_) => setState(() => level = i),
                ),
            ],
          ),
          Text(l.hint),
          if (level >= 2) Text(s.guide.skip(4).join('\n')),
          const Divider(),
          Text('第 ${step + 1} / 4 步 · ${p.action}'),
          Text(p.say, style: Theme.of(context).textTheme.headlineSmall),
          Text('孩子可以  ${p.responses.join("  /  ")}'),
          Text('家长接话  ${p.follow}'),
          TextButton.icon(
            onPressed: () => widget.talk(
              [p.say, p.action, ...p.responses, p.follow, l.hint].join('\n'),
            ),
            icon: const Icon(Icons.record_voice_over),
            label: const Text('和 Mia 演一遍'),
          ),
          for (final e in s.examples.skip(step * 2).take(2))
            ListTile(
              title: Text(e.english),
              subtitle: Text('${e.scene} · ${e.zh}'),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: step == 0 ? null : () => setState(() => step--),
                child: const Text('上一步'),
              ),
              if (step < 3)
                FilledButton(
                  onPressed: () => setState(() => step++),
                  child: Text(s.phases[step + 1].title),
                ),
            ],
          ),
          const Divider(),
          if (history.isNotEmpty)
            ExpansionTile(
              title: Text('以往观察 · ${history.length} 次'),
              children: [
                for (final row in history)
                  ListTile(
                    title: Text(
                      "${row['at'].toString().split('T').first} · ${row['level']}",
                    ),
                    subtitle: Text(
                      [
                        if (row['understood'] == true) '听懂',
                        if (row['repeated'] == true) '跟读',
                        if (row['uttered_words'] is List)
                          ...(row['uttered_words'] as List).whereType<String>(),
                        if (row['notes'] != '') row['notes'].toString(),
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
          const Text('本轮观察 · 只保存在本机，未勾选表示尚未观察到'),
          CheckboxListTile(
            title: const Text('听懂了邀请或指令'),
            value: understood,
            onChanged: (v) => setState(() => understood = v!),
          ),
          CheckboxListTile(
            title: const Text('愿意跟读'),
            value: repeated,
            onChanged: (v) => setState(() => repeated = v!),
          ),
          TextField(
            decoration: const InputDecoration(labelText: '说出的词或短句，用逗号分隔'),
            onChanged: (v) => words = v,
            maxLength: 200,
          ),
          TextField(
            decoration: const InputDecoration(labelText: '观察备注'),
            onChanged: (v) => notes = v,
            maxLength: 500,
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    setState(() => saving = true);
                    try {
                      final box = Hive.box<String>('prefs');
                      final old =
                          jsonDecode(box.get(widget.storageKey) ?? '[]')
                              as List;
                      final row = {
                        'at': DateTime.now().toIso8601String(),
                        'step': step,
                        'level': 'L$level',
                        'understood': understood,
                        'repeated': repeated,
                        'uttered_words': words
                            .split(RegExp('[,，]'))
                            .map((v) => v.trim())
                            .where((v) => v.isNotEmpty)
                            .toList(),
                        'notes': notes,
                      };
                      await box.put(
                        widget.storageKey,
                        jsonEncode([row, ...old.take(99)]),
                      );
                      if (context.mounted) Navigator.pop(context);
                    } catch (_) {
                      if (mounted) {
                        setState(() => saving = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('保存失败，请重试')),
                        );
                      }
                    }
                  },
            child: const Text('保存本轮观察'),
          ),
        ],
      ),
    );
  }
}
