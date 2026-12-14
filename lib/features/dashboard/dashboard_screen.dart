import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/capability.dart';
import '../../core/models/metrics.dart';
import '../../core/platform/terminux_bridge.dart';
import '../../core/state/caps.dart';
import '../../core/state/live_metrics.dart';
import '../../core/state/nav.dart';
import '../../core/state/power_mode.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/ring_buffer.dart';
import '../../widgets/live_line_chart.dart';
import '../../widgets/panel.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/terminal_header.dart';

/// DASH (spec §10.2): system overview tiles, top RAM consumers (Power Mode), HUD card.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.active, required this.onSettings});
  final bool active;
  final VoidCallback onSettings;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final live = LiveMetrics.instance;
  Timer? _slow;
  List<Map<String, Object?>>? _top;
  HudStatus? _hud;
  int? _selfKb;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(DashboardScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _apply();
  }

  void _apply() {
    if (widget.active) {
      live.attach(this);
      _refreshSlow();
      _slow ??= Timer.periodic(const Duration(seconds: 10), (_) => _refreshSlow());
    } else {
      live.detach(this);
      _slow?.cancel();
      _slow = null;
    }
  }

  Future<void> _refreshSlow() async {
    final b = TerminuxBridge.instance;
    final hud = await b.getHudStatus();
    final self = await b.getSelfPssKb();
    List<Map<String, Object?>>? top;
    if (PowerMode.instance.connected) {
      try {
        final r = await b.getProcesses();
        final items = (r['items'] as List?)?.map((e) => Map<String, Object?>.from(e as Map)).toList();
        if (items != null) {
          // Aggregate by package (an app may run several processes).
          final agg = <String, Map<String, Object?>>{};
          for (final p in items) {
            final key = (p['pkg'] ?? p['name']) as String;
            final cur = agg[key];
            final rss = (p['rssKb'] as num?)?.toInt() ?? 0;
            if (cur == null) {
              agg[key] = {...p, 'rssKb': rss};
            } else {
              cur['rssKb'] = (cur['rssKb'] as int) + rss;
            }
          }
          top = agg.values.toList()..sort((a, b) => (b['rssKb'] as int).compareTo(a['rssKb'] as int));
          top = top.take(5).toList();
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _hud = hud;
        _selfKb = self;
        _top = top;
      });
    }
  }

  @override
  void dispose() {
    live.detach(this);
    _slow?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([live, Caps.instance, PowerMode.instance]),
      builder: (context, _) {
        final m = live.latest ?? const Metrics({});
        final dev = Caps.instance.device;
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: TerminalHeader(
                route: 'dashboard',
                title: 'SYSTEM OVERVIEW',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PowerChip(),
                    SettingsGear(onTap: widget.onSettings),
                  ],
                ),
                subtitle: Text(dev?.summary ?? '', style: TxText.labelMd.copyWith(color: TxColors.textMuted)),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(TxSpace.page),
              sliver: SliverList.list(
                children: [
                  _tiles(m),
                  const SizedBox(height: TxSpace.sm),
                  Row(
                    children: [
                      Expanded(child: _battery(m)),
                      const SizedBox(width: TxSpace.sm),
                      Expanded(child: _network(m)),
                    ],
                  ),
                  SectionLabel(
                    'Top RAM consumers',
                    trailing: Text(
                      PowerMode.instance.connected ? 'RSS · TOP 5' : '',
                      style: TxText.labelSm.copyWith(color: TxColors.textDim),
                    ),
                  ),
                  _topRam(),
                  const SectionLabel('Floating HUD'),
                  _hudCard(),
                  const SizedBox(height: TxSpace.lg),
                  Center(
                    child: Text(
                      'terminux footprint: ${_selfKb == null ? '--' : Fmt.kb(_selfKb)} RAM · ${live.latest == null ? 'idle' : 'live'}',
                      style: TxText.labelSm.copyWith(color: TxColors.textDim),
                    ),
                  ),
                  const SizedBox(height: TxSpace.lg),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _tiles(Metrics m) {
    final caps = Caps.instance;
    final hasPct = m.cpuPct != null;
    final cpu = _Tile(
      label: 'CPU',
      badge: hasPct ? CapStatus.shizuku : CapStatus.live,
      badgeLabel: hasPct ? 'SHIZUKU' : 'LIVE',
      value: hasPct ? Fmt.pct(m.cpuPct) : Fmt.ghz(m.cpuAvgMhz),
      sub: hasPct
          ? '${Fmt.ghz(m.cpuAvgMhz)} avg · ${m.coresMhz?.length ?? 0}c'
          : 'avg clock · ${m.coresMhz?.length ?? 0}c · % needs Power Mode',
      color: TxColors.primary,
      data: hasPct ? live.cpuPct : live.cpuGhz,
      max: hasPct ? 100 : null,
      onTap: () => Nav.openPerf(0),
    );
    final swap = (m.swapTotalMb != null && m.swapFreeMb != null) ? m.swapTotalMb! - m.swapFreeMb! : null;
    final ram = _Tile(
      label: 'RAM',
      badge: caps.status('ram'),
      value: Fmt.pct(m.ramUsedPct),
      sub: '${Fmt.mb(m.ramUsedMb)} / ${Fmt.mb(m.ramTotalMb)}${swap != null ? ' · ZRAM ${Fmt.mb(swap)}' : ''}',
      color: TxColors.ram,
      data: live.ramPct,
      max: 100,
      onTap: () => Nav.openPerf(1),
    );
    final useCpuTemp = m.cpuTempC != null;
    final thermalColor = switch (m.thermalStatus ?? 0) {
      >= 3 => TxColors.critical,
      >= 1 => TxColors.warning,
      _ => TxColors.warning,
    };
    final thermal = _Tile(
      label: 'THERMAL',
      badge: useCpuTemp ? caps.status('cpu_temp') : caps.status('battery_temp'),
      value: Fmt.tempC(useCpuTemp ? m.cpuTempC : m.battTempC),
      sub: '${useCpuTemp ? 'cpu' : 'battery'} · ${Fmt.thermalStatus(m.thermalStatus)}',
      color: thermalColor,
      data: useCpuTemp ? live.cpuTemp : live.battTemp,
      onTap: () => Nav.openPerf(2),
    );
    final fpsOk = m.fps != null;
    final fps = _Tile(
      label: 'FPS',
      badge: fpsOk ? CapStatus.experimental : (PowerMode.instance.connected ? CapStatus.na : CapStatus.shizuku),
      value: fpsOk ? m.fps!.round().toString() : Fmt.na,
      sub: fpsOk
          ? '${(1000 / (m.fps! <= 0 ? 1 : m.fps!)).toStringAsFixed(1)}ms · ${Fmt.hz(m.refreshHz)} cap'
          : 'display ${Fmt.hz(m.refreshHz)}${m.fpsUnsupported ? ' · not supported' : ''}',
      color: TxColors.fps,
      data: live.fps,
      onTap: () => Nav.openPerf(5),
    );
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: cpu),
            const SizedBox(width: TxSpace.sm),
            Expanded(child: ram),
          ],
        ),
        const SizedBox(height: TxSpace.sm),
        Row(
          children: [
            Expanded(child: thermal),
            const SizedBox(width: TxSpace.sm),
            Expanded(child: fps),
          ],
        ),
      ],
    );
  }

  Widget _battery(Metrics m) {
    final cur = m.battCurrentMa;
    return _Tile(
      label: 'BATTERY',
      badge: Caps.instance.status('battery_level'),
      value: m.battLevel == null ? Fmt.na : '${m.battLevel}%',
      sub: '${Fmt.plugged(m.battPlugged)}${cur != null ? ' · ${cur.round()} mA${m.battCurrentEstimated ? '*' : ''}' : ''}',
      color: TxColors.primary,
      compact: true,
      onTap: () => Nav.openPerf(3),
    );
  }

  Widget _network(Metrics m) => _Tile(
    label: 'NETWORK',
    badge: Caps.instance.status('network'),
    value: '↓${Fmt.bytesPerSec(m.netRxBps)}',
    sub: '↑${Fmt.bytesPerSec(m.netTxBps)}',
    color: TxColors.network,
    compact: true,
    onTap: () => Nav.openPerf(4),
  );

  Widget _topRam() {
    if (!PowerMode.instance.connected) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_outline, size: 16, color: TxColors.warning),
                const SizedBox(width: 6),
                Expanded(child: Text('Per-app RAM requires Shizuku', style: TxText.titleSm)),
                const StatusBadge(CapStatus.shizuku),
              ],
            ),
            const SizedBox(height: 6),
            Text('Android doesn\'t let apps see other apps\' memory. Power Mode reads it through Shizuku.', style: TxText.bodySm),
            const SizedBox(height: TxSpace.md),
            TxButton('ENABLE POWER MODE', dense: true, color: TxColors.warning, onTap: () => showPowerSheet(context)),
          ],
        ),
      );
    }
    final top = _top;
    if (top == null) {
      return Panel(
        child: Text('reading processes…', style: TxText.labelMd.copyWith(color: TxColors.textMuted)),
      );
    }
    final maxKb = top.isEmpty ? 1 : (top.first['rssKb'] as int).clamp(1, 1 << 40);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: TxSpace.md, vertical: TxSpace.sm),
      onTap: () => Nav.tab.value = 2,
      child: Column(
        children: [
          for (final p in top)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  AppIcon(pkg: p['pkg'] as String?, label: (p['label'] ?? '') as String, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text((p['label'] ?? '') as String, style: TxText.labelLg, maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: (p['rssKb'] as int) / maxKb,
                            minHeight: 3,
                            backgroundColor: TxColors.elevated,
                            color: TxColors.ram,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(Fmt.kb(p['rssKb'] as int), style: TxText.labelLg.copyWith(color: TxColors.ram)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _hudCard() {
    final h = _hud;
    final on = h?.enabled ?? false;
    final status = h == null
        ? '…'
        : !on
        ? 'HUD off'
        : h.running
        ? 'HUD active · system-wide · ${h.cpuPct == null ? '--' : '${h.cpuPct!.toStringAsFixed(1)}% CPU'}, ${h.pssKb == null ? '--' : Fmt.kb(h.pssKb)} RAM'
        : 'HUD was stopped by the system · open HUD tab to resume';
    return Panel(
      onTap: () => Nav.tab.value = 3,
      borderColor: on ? TxColors.primaryDim : null,
      child: Row(
        children: [
          Icon(Icons.layers_outlined, color: on ? TxColors.primary : TxColors.textMuted, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('FLOATING HUD', style: TxText.titleSm),
                const SizedBox(height: 2),
                Text(
                  status,
                  style: TxText.labelSm.copyWith(color: h != null && h.stoppedBySystem ? TxColors.warning : TxColors.textMuted),
                ),
              ],
            ),
          ),
          Switch(
            value: on,
            onChanged: h == null
                ? null
                : (v) async {
                    final b = TerminuxBridge.instance;
                    try {
                      v ? await b.startHud() : await b.stopHud();
                    } catch (_) {
                      Nav.tab.value = 3; // missing overlay permission: HUD tab explains it
                    }
                    Future.delayed(const Duration(milliseconds: 600), _refreshSlow);
                  },
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.badge,
    this.badgeLabel,
    required this.value,
    required this.sub,
    required this.color,
    this.data,
    this.max,
    this.compact = false,
    this.onTap,
  });
  final String label;
  final CapStatus badge;
  final String? badgeLabel;
  final String value;
  final String sub;
  final Color color;
  final RingBuffer? data;
  final double? max;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: TxText.labelMd.copyWith(color: TxColors.textMuted, letterSpacing: 1)),
            ),
            StatusBadge(badge, label: badgeLabel),
          ],
        ),
        SizedBox(height: compact ? 6 : 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: (compact ? TxText.headlineMd : TxText.monoStat).copyWith(color: value == Fmt.na ? TxColors.textDim : color),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          style: TxText.labelSm.copyWith(color: TxColors.textMuted),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (data != null) ...[
          const SizedBox(height: 8),
          LiveLineChart(data: data!, color: color, max: max, height: 28, gridLines: 0),
        ],
      ],
    ),
  );
}
