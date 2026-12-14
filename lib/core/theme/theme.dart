import 'package:flutter/material.dart';

import 'colors.dart';
import 'typography.dart';

/// Dark only (spec §11).
ThemeData buildTerminuxTheme() {
  const scheme = ColorScheme.dark(
    surface: TxColors.surface,
    primary: TxColors.primary,
    onPrimary: TxColors.onPrimary,
    secondary: TxColors.ram,
    onSecondary: TxColors.onRam,
    error: TxColors.critical,
    onSurface: TxColors.text,
    outline: TxColors.border,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: TxColors.bg,
    fontFamily: TxText.mono,
    splashFactory: NoSplash.splashFactory,
    highlightColor: TxColors.surfaceTint,
    dividerColor: TxColors.border,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: TxColors.text, displayColor: TxColors.text),
    sliderTheme: const SliderThemeData(
      activeTrackColor: TxColors.primary,
      inactiveTrackColor: TxColors.elevated,
      thumbColor: TxColors.primary,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
      trackHeight: 2,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? TxColors.onPrimary : TxColors.textMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? TxColors.primary : TxColors.elevated),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? TxColors.primary : TxColors.border,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: TxColors.elevated,
      contentTextStyle: TxText.labelLg,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TxRadius.md),
        side: const BorderSide(color: TxColors.border),
      ),
    ),
  );
}
