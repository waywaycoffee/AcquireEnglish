import 'package:flutter/material.dart';

/// 三星显示。0 星也画三颗空星，避免"整块空白"看起来像加载失败。
class StarRow extends StatelessWidget {
  const StarRow({
    super.key,
    required this.stars,
    this.size = 16,
    this.max = 3,
  });

  final int stars;
  final int max;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List<Widget>.generate(
        max,
        (int i) => Padding(
          padding: EdgeInsets.only(right: size * 0.15),
          child: Icon(
            i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i < stars ? const Color(0xFFFFC53D) : const Color(0xFF4A505E),
          ),
        ),
      ),
    );
  }
}
