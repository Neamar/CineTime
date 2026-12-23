import 'package:flutter/material.dart';

/// Overlays a small star on the top right corner of [child], without changing its size.
class SpecialMarker extends StatelessWidget {
  const SpecialMarker({super.key, required this.child, this.isDimmed = false});

  final Widget child;
  final bool isDimmed;

  static const symbol = '✦';
  static const color = Color(0xFF7F77DD);

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,   // The star overflows [child]
      children: <Widget>[
        child,
        Positioned(
          top: -6,
          right: -5,
          child: Text(
            symbol,
            style: TextStyle(fontSize: 9, color: isDimmed ? color.withValues(alpha: 0.38) : color),
          ),
        ),
      ],
    );
  }
}
