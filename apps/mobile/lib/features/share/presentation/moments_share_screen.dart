import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../authentication/data/wechat_share_helper.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Poster variants matching `design/exports/moments-share`.
enum MomentsShareKind {
  /// 视频精听 / 今日学习报告
  listening,
  /// 阅读打卡
  reading,
  /// 配音打卡
  dubbing,
  /// 复习打卡（沿用双栏学会统计）
  review,
  /// 成长打卡（沿用双栏学会统计）
  growth;

  static MomentsShareKind fromQuery(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'reading':
      case 'read':
        return MomentsShareKind.reading;
      case 'dubbing':
      case 'dub':
        return MomentsShareKind.dubbing;
      case 'review':
        return MomentsShareKind.review;
      case 'growth':
        return MomentsShareKind.growth;
      case 'listening':
      case 'video':
      case 'checkin':
      case 'study':
      default:
        return MomentsShareKind.listening;
    }
  }

  String get badgeLabel => switch (this) {
        MomentsShareKind.listening => '今日打卡',
        MomentsShareKind.reading => '阅读打卡',
        MomentsShareKind.dubbing => '配音打卡',
        MomentsShareKind.review => '复习打卡',
        MomentsShareKind.growth => '成长打卡',
      };

  String get footerTag => switch (this) {
        MomentsShareKind.listening => '#爱快英语 · 今日学习报告',
        MomentsShareKind.reading => '#爱快英语 · 今日学习报告',
        MomentsShareKind.dubbing => '#爱快英语 · 配音分享',
        MomentsShareKind.review => '#爱快英语 · 复习分享',
        MomentsShareKind.growth => '#爱快英语 · 成长分享',
      };

  bool get isDubbing => this == MomentsShareKind.dubbing;
}

/// 朋友圈学习结果海报（暗色 + 荧光绿 / 天蓝）。
class MomentsShareScreen extends StatefulWidget {
  const MomentsShareScreen({
    super.key,
    this.kind = MomentsShareKind.listening,
    this.title,
    this.subtitle,
    this.detail,
    this.heroTitle,
    this.heroSubtitle,
    this.coverUrl,
    this.score,
    this.words,
    this.phrases,
    this.rhythmGrade,
    this.clarityGrade,
    this.durationLabel,
  });

  static const String route = '/share/moments';
  static const String androidDownloadUrl =
      'https://acquireenglish.app/download/android';
  static const String iosDownloadUrl =
      'https://acquireenglish.app/download/ios';

  final MomentsShareKind kind;
  final String? title;
  final String? subtitle;
  final String? detail;
  final String? heroTitle;
  final String? heroSubtitle;
  final String? coverUrl;
  final int? score;
  final int? words;
  final int? phrases;
  final String? rhythmGrade;
  final String? clarityGrade;
  final String? durationLabel;

  @override
  State<MomentsShareScreen> createState() => _MomentsShareScreenState();
}

class _MomentsShareScreenState extends State<MomentsShareScreen> {
  final GlobalKey _posterKey = GlobalKey();
  bool _busy = false;

  static const Color _posterBg = Color(0xFF0B0D10);
  static const Color _card = Color(0xFF171A20);
  static const Color _lime = Color(0xFF8CFF00);
  static const Color _sky = Color(0xFF40C4FF);

  String get _heroTitle {
    final String? raw = widget.heroTitle?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    final String? detail = widget.detail?.trim();
    if (detail != null && detail.isNotEmpty) return detail;
    return switch (widget.kind) {
      MomentsShareKind.listening => 'Friends · S01E03 口语精听',
      MomentsShareKind.reading => 'The Little Prince · Ch.4',
      MomentsShareKind.dubbing => 'Friends · S01E03 配音片段',
      MomentsShareKind.review => '今日复习巩固',
      MomentsShareKind.growth => '今日成长轨迹',
    };
  }

  String get _heroSubtitle {
    final String? raw = widget.heroSubtitle?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return switch (widget.kind) {
      MomentsShareKind.listening => '学完一集 · 可理解输入',
      MomentsShareKind.reading => '今日阅读完成 · 可理解输入',
      MomentsShareKind.dubbing =>
        (widget.durationLabel?.trim().isNotEmpty ?? false)
            ? '${widget.durationLabel} · 人声分离伴奏'
            : '01:12-03:48 · 人声分离伴奏',
      MomentsShareKind.review => '先回忆，再核对',
      MomentsShareKind.growth => '投入与收获已更新',
    };
  }

