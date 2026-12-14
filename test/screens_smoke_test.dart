import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:terminux/core/models/metrics.dart';
import 'package:terminux/core/state/live_metrics.dart';
import 'package:terminux/features/dashboard/dashboard_screen.dart';
import 'package:terminux/features/hud_studio/hud_studio_screen.dart';
import 'package:terminux/features/onboarding/onboarding_screen.dart';
import 'package:terminux/features/performance/performance_screen.dart';
import 'package:terminux/features/processes/processes_screen.dart';
import 'package:terminux/features/settings/settings_screen.dart';
import 'package:terminux/core/state/nav.dart';
import 'package:terminux/core/theme/theme.dart';

/// Renders every screen at a phone size (360x800 dp) with realistic channel data, in Basic and
/// Power Mode, so layout overflows / exceptions fail here instead of on a device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Real fonts (the default test font is much wider than JetBrains Mono).
    final loader = FontLoader('JetBrainsMono');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/JetBrainsMono-$f.ttf'));
    }
    await loader.load();
  });
  const control = MethodChannel('terminux/control');

  Map<String, Object?> sample({required bool power}) => {
        't': 1,
        'ramUsedPct': 70.4,
        'ramTotalMb': 5520,
        'ramAvailMb': 1630,
        'ramUsedMb': 3890,
        'lowMemory': false,
        'memCachedMb': 1200,
        'memBuffersMb': 20,
        'swapTotalMb': 5000,
        'swapFreeMb': 3000,
        'coresMhz': [1804, 1804, 691, 691, 2419, 2419, 2419, 0],
        'cpuAvgMhz': 1531.0,
        'cpuMaxMhz': 3187,
        'cpuPct': power ? 37.5 : null,
        'corePct': power ? [10.0, 20.0, 5.0, 80.0, 95.0, 30.0, 40.0, null] : null,
        'cpuTempC': 41.2,
        'cpuTempSource': 'cpu-zone:cpu-0-0-usr',
        'battTempC': 32.6,
        'battLevel': 88,
        'battCurrentMa': -412.0,
        'battCurrentEstimated': true,
        'battPlugged': 0,
        'battHealth': 2,
        'battVoltageMv': 4211,
        'thermalStatus': 1,
        'thermalHeadroom': 0.42,
        'netRxBps': 123456.0,
        'netTxBps': 2345.0,
        'refreshHz': 120.0,
        'fps': power ? 58.6 : null,
        'powerMode': power,
        'uptimeMs': 99999999,
      };

  void mockChannel({required bool power}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(control, (call) async {
      switch (call.method) {
        case 'getDeviceInfo':
          return {
            'manufacturer': 'realme',
            'model': 'RMX3371',
            'androidVersion': '14',
            'sdkInt': 34,
            'soc': 'SM8250',
            'kernel': '4.19.157-perf+',
            'abi': 'arm64-v8a',
            'appVersion': '1.0.0',
            'cores': 8,
            'ramTotalMb': 5520,
            'refreshHz': 120.0,
            'coreMaxMhz': [1804, 1804, 1804, 1804, 2419, 2419, 2419, 3187],
            'clusters': [
              {'maxMhz': 1804, 'cores': 4},
              {'maxMhz': 2419, 'cores': 3},
              {'maxMhz': 3187, 'cores': 1},
            ],
          };
        case 'getCapabilities':
          return {
            for (final id in ['ram', 'cpu_freq', 'cpu_temp', 'battery_temp', 'network', 'battery_level'])
              id: {'status': 'LIVE', 'reason': 'readable'},
            'cpu_usage': {'status': 'SHIZUKU', 'reason': '/proc/stat blocked for apps since Android 8; needs Power Mode (Shizuku)'},
            'fps': {'status': power ? 'EXPERIMENTAL' : 'SHIZUKU', 'reason': 'SurfaceFlinger'},
            'gpu': {'status': 'N/A', 'reason': 'no public API'},
            'battery_current': {'status': 'ESTIMATED', 'reason': 'vendor reports mA'},
          };
        case 'getPermissionStatus':
          return {
            'overlay': true,
            'usage': false,
            'notifications': true,
            'batteryUnrestricted': true,
            'shizuku': power ? 'connected' : 'not_installed',
            'oemKeepAliveRelevant': true,
            'manufacturer': 'realme',
          };
        case 'getShizukuInfo':
          return {'state': power ? 'connected' : 'not_installed', 'version': 13, 'shellBound': power};
        case 'getHudStatus':
          return {'enabled': true, 'running': true, 'pssKb': 16500, 'cpuPct': 0.8, 'shizuku': power};
        case 'getHudConfig':
          return '{"metrics":["RAM","CPU","TEMP","FPS"],"layout":"PILL"}';
        case 'getSelfFootprint':
          return {'pssKb': 73000};
        case 'getOnboardingDone':
          return true;
        case 'getSettings':
          return null;
        case 'getAppIcon':
          return null;
        case 'getProcesses':
          if (!power) {
            return {
              'mode': 'basic',
              'items': [
                {'pkg': 'com.android.chrome', 'label': 'Chrome with a very long application name indeed', 'foregroundMs': 5400000, 'lastUsed': 1, 'group': 'apps'},
                {'pkg': 'com.android.settings', 'label': 'Settings', 'foregroundMs': 30000, 'lastUsed': 1, 'group': 'system'},
              ],
            };
          }
          return {
            'mode': 'power',
            'items': [
              {'pid': 1, 'uid': 10100, 'rssKb': 412000, 'cpuPct': 8.4, 'state': 'RUN', 'name': 'com.android.chrome', 'pkg': 'com.android.chrome', 'label': 'Chrome', 'group': 'apps'},
              {'pid': 2, 'uid': 10100, 'rssKb': 112000, 'cpuPct': 0.4, 'state': 'SLEEP', 'name': 'com.android.chrome:sandboxed_process0:org.chromium.content.app.SandboxedProcessService0:0', 'pkg': 'com.android.chrome', 'label': 'Chrome', 'group': 'background'},
              {'pid': 3, 'uid': 1000, 'rssKb': 92000, 'cpuPct': 4.6, 'state': 'SLEEP', 'name': '/system/bin/surfaceflinger', 'pkg': null, 'label': 'surfaceflinger', 'group': 'system'},
            ],
          };
        case 'getAppDetail':
          return {
            'pkg': 'com.android.chrome',
            'label': 'Chrome',
            'version': '120.0.6099.210',
            'system': false,
            'usage': {'foregroundMs': 5400000, 'lastUsed': 1},
            'mode': power ? 'power' : 'basic',
            'mem': power ? {'totalPssKb': 412400, 'privateDirtyKb': 348100, 'javaHeapKb': 30000, 'nativeHeapKb': 90000, 'pid': 14820, 'running': true} : null,
          };
        default:
          return null;
      }
    });
  }

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: buildTerminuxTheme(), home: Scaffold(body: SafeArea(child: w)))));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  void feed(bool power) {
    final live = LiveMetrics.instance;
    // Push a few samples through the public path used by the stream.
    for (var i = 0; i < 5; i++) {
      live.latest = Metrics(sample(power: power));
      live.cpuPct.add(power ? 30.0 + i : null);
      live.ramPct.add(70);
      live.cpuGhz.add(1.5);
    }
  }

  for (final power in [false, true]) {
    final tag = power ? 'power' : 'basic';

    testWidgets('dashboard ($tag)', (t) async {
      mockChannel(power: power);
      feed(power);
      await pump(t, DashboardScreen(active: false, onSettings: () {}));
      expect(t.takeException(), isNull);
    });

    for (var sec = 0; sec < 6; sec++) {
      testWidgets('performance section $sec ($tag)', (t) async {
        mockChannel(power: power);
        feed(power);
        Nav.perfSection.value = sec;
        await pump(t, PerformanceScreen(active: false, onSettings: () {}));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('processes ($tag)', (t) async {
      mockChannel(power: power);
      await pump(t, ProcessesScreen(active: true, onSettings: () {}));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      // open the detail sheet
      await t.tap(find.textContaining('Chrome').first);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 4));
    });

    for (final layout in ['PILL', 'STACK', 'MINI', 'GRAPH']) {
      testWidgets('hud studio $layout ($tag)', (t) async {
        mockChannel(power: power);
        feed(power);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(control, (call) async {
          if (call.method == 'getHudConfig') return '{"metrics":["RAM","CPU","TEMP","FPS","NET","BATTERY"],"layout":"$layout","size":"L"}';
          if (call.method == 'getHudStatus') return {'enabled': true, 'running': false};
          if (call.method == 'getPermissionStatus') return {'overlay': false, 'notifications': true, 'oemKeepAliveRelevant': true, 'manufacturer': 'realme'};
          if (call.method == 'getShizukuInfo') return {'state': power ? 'connected' : 'not_installed'};
          return null;
        });
        await pump(t, HudStudioScreen(active: false, onSettings: () {}));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      });
    }

    testWidgets('settings ($tag)', (t) async {
      mockChannel(power: power);
      await pump(t, const SettingsScreen());
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
    });

    testWidgets('onboarding ($tag)', (t) async {
      mockChannel(power: power);
      await pump(t, OnboardingScreen(onLaunch: () {}));
      await t.pump(const Duration(seconds: 3));
      expect(t.takeException(), isNull);
    });
  }
}
