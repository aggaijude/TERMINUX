import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/metrics.dart';
import '../platform/terminux_bridge.dart';
import '../utils/ring_buffer.dart';
import 'app_settings.dart';

/// One metrics subscription shared by DASH, PERF and the HUD Studio preview. Screens call
/// [attach]/[detach] when they become visible/hidden; native sampling runs only while at least
/// one screen is attached and stops completely otherwise (spec §8, §10).
/// History buffers keep filling across tab switches while attached, so graphs don't reset.
class LiveMetrics extends ChangeNotifier {
  LiveMetrics._() {
    AppSettings.instance.addListener(_onSettings);
    _alloc();
  }
  static final instance = LiveMetrics._();

  Metrics? latest;
  StreamSubscription<Metrics>? _sub;
  final _owners = <Object>{};
  int _interval = 0;
  int _capacity = 0;

  late RingBuffer cpuPct, cpuGhz, ramPct, cpuTemp, battTemp, rx, tx, fps, battCurrent;
  List<RingBuffer> coreMhz = const [];

  void _alloc() {
    _capacity = AppSettings.instance.historySamples;
    RingBuffer b() => RingBuffer(_capacity);
    cpuPct = b();
    cpuGhz = b();
    ramPct = b();
    cpuTemp = b();
    battTemp = b();
    rx = b();
    tx = b();
    fps = b();
    battCurrent = b();
    coreMhz = const [];
  }

  void _onSettings() {
    final s = AppSettings.instance;
    if (s.historySamples != _capacity) {
      _alloc();
      notifyListeners();
    }
    if (_sub != null && s.intervalMs != _interval) {
      _stop();
      _start();
    }
  }

  void attach(Object owner) {
    if (_owners.add(owner) && _sub == null) _start();
  }

  void detach(Object owner) {
    if (_owners.remove(owner) && _owners.isEmpty) _stop();
  }

  /// Re-subscribes so native picks up a Power Mode change (it binds the shell on listen).
  void restart() {
    if (_sub == null) return;
    _stop();
    _start();
  }

  void _start() {
    _interval = AppSettings.instance.intervalMs;
    _sub = TerminuxBridge.instance.metrics(intervalMs: _interval).listen(_onSample);
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
  }

  void _onSample(Metrics m) {
    latest = m;
    cpuPct.add(m.cpuPct);
    cpuGhz.add(m.cpuAvgMhz == null ? null : m.cpuAvgMhz! / 1000);
    ramPct.add(m.ramUsedPct);
    cpuTemp.add(m.cpuTempC);
    battTemp.add(m.battTempC);
    rx.add(m.netRxBps);
    tx.add(m.netTxBps);
    fps.add(m.fps);
    battCurrent.add(m.battCurrentMa);
    final cores = m.coresMhz;
    if (cores != null) {
      if (coreMhz.length != cores.length) {
        coreMhz = List.generate(cores.length, (_) => RingBuffer(_capacity));
      }
      for (var i = 0; i < cores.length; i++) {
        coreMhz[i].add(cores[i] <= 0 ? null : cores[i].toDouble());
      }
    }
    notifyListeners();
  }
}
