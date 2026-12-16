import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../constants/endpoints.dart';
import '../../domain/word_guard_assets.dart';
import '../../domain/forest_team.dart';
import '../../domain/word_guard_collectibles.dart';
import '../../domain/word_guard_stages.dart';
import '../wg_skills.dart';

const specialArt = <String, String>{
  'moth': 'moth',
  'heal': 'bloom',
  'split': 'twins',
};

Iterable<String> forestPreview(
  WordGuardStage stage, {
  bool endless = false,
}) sync* {
  for (final kind in endless ? forestKinds : stage.enemyPool) {
    yield specialArt[kind] ?? kind;
  }
  if (forestRanged(
    stage: stage.id,
    wave: stage.waveCount,
    spawn: 3,
    endless: endless,
  )) {
    yield 'moth';
  }
}

const Map<String, (String, String)> forestEnemies = <String, (String, String)>{
  'slime': ('蘑菇蹦跳', 'assets/word_guard/mob_mushroom_puff.webp'),
  'flyer': ('蝙蝠俯冲', WordGuardAssets.enemyBatTypoIcon),
  'shield': ('盾甲防御', WordGuardAssets.enemyShieldBeetle),
  'split': ('软泥分裂', WordGuardAssets.enemySplitSlime),
  'heal': ('蘑菇吐孢', WordGuardAssets.enemyHealMushroom),
  'summon': ('图腾召唤', WordGuardAssets.enemySummonTotem),
};

enum ForestFilmGroup {
  pets('伙伴'),
  mobs('小怪'),
  bosses('首领'),
  skills('技能'),
  effects('特效');

  const ForestFilmGroup(this.title);
  final String title;
}

class ForestFilm {
  const ForestFilm(this.id, this.title, this.group, {this.art, this.icon});
  final String id;
  final String title;
  final ForestFilmGroup group;
  final String? art;
  final IconData? icon;

  static const effects = <ForestFilm>[
    ForestFilm(
      'comet',
      '星焰飞弹',
      ForestFilmGroup.effects,
      icon: Icons.rocket_launch_rounded,
    ),
    ForestFilm(
      'strike',
      '破甲闪击',
      ForestFilmGroup.effects,
      icon: Icons.flash_on_rounded,
    ),
    ForestFilm(
      'aurora',
      '极光爆发',
      ForestFilmGroup.effects,
      icon: Icons.auto_awesome_rounded,
    ),
  ];

  static final List<ForestFilm> all = <ForestFilm>[
    for (final WordGuardPetDef pet in kWordGuardPets)
      ForestFilm(
        pet.id.name,
        pet.name,
        ForestFilmGroup.pets,
        art: WordGuardAssets.petFull(pet.id),
      ),
    const ForestFilm(
      'moth',
      '星莓灯蛾',
      ForestFilmGroup.mobs,
      art: 'assets/word_guard/mob_moth.webp',
    ),
    const ForestFilm(
      'bloom',
      '蜜露伞灵',
      ForestFilmGroup.mobs,
      art: 'assets/word_guard/mob_bloom.webp',
    ),
    const ForestFilm(
      'twins',
      '双芯软糖怪',
      ForestFilmGroup.mobs,
      art: 'assets/word_guard/mob_twins.webp',
    ),
    for (final MapEntry<String, (String, String)> e in forestEnemies.entries)
      ForestFilm(e.key, e.value.$1, ForestFilmGroup.mobs, art: e.value.$2),
    for (final WordGuardStage stage in kWordGuardStages)
      if (stage.isZoneFinal)
        ForestFilm(
          'boss${stage.zoneId}',
          stage.bossName,
          ForestFilmGroup.bosses,
          art: WordGuardAssets.bossForZone(stage.zoneId),
        ),
    for (final WgSkillDef skill in kWgSkills)
      ForestFilm(
        skill.id.name,
        skill.name,
        ForestFilmGroup.skills,
        icon: skill.icon,
      ),
    ...effects,
  ];

