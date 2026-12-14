import 'package:flutter/material.dart';

import '../core/theme/colors.dart';

/// Hero-card texture: 1 px phosphor lines every 3 px at 3% opacity. Painted once (static), behind
/// [child], inside a RepaintBoundary so it never repaints with live content.
class Scanlines extends StatelessWidget {
  const Scanlines({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Stack(
      children: [
        const Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: _ScanlinePainter())),
        ),
        child,
      ],
    );
  }
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = TxColors.primary.withValues(alpha: 0.03);
    for (double y = 0; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(_ScanlinePainter old) => false;
}
