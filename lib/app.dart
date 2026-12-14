import 'dart:async';

import 'package:flutter/material.dart';

import 'core/platform/terminux_bridge.dart';
import 'core/state/app_settings.dart';
import 'core/state/caps.dart';
import 'core/state/nav.dart';
import 'core/state/power_mode.dart';
import 'core/theme/colors.dart';
import 'core/theme/theme.dart';
import 'core/theme/typography.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/hud_studio/hud_studio_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/performance/performance_screen.dart';
import 'features/processes/processes_screen.dart';
import 'features/settings/settings_screen.dart';

class TerminuxApp extends StatelessWidget {
  const TerminuxApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSettings.instance,
    builder: (context, _) {
      final t = buildTerminuxTheme();
      final theme = AppSettings.instance.amoled ? t.copyWith(scaffoldBackgroundColor: const Color(0xFF000000)) : t;
      return MaterialApp(
        title: 'TERMINUX',
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: const _FirstRunGate(),
      );
    },
  );
}

/// Shows onboarding until the user taps LAUNCH once; after that the app opens straight to the
/// tabs. The flag lives in main-process SharedPreferences (native side).
class _FirstRunGate extends StatefulWidget {
  const _FirstRunGate();

  @override
  State<_FirstRunGate> createState() => _FirstRunGateState();
}

class _FirstRunGateState extends State<_FirstRunGate> {
  bool? _done;

  @override
  void initState() {
    super.initState();
    Future.wait([TerminuxBridge.instance.getOnboardingDone(), AppSettings.instance.load()]).then((r) {
      if (mounted) setState(() => _done = r[0] as bool);
    });
    Caps.instance.refresh();
    PowerMode.instance.refresh();
  }

  @override
  Widget build(BuildContext context) => switch (_done) {
    null => const ColoredBox(color: TxColors.bg),
    false => OnboardingScreen(
      onLaunch: () {
        TerminuxBridge.instance.setOnboardingDone(true);
        setState(() => _done = true);
      },
    ),
    true => const RootShell(),
  };
}

/// Bottom nav DASH · PERF · PROCS · HUD over an IndexedStack. Each tab gets `active`, which is
/// true only while it is the visible tab AND the app is resumed, so only that tab subscribes to
/// metrics, and nothing samples while TERMINUX is in the background (spec §8, §10).
class RootShell extends StatefulWidget {
  const RootShell({super.key});
  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  bool _resumed = true;
  bool _settingsOpen = false;
  Timer? _bannerPoll;
  String? _banner; // global problem banner (spec §10: permission revoked, HUD stopped, …)
  String _bannerAction = '';
  VoidCallback? _bannerTap;
  late final AppLifecycleListener _life;

  static const _tabs = ['DASH', 'PERF', 'PROCS', 'HUD'];

  @override
  void initState() {
    super.initState();
    Nav.tab.addListener(_onTab);
    _checkBanner();
    _bannerPoll = Timer.periodic(const Duration(seconds: 15), (_) => _checkBanner());
    _life = AppLifecycleListener(
      onResume: () {
        setState(() => _resumed = true);
        PowerMode.instance.refresh();
        Caps.instance.refresh(probe: true);
        _checkBanner();
      },
      onPause: () => setState(() => _resumed = false),
      onHide: () => setState(() => _resumed = false),
      onShow: () => setState(() => _resumed = true),
    );
  }

  void _onTab() => setState(() {});

  int get _index => Nav.tab.value;

  Future<void> _checkBanner() async {
    if (!_resumed) return;
    final b = TerminuxBridge.instance;
    try {
      final p = await b.getPermissions();
      final h = await b.getHudStatus();
      String? text;
      String action = '';
      VoidCallback? tap;
      if (h.enabled && !p.overlay) {
        text = 'Display-over-apps was turned off. The HUD can\'t show.';
        action = 'FIX';
        tap = () => b.requestPermission('overlay');
      } else if (h.stoppedBySystem) {
        text = 'The HUD was stopped by the system.';
        action = 'RESUME';
        tap = () async {
          try {
            await b.startHud();
          } catch (_) {}
          Future.delayed(const Duration(seconds: 1), _checkBanner);
        };
      } else if (h.enabled && !p.notifications) {
        text = 'Notifications are off: Android may stop the HUD.';
        action = 'ALLOW';
        tap = () => b.requestPermission('notifications');
      }
      if (mounted) {
        setState(() {
          _banner = text;
          _bannerAction = action;
          _bannerTap = tap;
        });
      }
    } catch (_) {}
  }

  Future<void> _openSettings() async {
    setState(() => _settingsOpen = true);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    if (mounted) setState(() => _settingsOpen = false);
    _checkBanner();
  }

  @override
  void dispose() {
    Nav.tab.removeListener(_onTab);
    _bannerPoll?.cancel();
    _life.dispose();
    super.dispose();
  }

  bool _active(int i) => _resumed && !_settingsOpen && _index == i;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (_banner != null)
              GestureDetector(
                onTap: _bannerTap,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: TxSpace.page, vertical: 8),
                  color: TxColors.warning.withValues(alpha: 0.12),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: TxColors.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_banner!, style: TxText.labelMd.copyWith(color: TxColors.warning)),
                      ),
                      Text('[$_bannerAction]', style: TxText.labelMd.copyWith(color: TxColors.primary)),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [
                  DashboardScreen(active: _active(0), onSettings: _openSettings),
                  PerformanceScreen(active: _active(1), onSettings: _openSettings),
                  ProcessesScreen(active: _active(2), onSettings: _openSettings),
                  HudStudioScreen(active: _active(3), onSettings: _openSettings),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: TxColors.surface,
          border: Border(top: BorderSide(color: TxColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Nav.tab.value = i,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: _index == i ? TxColors.surfaceTint : null,
                          borderRadius: BorderRadius.circular(TxRadius.sm),
                        ),
                        child: Text(
                          _tabs[i],
                          textAlign: TextAlign.center,
                          style: TxText.labelMd.copyWith(color: _index == i ? TxColors.primary : TxColors.textMuted),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
