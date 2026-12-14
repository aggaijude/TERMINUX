import 'package:flutter/material.dart';

import '../../core/models/capability.dart';
import '../../core/models/metrics.dart';
import '../../core/state/app_settings.dart';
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

/// PERF (spec §10.3): Task-Manager-style subsystem selector with a detailed panel for each.
class PerformanceScreen extends StatefulWidget {
  const PerformanceScreen({super.key, required this.active, required this.onSettings});
  final bool active;
  final VoidCallback onSettings;

  @override
  State<PerformanceScreen> createState() => _PerformanceScreenState();
}

class _PerformanceScreenState extends State<PerformanceScreen> {
  final live = LiveMetrics.instance;

  static const _names = ['CPU', 'MEMORY', 'THERMAL', 'BATTERY', 'NETWORK', 'DISPLAY'];

  @override
  void initState() {
    super.initState();
    Nav.perfSection.addListener(_onSection);
    if (widget.active) live.attach(this);
  }

  void _onSection() => setState(() {});

  @override
  void didUpdateWidget(PerformanceScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) widget.active ? live.attach(this) : live.detach(this);
  }

  @override
  void dispose() {
    Nav.perfSection.removeListener(_onSection);
    live.detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sel = Nav.perfSection.value;
    return ListenableBuilder(
      listenable: Listenable.merge([live, Caps.instance, PowerMode.instance]),
      builder: (context, _) {
        final m = live.latest ?? const Metrics({});
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: TerminalHeader(
                route: 'performance',
                title: 'PERFORMANCE',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PowerChip(),
                    SettingsGear(onTap: widget.onSettings),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(child: _selector(m, sel)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(TxSpace.page, 0, TxSpace.page, TxSpace.xl),
              sliver: SliverList.list(
                children: [
                  switch (sel) {
                    0 => _cpu(m),
                    1 => _memory(m),
                    2 => _thermal(m),
                    3 => _battery(m),
                    4 => _network(m),
                    _ => _display(m),
                  },
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------------ selector

  Widget _selector(Metrics m, int sel) {
    final vals = [
      m.cpuPct != null ? Fmt.pct(m.cpuPct) : Fmt.ghz(m.cpuAvgMhz),
      Fmt.pct(m.ramUsedPct),
      Fmt.tempC(m.cpuTempC ?? m.battTempC, digits: 0),
      m.battLevel == null ? Fmt.na : '${m.battLevel}%',
      _shortRate((m.netRxBps ?? 0) + (m.netTxBps ?? 0), m.netRxBps == null),
      m.fps != null ? '${m.fps!.round()}fps' : Fmt.hz(m.refreshHz),
    ];
    final bufs = <RingBuffer>[
      m.cpuPct != null ? live.cpuPct : live.cpuGhz,
      live.ramPct,
      m.cpuTempC != null ? live.cpuTemp : live.battTemp,
      live.battCurrent,
      live.rx,
      live.fps,
    ];
    const colors = [TxColors.primary, TxColors.ram, TxColors.warning, TxColors.primary, TxColors.network, TxColors.fps];
    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(TxSpace.page),
        itemCount: _names.length,
        separatorBuilder: (_, _) => const SizedBox(width: TxSpace.sm),
        itemBuilder: (context, i) {
          final on = i == sel;
          return GestureDetector(
            onTap: () => Nav.perfSection.value = i,
            child: Container(
              width: 104,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              decoration: BoxDecoration(
                color: on ? TxColors.surfaceTint : TxColors.surface,
                borderRadius: BorderRadius.circular(TxRadius.md),
                border: Border.all(color: on ? colors[i] : TxColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(_names[i], style: TxText.labelSm.copyWith(color: on ? colors[i] : TxColors.textMuted)),
                      const Spacer(),
                      Flexible(
                        child: Text(vals[i], style: TxText.labelSm, maxLines: 1, overflow: TextOverflow.clip),
                      ),
                    ],
                  ),
                  const Spacer(),
                  LiveLineChart(
                    data: bufs[i],
                    color: colors[i],
                    height: 16,
                    gridLines: 0,
                    max: i <= 1 && m.cpuPct != null || i == 1 ? 100 : null,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static String _shortRate(double bps, bool na) {
    if (na) return Fmt.na;
    final k = bps / 1024;
    if (k < 1000) return '${k.toStringAsFixed(0)}K';
    return '${(k / 1024).toStringAsFixed(1)}M';
  }

  // ------------------------------------------------------------------ panels

  Widget _graphCard({
    required String title,
    required String subtitle,
    required String value,
    required CapStatus badge,
    String? badgeLabel,
    required Color color,
    required RingBuffer data,
    double? max,
    String unit = '',
  }) {
    final secs = AppSettings.instance.historySec;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TxText.headlineMd),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TxText.labelSm.copyWith(color: TxColors.textMuted)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(value, style: TxText.monoStat.copyWith(color: value == Fmt.na ? TxColors.textDim : color)),
                  const SizedBox(height: 4),
                  StatusBadge(badge, label: badgeLabel),
                ],
              ),
            ],
          ),
          const SizedBox(height: TxSpace.md),
          Row(
            children: [
              Text(unit, style: TxText.labelSm.copyWith(color: TxColors.textDim)),
              const Spacer(),
              Text(max == null ? 'auto' : '${max.round()}', style: TxText.labelSm.copyWith(color: TxColors.textDim)),
            ],
          ),
          const SizedBox(height: 4),
          LiveLineChart(data: data, color: color, max: max, height: 120, gridLines: 3),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(secs >= 60 ? '${secs ~/ 60} min' : '$secs seconds', style: TxText.labelSm.copyWith(color: TxColors.textDim)),
              const Spacer(),
              Text('now', style: TxText.labelSm.copyWith(color: TxColors.textDim)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cpu(Metrics m) {
    final dev = Caps.instance.device;
    final hasPct = m.cpuPct != null;
    final cores = m.coresMhz ?? const <int>[];
    final corePct = m.corePct;
    final maxMhz = dev?.coreMaxMhz ?? const <int>[];
    final clusters = dev?.clusters ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _graphCard(
          title: hasPct ? 'CPU Utilization' : 'CPU Clock',
          subtitle: dev?.soc.isNotEmpty == true ? '${dev!.soc} · ${dev.abi}' : (dev?.abi ?? ''),
          value: hasPct ? Fmt.pct(m.cpuPct) : Fmt.ghz(m.cpuAvgMhz),
          badge: hasPct ? CapStatus.shizuku : CapStatus.live,
          badgeLabel: hasPct ? 'SHIZUKU' : 'LIVE',
          color: TxColors.primary,
          data: hasPct ? live.cpuPct : live.cpuGhz,
          max: hasPct ? 100 : null,
          unit: hasPct ? '% utilization' : 'average GHz across cores',
        ),
        if (!hasPct) ...[
          const SizedBox(height: TxSpace.sm),
          _lockNote(
            'CPU usage % needs Power Mode',
            'Android 8+ blocks /proc/stat for apps. The clock speed above is live and real.',
          ),
        ],
        SectionLabel(
          'Logical cores (0–${cores.isEmpty ? 0 : cores.length - 1})',
          trailing: StatusBadge(Caps.instance.status('cpu_freq')),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.15,
          ),
          itemCount: cores.length,
          itemBuilder: (context, i) {
            final mhz = cores[i];
            final mx = i < maxMhz.length && maxMhz[i] > 0 ? maxMhz[i] : (m.cpuMaxMhz ?? 1);
            final pct = corePct != null && i < corePct.length ? corePct[i] : null;
            final load = pct != null ? pct / 100 : (mhz <= 0 ? 0.0 : (mhz / mx).clamp(0.0, 1.0));
            final c = load >= .9 ? TxColors.critical : (load >= .7 ? TxColors.warning : TxColors.primary);
            return Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: TxColors.surface,
                borderRadius: BorderRadius.circular(TxRadius.md),
                border: Border.all(color: TxColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('C$i', style: TxText.labelSm.copyWith(color: TxColors.textMuted)),
                      const Spacer(),
                      Text(mhz <= 0 ? 'OFF' : '${(mhz / 1000).toStringAsFixed(1)}G', style: TxText.labelSm),
                    ],
                  ),
                  const Spacer(),
                  if (i < live.coreMhz.length)
                    Expanded(
                      flex: 3,
                      child: LiveLineChart(data: live.coreMhz[i], color: c, max: mx.toDouble(), height: 22, gridLines: 0),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    pct != null ? '${pct.round()}%' : '${(load * 100).round()}% clk',
                    style: TxText.labelSm.copyWith(color: c, fontSize: 9),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: TxSpace.md),
        KvGrid([
          ('Utilization', Fmt.pct(m.cpuPct)),
          ('Speed', Fmt.ghz(m.cpuAvgMhz)),
          ('Max speed', m.cpuMaxMhz == null ? Fmt.na : Fmt.ghz(m.cpuMaxMhz!.toDouble())),
          ('Cores', clusters.isEmpty ? '${cores.length}' : '${cores.length} (${clusters.map((c) => c.cores).join('+')})'),
          ('Clusters', clusters.isEmpty ? Fmt.na : clusters.map((c) => '${(c.maxMhz / 1000).toStringAsFixed(1)}G').join(' · ')),
          ('Up time', Fmt.duration(m.uptimeMs)),
          ('Kernel', dev?.kernel ?? Fmt.na),
          ('ABI', dev?.abi ?? Fmt.na),
        ]),
      ],
    );
  }

  Widget _memory(Metrics m) {
    final total = m.ramTotalMb;
    final avail = m.ramAvailMb;
    final cached = m.memCachedMb;
    final used = m.ramUsedMb;
    final swapUsed = (m.swapTotalMb != null && m.swapFreeMb != null) ? m.swapTotalMb! - m.swapFreeMb! : null;
    final hasComp = total != null && avail != null && cached != null && used != null && total > 0;
    // In use = total - available; "available" includes reclaimable cache, so split it.
    final cachedPart = hasComp ? cached.clamp(0, avail) : 0;
    final freePart = hasComp ? avail - cachedPart : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _graphCard(
          title: 'Memory',
          subtitle: total == null ? '' : '${Fmt.mb(total)} RAM',
          value: Fmt.mb(used),
          badge: Caps.instance.status('ram'),
          color: TxColors.ram,
          data: live.ramPct,
          max: 100,
          unit: '% in use',
        ),
        const SizedBox(height: TxSpace.sm),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Memory composition', style: TxText.labelMd),
                  const Spacer(),
                  hasComp
                      ? Text('${Fmt.mb(total)} total', style: TxText.labelSm.copyWith(color: TxColors.textMuted))
                      : StatusBadge(Caps.instance.status('ram_composition')),
                ],
              ),
              const SizedBox(height: TxSpace.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(TxRadius.sm),
                child: SizedBox(
                  height: 14,
                  child: hasComp
                      ? Row(
                          children: [
                            Expanded(
                              flex: used.clamp(1, total),
                              child: Container(color: TxColors.ram),
                            ),
                            Expanded(
                              flex: cachedPart.clamp(1, total),
                              child: Container(color: TxColors.cyanTintHigh),
                            ),
                            Expanded(
                              flex: freePart.clamp(1, total),
                              child: Container(color: TxColors.elevated),
                            ),
                          ],
                        )
                      : Container(color: TxColors.elevated),
                ),
              ),
              const SizedBox(height: TxSpace.sm),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  _legend(TxColors.ram, 'In use ${Fmt.mb(used)}'),
                  _legend(TxColors.cyanTintHigh, 'Cached ${hasComp ? Fmt.mb(cachedPart) : Fmt.na}'),
                  _legend(TxColors.elevated, 'Free ${hasComp ? Fmt.mb(freePart) : Fmt.na}'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: TxSpace.md),
        KvGrid([
          ('Total', Fmt.mb(total)),
          ('Available', Fmt.mb(avail)),
          ('Cached', Fmt.mb(cached)),
          ('Buffers', Fmt.mb(m.memBuffersMb)),
          ('Swap / ZRAM', m.swapTotalMb == null ? Fmt.na : '${Fmt.mb(swapUsed)} / ${Fmt.mb(m.swapTotalMb)}'),
          ('Low memory', m.raw['lowMemory'] == null ? Fmt.na : (m.lowMemory ? 'YES' : 'no')),
        ]),
      ],
    );
  }

  Widget _legend(Color c, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: c,
          border: Border.all(color: TxColors.border),
        ),
      ),
      const SizedBox(width: 4),
      Text(t, style: TxText.labelSm.copyWith(color: TxColors.textMuted)),
    ],
  );

  Widget _thermal(Metrics m) {
    final caps = Caps.instance;
    final status = m.thermalStatus;
    const steps = ['NONE', 'LIGHT', 'MOD', 'SEVERE', 'CRIT'];
    final headroom = m.thermalHeadroom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _graphCard(
          title: 'Thermal',
          subtitle: m.cpuTempC != null ? (m.cpuTempSource ?? 'cpu thermal zone') : 'battery sensor (CPU zone not exposed)',
          value: Fmt.tempC(m.cpuTempC ?? m.battTempC),
          badge: m.cpuTempC != null ? caps.status('cpu_temp') : caps.status('battery_temp'),
          color: TxColors.warning,
          data: m.cpuTempC != null ? live.cpuTemp : live.battTemp,
          unit: Fmt.fahrenheit ? 'history (°C scale)' : '°C',
        ),
        const SizedBox(height: TxSpace.md),
        KvGrid([
          ('Battery temp', Fmt.tempC(m.battTempC)),
          ('Headroom', headroom == null ? Fmt.na : '${(headroom * 100).round()}% used'),
        ]),
        const SizedBox(height: TxSpace.md),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('THERMAL STATUS LADDER', style: TxText.labelMd.copyWith(color: TxColors.textMuted)),
                  const Spacer(),
                  StatusBadge(caps.status('thermal_status')),
                ],
              ),
              const SizedBox(height: TxSpace.sm),
              Row(
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: status != null && (status.clamp(0, 4)) == i
                              ? [
                                  TxColors.primary,
                                  TxColors.warning,
                                  TxColors.warning,
                                  TxColors.critical,
                                  TxColors.critical,
                                ][i].withValues(alpha: 0.2)
                              : TxColors.elevated,
                          borderRadius: BorderRadius.circular(TxRadius.sm),
                          border: Border.all(
                            color: status != null && status.clamp(0, 4) == i
                                ? [TxColors.primary, TxColors.warning, TxColors.warning, TxColors.critical, TxColors.critical][i]
                                : TxColors.border,
                          ),
                        ),
                        child: Text(steps[i], style: TxText.labelSm.copyWith(fontSize: 9)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: TxSpace.md),
        _capRow('CPU die temp', Fmt.tempC(m.cpuTempC), 'cpu_temp'),
        const SizedBox(height: TxSpace.sm),
        _capRow('GPU usage / temp', Fmt.na, 'gpu'),
      ],
    );
  }

  Widget _battery(Metrics m) {
    final caps = Caps.instance;
    final health = switch (m.battHealth) {
      null => Fmt.na,
      2 => 'Good',
      3 => 'Overheat',
      4 => 'Dead',
      5 => 'Over voltage',
      7 => 'Cold',
      _ => 'Unknown',
    };
    final cur = m.battCurrentMa;
    final watts = (cur != null && m.battVoltageMv != null) ? (cur.abs() * m.battVoltageMv! / 1e6) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _graphCard(
          title: 'Battery',
          subtitle: Fmt.plugged(m.battPlugged),
          value: m.battLevel == null ? Fmt.na : '${m.battLevel}%',
          badge: caps.status('battery_current'),
          badgeLabel: m.battCurrentEstimated ? 'ESTIMATED' : null,
          color: TxColors.primary,
          data: live.battCurrent,
          unit: 'current mA (+ charging / − draining)',
        ),
        const SizedBox(height: TxSpace.md),
        KvGrid([
          ('Level', m.battLevel == null ? Fmt.na : '${m.battLevel}%'),
          ('Current', cur == null ? Fmt.na : '${cur.round()} mA'),
          ('Voltage', m.battVoltageMv == null ? Fmt.na : '${(m.battVoltageMv! / 1000).toStringAsFixed(2)} V'),
          ('Power', watts == null ? Fmt.na : '${watts.toStringAsFixed(1)} W'),
          ('Temperature', Fmt.tempC(m.battTempC)),
          ('Health', health),
        ]),
        if (m.battCurrentEstimated) ...[
          const SizedBox(height: TxSpace.sm),
          Text(
            '* This device reports current in mA instead of µA, so the unit is inferred: marked ESTIMATED.',
            style: TxText.bodySm,
          ),
        ],
      ],
    );
  }

  Widget _network(Metrics m) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _graphCard(
        title: 'Download',
        subtitle: 'all interfaces · TrafficStats',
        value: Fmt.bytesPerSec(m.netRxBps),
        badge: Caps.instance.status('network'),
        color: TxColors.network,
        data: live.rx,
        unit: 'bytes/s',
      ),
      const SizedBox(height: TxSpace.sm),
      _graphCard(
        title: 'Upload',
        subtitle: 'all interfaces · TrafficStats',
        value: Fmt.bytesPerSec(m.netTxBps),
        badge: Caps.instance.status('network'),
        color: TxColors.primary,
        data: live.tx,
        unit: 'bytes/s',
      ),
    ],
  );

  Widget _display(Metrics m) {
    final power = PowerMode.instance.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _graphCard(
          title: 'Frame rate',
          subtitle: 'screen composition (SurfaceFlinger)',
          value: m.fps == null ? Fmt.na : m.fps!.round().toString(),
          badge: m.fps != null ? CapStatus.experimental : (power ? CapStatus.na : CapStatus.shizuku),
          color: TxColors.fps,
          data: live.fps,
          max: m.refreshHz,
          unit: 'fps',
        ),
        const SizedBox(height: TxSpace.sm),
        if (!power)
          _lockNote(
            'FPS needs Power Mode',
            'It is read from SurfaceFlinger through Shizuku. Without it TERMINUX shows -- rather than a guess.',
          ),
        if (power && m.fpsUnsupported)
          _lockNote('FPS not supported here', 'This device\'s SurfaceFlinger doesn\'t expose the frame counter.'),
        const SizedBox(height: TxSpace.sm),
        KvGrid([
          ('Refresh rate', Fmt.hz(m.refreshHz)),
          ('Frame time', m.fps == null || m.fps! <= 0 ? Fmt.na : '${(1000 / m.fps!).toStringAsFixed(1)} ms'),
        ]),
        const SizedBox(height: TxSpace.sm),
        Text(
          'FPS here is how often the screen is recomposed. It drops when nothing changes on screen, and can differ from a game\'s internal FPS counter.',
          style: TxText.bodySm,
        ),
      ],
    );
  }

  Widget _lockNote(String title, String body) => Panel(
    color: TxColors.warning.withValues(alpha: 0.06),
    borderColor: TxColors.warning.withValues(alpha: 0.5),
    onTap: () => showPowerSheet(context),
    child: Row(
      children: [
        const Icon(Icons.bolt_outlined, color: TxColors.warning, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TxText.labelLg.copyWith(color: TxColors.warning)),
              const SizedBox(height: 2),
              Text(body, style: TxText.bodySm),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _capRow(String label, String value, String id) {
    final caps = Caps.instance;
    final st = caps.status(id);
    return Panel(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TxText.labelLg),
                const SizedBox(height: 2),
                Text(caps.reason(id), style: TxText.labelSm.copyWith(color: TxColors.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(value, style: TxText.titleMd.copyWith(color: value == Fmt.na ? TxColors.textDim : TxColors.warning)),
          const SizedBox(width: 6),
          StatusBadge(st),
        ],
      ),
    );
  }
}
