import 'package:flutter/material.dart';

import '../core/theme/colors.dart';
import '../core/utils/ring_buffer.dart';

/// Line + area chart drawn with a CustomPainter that repaints only when [data] changes.
/// Missing samples (NaN) break the line. No chart libraries (spec §4).
class LiveLineChart extends StatelessWidget {
  const LiveLineChart({
    super.key,
    required this.data,
    required this.color,
    this.min = 0,
    this.max,
    this.height = 32,
    this.gridLines = 2,
  });

  final RingBuffer data;
  final Color color;
  final double min;
  final double? max; // null = auto from data
  final double height;
  final int gridLines;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _LinePainter(data, color, min, max, gridLines)),
    ),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.data, this.color, this.min, this.max, this.gridLines) : super(repaint: data);

  final RingBuffer data;
  final Color color;
  final double min;
  final double? max;
  final int gridLines;

  final _grid = Paint()
    ..color = TxColors.border
    ..strokeWidth = 1;
  late final _line = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeJoin = StrokeJoin.round;
  late final _fill = Paint()..color = color.withValues(alpha: 0.15);
  final _path = Path();
  final _area = Path();

  @override
  void paint(Canvas canvas, Size size) {
    for (var g = 1; g <= gridLines; g++) {
      final y = size.height * g / (gridLines + 1);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), _grid);
    }
    final n = data.length;
    if (n < 2) return;
    var hi = max;
    if (hi == null) {
      hi = min + 1;
      for (var i = 0; i < n; i++) {
        final v = data[i];
        if (!v.isNaN && v > hi!) hi = v;
      }
      hi = hi! * 1.1;
    }
    final range = (hi - min).abs() < 1e-9 ? 1.0 : hi - min;
    final step = size.width / (data.capacity - 1);
    final x0 = (data.capacity - n) * step;
    _path.reset();
    _area.reset();
    var open = false;
    double lastX = 0, firstX = 0;
    for (var i = 0; i < n; i++) {
      final v = data[i];
      final x = x0 + i * step;
      if (v.isNaN) {
        if (open) _closeArea(size, lastX, firstX);
        open = false;
        continue;
      }
      final y = size.height - (size.height * ((v - min) / range).clamp(0.0, 1.0));
      if (!open) {
        _path.moveTo(x, y);
        _area.moveTo(x, size.height);
        _area.lineTo(x, y);
        firstX = x;
        open = true;
      } else {
        _path.lineTo(x, y);
        _area.lineTo(x, y);
      }
      lastX = x;
    }
    if (open) _closeArea(size, lastX, firstX);
    canvas.drawPath(_area, _fill);
    canvas.drawPath(_path, _line);
  }

  void _closeArea(Size size, double lastX, double firstX) {
    _area.lineTo(lastX, size.height);
    _area.lineTo(firstX, size.height);
    _area.close();
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.data != data || old.color != color || old.max != max;
}
