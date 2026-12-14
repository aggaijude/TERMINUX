import 'package:flutter/material.dart';

import '../../core/models/capability.dart';
import '../../core/platform/terminux_bridge.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/caps.dart';
import '../../core/state/power_mode.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/panel.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/terminal_header.dart';
import '../onboarding/onboarding_screen.dart';

/// Settings (spec §10.6): monitoring, access & Power Mode, data transparency (capabilities),
/// appearance & units, footprint.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _b = TerminuxBridge.instance;
  PermissionStatus _perms = PermissionStatus.empty;
  int? _selfKb;
  HudStatus? _hud;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _refresh);
    _refresh();
    Caps.instance.refresh(probe: true);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    PowerMode.instance.refresh();
    try {
      final p = await _b.getPermissions();
      final kb = await _b.getSelfPssKb();
      final h = await _b.getHudStatus();
      if (mounted) {
        setState(() {
          _perms = p;
          _selfKb = kb;
          _hud = h;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([s, Caps.instance, PowerMode.instance]),
          builder: (context, _) => CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: TerminalHeader(
                  route: 'config --edit',
                  title: 'SETTINGS',
                  trailing: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('< BACK', style: TxText.labelMd.copyWith(color: TxColors.primary)),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(TxSpace.page, 0, TxSpace.page, TxSpace.xl),
                sliver: SliverList.list(
                  children: [
                    const SectionLabel('Monitoring'),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _choiceRow(
                            'Sampling interval',
                            'in-app graphs (the HUD has its own rate)',
                            [500, 1000, 2000],
                            s.intervalMs,
                            (v) => '$v ms',
                            (v) => s.update((x) => x.intervalMs = v),
                          ),
                          const Divider(height: 20),
                          _choiceRow(
                            'Graph history',
                            'PERF / DASH graphs',
                            [30, 60, 300],
                            s.historySec,
                            (v) => v >= 60 ? '${v ~/ 60}m' : '${v}s',
                            (v) => s.update((x) => x.historySec = v),
                          ),
                          const Divider(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Pause when screen off', style: TxText.labelLg),
                                    Text(
                                      'Always on: nothing samples while the screen is off, HUD included.',
                                      style: TxText.bodySm,
                                    ),
                                  ],
                                ),
                              ),
                              const StatusBadge(CapStatus.live, label: 'ALWAYS'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SectionLabel('Access & Power Mode'),
                    Panel(
                      child: Column(
                        children: [
                          _navRow(
                            icon: Icons.bolt_outlined,
                            title: 'Shizuku',
                            sub: PowerMode.instance.explain,
                            trailing: StatusBadge(
                              PowerMode.instance.connected ? CapStatus.live : CapStatus.shizuku,
                              label: PowerMode.instance.connected
                                  ? 'ACTIVE'
                                  : PowerMode.instance.state.toUpperCase().replaceAll('_', ' '),
                            ),
                            onTap: () => showPowerSheet(context),
                          ),
                          const Divider(height: 20),
                          _navRow(
                            icon: Icons.verified_user_outlined,
                            title: 'System permissions',
                            sub: _perms.loaded
                                ? '${_perms.requiredGranted} / ${PermissionStatus.requiredTotal} required granted'
                                : '…',
                            trailing: const Icon(Icons.chevron_right, color: TxColors.textMuted),
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (ctx) =>
                                      OnboardingScreen(launchLabel: '> DONE_', onLaunch: () => Navigator.of(ctx).pop()),
                                ),
                              );
                              _refresh();
                            },
                          ),
                          if (_perms.oemKeepAliveRelevant) ...[
                            const Divider(height: 20),
                            _navRow(
                              icon: Icons.battery_saver_outlined,
                              title: 'Device keep-alive guide',
                              sub: '${_perms.manufacturer}: allow autostart so the HUD survives reboots and cleanups',
                              trailing: const Icon(Icons.chevron_right, color: TxColors.textMuted),
                              onTap: () => _b.openOemKeepAlive(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SectionLabel(
                      'Data transparency · capabilities',
                      trailing: GestureDetector(
                        onTap: () => Caps.instance.refresh(probe: true),
                        child: Text('[RE-PROBE]', style: TxText.labelSm.copyWith(color: TxColors.primary)),
                      ),
                    ),
                    Text(
                      'What this device exposes, measured on this device. Anything not available shows "--", never a guess.',
                      style: TxText.bodySm,
                    ),
                    const SizedBox(height: TxSpace.sm),
                    _capsTable(),
                    const SectionLabel('Appearance & units'),
                    Panel(
                      child: Column(
                        children: [
                          _switch(
                            'Scanline effect (3%)',
                            'subtle CRT lines on headers',
                            s.scanlines,
                            (v) => s.update((x) => x.scanlines = v),
                          ),
                          _switch('AMOLED pure black', 'background #000000', s.amoled, (v) => s.update((x) => x.amoled = v)),
                          const Divider(height: 20),
                          _choiceRow(
                            'Temperature',
                            'display only',
                            [false, true],
                            s.fahrenheit,
                            (v) => v ? '°F' : '°C',
                            (v) => s.update((x) => x.fahrenheit = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: TxSpace.xl),
                    Center(
                      child: Column(
                        children: [
                          Text(
                            'TERMINUX v${Caps.instance.device?.appVersion ?? ''}',
                            style: TxText.labelMd.copyWith(color: TxColors.textMuted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'app: ${Fmt.kb(_selfKb)} RAM'
                            '${_hud?.running == true ? ' · hud: ${Fmt.kb(_hud!.pssKb)} RAM, ${_hud!.cpuPct?.toStringAsFixed(1) ?? '--'}% CPU' : ''}',
                            style: TxText.labelSm.copyWith(color: TxColors.textDim),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'No ads · no analytics · no network access',
                            style: TxText.labelSm.copyWith(color: TxColors.textDim),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _capsTable() {
    final caps = Caps.instance.map;
    final dev = Caps.instance.device;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: TxSpace.md, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: TxColors.border)),
            ),
            child: Text(
              dev == null ? '' : '${dev.manufacturer} ${dev.model} · Android ${dev.androidVersion}',
              style: TxText.labelMd.copyWith(color: TxColors.primary),
            ),
          ),
          for (final e in capabilityLabels.entries)
            if (caps[e.key] != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: TxSpace.md, vertical: 9),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: TxColors.borderSubtle)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.value, style: TxText.labelLg),
                          const SizedBox(height: 2),
                          Text(caps[e.key]!.reason, style: TxText.labelSm.copyWith(color: TxColors.textMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(caps[e.key]!.status),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _navRow({
    required IconData icon,
    required String title,
    required String sub,
    required Widget trailing,
    VoidCallback? onTap,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Row(
      children: [
        Icon(icon, size: 20, color: TxColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TxText.labelLg),
              const SizedBox(height: 2),
              Text(sub, style: TxText.bodySm),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    ),
  );

  Widget _switch(String title, String sub, bool v, ValueChanged<bool> f) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TxText.labelLg),
            Text(sub, style: TxText.bodySm),
          ],
        ),
      ),
      Switch(value: v, onChanged: f),
    ],
  );

  Widget _choiceRow<T>(String title, String sub, List<T> values, T current, String Function(T) label, ValueChanged<T> f) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TxText.labelLg),
            Text(sub, style: TxText.bodySm),
          ],
        ),
      ),
      for (final v in values) ...[
        const SizedBox(width: 4),
        GestureDetector(
          onTap: () => f(v),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: v == current ? TxColors.surfaceTint : null,
              borderRadius: BorderRadius.circular(TxRadius.sm),
              border: Border.all(color: v == current ? TxColors.primary : TxColors.border),
            ),
            child: Text(label(v), style: TxText.labelMd.copyWith(color: v == current ? TxColors.primary : TxColors.textMuted)),
          ),
        ),
      ],
    ],
  );
}
