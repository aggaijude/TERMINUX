import 'package:flutter/services.dart';

import '../models/capability.dart';
import '../models/device_info.dart';
import '../models/hud_config.dart';
import '../models/metrics.dart';
import '../models/permission_status.dart';

export '../models/permission_status.dart';

/// Wrapper over MethodChannel `terminux/control` and EventChannel `terminux/metrics` (spec §8).
class TerminuxBridge {
  TerminuxBridge._();
  static final instance = TerminuxBridge._();

  static const _control = MethodChannel('terminux/control');
  static const _metrics = EventChannel('terminux/metrics');

  /// Starts native sampling on listen; native sampling stops completely on cancel.
  Stream<Metrics> metrics({int intervalMs = 1000, List<String>? include}) =>
      _metrics.receiveBroadcastStream({'intervalMs': intervalMs, 'include': ?include}).map(Metrics.fromEvent);

  Future<DeviceInfo> getDeviceInfo() async => DeviceInfo.from(await _control.invokeMethod('getDeviceInfo'));

  Future<Map<String, Capability>> getCapabilities({bool refresh = false}) async =>
      Capability.parseMap(await _control.invokeMethod('getCapabilities', {'refresh': refresh}));

  Future<Map<String, Object?>> getPermissionStatus() async =>
      Map<String, Object?>.from(await _control.invokeMethod('getPermissionStatus') as Map);

  Future<PermissionStatus> getPermissions() async => PermissionStatus(await getPermissionStatus());

  Future<bool> requestPermission(String name) async =>
      (await _control.invokeMethod<bool>('requestPermission', {'name': name})) ?? false;

  Future<String> openOemKeepAlive() async => (await _control.invokeMethod<String>('openOemKeepAlive')) ?? 'none';

  Future<void> startHud() => _control.invokeMethod('startHud');
  Future<void> stopHud() => _control.invokeMethod('stopHud');

  Future<HudStatus> getHudStatus() async => HudStatus.from(await _control.invokeMethod('getHudStatus'));

  Future<HudConfig> getHudConfig() async => HudConfig.decode(await _control.invokeMethod<String>('getHudConfig'));

  /// Saves the config. The position the user dragged the HUD to is kept unless
  /// [keepPosition] is false (used by "reset position").
  Future<void> saveHudConfig(HudConfig c, {bool keepPosition = true}) =>
      _control.invokeMethod('saveHudConfig', {'json': c.encode(), 'keepPosition': keepPosition});

  Future<void> openAppInfo(String pkg) => _control.invokeMethod('openAppInfo', {'pkg': pkg});

  Future<bool> getOnboardingDone() async => (await _control.invokeMethod<bool>('getOnboardingDone')) ?? false;

  Future<void> setOnboardingDone(bool done) => _control.invokeMethod('setOnboardingDone', {'done': done});

  Future<String?> getSettings() => _control.invokeMethod<String>('getSettings');
  Future<void> saveSettings(String json) => _control.invokeMethod('saveSettings', {'json': json});

  // ---- Power Mode ----
  Future<Map<String, Object?>> getShizukuInfo() async =>
      Map<String, Object?>.from(await _control.invokeMethod('getShizukuInfo') as Map);
  Future<void> requestShizuku() => _control.invokeMethod('requestShizuku');
  Future<void> acquirePower() => _control.invokeMethod('acquirePower');
  Future<void> releasePower() => _control.invokeMethod('releasePower');

  /// {mode: power|basic, items: [...] | null, needsUsage?, binding?}
  Future<Map<String, Object?>> getProcesses() async =>
      Map<String, Object?>.from(await _control.invokeMethod('getProcesses') as Map);
  Future<Map<String, Object?>> getAppDetail(String pkg) async =>
      Map<String, Object?>.from(await _control.invokeMethod('getAppDetail', {'pkg': pkg}) as Map);
  Future<Uint8List?> getAppIcon(String pkg) => _control.invokeMethod<Uint8List>('getAppIcon', {'pkg': pkg});

  Future<int?> getSelfPssKb() async => ((await _control.invokeMethod('getSelfFootprint') as Map?)?['pssKb'] as num?)?.toInt();
}

class HudStatus {
  const HudStatus({required this.enabled, required this.running, this.pssKb, this.cpuPct, this.shizuku = false});
  final bool shizuku;
  final bool enabled;
  final bool running;
  final int? pssKb;
  final double? cpuPct;

  /// The user had the HUD on, but it isn't running (killed by the system, force-stopped, …).
  bool get stoppedBySystem => enabled && !running;

  factory HudStatus.from(Object? r) {
    final m = r is Map ? r : const {};
    return HudStatus(
      enabled: m['enabled'] == true,
      running: m['running'] == true,
      pssKb: (m['pssKb'] as num?)?.toInt(),
      cpuPct: (m['cpuPct'] as num?)?.toDouble(),
      shizuku: m['shizuku'] == true,
    );
  }
}
