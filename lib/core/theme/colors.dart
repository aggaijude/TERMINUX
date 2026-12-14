import 'package:flutter/painting.dart';

/// Design tokens from design/stitch/terminux_design_system.md.
abstract final class TxColors {
  static const bg = Color(0xFF0A0E0C);
  static const surface = Color(0xFF111714);
  static const elevated = Color(0xFF18201C);
  static const surfaceTint = Color(0xFF14221B);
  static const border = Color(0xFF1F2A24);
  static const borderSubtle = Color(0xFF16201B);

  static const primary = Color(0xFF39FF88); // CPU / system
  static const onPrimary = Color(0xFF00210B);
  static const primaryDim = Color(0xFF2BA862);
  static const ram = Color(0xFF22D3EE); // memory (secondary)
  static const onRam = Color(0xFF00242A);
  static const warning = Color(0xFFFFB020); // thermal / Shizuku
  static const onWarning = Color(0xFF241A00);
  static const critical = Color(0xFFFF4D5E);
  static const network = Color(0xFF60A5FA);
  static const fps = Color(0xFFA78BFA); // display / experimental

  static const text = Color(0xFFE2ECE6);
  static const textMuted = Color(0xFF83968B);
  static const textDim = Color(0xFF758A7E);

  static const cyanTint = Color(0xFF0E252A);
  static const cyanTintMid = Color(0xFF12363E);
  static const cyanTintHigh = Color(0xFF164A56);
}

abstract final class TxSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const page = 16.0;
}

abstract final class TxRadius {
  static const sm = 4.0;
  static const md = 6.0;
  static const lg = 8.0;
}
