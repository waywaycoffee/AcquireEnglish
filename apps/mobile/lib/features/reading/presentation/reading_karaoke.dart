import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../authentication/presentation/auth_session.dart';

class ReadingKaraoke extends ConsumerStatefulWidget {
  const ReadingKaraoke({super.key, required this.text});
  final String text;
  @override
  ConsumerState<ReadingKaraoke> createState() => _ReadingKaraokeState();
}

class _ReadingKaraokeState extends ConsumerState<ReadingKaraoke>
    with WidgetsBindingObserver {
  Completer<void>? cancelled;
  Player? player;
  int index = 0, generation = 0;
  bool playing = false, paused = false, loading = false;
  String voice = '';
  List<String> voices = [];
  bool voicesLoading = true;
  String? error;
  double rate = 1;
  List<String> get lines => widget.text
      .split(RegExp(r'(?<=[.!?])\s+|\n+'))
      .expand((s) sync* {
        for (int i = 0; i < s.length; i += 450) {
          yield s.substring(i, (i + 450).clamp(0, s.length));
        }
      })
      .where((s) => s.trim().isNotEmpty)
      .toList();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.microtask(loadVoices);
  }

  Future<void> loadVoices() async {
    try {
      final data = await ref.read(acquireApiClientProvider).readingVoices();
      if (!mounted) return;
      setState(() {
        voices = (data['voices'] as List<dynamic>? ?? []).cast<String>();
        voice = voices.isEmpty ? '' : voices.first;
      });
    } catch (_) {
      if (mounted) setState(() => error = '音色列表暂不可用，可稍后重试');
    } finally {
      if (mounted) setState(() => voicesLoading = false);
    }
  }

  void stop() {
    generation++;
    if (cancelled?.isCompleted == false) cancelled!.complete();
    unawaited(player?.stop());
    if (mounted)
      setState(() {
        playing = false;
        paused = false;
        loading = false;
      });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop();
  }

  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    if (cancelled?.isCompleted == false) cancelled!.complete();
    unawaited(player?.stop());
    super.dispose();
  }

  Future<void> play() async {
    if (voice.isEmpty) {
      setState(() => error = '阿里云音色待接入');
      return;
    }
    if (playing) {
      if (paused) {
        await player?.play();
      } else {
        await player?.pause();
      }
      if (mounted) setState(() => paused = !paused);
      return;
    }
    if (!ref.read(authSessionProvider).isLoggedIn) {
      setState(() => error = '请先登录以使用阿里云朗读');
      return;
    }
    final epoch = ++generation;
    final cancellation = Completer<void>();
    cancelled = cancellation;
    setState(() {
      playing = true;
      error = null;
    });
    try {
      final chunks = lines;
      for (int i = index; i < chunks.length; i++) {
        if (!mounted || epoch != generation) return;
        setState(() {
          index = i;
          loading = true;
        });
        final audio = await ref
            .read(acquireApiClientProvider)
            .readingSpeech(chunks[i], voice);
        if (!mounted || epoch != generation) return;
        final p = Player();
        player = p;
        try {
          final done = p.stream.completed.firstWhere((v) => v);
          await p.open(Media(audio));
          await p.setRate(rate);
          if (mounted && epoch == generation) setState(() => loading = false);
          await Future.any<void>([
            done.then((_) {}),
            cancellation.future,
          ]).timeout(const Duration(minutes: 3));
        } finally {
          if (identical(player, p)) player = null;
          await p.dispose();
        }
      }
      if (mounted && epoch == generation) setState(() => index = 0);
    } catch (_) {
      if (mounted && epoch == generation)
        setState(() => error = '朗读未完成，请重试。音频生成需网络和阿里云服务可用。');
    } finally {
      if (mounted && epoch == generation)
        setState(() {
          playing = false;
          paused = false;
          loading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authSessionProvider.select((s) => s.accessToken), (_, __) {
      stop();
      setState(() => index = 0);
    });
    final chunks = lines;
    if (chunks.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '阿里云配音 · 逐句卡拉 OK',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            DropdownButton<String>(
              value: voice.isEmpty ? null : voice,
              hint: Text(voicesLoading ? '正在加载音色…' : '阿里云音色待接入'),
              isExpanded: true,
              items: [
                for (final v in voices)
                  DropdownMenuItem(value: v, child: Text(v)),
              ],
              onChanged: (v) {
                stop();
                setState(() => voice = v!);
              },
            ),
            Text('第 ${index + 1} / ${chunks.length} 句'),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                chunks[index.clamp(0, chunks.length - 1)],
                style: TextStyle(
                  fontSize: 21,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: loading || voice.isEmpty ? null : play,
                  icon: Icon(
                    playing && !paused ? Icons.pause : Icons.play_arrow,
                  ),
                  label: Text(playing ? (paused ? '继续' : '暂停') : '开始朗读'),
                ),
                TextButton(onPressed: stop, child: const Text('停止')),
                TextButton(
                  onPressed: () {
                    stop();
                    setState(() => index = (index + 1) % chunks.length);
                  },
                  child: const Text('下一句'),
                ),
              ],
            ),
            Slider(
              value: rate,
              min: .6,
              max: 1.4,
              divisions: 8,
              label: '${rate.toStringAsFixed(1)}×',
              onChanged: (v) {
                setState(() => rate = v);
                unawaited(player?.setRate(v));
              },
            ),
            if (error != null) Text(error!),
            const Text('点击朗读后，当前句将发送阿里云生成配音，并由服务器保存和播放。高亮随每句实际音频切换。'),
          ],
        ),
      ),
    );
  }
}
