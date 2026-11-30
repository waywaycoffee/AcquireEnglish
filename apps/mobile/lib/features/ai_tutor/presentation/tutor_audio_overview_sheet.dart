import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../../constants/endpoints.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

Future<void> showTutorAudioOverviewSheet({
  required BuildContext context,
  required WidgetRef ref,
  required String passage,
  String materialId = '',
  String title = '',
  String sessionId = '',
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (BuildContext ctx) => _TutorAudioOverviewBody(
      passage: passage,
      materialId: materialId,
      title: title,
      sessionId: sessionId,
    ),
  );
}

class _TutorAudioOverviewBody extends ConsumerStatefulWidget {
  const _TutorAudioOverviewBody({
    required this.passage,
    this.materialId = '',
    this.title = '',
    this.sessionId = '',
  });

  final String passage;
  final String materialId;
  final String title;
  final String sessionId;

  @override
  ConsumerState<_TutorAudioOverviewBody> createState() =>
      _TutorAudioOverviewBodyState();
}

class _TutorAudioOverviewBodyState extends ConsumerState<_TutorAudioOverviewBody> {
  bool _loading = true;
  String _outline = '';
  String _audioUrl = '';
  String? _error;
  Player? _player;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  @override
  void dispose() {
    unawaited(_player?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  LearnLoopClient _client() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Map<String, dynamic> res = await _client().fetchTutorAudioOverview(
        passage: widget.passage,
        materialId: widget.materialId,
        title: widget.title.isNotEmpty ? widget.title : '听概要',
        sessionId: widget.sessionId,
      );
      final Map<String, dynamic> overview = Map<String, dynamic>.from(
        (res['overview'] as Map?) ?? const <String, dynamic>{},
      );
      if (!mounted) return;
      setState(() {
        _outline = '${overview['outline'] ?? ''}'.trim();
        _audioUrl = '${res['audio_url'] ?? overview['audio_url'] ?? ''}'.trim();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '概要暂不可用，请确认已登录且 ECS 已配置 DeepTutor';
      });
    }
  }

  String? _resolveUrl(String raw) {
    final String u = raw.trim();
    if (u.isEmpty) return null;
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    if (u.startsWith('/')) {
      final String base = Endpoints.normalizeBaseUrl(Endpoints.baseUrl);
      return base.endsWith('/')
          ? '${base.substring(0, base.length - 1)}$u'
          : '$base$u';
    }
    return u;
  }

  Future<void> _togglePlay() async {
    final String? url = _resolveUrl(_audioUrl);
    if (url == null) return;
    if (_playing) {
      await _player?.pause();
      setState(() => _playing = false);
      return;
    }
    _player ??= Player();
    await _player!.open(Media(url), play: true);
    setState(() => _playing = true);
    _player!.stream.completed.listen((bool done) {
      if (done && mounted) setState(() => _playing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final double padBottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 16, 18, 12 + padBottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '听概要',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Text(_error!, style: TextStyle(color: AppDesignTokens.textSecondary))
          else ...<Widget>[
            if (_audioUrl.isNotEmpty)
              FilledButton.icon(
                onPressed: _togglePlay,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                ),
                icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(_playing ? '暂停' : '播放语音概要'),
              )
            else
              Text(
                '语音合成暂不可用，仍可阅读文字概要。',
                style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
              ),
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppDesignTokens.softWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: SingleChildScrollView(
                child: Text(
                  _outline.isEmpty ? '（无概要文本）' : _outline,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    height: 1.45,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}