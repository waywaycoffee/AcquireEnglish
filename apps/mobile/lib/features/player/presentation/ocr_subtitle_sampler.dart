import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'bilingual_subtitle_helpers.dart';
import 'ffmpeg_runner.dart';
import 'local_ocr_models.dart';

typedef OcrFrameCapturer =
    Future<Uint8List?> Function({
      required Player? player,
      required String? videoPath,
      required int positionMs,
    });

typedef OcrTextRecognizer = Future<List<String>> Function(Uint8List jpegBytes);

/// Samples video frames while playing and OCR-reads the bottom subtitle band.
class OcrSubtitleSampler {
  OcrSubtitleSampler({
    // Faster samples keep hardsub English aligned to the video clock.
    this.interval = const Duration(milliseconds: 350),
    // English hardsubs sit above Chinese — take a taller lower band.
    this.bottomBandRatio = 0.48,
    // Explicit band handed in by the learner (drag-on-screen wizard). When
    // omitted the band stays the historical bottom slice.
    double? bandTopRatio,
    double? bandBottomRatio,
    this.captureFrame,
    this.recognizeText,
  })  : bandTopRatio =
            (bandTopRatio ?? (1 - bottomBandRatio)).clamp(0.0, 0.94),
        bandBottomRatio = (bandBottomRatio ?? 1.0).clamp(0.06, 1.0);

  final Duration interval;
  final double bottomBandRatio;

  /// Vertical slice of the frame that holds the burned-in subtitle, 0 = top.
  final double bandTopRatio;
  final double bandBottomRatio;
  final OcrFrameCapturer? captureFrame;
  final OcrTextRecognizer? recognizeText;

  static const MethodChannel _audioToolsChannel = MethodChannel(
    'com.shadowing.english/audio_tools',
  );

  TextRecognizer? _latinRecognizer;
  TextRecognizer? _chineseRecognizer;
  Timer? _timer;
  bool _busy = false;
  bool _cancelled = false;
  int _pausedSamples = 0;
  Player? _player;
  String? _videoPath;
  bool Function()? _isPlaying;
  int Function()? _positionMs;
  void Function(int positionMs, OcrCueText cue)? _onCue;

  bool get isRunning => _timer != null && !_cancelled;

  Future<void> start({
    required Player? player,
    required String? videoPath,
    required bool Function() isPlaying,
    required int Function() positionMs,
    required void Function(int positionMs, OcrCueText cue) onCue,
  }) async {
    await stop();
    _cancelled = false;
    _pausedSamples = 0;
    _player = player;
    _videoPath = videoPath;
    _isPlaying = isPlaying;
    _positionMs = positionMs;
    _onCue = onCue;
    if (recognizeText == null) {
      // Model assets come from the official ECS pack (not packaged in the APK).
      try {
        await LocalOcrModels.instance.ensureModels();
      } catch (error) {
        debugPrint('ocr: ensureModels failed: $error');
      }
      try {
        _latinRecognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
      } catch (_) {
        _latinRecognizer = null;
      }
      try {
        _chineseRecognizer ??= TextRecognizer(
          script: TextRecognitionScript.chinese,
        );
      } catch (_) {
        _chineseRecognizer = null;
      }
    }
    _timer = Timer.periodic(interval, (_) {
      unawaited(_tick());
    });
    unawaited(_tick());
  }

  Future<void> stop() async {
    _cancelled = true;
    _timer?.cancel();
    _timer = null;
    _busy = false;
  }

  Future<void> dispose() async {
    await stop();
    await _latinRecognizer?.close();
    await _chineseRecognizer?.close();
    _latinRecognizer = null;
    _chineseRecognizer = null;
  }

  Future<void> _tick() async {
    if (_cancelled || _busy) {
      return;
    }
    final bool Function()? playing = _isPlaying;
    final bool isPlayingNow = playing?.call() ?? false;
    // Hardsubs are visible while paused too — sample a few frames so opening
    // a Chinese-only episode still fills English without waiting for Play.
    if (!isPlayingNow) {
      if (_pausedSamples >= 4) {
        return;
      }
      _pausedSamples += 1;
    } else {
      _pausedSamples = 0;
    }
    _busy = true;
    try {
      // Snapshot the video clock at capture time — hardsubs live on the frame.
      final int captureMs = _positionMs?.call() ?? 0;
      final Uint8List? frame = await (captureFrame ?? defaultCaptureFrame)(
        player: _player,
        videoPath: _videoPath,
        positionMs: captureMs,
      );
      if (_cancelled || frame == null || frame.isEmpty) {
        return;
      }
      final Uint8List band = cropBand(frame, bandTopRatio, bandBottomRatio);
      final List<String> blocks = await (recognizeText ?? _recognizeWithMlKit)(
        band,
      );
      if (_cancelled || blocks.isEmpty) {
        return;
      }
      final OcrCueText cue = splitOcrTextBlocks(blocks);
      if (cue.isEmpty) {
        return;
      }
      // Always stamp the cue with the capture clock so slow OCR cannot slide
      // hardsub English onto a later Chinese line.
      _onCue?.call(captureMs, cue);
    } catch (_) {
      // OCR is best-effort; keep playback uninterrupted.
    } finally {
      _busy = false;
    }
  }

