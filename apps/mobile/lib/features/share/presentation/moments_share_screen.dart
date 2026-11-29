import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../authentication/data/wechat_share_helper.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

enum MomentsShareKind {
  growth,
  review,
  dubbing,
  checkin;

  static MomentsShareKind fromQuery(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'review':
        return MomentsShareKind.review;
      case 'dubbing':
      case 'dub':
        return MomentsShareKind.dubbing;
      case 'checkin':
      case 'study':
        return MomentsShareKind.checkin;
      default:
        return MomentsShareKind.growth;
    }
  }

  String get badgeLabel {
    switch (this) {
      case MomentsShareKind.growth:
        return '成长打卡';
      case MomentsShareKind.review:
        return '复习打卡';
      case MomentsShareKind.dubbing:
        return '配音打卡';
      case MomentsShareKind.checkin:
        return '学习打卡';
    }
  }

  String get footerTag {
    switch (this) {
      case MomentsShareKind.growth:
        return '#爱快英语 · 成长分享';
      case MomentsShareKind.review:
        return '#爱快英语 · 复习分享';
      case MomentsShareKind.dubbing:
        return '#爱快英语 · 配音分享';
      case MomentsShareKind.checkin:
        return '#爱快英语 · 打卡分享';
    }
  }
}

/// 朋友圈学习结果海报（exports/moments-share）。
class MomentsShareScreen extends StatefulWidget {
  const MomentsShareScreen({
    super.key,
    this.kind = MomentsShareKind.growth,
    this.title,
    this.subtitle,
    this.score,
    this.detail,
  });

  static const String route = '/share/moments';

  final MomentsShareKind kind;
  final String? title;
  final String? subtitle;
  final int? score;
  final String? detail;

  @override
  State<MomentsShareScreen> createState() => _MomentsShareScreenState();
}

class _MomentsShareScreenState extends State<MomentsShareScreen> {
  final GlobalKey _posterKey = GlobalKey();
  bool _busy = false;

  String get _title =>
      (widget.title ?? '').trim().isEmpty ? _defaultTitle : widget.title!.trim();

  String get _subtitle => (widget.subtitle ?? '').trim().isEmpty
      ? _defaultSubtitle
      : widget.subtitle!.trim();

  String get _detail =>
      (widget.detail ?? '').trim().isEmpty ? _defaultDetail : widget.detail!.trim();

  int get _score => widget.score ?? _defaultScore;

  String get _defaultTitle {
    switch (widget.kind) {
      case MomentsShareKind.growth:
        return '今日成长';
      case MomentsShareKind.review:
        return '今日复习';
      case MomentsShareKind.dubbing:
        return '今日配音';
      case MomentsShareKind.checkin:
        return '今日打卡';
    }
  }

  String get _defaultSubtitle {
    switch (widget.kind) {
      case MomentsShareKind.growth:
        return '坚持投入 · 勋章慢慢点亮';
      case MomentsShareKind.review:
        return '先回忆，再核对 · 把学过的真正记住';
      case MomentsShareKind.dubbing:
        return '完成 1 段跟读配音 · 节奏 / 清晰度双评';
      case MomentsShareKind.checkin:
        return '完成今日学习任务 · 和同伴一起坚持';
    }
  }

  String get _defaultDetail {
    switch (widget.kind) {
      case MomentsShareKind.growth:
        return '成长轨迹已更新';
      case MomentsShareKind.review:
        return '到期卡片已巩固';
      case MomentsShareKind.dubbing:
        return 'Friends · 配音片段';
      case MomentsShareKind.checkin:
        return '学习打卡成功';
    }
  }

  int get _defaultScore {
    switch (widget.kind) {
      case MomentsShareKind.dubbing:
        return 92;
      case MomentsShareKind.review:
        return 18;
      case MomentsShareKind.checkin:
        return 1;
      case MomentsShareKind.growth:
        return 7;
    }
  }

  String get _scoreCaption {
    switch (widget.kind) {
      case MomentsShareKind.growth:
        return '连续天数';
      case MomentsShareKind.review:
        return '今日复习';
      case MomentsShareKind.dubbing:
        return '配音得分';
      case MomentsShareKind.checkin:
        return '打卡次数';
    }
  }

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
      final WechatShareOutcome outcome =
          await WechatShareHelper.shareImageFile(
        filePath: file.path,
        title: '爱快英语 · ${widget.kind.badgeLabel}',
        description: _title,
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
          text: '$_title · 爱快英语',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color canvas = AppDesignTokens.softWhite;
    final Color card = AppDesignTokens.appWhite;
    final Color primary = AppDesignTokens.textPrimary;
    final Color secondary = AppDesignTokens.textSecondary;
    const Color lime = Color(0xFF8CFF00);

    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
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
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1015),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: lime,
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
                          widget.kind.badgeLabel,
                          style: TextStyle(
                            color: lime.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      height: 140,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            Color(0xFF1A2740),
                            Color(0xFF0E1624),
                            Color(0xFF243018),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(16),
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        _detail,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          width: 88,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF151C28),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            children: <Widget>[
                              Text(
                                '$_score',
                                style: const TextStyle(
                                  color: lime,
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  height: 1,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _scoreCaption,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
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
                                _title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _subtitle,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: <Widget>[
                                  _PosterPill(label: widget.kind.badgeLabel),
                                  const _PosterPill(label: '爱快英语'),
                                  const _PosterPill(label: '一起学'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151C28),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: <Widget>[
                          _FakeQr(label: 'Android 下载'),
                          const SizedBox(width: 10),
                          _FakeQr(label: 'iOS 下载'),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Text(
                                  '扫码一起学',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '好友经你的码下载，你得积分',
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.65),
                                    fontSize: 11,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Text(
                          widget.kind.footerTag,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 11,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'acquireenglish.app',
                          style: TextStyle(
                            color: const Color(0xFF4A90E2)
                                .withValues(alpha: 0.9),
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
          // keep card color referenced for light theme contrast checks
          Opacity(opacity: 0, child: ColoredBox(color: card, child: const SizedBox.shrink())),
        ],
      ),
    );
  }
}

class _PosterPill extends StatelessWidget {
  const _PosterPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1E2A3A),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFF7EB6FF),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _FakeQr extends StatelessWidget {
  const _FakeQr({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: CustomPaint(painter: _QrPainter()),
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

class _QrPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = Colors.black;
    const int n = 7;
    final double cell = size.width / n;
    for (int y = 0; y < n; y++) {
      for (int x = 0; x < n; x++) {
        if ((x + y) % 2 == 0 || (x == 0 || y == 0 || x == n - 1 || y == n - 1)) {
          if (x == 1 && y == 1) continue;
          canvas.drawRect(
            Rect.fromLTWH(x * cell + 1, y * cell + 1, cell - 2, cell - 2),
            p,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
