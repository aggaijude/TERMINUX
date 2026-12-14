/// One sample from the `terminux/metrics` EventChannel. `null` = unavailable on this device
/// (rendered as `--` plus a capability badge). Never filled with guessed values.
class Metrics {
  const Metrics(this.raw);

  final Map<String, Object?> raw;

  factory Metrics.fromEvent(Object? e) => Metrics(e is Map ? e.map((k, v) => MapEntry(k.toString(), v)) : const {});

  double? _d(String k) => (raw[k] as num?)?.toDouble();
  int? _i(String k) => (raw[k] as num?)?.toInt();

  int get t => _i('t') ?? 0;

  double? get ramUsedPct => _d('ramUsedPct');
  int? get ramTotalMb => _i('ramTotalMb');
  int? get ramAvailMb => _i('ramAvailMb');
  int? get ramUsedMb => _i('ramUsedMb');
  bool get lowMemory => raw['lowMemory'] == true;
  int? get memCachedMb => _i('memCachedMb');
  int? get memBuffersMb => _i('memBuffersMb');
  int? get swapTotalMb => _i('swapTotalMb');
  int? get swapFreeMb => _i('swapFreeMb');

  List<int>? get coresMhz => (raw['coresMhz'] as List?)?.map((e) => (e as num).toInt()).toList();
  double? get cpuAvgMhz => _d('cpuAvgMhz');
  int? get cpuMaxMhz => _i('cpuMaxMhz');
  double? get cpuPct => _d('cpuPct');
  List<double?>? get corePct => (raw['corePct'] as List?)?.map((e) => (e as num?)?.toDouble()).toList();
  bool get powerMode => raw['powerMode'] == true;
  int? get uptimeMs => _i('uptimeMs');
  bool get fpsUnsupported => raw['fpsUnsupported'] == true;
  double? get cpuTempC => _d('cpuTempC');
  String? get cpuTempSource => raw['cpuTempSource'] as String?;

  double? get battTempC => _d('battTempC');
  int? get battLevel => _i('battLevel');
  double? get battCurrentMa => _d('battCurrentMa');
  bool get battCurrentEstimated => raw['battCurrentEstimated'] == true;
  int? get battPlugged => _i('battPlugged');
  int? get battHealth => _i('battHealth');
  int? get battVoltageMv => _i('battVoltageMv');
  int? get thermalStatus => _i('thermalStatus');
  double? get thermalHeadroom => _d('thermalHeadroom');

  double? get netRxBps => _d('netRxBps');
  double? get netTxBps => _d('netTxBps');

  double? get refreshHz => _d('refreshHz');
  double? get fps => _d('fps');
}
