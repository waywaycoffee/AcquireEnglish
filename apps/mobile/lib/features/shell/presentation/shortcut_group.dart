import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

class DoorShortcut {
  const DoorShortcut(this.icon, this.label, String path)
    : route = path,
      onTap = null;
  const DoorShortcut.action(this.icon, this.label, VoidCallback action)
    : route = null,
      onTap = action;

  final IconData icon;
  final String label;
  final String? route;
  final VoidCallback? onTap;
}

/// Let the labels wrap and grow at large font sizes, without horizontal scrolling.
class ShortcutGroup extends StatelessWidget {
  const ShortcutGroup({required this.items, this.title, super.key});

  final List<DoorShortcut> items;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final Color ink = AppDesignTokens.textPrimary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 8),
            child: Text(
              title!,
              style: TextStyle(
                color: ink,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        Material(
          color: AppDesignTokens.appWhite,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: AppDesignTokens.borderGray),
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final double unit =
                  MediaQuery.textScalerOf(context).scale(13) * 5.3;
              final int columns =
                  box.maxWidth >= 720 && items.length > 4 && unit <= 90
                  ? 8
                  : box.maxWidth < unit * 4
                  ? 2
                  : 4;
              return Wrap(
                children: <Widget>[
                  for (final DoorShortcut item in items)
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: Semantics(
                        button: true,
                        child: InkWell(
                          onTap: item.onTap ?? () => context.push(item.route!),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 2,
                            ),
                            child: Column(
                              children: <Widget>[
                                Icon(
                                  item.icon,
                                  size: 23,
                                  color: AppDesignTokens.navAccent,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
