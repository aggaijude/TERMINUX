import 'package:flutter/foundation.dart';

import '../platform/terminux_bridge.dart';
import 'live_metrics.dart';

/// Shizuku / Power Mode state for the UI (spec §7). Refreshed on app resume and after requests.
class PowerMode extends ChangeNotifier {
  PowerMode._();
  static final instance = PowerMode._();

  /// not_installed | not_running | unsupported | permission | connected
  String state = 'not_installed';
  int version = -1;

  bool get connected => state == 'connected';

  String get label => switch (state) {
    'connected' => 'POWER MODE',
    'permission' => 'SHIZUKU: ALLOW',
    'not_running' => 'SHIZUKU: START',
    'unsupported' => 'SHIZUKU: UPDATE',
    _ => 'BASIC MODE',
  };

  String get explain => switch (state) {
    'connected' =>
      'Shizuku connected${version > 0 ? ' · API v$version' : ''}. CPU %, processes, per-app RAM and FPS are unlocked.',
    'permission' => 'Shizuku is running. Allow TERMINUX in the Shizuku prompt to unlock Power Mode.',
    'not_running' => 'Shizuku is installed but not running. Open Shizuku and start it (wireless debugging or root).',
    'unsupported' => 'This Shizuku version is too old. Update Shizuku to v11 or newer.',
    _ => 'Power Mode uses Shizuku (free, open source) to read CPU %, processes, per-app RAM and FPS.',
  };

  String get action => switch (state) {
    'connected' => 'CONNECTED',
    'permission' => 'ALLOW',
    'not_running' => 'OPEN SHIZUKU',
    'unsupported' => 'UPDATE',
    _ => 'GET SHIZUKU',
  };

  Future<void> refresh() async {
    try {
      final m = await TerminuxBridge.instance.getShizukuInfo();
      final was = state;
      state = (m['state'] as String?) ?? 'not_installed';
      version = (m['version'] as num?)?.toInt() ?? -1;
      notifyListeners();
      if (was != state) LiveMetrics.instance.restart();
    } catch (_) {}
  }

  Future<void> request() async {
    await TerminuxBridge.instance.requestShizuku();
    Future.delayed(const Duration(milliseconds: 1500), refresh);
  }
}
