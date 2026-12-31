import 'package:flutter/material.dart';

/// YouTube-style share glyph: a rounded reply arrow mirrored to point forward.
class ShareArrowIcon extends StatelessWidget {
  const ShareArrowIcon({
    super.key,
    this.size = 24,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Transform.flip(
      flipX: true,
      child: Icon(
        Icons.reply_rounded,
        size: size,
        color: color,
      ),
    );
  }
}
