import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../player/presentation/video_playback_guard.dart';
import 'fx/mochu_media.dart';
import 'game/wg_skin.dart';
import 'pet_shell_buddy.dart' show popShellPetQuiet, pushShellPetQuiet;

Future<void> openForestCinema(BuildContext context, {String? initial}) async {
  pushShellPetQuiet();
  try {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => ForestCinema(initial: initial)),
    );
  } finally {
    popShellPetQuiet();
  }
}

class ForestCinema extends StatefulWidget {
  const ForestCinema({this.initial, this.loadMovie, super.key});
  final String? initial;
  final Future<File> Function(String)? loadMovie;
  @override
  State<ForestCinema> createState() => _ForestCinemaState();
}

class _ForestCinemaState extends State<ForestCinema> {
  late ForestFilmGroup _group;
  late ForestFilm _film;
  final ScrollController _scroll = ScrollController();
  int _attempt = 0;
  StreamSubscription<int>? _cache;
  int? _ready;

  void _cacheAnimations() {
    if (_cache != null) {
      unawaited(_cache!.cancel());
      setState(() => _cache = null);
      return;
    }
    setState(() {
      _ready = 0;
      _cache = ForestMedia.shared.cacheSheets().listen(
        (int count) => setState(() => _ready = count),
        onDone: () => setState(() => _cache = null),
      );
    });
  }

  @override
  void dispose() {
    unawaited(_cache?.cancel());
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _film = widget.initial == null
        ? ForestFilm.all.first
        : ForestFilm.byId(widget.initial!);
    _group = _film.group;
  }

  void _select(ForestFilm film, {bool retry = false}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (!retry && film == _film) return;
    setState(() {
      _film = film;
      _group = film.group;
      _attempt++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<ForestFilm> films = ForestFilm.all
        .where((ForestFilm f) => f.group == _group)
        .toList();
    return Scaffold(
      backgroundColor: WgPalette.night,
      appBar: AppBar(
        backgroundColor: WgPalette.night,
        foregroundColor: Colors.white,
        title: const Text('森林动作图鉴'),
        actions: [
          TextButton.icon(
            onPressed: _cache == null && _ready == ForestFilm.catalog.length
                ? null
                : _cacheAnimations,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white70,
            ),
            icon: Icon(
              _cache == null ? Icons.download_rounded : Icons.stop_rounded,
            ),
            label: Text(
              _cache != null
                  ? '停止'
                  : _ready == null
                  ? '缓存动画'
                  : _ready == ForestFilm.catalog.length
                  ? '已缓存'
                  : '重试',
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                children: <Widget>[
                  if (_ready != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '游戏动画已缓存 $_ready / ${ForestFilm.catalog.length} · 原片按需加载',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (MediaQuery.sizeOf(context).height * .41)
                            .clamp(180, 410),
                      ),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: specialArt.values.contains(_film.id)
                              ? ForestPortrait(
                                  id: _film.id,
                                  size: 410,
                                  fallback: _film.poster(410),
                                )
                              : _OriginalFilm(
                                  key: ValueKey<int>(_attempt),
                                  film: _film,
                                  loadMovie: widget.loadMovie,
                                  onRetry: () => _select(_film, retry: true),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _film.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_film.actions.isNotEmpty) ...<Widget>[
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 5,
                      children: <Widget>[
                        for (final MapEntry<String, String> action
                            in <String, String>{
                              '': '原片',
                              ..._film.actions,
                            }.entries)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(action.value),
                            selected:
                                _film.id ==
                                (action.key.isEmpty
                                    ? _film.baseId
                                    : '${_film.baseId}_${action.key}'),
                            onSelected: (_) => _select(
                              ForestFilm.byId(
                                action.key.isEmpty
                                    ? _film.baseId
                                    : '${_film.baseId}_${action.key}',
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Divider(color: Colors.white24),
                  ],
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    children: <Widget>[
                      for (final ForestFilmGroup group
                          in ForestFilmGroup.values)
                        ChoiceChip(
                          showCheckmark: false,
                          selected: _group == group,
                          label: Text(group.title),
                          onSelected: (bool value) {
                            if (value)
                              _select(
                                ForestFilm.all.firstWhere(
                                  (ForestFilm f) => f.group == group,
                                ),
                              );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.center,
                    runSpacing: 8,
                    spacing: 8,
                    children: <Widget>[
                      for (final ForestFilm f in films)
                        Semantics(
                          selected: f.id == _film.baseId,
                          button: true,
                          child: Material(
                            color: f.id == _film.baseId
                                ? WgPalette.cream
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _select(f),
                              child: SizedBox(
                                width: 90,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Column(
                                    children: <Widget>[
                                      SizedBox.square(
                                        dimension: 46,
                                        child: f.poster(46),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        f.title,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: f.id == _film.baseId
                                              ? WgPalette.ink
                                              : Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OriginalFilm extends StatefulWidget {
  const _OriginalFilm({
    required this.film,
    this.loadMovie,
    required this.onRetry,
    super.key,
  });
  final ForestFilm film;
  final Future<File> Function(String)? loadMovie;
  final VoidCallback onRetry;
  @override
  State<_OriginalFilm> createState() => _OriginalFilmState();
}

class _OriginalFilmState extends State<_OriginalFilm> {
  Player? _player;
  VideoController? _controller;
  StreamSubscription<String>? _errors;
  bool _failed = false;
  File? _file;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      final File file =
          await (widget.loadMovie?.call(widget.film.id) ??
              ForestMedia.shared.load(widget.film.id, movie: true));
      if (!mounted) return;
      _file = file;
      final Player player = Player();
      _player = player;
      VideoPlaybackGuard.instance.attach(player);
      _errors = player.stream.error.listen((String message) {
        if (mounted && message.isNotEmpty) _fail();
      });
      final VideoController controller = VideoController(player);
      await player.setVolume(0);
      if (!mounted) return;
      await player
          .open(Media(file.uri.toString()), play: false)
          .timeout(const Duration(seconds: 8));
      if (!mounted || _failed) return;
      setState(() => _controller = controller);
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await player.play();
      }
    } catch (_) {
      if (mounted) _fail();
    }
  }

  void _fail() {
    if (_failed) return;
    setState(() => _failed = true);
    final File? file = _file;
    if (file != null) unawaited(_evict(file));
  }

  Future<void> _evict(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // The platform may still have a handle open.
    }
  }

  @override
  void dispose() {
    unawaited(_errors?.cancel());
    final Player? player = _player;
    if (player != null) {
      VideoPlaybackGuard.instance.detach(player);
      unawaited(player.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_failed && _controller != null) {
      return Video(controller: _controller!, fit: BoxFit.contain);
    }
    return ColoredBox(
      color: Colors.black26,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            widget.film.poster(76),
            const SizedBox(height: 12),
            if (_failed)
              FilledButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('加载失败，重试'),
              )
            else
              const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
      ),
    );
  }
}
