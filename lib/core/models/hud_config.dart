// ignore_for_file: constant_identifier_names

import 'dart:convert';

/// Mirror of the Kotlin HudConfig (android/.../hud/HudConfig.kt); same JSON schema.
enum HudMetric { RAM, CPU, TEMP, FPS, NET, BATTERY }

enum HudLayout { PILL, STACK, MINI, GRAPH }

enum HudSize { S, M, L }

enum HudBg { SOLID, GLASS, NONE }

class HudConfig {
  const HudConfig({
    this.metrics = const [HudMetric.RAM, HudMetric.CPU, HudMetric.TEMP],
    this.layout = HudLayout.PILL,
    this.opacity = 0.8,
    this.size = HudSize.M,
    this.textColor = 0,
    this.background = HudBg.GLASS,
    this.colorByLoad = true,
    this.snapToEdge = true,
    this.locked = false,
    this.intervalMs = 1000,
    this.posXFrac = 0,
    this.posYFrac = 0.08,
    this.collapsed = false,
  });

  final List<HudMetric> metrics;
  final HudLayout layout;
  final double opacity; // 0.3..0.8 (Android 12+ touch pass-through rule)
  final HudSize size;
  final int textColor; // ARGB, 0 = per-metric colours
  final HudBg background;
  final bool colorByLoad;
  final bool snapToEdge;
  final bool locked;
  final int intervalMs; // 500, 1000, 2000, 5000
  final double posXFrac;
  final double posYFrac;
  final bool collapsed;

  static const intervals = [500, 1000, 2000, 5000];

  HudConfig copyWith({
    List<HudMetric>? metrics,
    HudLayout? layout,
    double? opacity,
    HudSize? size,
    int? textColor,
    HudBg? background,
    bool? colorByLoad,
    bool? snapToEdge,
    bool? locked,
    int? intervalMs,
    double? posXFrac,
    double? posYFrac,
    bool? collapsed,
  }) => HudConfig(
    metrics: metrics ?? this.metrics,
    layout: layout ?? this.layout,
    opacity: (opacity ?? this.opacity).clamp(0.3, 0.8),
    size: size ?? this.size,
    textColor: textColor ?? this.textColor,
    background: background ?? this.background,
    colorByLoad: colorByLoad ?? this.colorByLoad,
    snapToEdge: snapToEdge ?? this.snapToEdge,
    locked: locked ?? this.locked,
    intervalMs: intervalMs ?? this.intervalMs,
    posXFrac: posXFrac ?? this.posXFrac,
    posYFrac: posYFrac ?? this.posYFrac,
    collapsed: collapsed ?? this.collapsed,
  );

  Map<String, Object?> toJson() => {
    'metrics': metrics.map((m) => m.name).toList(),
    'layout': layout.name,
    'opacity': opacity,
    'size': size.name,
    'textColor': textColor,
    'background': background.name,
    'colorByLoad': colorByLoad,
    'snapToEdge': snapToEdge,
    'locked': locked,
    'intervalMs': intervalMs,
    'posXFrac': posXFrac,
    'posYFrac': posYFrac,
    'collapsed': collapsed,
  };

  String encode() => jsonEncode(toJson());

  static T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  factory HudConfig.decode(String? s) {
    if (s == null || s.isEmpty) return const HudConfig();
    try {
      return HudConfig.fromJson(jsonDecode(s) as Map<String, Object?>);
    } catch (_) {
      return const HudConfig();
    }
  }

  factory HudConfig.fromJson(Map<String, Object?> j) {
    const d = HudConfig();
    final ms =
        (j['metrics'] as List?)
            ?.map((e) => HudMetric.values.where((m) => m.name == e).firstOrNull)
            .whereType<HudMetric>()
            .toSet()
            .toList() ??
        d.metrics;
    final iv = (j['intervalMs'] as num?)?.toInt() ?? d.intervalMs;
    return HudConfig(
      metrics: ms.isEmpty ? d.metrics : ms,
      layout: _enum(HudLayout.values, j['layout'], d.layout),
      opacity: ((j['opacity'] as num?)?.toDouble() ?? d.opacity).clamp(0.3, 0.8),
      size: _enum(HudSize.values, j['size'], d.size),
      textColor: (j['textColor'] as num?)?.toInt() ?? 0,
      background: _enum(HudBg.values, j['background'], d.background),
      colorByLoad: j['colorByLoad'] as bool? ?? d.colorByLoad,
      snapToEdge: j['snapToEdge'] as bool? ?? d.snapToEdge,
      locked: j['locked'] as bool? ?? d.locked,
      intervalMs: intervals.contains(iv) ? iv : d.intervalMs,
      posXFrac: ((j['posXFrac'] as num?)?.toDouble() ?? d.posXFrac).clamp(0.0, 1.0),
      posYFrac: ((j['posYFrac'] as num?)?.toDouble() ?? d.posYFrac).clamp(0.0, 1.0),
      collapsed: j['collapsed'] as bool? ?? d.collapsed,
    );
  }
}