  static const Map<String, String> petActions = <String, String>{
    'attack': '攻击',
    'hurt': '受伤',
    'sleep': '睡觉',
    'eat': '进食',
    'love': '撒娇',
  };
  static const Map<String, String> bossActions = <String, String>{
    'enter': '出场',
    'charge': '蓄力',
    'death': '战败消散',
  };
  String get baseId => id.split('_').first;
  Map<String, String> get actions => switch (group) {
    ForestFilmGroup.pets => petActions,
    ForestFilmGroup.bosses => bossActions,
    _ => const <String, String>{},
  };
  static final Map<String, ForestFilm> catalog = <String, ForestFilm>{
    for (final ForestFilm base in all) ...<String, ForestFilm>{
      base.id: base,
      for (final MapEntry<String, String> a in base.actions.entries)
        '${base.id}_${a.key}': ForestFilm(
          '${base.id}_${a.key}',
          '${base.title} · ${a.value}',
          base.group,
          art: base.art,
        ),
    },
  };
  static ForestFilm byId(String id) =>
      catalog[id] ?? (throw ArgumentError.value(id));

  Widget poster(double size) => art == null
      ? Icon(icon, size: size * .68, color: Colors.amber)
      : Image.asset(art!, width: size, height: size, fit: BoxFit.contain);
}

