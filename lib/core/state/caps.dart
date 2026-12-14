import 'package:flutter/foundation.dart';

import '../models/capability.dart';
import '../models/device_info.dart';
import '../platform/terminux_bridge.dart';

/// Probed capabilities (spec §5) and static device info, shared by every screen.
class Caps extends ChangeNotifier {
  Caps._();
  static final instance = Caps._();

  Map<String, Capability> map = const {};
  DeviceInfo? device;

  CapStatus status(String id) => map[id]?.status ?? CapStatus.na;
  String reason(String id) => map[id]?.reason ?? '';

  Future<void> refresh({bool probe = false}) async {
    try {
      device ??= await TerminuxBridge.instance.getDeviceInfo();
      map = await TerminuxBridge.instance.getCapabilities(refresh: probe);
      notifyListeners();
    } catch (_) {}
  }
}
