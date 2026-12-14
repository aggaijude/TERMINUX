class DeviceInfo {
  const DeviceInfo(this.raw);
  final Map<String, Object?> raw;

  factory DeviceInfo.from(Object? r) => DeviceInfo(r is Map ? r.map((k, v) => MapEntry(k.toString(), v)) : const {});

  String get manufacturer => (raw['manufacturer'] ?? '') as String;
  String get model => (raw['model'] ?? '') as String;
  String get androidVersion => (raw['androidVersion'] ?? '') as String;
  int get sdkInt => (raw['sdkInt'] as num?)?.toInt() ?? 0;
  String get soc => (raw['soc'] ?? '') as String;
  String get kernel => (raw['kernel'] ?? '') as String;
  String get abi => (raw['abi'] ?? '') as String;
  String get appVersion => (raw['appVersion'] ?? '') as String;
  int get cores => (raw['cores'] as num?)?.toInt() ?? 0;
  int? get ramTotalMb => (raw['ramTotalMb'] as num?)?.toInt();
  double? get refreshHz => (raw['refreshHz'] as num?)?.toDouble();
  List<int> get coreMaxMhz => ((raw['coreMaxMhz'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
  List<({int maxMhz, int cores})> get clusters => ((raw['clusters'] as List?) ?? const [])
      .map((e) => (maxMhz: ((e as Map)['maxMhz'] as num).toInt(), cores: (e['cores'] as num).toInt()))
      .toList();

  /// "RMX3371 · Android 14 · MT6893 · 8 cores"
  String get summary => [model, 'Android $androidVersion', soc, '$cores cores'].where((s) => s.trim().isNotEmpty).join(' · ');
}