/// Write atomically
/// so a partial download can never be mistaken for an offline cache hit.
class ForestMedia {
  ForestMedia({this.directory, this.fetch});
  static final ForestMedia shared = ForestMedia();
  static const String version = 'mochu-v1';
  final Directory? directory;
  final Future<List<int>> Function(Uri)? fetch;
  final Map<String, Future<File>> _pending = <String, Future<File>>{};
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );

  static const _cutouts = {
    'ember',
    'catNight',
    'slime',
    'shield',
    'summon',
    'boss4',
    'boss1',
  };
  static String folderFor(String file) {
    final id = file.split('.').first;
    if (specialArt.values.contains(id)) return 'special-v1';
    if (ForestFilm.catalog[id]?.group == ForestFilmGroup.effects ||
        (file.endsWith('.webp') && (id.contains('_') || _cutouts.contains(id))))
      return 'cut-v3';
    return file.contains('_') ? 'actions-v2' : version;
  }

  static Uri uri(String file) =>
      Uri.parse(Endpoints.normalizeBaseUrl(Endpoints.baseUrl))
          .resolve('api/content/media/oss-redirect')
          .replace(
            queryParameters: <String, String>{
              'rel': 'misc/forest/${folderFor(file)}/$file',
            },
          );

  Future<File> load(String id, {bool movie = false}) {
    final String file = '${ForestFilm.byId(id).id}.${movie ? 'mp4' : 'webp'}';
    return _pending.putIfAbsent(
      file,
      () => _download(file).whenComplete(() {
        _pending.remove(file);
      }),
    );
  }

  Future<List<int>> _fetchBytes(Uri url) async {
    Future<List<int>> request() async => (await _dio.getUri<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    )).data!;
    try {
      return await request();
    } on DioException catch (error) {
      // A transient disconnect during OSS redirect must restart at the API.
      if (error.response != null ||
          error.type == DioExceptionType.cancel ||
          error.type == DioExceptionType.badCertificate)
        rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      return request();
    }
  }

  Future<File> _download(String file) async {
    final Directory root = directory ?? await getTemporaryDirectory();
    final Directory folder = Directory(
      '${root.path}/forest/${folderFor(file)}',
    );
    final File local = File('${folder.path}/$file');
    if (await local.exists() && await local.length() > 0) return local;
    final Uri url = uri(file);
    final List<int> bytes = await (fetch ?? _fetchBytes)(url);
    if (bytes.length < 12 ||
        (file.endsWith('.webp')
            ? String.fromCharCodes(bytes, 8, 12) != 'WEBP'
            : String.fromCharCodes(bytes, 4, 8) != 'ftyp')) {
      throw const FormatException('Invalid forest media');
    }
    await folder.create(recursive: true);
    final File tmp = File('${local.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    return tmp.rename(local.path);
  }

  /// Keep memory bounded and allow cancellation between batches.
  Stream<int> cacheSheets() async* {
    final ids = ForestFilm.catalog.keys.toList();
    int ready = 0;
    for (int i = 0; i < ids.length; i += 3) {
      final results = await Future.wait(
        ids.skip(i).take(3).map((String id) async {
          final ui.Image? image = await sheet(id);
          image?.dispose();
          return image != null;
        }),
      );
      ready += results.where((bool ok) => ok).length;
      yield ready;
    }
  }

  Future<ui.Image?> sheet(String id) async {
    try {
      final File file = await load(id);
      try {
        final ui.Codec codec = await ui.instantiateImageCodec(
          await file.readAsBytes(),
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } catch (_) {
        if (await file.exists()) await file.delete();
        return null;
      }
    } catch (_) {
      // The local character or procedural effect remains visible offline.
      return null;
    }
  }
}

Rect specialFrame(ui.Image image, int frame) {
  final side = image.width / 3;
  final index = frame % 9;
  return Rect.fromLTWH((index % 3) * side, (index ~/ 3) * side, side, side);
}

Rect forestFrame(ui.Image image, double t) {
  final int index = (t * 25).floor().clamp(0, 24);
  final double side = image.width / 5;
  return Rect.fromLTWH(index % 5 * side, index ~/ 5 * side, side, side);
}

class ForestPortrait extends StatefulWidget {
  const ForestPortrait({
    required this.id,
    required this.size,
    required this.fallback,
    super.key,
  });
  final String id;
  final double size;
  final Widget fallback;
  @override
  State<ForestPortrait> createState() => _ForestPortraitState();
}

class _ForestPortraitState extends State<ForestPortrait>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  ui.Image? _image;
  String? _showing;
  String? _requested;
  Timer? _retry;
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    _clock.addListener(() {
      final count = specialArt.values.contains(widget.id) ? 9 : 25;
      _frame.value = (_clock.value * count).floor().clamp(0, count - 1);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ForestPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _retry?.cancel();
      _attempts = 0;
      _requested = null;
      if (oldWidget.id.split('_').first != widget.id.split('_').first) {
        _clock.stop();
        _image?.dispose();
        _image = null;
        _showing = null;
      }
      _sync();
    }
  }

  void _sync() {
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _clock.stop();
      _retry?.cancel();
      return;
    }
    if (_image != null && !_clock.isAnimating) _clock.repeat();
    final String id = widget.id;
    if (_showing == id || _requested == id || (_retry?.isActive ?? false))
      return;
    _requested = id;
    ForestMedia.shared.sheet(id).then((ui.Image? image) {
      if (!mounted || widget.id != id || _showing == id) {
        image?.dispose();
        return;
      }
      _requested = null;
      if (image == null) {
        if (_image != null) {
          _clock.stop();
          _image?.dispose();
          setState(() {
            _showing = null;
            _image = null;
          });
        }
        if (++_attempts <= 2) {
          _retry = Timer(Duration(seconds: 3 * _attempts), _sync);
        }
        return;
      }
      _clock.duration = Duration(
        milliseconds: specialArt.values.contains(id) ? 1800 : 2500,
      );
      _clock.reset();
      _image?.dispose();
      setState(() {
        _image = image;
        _showing = id;
      });
      _sync();
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    _clock.dispose();
    _frame.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_image == null || MediaQuery.disableAnimationsOf(context))
      return widget.fallback;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: ForestFramePainter(_image!, _frame, id: _showing!),
      ),
    );
  }
}

class ForestFramePainter extends CustomPainter {
  ForestFramePainter(
    this.image,
    this.clock, {
    required this.id,
    this.offset = 0,
  }) : super(repaint: clock);
  final String id;
  final int offset;
  final ui.Image image;
  final ValueListenable<int> clock;
  @override
  void paint(Canvas canvas, Size size) {
    final Rect dst = Offset.zero & size;
    canvas.save();
    canvas.drawImageRect(
      image,
      specialArt.values.contains(id)
          ? specialFrame(image, clock.value)
          : forestFrame(image, ((clock.value + offset) % 25) / 25),
      dst,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ForestFramePainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.id != id ||
      oldDelegate.offset != offset ||
      oldDelegate.clock != clock;
}

class ForestActionFrame extends CustomPainter {
  const ForestActionFrame(this.sheet, this.frame);
  final ui.Image sheet;
  final int frame;
  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.save();

    canvas.drawImageRect(
      sheet,
      forestFrame(sheet, frame / 25),
      bounds,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ForestActionFrame oldDelegate) =>
      oldDelegate.sheet != sheet || oldDelegate.frame != frame;
}
