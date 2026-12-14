import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../platform/terminux_bridge.dart';
import '../utils/formatters.dart';

/// App-wide preferences (Settings screen). Stored as JSON in main-process SharedPreferences.
/// The HUD has its own config (HudConfig); nothing here affects the :hud process.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final instance = AppSettings._();

  /// In-app sampling interval for DASH / PERF (ms).
  int intervalMs = 1000;

  /// Graph history in seconds: 30, 60 or 300.
  int historySec = 60;
  bool scanlines = true;
  bool amoled = false;
  bool fahrenheit = false;
  bool loaded = false;

  int get historySamples => (historySec * 1000 / intervalMs).round().clamp(10, 600);

  Future<void> load() async {
    try {
      final s = await TerminuxBridge.instance.getSettings();
      if (s != null) {
        final m = jsonDecode(s) as Map<String, dynamic>;
        intervalMs = (m['intervalMs'] as num?)?.toInt() ?? intervalMs;
        if (!const [500, 1000, 2000].contains(intervalMs)) intervalMs = 1000;
        historySec = (m['historySec'] as num?)?.toInt() ?? historySec;
        if (!const [30, 60, 300].contains(historySec)) historySec = 60;
        scanlines = m['scanlines'] as bool? ?? scanlines;
        amoled = m['amoled'] as bool? ?? amoled;
        fahrenheit = m['fahrenheit'] as bool? ?? fahrenheit;
      }
    } catch (_) {}
    Fmt.fahrenheit = fahrenheit;
    loaded = true;
    notifyListeners();
  }

  void update(void Function(AppSettings s) f) {
    f(this);
    Fmt.fahrenheit = fahrenheit;
    notifyListeners();
    TerminuxBridge.instance.saveSettings(
      jsonEncode({
        'intervalMs': intervalMs,
        'historySec': historySec,
        'scanlines': scanlines,
        'amoled': amoled,
        'fahrenheit': fahrenheit,
      }),
    );
  }
}
