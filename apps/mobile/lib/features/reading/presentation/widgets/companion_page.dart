import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import 'tap_page_image.dart';

/// Reader metadata stays on device, separate from the conversation sent to ASR.
class CompanionPage {
  const CompanionPage({
    required this.title,
    required this.number,
    required this.total,
    this.imageUrl = '',
  });
  final String title;
  final int number;
  final int total;
  final String imageUrl;

  bool get hasPicture {
    final url = Uri.tryParse(imageUrl);
    return url != null &&
        url.host.isNotEmpty &&
        (url.scheme == 'https' || url.scheme == 'http');
  }
}

class CompanionPagePreview extends StatelessWidget {
  const CompanionPagePreview({
    super.key,
    this.page,
    required this.text,
    required this.onOpen,
  });
  final CompanionPage? page;
  final String text;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final picture = page?.hasPicture == true;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: '打开原文',
      child: GestureDetector(
        onTap: onOpen,
        child: Transform.rotate(
          angle: .045,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dark && !picture ? const Color(0xff243d45) : Colors.white,
              borderRadius: BorderRadius.circular(15),
              boxShadow: const [
                BoxShadow(
                  offset: Offset(0, 8),
                  blurRadius: 15,
                  color: Color(0x231e6960),
                ),
                BoxShadow(offset: Offset(0, 4), color: Color(0xffd4e3d9)),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: EdgeInsets.all(picture ? 7 : 14),
                  child: picture
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: TapPageImage(
                            url: page!.imageUrl,
                            fit: BoxFit.contain,
                            backgroundColor: Colors.white,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.auto_stories_rounded,
                              size: 21,
                              color: dark
                                  ? const Color(0xff8be3d0)
                                  : const Color(0xff0c7c70),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: ClipRect(
                                child: Text(
                                  text,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 15,
                                    height: 1.38,
                                    color: dark
                                        ? Colors.white
                                        : const Color(0xff223c40),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
                const Positioned(
                  top: -5,
                  right: 12,
                  child: Icon(
                    Icons.bookmark_rounded,
                    color: Color(0xffffb647),
                    size: 26,
                    shadows: [Shadow(color: Color(0x19000000), blurRadius: 4)],
                  ),
                ),
                Positioned(
                  bottom: 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xffe1f6f0),
                    ),
                    child: const Icon(
                      Icons.open_in_full_rounded,
                      size: 15,
                      color: Color(0xff146b62),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showCompanionPage(
  BuildContext context, {
  required String source,
  required String text,
  CompanionPage? page,
}) {
  final bool picture = page?.hasPicture == true;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (sheet) {
      final double height = MediaQuery.sizeOf(sheet).height;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * (picture ? .92 : .8)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 22, right: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        source,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭原文',
                      onPressed: () => Navigator.pop(sheet),
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (picture) ...[
                        SizedBox(
                          height: height * .68,
                          child: InteractiveViewer(
                            maxScale: 4,
                            child: TapPageImage(
                              url: page!.imageUrl,
                              fit: BoxFit.contain,
                              backgroundColor: AppDesignTokens.appWhite,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      SelectableText(
                        text,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.55,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
