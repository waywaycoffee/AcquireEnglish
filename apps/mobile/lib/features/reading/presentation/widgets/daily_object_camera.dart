import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../digital_human/data/live_scene_camera.dart';
import '../../../digital_human/data/scene_word_recognizer.dart';
import '../../../settings/presentation/settings_provider.dart';

/// Only a selected English label may leave the device. Stop on background.
class DailyObjectCamera extends ConsumerStatefulWidget {
  const DailyObjectCamera({super.key});
  @override
  ConsumerState<DailyObjectCamera> createState() => _State();
}

class _State extends ConsumerState<DailyObjectCamera>
    with WidgetsBindingObserver {
  final camera = LiveSceneCamera();
  bool busy = false;
  String? error;
  List<String> words = [];
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(start());
  }

  Future<void> start() async {
    final id = ++generation;
    try {
      await camera.start();
      if (mounted && id == generation) setState(() => error = null);
    } catch (_) {
      if (mounted && id == generation) setState(() => error = '相机不可用，可直接返回练习。');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      generation++;
      unawaited(camera.stop());
      if (mounted)
        setState(() {
          busy = false;
          error = '相机已关闭';
        });
    }
  }

  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(camera.stop());
    super.dispose();
  }

  Future<void> scan() async {
    if (!camera.isReady || busy) return;
    final id = generation;
    setState(() {
      busy = true;
      error = null;
      words = [];
    });
    XFile? file;
    try {
      file = await camera.controller!.takePicture();
      if (!mounted || id != generation) return;
      final labels = await ref
          .read(sceneWordRecognizerProvider)
          .recognize(
            file.path,
            settings: ref.read(learningSettingsProvider),
            offlineOnly: true,
            limit: 5,
          );
      if (!mounted || id != generation) return;
      words = labels
          .map((e) => e.word)
          .where((w) => RegExp(r"^[a-zA-Z -]{1,40}$").hasMatch(w))
          .toList();
      if (words.isEmpty) error = '没有认清，换一个角度试试。';
    } catch (_) {
      if (mounted && id == generation) error = '识别不可用，可直接返回练习。';
    } finally {
      if (file != null) {
        try {
          await File(file.path).delete();
        } on FileSystemException catch (_) {}
      }
      if (mounted && id == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: Row(
      children: [
        Expanded(
          child: Center(
            child:
                camera.isReady &&
                    WidgetsBinding.instance.lifecycleState ==
                        AppLifecycleState.resumed
                ? CameraPreview(camera.controller!)
                : const Icon(Icons.photo_camera_outlined),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              const Text(
                '找一件身边的物品',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const Text('本机识别，不上传照片。选中的英文词会用于课堂对话。'),
              if (error != null) Text(error!),
              if (busy) const LinearProgressIndicator(),
              Wrap(
                spacing: 5,
                children: [
                  for (final word in words)
                    ActionChip(
                      label: Text(word),
                      onPressed: () => Navigator.pop(context, word),
                    ),
                ],
              ),
              FilledButton(
                onPressed: camera.isReady && !busy ? scan : null,
                child: const Text('识别物品'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('返回课堂'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
