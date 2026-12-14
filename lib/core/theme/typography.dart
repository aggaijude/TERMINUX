import 'package:flutter/painting.dart';

import 'colors.dart';

/// Type scale from the design system. All telemetry uses JetBrains Mono with tabular figures.
/// Body text is meant to be Inter; until Inter is bundled it uses the platform sans-serif.
abstract final class TxText {
  static const mono = 'JetBrainsMono';
  static const _tab = [FontFeature.tabularFigures()];

  static TextStyle _m(double size, double height, FontWeight w, double ls) => TextStyle(
    fontFamily: mono,
    fontSize: size,
    height: height / size,
    fontWeight: w,
    letterSpacing: ls,
    color: TxColors.text,
    fontFeatures: _tab,
  );

  static final displayLg = _m(36, 42, FontWeight.w700, -0.5);
  static final displayMobile = _m(28, 34, FontWeight.w700, -0.25);
  static final monoStat = _m(26, 30, FontWeight.w700, -0.25);
  static final headlineLg = _m(22, 28, FontWeight.w700, -0.25);
  static final headlineMd = _m(18, 24, FontWeight.w600, 0);
  static final titleMd = _m(14, 20, FontWeight.w600, 0);
  static final titleSm = _m(12, 16, FontWeight.w600, 0.2);
  static final labelLg = _m(12, 16, FontWeight.w500, 0.2);
  static final labelMd = _m(11, 14, FontWeight.w500, 0.3);
  static final labelSm = _m(10, 12, FontWeight.w500, 0.4);

  static const bodyMd = TextStyle(fontSize: 13, height: 20 / 13, color: TxColors.text);
  static const bodySm = TextStyle(fontSize: 12, height: 18 / 12, color: TxColors.textMuted);
}
