import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/capability.dart';
import 'models/device_info.dart';
import 'platform/terminux_bridge.dart';

final bridgeProvider = Provider<TerminuxBridge>((_) => TerminuxBridge.instance);

final deviceInfoProvider = FutureProvider<DeviceInfo>((ref) => ref.watch(bridgeProvider).getDeviceInfo());

final capabilitiesProvider = FutureProvider<Map<String, Capability>>((ref) => ref.watch(bridgeProvider).getCapabilities());