  String get _sectionTitle => switch (widget.kind) {
        MomentsShareKind.listening => '今日学会',
        MomentsShareKind.reading => '今日阅读',
        MomentsShareKind.dubbing => '今日配音',
        MomentsShareKind.review => '今日复习',
        MomentsShareKind.growth => '今日成长',
      };

  String get _sectionSubtitle {
    final String? raw = widget.subtitle?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return switch (widget.kind) {
      MomentsShareKind.listening => '用真实视频把英语装进脑子',
      MomentsShareKind.reading => '读完今天计划 · 不是整本书',
      MomentsShareKind.dubbing => '完成 1 段跟读配音 · 节奏 / 清晰度双评',
      MomentsShareKind.review => '把学过的真正记住',
      MomentsShareKind.growth => '看投入与收获，水平另算',
    };
  }

  int get _words => widget.words ?? switch (widget.kind) {
        MomentsShareKind.listening => 36,
        MomentsShareKind.reading => 28,
        MomentsShareKind.review => 18,
        MomentsShareKind.growth => 12,
        MomentsShareKind.dubbing => 0,
      };

  int get _phrases => widget.phrases ?? switch (widget.kind) {
        MomentsShareKind.listening => 12,
        MomentsShareKind.reading => 9,
        MomentsShareKind.review => 6,
        MomentsShareKind.growth => 4,
        MomentsShareKind.dubbing => 0,
      };

  int get _score => widget.score ?? 92;

  String get _rhythm =>
      (widget.rhythmGrade?.trim().isNotEmpty ?? false)
          ? widget.rhythmGrade!.trim()
          : 'A';

  String get _clarity =>
      (widget.clarityGrade?.trim().isNotEmpty ?? false)
          ? widget.clarityGrade!.trim()
          : 'A-';

  String get _duration =>
      (widget.durationLabel?.trim().isNotEmpty ?? false)
          ? widget.durationLabel!.trim()
          : '2:36';

  String get _qrHeadline =>
      widget.kind.isDubbing ? '扫码一起配' : '扫码一起学';

  String get _qrBody => widget.kind.isDubbing
      ? '好友经你的码下载 / 你得积分 · 送 Pro 一周'
      : '安卓 / iOS 同账号同步 | 今日进度自动记账';

