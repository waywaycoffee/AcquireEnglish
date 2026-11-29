// Harmony-only stub of the pdfrx API used by K12 textbook study.
// The PDF viewer is not available on OHOS yet; the screen shows the error banner.
import 'package:flutter/widgets.dart';

class PdfDocumentRef {
  const PdfDocumentRef();
}

class PdfPageRawText {
  const PdfPageRawText(this.fullText);
  final String fullText;
}

class PdfPage {
  Future<PdfPageRawText?> loadText() async => null;
}

class PdfDocument {
  static Future<PdfDocument> openUri(Uri uri) =>
      Future<PdfDocument>.error(UnsupportedError('PDF 预览暂未支持鸿蒙'));
  List<PdfPage> get pages => const <PdfPage>[];
  Future<void> dispose() async {}
}

class PdfViewerController {
  int? get pageNumber => null;
}

class PdfViewerParams {
  const PdfViewerParams({
    this.backgroundColor,
    this.onPageChanged,
    this.loadingBannerBuilder,
    this.errorBannerBuilder,
  });
  final Color? backgroundColor;
  final void Function(int? pageNumber)? onPageChanged;
  final Widget Function(BuildContext, int, int?)? loadingBannerBuilder;
  final Widget Function(
    BuildContext,
    Object,
    StackTrace?,
    PdfDocumentRef,
  )? errorBannerBuilder;
}

class PdfViewer extends StatelessWidget {
  const PdfViewer.uri(
    this.uri, {
    super.key,
    this.controller,
    this.params = const PdfViewerParams(),
  });
  final Uri uri;
  final PdfViewerController? controller;
  final PdfViewerParams params;

  @override
  Widget build(BuildContext context) {
    final builder = params.errorBannerBuilder;
    final Object error = UnsupportedError('PDF 预览暂未支持鸿蒙');
    return builder != null
        ? builder(context, error, null, const PdfDocumentRef())
        : const SizedBox.shrink();
  }
}