  Future<List<String>> _recognizeWithMlKit(Uint8List jpegBytes) async {
    final Directory tmp = await getTemporaryDirectory();
    final File file = File(
      '${tmp.path}${Platform.pathSeparator}ocr_band_'
      '${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    try {
      await file.writeAsBytes(jpegBytes, flush: true);
      final InputImage input = InputImage.fromFilePath(file.path);
      final List<String> blocks = <String>[];
      final Set<String> seen = <String>{};
      // Latin first: burned-in English hardsubs are the preferred EN source.
      for (final TextRecognizer? recognizer in <TextRecognizer?>[
        _latinRecognizer,
        _chineseRecognizer,
      ]) {
        if (recognizer == null) {
          continue;
        }
        final RecognizedText result = await recognizer.processImage(input);
        for (final TextBlock block in result.blocks) {
          for (final TextLine line in block.lines) {
            // Prefer element-level words + gap spacing; line.text often glues
            // hardsub words (`agate`, `andright`).
            final String text = _lineTextWithElementGaps(line).trim();
            if (text.isEmpty || !seen.add(text)) {
              continue;
            }
            blocks.add(text);
          }
        }
        for (final TextBlock block in result.blocks) {
          final String text = block.text.trim();
          if (text.isEmpty || !seen.add(text)) {
            continue;
          }
          blocks.add(text);
        }
      }
      return blocks;
    } finally {
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  /// Prefer live media_kit screenshot; then native frame grab (Android/iOS);
  /// finally FFmpegKit still for MKV and other containers.
  static Future<Uint8List?> defaultCaptureFrame({
    required Player? player,
    required String? videoPath,
    required int positionMs,
  }) async {
    try {
      final Uint8List? shot = await player?.screenshot(format: 'image/jpeg');
      if (shot != null && shot.isNotEmpty) {
        return shot;
      }
    } catch (_) {}
    final String? path = videoPath;
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      return null;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final Object? raw = await _audioToolsChannel.invokeMethod(
          'captureFrameAt',
          <String, Object?>{'sourcePath': path, 'positionMs': positionMs},
        );
        if (raw is Uint8List && raw.isNotEmpty) {
          return raw;
        }
        if (raw is String && raw.isNotEmpty) {
          final File file = File(raw);
          if (file.existsSync()) {
            final Uint8List bytes = await file.readAsBytes();
            file.deleteSync();
            return bytes;
          }
        }
      } catch (_) {}
    }
    return _captureFrameWithFfmpeg(path: path, positionMs: positionMs);
  }

  static Future<Uint8List?> _captureFrameWithFfmpeg({
    required String path,
    required int positionMs,
  }) async {
    if (!await isFfmpegAvailable()) return null;
    try {
      final Directory temp = await Directory.systemTemp.createTemp('ae_frame_');
      final String out =
          '${temp.path}${Platform.pathSeparator}frame_${positionMs}.jpg';
      final FfmpegRunResult result = await runFfmpeg(<String>[
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        '-ss',
        (positionMs / 1000).toStringAsFixed(3),
        '-i',
        path,
        '-frames:v',
        '1',
        '-q:v',
        '3',
        out,
      ]);
      final File file = File(out);
      if (!result.ok || !file.existsSync()) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {}
        return null;
      }
      final Uint8List bytes = await file.readAsBytes();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Join ML Kit word elements using horizontal gaps as space boundaries.
  static String _lineTextWithElementGaps(TextLine line) {
    final List<TextElement> elements = line.elements;
    if (elements.isEmpty) {
      return line.text;
    }
    final StringBuffer buffer = StringBuffer();
    TextElement? previous;
    for (final TextElement element in elements) {
      final String text = element.text.trim();
      if (text.isEmpty) {
        continue;
      }
      if (previous != null) {
        final double gap =
            element.boundingBox.left - previous.boundingBox.right;
        final double charWidth =
            previous.boundingBox.width /
            (previous.text.trim().isEmpty ? 1 : previous.text.trim().length);
        // Hardsubs are spaced; glued glyphs sit nearly edge-to-edge.
        if (gap > charWidth * 0.28) {
          buffer.write(' ');
        }
      }
      buffer.write(text);
      previous = element;
    }
    final String joined = buffer.toString().trim();
    return joined.isEmpty ? line.text : joined;
  }

  /// Crops [topRatio]..[bottomRatio] of a JPEG frame for hard-subtitle OCR.
  static Uint8List cropBand(
    Uint8List jpegBytes,
    double topRatio,
    double bottomRatio,
  ) {
    final img.Image? decoded = img.decodeImage(jpegBytes);
    if (decoded == null) {
      return jpegBytes;
    }
    final double safeTop = topRatio.clamp(0.0, 0.94);
    final double safeBottom = bottomRatio.clamp(safeTop + 0.05, 1.0);
    final int y = (decoded.height * safeTop).round().clamp(0, decoded.height);
    final int height = ((decoded.height * safeBottom).round() - y).clamp(
      1,
      decoded.height - y,
    );
    final img.Image band = img.copyCrop(
      decoded,
      x: 0,
      y: y,
      width: decoded.width,
      height: height,
    );
    return Uint8List.fromList(img.encodeJpg(band, quality: 85));
  }

  /// Crops the lower [ratio] of a JPEG frame for hard-subtitle OCR.
  static Uint8List cropBottomBand(Uint8List jpegBytes, double ratio) {
    final img.Image? decoded = img.decodeImage(jpegBytes);
    if (decoded == null) {
      return jpegBytes;
    }
    final double safeRatio = ratio.clamp(0.15, 0.65);
    final int bandHeight = (decoded.height * safeRatio).round().clamp(
      1,
      decoded.height,
    );
    final int y = decoded.height - bandHeight;
    final img.Image band = img.copyCrop(
      decoded,
      x: 0,
      y: y,
      width: decoded.width,
      height: bandHeight,
    );
    return Uint8List.fromList(img.encodeJpg(band, quality: 85));
  }

}
