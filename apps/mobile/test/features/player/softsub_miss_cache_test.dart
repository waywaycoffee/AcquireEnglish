import 'dart:io';

import 'package:common_learn_english/features/player/data/softsub_miss_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// 远程字幕缺失负缓存：记住一次之后，TTL 内其它调用方都不该再发请求。
void main() {
  late Directory dir;
  late DateTime now;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('softsub_miss_test');
    now = DateTime(2026, 12, 16, 8);
    SoftsubMissCache.debugOverrideDirectory(dir);
    SoftsubMissCache.debugNow = () => now;
  });

  tearDown(() {
    SoftsubMissCache.debugOverrideDirectory(null);
    SoftsubMissCache.debugNow = DateTime.now;
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('没记录过就不是缺失', () async {
    expect(await SoftsubMissCache.isFresh('subtitles/bilibili/BV1/en.srt'), isFalse);
  });

  test('记录后 TTL 内判定为缺失', () async {
    const String rel = 'subtitles/bilibili/BV1/en.srt';
    await SoftsubMissCache.remember(rel);
    expect(await SoftsubMissCache.isFresh(rel), isTrue);
    expect(await SoftsubMissCache.isFresh('subtitles/bilibili/BV1/zh.srt'), isFalse);
  });

  test('TTL 过期后允许重新探测', () async {
    const String rel = 'subtitles/bilibili/BV1/en.srt';
    await SoftsubMissCache.remember(rel);
    now = now.add(SoftsubMissCache.ttl - const Duration(minutes: 1));
    expect(await SoftsubMissCache.isFresh(rel), isTrue);
    now = now.add(const Duration(minutes: 2));
    expect(await SoftsubMissCache.isFresh(rel), isFalse);
  });

  test('重启后（内存清空）仍从磁盘恢复记录', () async {
    const String rel = 'subtitles/bilibili/BV2/zh.srt';
    await SoftsubMissCache.remember(rel);
    // 模拟冷启动：丢掉内存态但保留目录
    SoftsubMissCache.debugOverrideDirectory(dir);
    expect(await SoftsubMissCache.isFresh(rel), isTrue);
    final List<File> files = dir.listSync().whereType<File>().toList();
    expect(files.where((File f) => f.path.endsWith('.json')), isNotEmpty);
  });

  test('空白 key 不落盘也不命中', () async {
    await SoftsubMissCache.remember('   ');
    expect(await SoftsubMissCache.isFresh(''), isFalse);
    expect(await SoftsubMissCache.isFresh('   '), isFalse);
  });
}
