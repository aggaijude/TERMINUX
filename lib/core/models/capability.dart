enum CapStatus {
  live('LIVE'),
  shizuku('SHIZUKU'),
  experimental('EXPERIMENTAL'),
  na('N/A'),
  estimated('ESTIMATED');

  const CapStatus(this.label);
  final String label;

  static CapStatus parse(String? s) => switch (s) {
    'LIVE' => live,
    'SHIZUKU' => shizuku,
    'EXPERIMENTAL' => experimental,
    'ESTIMATED' => estimated,
    _ => na,
  };
}

class Capability {
  const Capability(this.status, this.reason);
  final CapStatus status;
  final String reason;

  static Map<String, Capability> parseMap(Object? raw) {
    if (raw is! Map) return const {};
    return raw.map((k, v) {
      final m = v is Map ? v : const {};
      return MapEntry(k.toString(), Capability(CapStatus.parse(m['status'] as String?), (m['reason'] ?? '') as String));
    });
  }
}

/// Human labels for the capability ids returned by CapabilityProbe.
const capabilityLabels = <String, String>{
  'ram': 'RAM used / available',
  'ram_composition': 'RAM composition (meminfo)',
  'cpu_freq': 'CPU per-core frequency',
  'cpu_usage': 'CPU total usage %',
  'cpu_temp': 'CPU temperature',
  'battery_temp': 'Battery temperature',
  'battery_level': 'Battery level',
  'battery_current': 'Battery current',
  'thermal_status': 'Thermal status',
  'thermal_headroom': 'Thermal headroom',
  'network': 'Network speed',
  'display_refresh': 'Display refresh rate',
  'fps': 'FPS (screen composition)',
  'processes': 'Running processes',
  'per_app_ram': 'Per-app RAM',
  'usage_stats': 'App usage time',
  'gpu': 'GPU usage',
};