  Future<File?> _capturePoster() async {
    final BuildContext? ctx = _posterKey.currentContext;
    if (ctx == null) return null;
    final RenderObject? ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary) return null;
    final ui.Image image = await ro.toImage(pixelRatio: 3);
    final ByteData? bytes =
        await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return null;
    final Directory dir = await getTemporaryDirectory();
    final File file = File(
      '${dir.path}/moments_share_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes.buffer.asUint8List());
    return file;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final File? file = await _capturePoster();
      if (file == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('海报生成失败，请稍后重试')),
          );
        }
        return;
      }
      final WechatShareOutcome outcome = await WechatShareHelper.shareImageFile(
        filePath: file.path,
        title: '爱快英语 · ${widget.kind.badgeLabel}',
        description: _sectionTitle,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            outcome.success
                ? (outcome.errorMessage ?? '已打开分享')
                : (outcome.errorMessage ?? '分享失败，请稍后重试'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _systemShare() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final File? file = await _capturePoster();
      if (file == null) return;
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          text: '$_sectionTitle · 爱快英语',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color canvas = AppDesignTokens.softWhite;
    final Color primary = AppDesignTokens.textPrimary;
    final Color secondary = AppDesignTokens.textSecondary;

    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: canvas,
        foregroundColor: primary,
        title: const Text('分享到朋友圈'),
        actions: <Widget>[
          TextButton(
            onPressed: _busy ? null : _systemShare,
            child: Text('系统分享', style: TextStyle(color: secondary)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: <Widget>[
          Center(
            child: RepaintBoundary(
              key: _posterKey,
              child: Container(
                width: 340,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                decoration: BoxDecoration(
                  color: _posterBg,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _PosterHeader(badge: widget.kind.badgeLabel),
                    const SizedBox(height: 14),
                    _HeroCard(
                      coverUrl: widget.coverUrl,
                      title: _heroTitle,
                      subtitle: _heroSubtitle,
                      kind: widget.kind,
                    ),
                    const SizedBox(height: 16),
                    if (widget.kind.isDubbing)
                      _DubbingBody(
                        score: _score,
                        title: _sectionTitle,
                        subtitle: _sectionSubtitle,
                        rhythm: _rhythm,
                        clarity: _clarity,
                        duration: _duration,
                      )
                    else
                      _LearnStatsBody(
                        title: _sectionTitle,
                        subtitle: _sectionSubtitle,
                        words: _words,
                        phrases: _phrases,
                      ),
                    const SizedBox(height: 14),
                    _QrFooter(
                      headline: _qrHeadline,
                      body: _qrBody,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            widget.kind.footerTag,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.45),
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const Text(
                          'acquireenglish.app',
                          style: TextStyle(
                            color: _sky,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _share,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wechat),
            label: Text(_busy ? '生成中…' : '分享到朋友圈'),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: const Color(0xFF102000),
              minimumSize: const Size.fromHeight(52),
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '未安装微信时将使用系统分享。海报保存在本机临时目录。',
            textAlign: TextAlign.center,
            style: TextStyle(color: secondary, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _PosterHeader extends StatelessWidget {
  const _PosterHeader({required this.badge});

  final String badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: Color(0xFF8CFF00),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        const Text(
          '爱快英语',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        const Spacer(),
        Text(
          badge,
          style: TextStyle(
            color: const Color(0xFF8CFF00).withValues(alpha: 0.9),
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.coverUrl,
    required this.title,
    required this.subtitle,
    required this.kind,
  });

  final String? coverUrl;
  final String title;
  final String subtitle;
  final MomentsShareKind kind;

  List<Color> get _fallbackColors => switch (kind) {
        MomentsShareKind.reading => const <Color>[
            Color(0xFF2A3340),
            Color(0xFF151A22),
            Color(0xFF1E2A20),
          ],
        MomentsShareKind.dubbing => const <Color>[
            Color(0xFF1A2740),
            Color(0xFF0E1624),
            Color(0xFF182430),
          ],
        _ => const <Color>[
            Color(0xFF243018),
            Color(0xFF0E1624),
            Color(0xFF1A2740),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final String? url = coverUrl?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 168,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (url != null && url.isNotEmpty)
              Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _fallbackColors,
                    ),
                  ),
                ),
              )
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _fallbackColors,
                  ),
                ),
                child: Align(
                  alignment: Alignment.center,
                  child: Icon(
                    kind == MomentsShareKind.reading
                        ? Icons.menu_book_rounded
                        : kind == MomentsShareKind.dubbing
                            ? Icons.mic_rounded
                            : Icons.movie_filter_rounded,
                    size: 48,
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Colors.transparent,
                    Color(0xCC0B0D10),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LearnStatsBody extends StatelessWidget {
  const _LearnStatsBody({
    required this.title,
    required this.subtitle,
    required this.words,
    required this.phrases,
  });

  final String title;
  final String subtitle;
  final int words;
  final int phrases;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 12,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: _StatCard(
                value: '$words',
                label: '学会 单词',
                valueColor: const Color(0xFF8CFF00),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatCard(
                value: '$phrases',
                label: '学会 词组',
                valueColor: const Color(0xFF40C4FF),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.value,
    required this.label,
    required this.valueColor,
  });

  final String value;
  final String label;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF171A20),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 34,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DubbingBody extends StatelessWidget {
  const _DubbingBody({
    required this.score,
    required this.title,
    required this.subtitle,
    required this.rhythm,
    required this.clarity,
    required this.duration,
  });

  final int score;
  final String title;
  final String subtitle;
  final String rhythm;
  final String clarity;
  final String duration;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 92,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF171A20),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: <Widget>[
              Text(
                '$score',
                style: const TextStyle(
                  color: Color(0xFF8CFF00),
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '配音得分',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.68),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  _GradePill(label: '节奏', value: rhythm),
                  _GradePill(label: '清晰', value: clarity),
                  _GradePill(label: '时长', value: duration, muted: true),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GradePill extends StatelessWidget {
  const _GradePill({
    required this.label,
    required this.value,
    this.muted = false,
  });

  final String label;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: muted ? const Color(0xFF1E2430) : const Color(0xFF16324A),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          color: muted
              ? const Color(0xFF40C4FF).withValues(alpha: 0.9)
              : const Color(0xFF7EC8FF),
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _QrFooter extends StatelessWidget {
  const _QrFooter({required this.headline, required this.body});

  final String headline;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF171A20),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          const _PosterQr(
            data: MomentsShareScreen.androidDownloadUrl,
            label: 'Android 下载',
          ),
          const SizedBox(width: 10),
          const _PosterQr(
            data: MomentsShareScreen.iosDownloadUrl,
            label: 'iOS 下载',
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  headline,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterQr extends StatelessWidget {
  const _PosterQr({required this.data, required this.label});

  final String data;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          width: 54,
          height: 54,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: QrImageView(
            data: data,
            version: QrVersions.auto,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: Colors.black,
            ),
            dataModuleStyle: const QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: Colors.black,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55),
            fontSize: 9,
          ),
        ),
      ],
    );
  }
}
