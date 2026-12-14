import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/capability.dart';
import '../../core/models/hud_config.dart';
import '../../core/models/metrics.dart';
import '../../core/platform/terminux_bridge.dart';
import '../../core/state/caps.dart';
import '../../core/state/live_metrics.dart';
import '../../core/state/power_mode.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/panel.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/terminal_header.dart';
import '../onboarding/onboarding_screen.dart';

/// HUD Studio (spec §10.5): live preview with real values, drag-to-position map, metrics,
/// layout, style and behaviour. Every change saves (300 ms debounce) and the running HUD reloads.
class HudStudioScreen extends StatefulWidget {
  const HudStudioScreen({super.key, required this.active, required this.onSettings});
  final bool active;
  final VoidCallback onSettings;

  @override
  State<HudStudioScreen> createState() => _HudStudioScreenState();
}

class _HudStudioScreenState extends State<HudStudioScreen> {
  final _b = TerminuxBridge.instance;
  final live = LiveMetrics.instance;
  HudConfig? _cfg;
  HudStatus? _status;
  PermissionStatus _perms = PermissionStatus.empty;
  Timer? _poll;
  Timer? _debounce;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _b.getHudConfig().then((c) => mounted ? setState(() => _cfg = c) : null);
    _sync();
  }

  @override
  void didUpdateWidget(HudStudioScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  void _sync() {
    if (widget.active) {
      live.attach(this);
      _refresh();
      // Reload config too: the user may have dragged or collapsed the HUD meanwhile.
      _b.getHudConfig().then((c) => mounted && _debounce?.isActive != true ? setState(() => _cfg = c) : null);
      _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    } else {
      live.detach(this);
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _refresh() async {
    try {
      final s = await _b.getHudStatus();
      final p = await _b.getPermissions();
      if (mounted) {
        setState(() {
          _status = s;
          _perms = p;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    live.detach(this);
    _poll?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    if (on && !_perms.overlay) {
      await _b.requestPermission('overlay');
      return;
    }
    setState(() => _busy = true);
    try {
      on ? await _b.startHud() : await _b.stopHud();
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  void _update(HudConfig c, {bool keepPosition = true}) {
    setState(() => _cfg = c);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _b.saveHudConfig(c, keepPosition: keepPosition));
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _cfg;
    final st = _status;
    final on = st?.enabled ?? false;
    return ListenableBuilder(
      listenable: Listenable.merge([live, PowerMode.instance, Caps.instance]),
      builder: (context, _) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: TerminalHeader(
              route: 'hud --studio',
              title: 'HUD STUDIO',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PowerChip(),
                  SettingsGear(onTap: widget.onSettings),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(TxSpace.page),
            sliver: SliverList.list(
              children: [
                if (st != null && st.stoppedBySystem) _banner('HUD was stopped by the system.', 'RESUME', () => _toggle(true)),
                if (_perms.loaded && !_perms.overlay)
                  _banner(
                    'Display-over-apps permission is off. The HUD can\'t show.',
                    'GRANT',
                    () => _b.requestPermission('overlay'),
                  ),
                _toggleCard(st, on),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: TxSpace.sm),
                  child: Text('HUD keeps running after you close TERMINUX. Turn it off only here.', style: TxText.bodySm),
                ),
                if (cfg != null) ...[_previewArea(cfg), ..._configControls(cfg)],
                _permissionsCard(),
                const SizedBox(height: TxSpace.xl),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ top

  Widget _banner(String text, String action, VoidCallback onTap) => Container(
    margin: const EdgeInsets.only(bottom: TxSpace.md),
    padding: const EdgeInsets.all(TxSpace.md),
    decoration: BoxDecoration(
      color: TxColors.elevated,
      border: Border.all(color: TxColors.warning),
      borderRadius: BorderRadius.circular(TxRadius.md),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: TxText.labelMd.copyWith(color: TxColors.warning)),
        ),
        GestureDetector(
          onTap: onTap,
          child: Text('[$action]', style: TxText.labelMd.copyWith(color: TxColors.primary)),
        ),
      ],
    ),
  );

  Widget _toggleCard(HudStatus? st, bool on) => Panel(
    borderColor: on ? TxColors.primaryDim : null,
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: st?.running == true ? TxColors.primary : TxColors.textDim,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('HUD: ${on ? 'ON' : 'OFF'}', style: TxText.titleMd),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                st?.running == true
                    ? 'running · ${st!.pssKb == null ? '--' : Fmt.kb(st.pssKb)} PSS · '
                          '${st.cpuPct == null ? '--' : '${st.cpuPct!.toStringAsFixed(1)}%'} CPU'
                          '${st.shizuku ? ' · POWER' : ''}${_cfg?.locked == true ? ' · LOCKED' : ''}'
                    : (on ? 'starting / not responding' : 'stopped'),
                style: TxText.labelSm.copyWith(color: st?.running == true ? TxColors.primary : TxColors.textMuted),
              ),
            ],
          ),
        ),
        Switch(value: on, onChanged: _busy ? null : _toggle),
      ],
    ),
  );

  // ------------------------------------------------------------------ preview + position

  Widget _previewArea(HudConfig cfg) {
    final m = live.latest ?? const Metrics({});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Live preview'),
        Panel(
          padding: const EdgeInsets.all(TxSpace.md),
          color: TxColors.bg,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  height: 150,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(TxRadius.md),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF1B2B3A), Color(0xFF2A1E2E), Color(0xFF13261C)],
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: HudPreview(cfg: cfg, m: m),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: TxSpace.md),
              _PositionMap(
                x: cfg.posXFrac,
                y: cfg.posYFrac,
                onChanged: (x, y) => _update(cfg.copyWith(posXFrac: x, posYFrac: y, collapsed: false), keepPosition: false),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Drag the block on the phone to move the HUD. You can also drag the HUD itself, or long-press it for Move · Collapse.',
          style: TxText.bodySm,
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ controls

  List<Widget> _configControls(HudConfig cfg) {
    final power = PowerMode.instance.connected;
    CapStatus capFor(HudMetric m) => switch (m) {
      HudMetric.CPU => power ? CapStatus.shizuku : CapStatus.live,
      HudMetric.FPS => power ? CapStatus.experimental : CapStatus.shizuku,
      HudMetric.TEMP =>
        Caps.instance.status('cpu_temp') == CapStatus.live ? CapStatus.live : Caps.instance.status('battery_temp'),
      HudMetric.RAM => Caps.instance.status('ram'),
      HudMetric.NET => Caps.instance.status('network'),
      HudMetric.BATTERY => Caps.instance.status('battery_level'),
    };
    String nameFor(HudMetric m) => switch (m) {
      HudMetric.CPU => power ? 'CPU %' : 'CPU GHz',
      HudMetric.TEMP => 'TEMP',
      HudMetric.NET => 'NET ↓',
      HudMetric.BATTERY => 'BATTERY %',
      HudMetric.RAM => 'RAM %',
      HudMetric.FPS => 'FPS',
    };
    return [
      const SectionLabel('Metrics'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final m in HudMetric.values)
            _chip(nameFor(m), cfg.metrics.contains(m), () {
              final list = [...cfg.metrics];
              list.contains(m) ? list.remove(m) : list.add(m);
              if (list.isNotEmpty) _update(cfg.copyWith(metrics: list));
            }, badge: capFor(m)),
        ],
      ),
      if (!power && (cfg.metrics.contains(HudMetric.FPS)))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('FPS shows -- until Power Mode (Shizuku) is on.', style: TxText.bodySm.copyWith(color: TxColors.warning)),
        ),
      const SectionLabel('Layout'),
      Row(
        children: [
          for (final l in HudLayout.values) ...[
            if (l != HudLayout.values.first) const SizedBox(width: 6),
            Expanded(child: _layoutTile(l, cfg.layout == l, () => _update(cfg.copyWith(layout: l)))),
          ],
        ],
      ),
      const SectionLabel('Style'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Opacity', style: TxText.labelLg),
                const Spacer(),
                Text('${(cfg.opacity * 100).round()}%', style: TxText.labelLg.copyWith(color: TxColors.primary)),
              ],
            ),
            Slider(
              value: cfg.opacity,
              min: 0.3,
              max: 0.8,
              divisions: 10,
              onChanged: (v) => _update(cfg.copyWith(opacity: v)),
            ),
            Text('Capped at 80%: Android only lets touches pass through overlays up to that opacity.', style: TxText.bodySm),
            const SizedBox(height: TxSpace.md),
            Row(
              children: [
                SizedBox(width: 92, child: Text('Size', style: TxText.labelLg)),
                for (final s in HudSize.values) ...[
                  _chip(s.name, cfg.size == s, () => _update(cfg.copyWith(size: s))),
                  const SizedBox(width: 6),
                ],
              ],
            ),
            const SizedBox(height: TxSpace.sm),
            Row(
              children: [
                SizedBox(width: 92, child: Text('Background', style: TxText.labelLg)),
                for (final b in HudBg.values) ...[
                  _chip(b.name, cfg.background == b, () => _update(cfg.copyWith(background: b))),
                  const SizedBox(width: 6),
                ],
              ],
            ),
            const SizedBox(height: TxSpace.sm),
            Row(
              children: [
                SizedBox(width: 92, child: Text('Text colour', style: TxText.labelLg)),
                for (final c in const [0, 0xFF39FF88, 0xFFE2ECE6, 0xFF22D3EE, 0xFFFFB020]) ...[
                  _swatch(c, cfg.textColor == c, () => _update(cfg.copyWith(textColor: c))),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            _switchRow(
              'Colour-code by load',
              'amber ≥70%, red ≥90% · temp ≥40/45°C',
              cfg.colorByLoad,
              (v) => _update(cfg.copyWith(colorByLoad: v)),
            ),
          ],
        ),
      ),
      const SectionLabel('Behaviour'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _switchRow('Snap to edge', 'after dragging', cfg.snapToEdge, (v) => _update(cfg.copyWith(snapToEdge: v))),
            _switchRow(
              'Lock position (click-through)',
              cfg.locked
                  ? 'ON: the HUD ignores touches, so it can\'t be moved. Turn this off to drag it.'
                  : 'touches pass through the HUD to the app below',
              cfg.locked,
              (v) => _update(cfg.copyWith(locked: v)),
            ),
            const SizedBox(height: TxSpace.sm),
            Text('Update rate · slower = less battery', style: TxText.labelLg),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final iv in HudConfig.intervals) ...[
                  Expanded(
                    child: _chip(
                      iv < 1000 ? '${iv / 1000}s' : '${iv ~/ 1000}s',
                      cfg.intervalMs == iv,
                      () => _update(cfg.copyWith(intervalMs: iv)),
                      center: true,
                    ),
                  ),
                  if (iv != HudConfig.intervals.last) const SizedBox(width: 6),
                ],
              ],
            ),
            const SizedBox(height: TxSpace.md),
            Row(
              children: [
                Expanded(child: Text('HUD out of reach? Move it back to the top-left, expanded.', style: TxText.bodySm)),
                const SizedBox(width: TxSpace.sm),
                TxButton(
                  'RESET POSITION',
                  dense: true,
                  onTap: () {
                    _debounce?.cancel();
                    final c = cfg.copyWith(posXFrac: 0, posYFrac: 0.1, collapsed: false);
                    setState(() => _cfg = c);
                    _b.saveHudConfig(c, keepPosition: false);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  Widget _permissionsCard() => Padding(
    padding: const EdgeInsets.only(top: TxSpace.lg),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('PERMISSIONS', style: TxText.titleSm)),
              TxButton(
                'FULL SETUP',
                dense: true,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (ctx) => OnboardingScreen(launchLabel: '> DONE_', onLaunch: () => Navigator.of(ctx).pop()),
                    ),
                  );
                  _refresh();
                },
              ),
            ],
          ),
          const SizedBox(height: TxSpace.sm),
          _perm('Display over other apps', 'REQUIRED', _perms.overlay, 'overlay'),
          _perm('Notifications', 'REQUIRED', _perms.notifications, 'notifications'),
          _perm('Battery unrestricted', 'RECOMMENDED', _perms.batteryUnrestricted, 'battery'),
          if (_perms.oemKeepAliveRelevant)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(child: Text('${_perms.manufacturer} autostart / keep-alive', style: TxText.labelMd)),
                  TxButton('OPEN', dense: true, onTap: () => _b.openOemKeepAlive()),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  // ------------------------------------------------------------------ small widgets

  Widget _chip(String label, bool selected, VoidCallback onTap, {CapStatus? badge, bool center = false}) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? TxColors.surfaceTint : TxColors.surface,
        border: Border.all(color: selected ? TxColors.primary : TxColors.border),
        borderRadius: BorderRadius.circular(TxRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          if (selected) Text('✓ ', style: TxText.labelMd.copyWith(color: TxColors.primary)),
          Text(label, style: TxText.labelMd.copyWith(color: selected ? TxColors.primary : TxColors.textMuted)),
          if (badge != null && badge != CapStatus.live) ...[
            const SizedBox(width: 4),
            Text('[${badge.label}]', style: TxText.labelSm.copyWith(color: StatusBadge.colorOf(badge), fontSize: 8)),
          ],
        ],
      ),
    ),
  );

  Widget _swatch(int c, bool selected, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? TxColors.primary : TxColors.border, width: selected ? 2 : 1),
        gradient: c == 0
            ? const SweepGradient(colors: [TxColors.ram, TxColors.primary, TxColors.warning, TxColors.fps, TxColors.ram])
            : null,
        color: c == 0 ? null : Color(c),
      ),
    ),
  );

  Widget _layoutTile(HudLayout l, bool on, VoidCallback onTap) {
    final icon = switch (l) {
      HudLayout.PILL => Icons.horizontal_rule_rounded,
      HudLayout.STACK => Icons.view_agenda_outlined,
      HudLayout.MINI => Icons.donut_large_outlined,
      HudLayout.GRAPH => Icons.show_chart,
    };
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: on ? TxColors.surfaceTint : TxColors.surface,
          border: Border.all(color: on ? TxColors.primary : TxColors.border),
          borderRadius: BorderRadius.circular(TxRadius.md),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: on ? TxColors.primary : TxColors.textMuted),
            const SizedBox(height: 4),
            Text(
              l.name[0] + l.name.substring(1).toLowerCase(),
              style: TxText.labelSm.copyWith(color: on ? TxColors.primary : TxColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _perm(String name, String tag, bool ok, String id) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(ok ? '[✓]' : '[ ]', style: TxText.labelMd.copyWith(color: ok ? TxColors.primary : TxColors.warning)),
        const SizedBox(width: 8),
        Expanded(child: Text(name, style: TxText.labelMd)),
        Text(tag, style: TxText.labelSm.copyWith(color: TxColors.textDim)),
        const SizedBox(width: 8),
        if (!ok) TxButton('GRANT', dense: true, onTap: () => _b.requestPermission(id)),
      ],
    ),
  );

  Widget _switchRow(String title, String sub, bool v, ValueChanged<bool> onChanged) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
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
        Switch(value: v, onChanged: onChanged),
      ],
    ),
  );
}

/// Phone-shaped map; dragging the block sets posXFrac/posYFrac (saved, the HUD moves there).
class _PositionMap extends StatelessWidget {
  const _PositionMap({required this.x, required this.y, required this.onChanged});
  final double x, y;
  final void Function(double x, double y) onChanged;

  static const w = 72.0, h = 150.0, bw = 34.0, bh = 10.0, pad = 6.0;

  @override
  Widget build(BuildContext context) {
    void handle(Offset p) {
      final nx = ((p.dx - pad - bw / 2) / (w - 2 * pad - bw)).clamp(0.0, 1.0);
      final ny = ((p.dy - pad - bh / 2) / (h - 2 * pad - bh)).clamp(0.0, 1.0);
      onChanged(nx, ny);
    }

    return GestureDetector(
      onPanDown: (d) => handle(d.localPosition),
      onPanUpdate: (d) => handle(d.localPosition),
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: TxColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: TxColors.textDim, width: 1.5),
        ),
        child: Stack(
          children: [
            Positioned(
              left: pad + (w - 2 * pad - bw) * x.clamp(0.0, 1.0),
              top: pad + (h - 2 * pad - bh) * y.clamp(0.0, 1.0),
              child: Container(
                width: bw,
                height: bh,
                decoration: BoxDecoration(color: TxColors.primary, borderRadius: BorderRadius.circular(3)),
              ),
            ),
            Positioned(
              bottom: 3,
              left: 0,
              right: 0,
              child: Center(child: Container(width: 20, height: 2, color: TxColors.border)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Flutter replica of the native HudView for the Studio preview, using the same real values.
class HudPreview extends StatelessWidget {
  const HudPreview({super.key, required this.cfg, required this.m});
  final HudConfig cfg;
  final Metrics m;

  static const _metricColor = {
    HudMetric.RAM: TxColors.ram,
    HudMetric.CPU: TxColors.primary,
    HudMetric.TEMP: TxColors.warning,
    HudMetric.FPS: TxColors.fps,
    HudMetric.NET: TxColors.network,
    HudMetric.BATTERY: TxColors.primary,
  };

  double get _fs => switch (cfg.size) {
    HudSize.S => 9,
    HudSize.M => 11,
    HudSize.L => 13,
  };

  (String, double?, Color) _value(HudMetric id) {
    Color load(double? v, double amber, double red) {
      if (!cfg.colorByLoad || v == null) return _colorFor(id);
      if (v >= red) return TxColors.critical;
      if (v >= amber) return TxColors.warning;
      return _colorFor(id);
    }

    switch (id) {
      case HudMetric.RAM:
        final v = m.ramUsedPct;
        return (v == null ? '--' : '${v.round()}%', v == null ? null : v / 100, load(v, 70, 90));
      case HudMetric.CPU:
        if (m.cpuPct != null) return ('${m.cpuPct!.round()}%', m.cpuPct! / 100, load(m.cpuPct, 70, 90));
        if (m.cpuAvgMhz != null) {
          return (
            '${(m.cpuAvgMhz! / 1000).toStringAsFixed(1)}GHz',
            m.cpuMaxMhz == null ? 0 : m.cpuAvgMhz! / m.cpuMaxMhz!,
            _colorFor(id),
          );
        }
        return ('--', null, _colorFor(id));
      case HudMetric.TEMP:
        final t = m.cpuTempC ?? m.battTempC;
        return (t == null ? '--' : '${t.round()}°C', t == null ? null : (t / 60).clamp(0, 1), load(t, 40, 45));
      case HudMetric.FPS:
        return (m.fps == null ? '--' : '${m.fps!.round()}', m.fps == null ? null : m.fps! / (m.refreshHz ?? 60), _colorFor(id));
      case HudMetric.NET:
        final r = m.netRxBps;
        String s;
        if (r == null) {
          s = '--';
        } else if (r < 1024 * 1000) {
          s = '${(r / 1024).round()}K';
        } else {
          s = '${(r / 1048576).toStringAsFixed(1)}M';
        }
        return (s, r == null ? null : (r / 5e6).clamp(0, 1), _colorFor(id));
      case HudMetric.BATTERY:
        final b = m.battLevel;
        return (b == null ? '--' : '$b%', b == null ? null : b / 100, _colorFor(id));
    }
  }

  Color _colorFor(HudMetric id) => cfg.textColor != 0 ? Color(cfg.textColor) : _metricColor[id]!;

  static const _pillPrefix = {HudMetric.RAM: 'RAM ', HudMetric.CPU: 'CPU ', HudMetric.NET: '↓', HudMetric.BATTERY: 'BAT '};
  static const _label = {
    HudMetric.RAM: 'RAM',
    HudMetric.CPU: 'CPU',
    HudMetric.TEMP: 'TEMP',
    HudMetric.FPS: 'FPS',
    HudMetric.NET: 'NET',
    HudMetric.BATTERY: 'BAT',
  };

  @override
  Widget build(BuildContext context) {
    final fs = _fs;
    TextStyle st(Color c) =>
        TextStyle(fontFamily: TxText.mono, fontSize: fs, color: c, fontWeight: FontWeight.w700, height: 1.25);
    final dim = st(TxColors.textDim);
    final metrics = cfg.metrics;
    final Widget body;
    switch (cfg.layout) {
      case HudLayout.PILL:
        body = Text.rich(
          TextSpan(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) TextSpan(text: ' · ', style: dim),
                () {
                  final (v, _, c) = _value(metrics[i]);
                  final suffix = metrics[i] == HudMetric.FPS ? 'FPS' : '';
                  return TextSpan(text: '${_pillPrefix[metrics[i]] ?? ''}$v$suffix', style: st(v == '--' ? TxColors.textDim : c));
                }(),
              ],
            ],
          ),
        );
      case HudLayout.STACK:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in metrics)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: fs * 3.2,
                    child: Text(_label[id]!, style: dim),
                  ),
                  () {
                    final (v, _, c) = _value(id);
                    return Text(v, style: st(v == '--' ? TxColors.textDim : c));
                  }(),
                ],
              ),
          ],
        );
      case HudLayout.MINI:
        body = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in metrics)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: fs * 0.3),
                child: () {
                  final (v, p, c) = _value(id);
                  final d = fs * 3.2;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: d,
                        height: d,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CircularProgressIndicator(
                              value: (p ?? 0).toDouble().clamp(0, 1),
                              strokeWidth: fs * 0.22,
                              color: c,
                              backgroundColor: TxColors.border,
                            ),
                            Text(v.replaceAll('GHz', '').replaceAll('°C', '°'), style: st(c).copyWith(fontSize: fs * 0.8)),
                          ],
                        ),
                      ),
                      Text(_label[id]!, style: dim.copyWith(fontSize: fs * 0.75)),
                    ],
                  );
                }(),
              ),
          ],
        );
      case HudLayout.GRAPH:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in metrics)
              Padding(
                padding: EdgeInsets.symmetric(vertical: fs * 0.15),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: fs * 3.2,
                      child: Text(_label[id]!, style: st(_colorFor(id))),
                    ),
                    () {
                      final (v, p, c) = _value(id);
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: fs * 4.6,
                            child: Text(v, style: st(v == '--' ? TxColors.textDim : c)),
                          ),
                          CustomPaint(size: Size(fs * 5, fs), painter: _Spark(p?.toDouble(), c)),
                        ],
                      );
                    }(),
                  ],
                ),
              ),
          ],
        );
    }
    final bg = switch (cfg.background) {
      HudBg.SOLID => TxColors.bg,
      HudBg.GLASS => TxColors.bg.withValues(alpha: 0.72),
      HudBg.NONE => Colors.transparent,
    };
    return Opacity(
      opacity: cfg.opacity.clamp(0.3, 1.0),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: fs * 0.7, vertical: fs * 0.45),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(fs * 0.8),
          border: cfg.background == HudBg.NONE ? null : Border.all(color: TxColors.border),
        ),
        child: DefaultTextStyle(style: st(TxColors.text), child: body),
      ),
    );
  }
}

class _Spark extends CustomPainter {
  _Spark(this.p, this.c);
  final double? p;
  final Color c;

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()..color = TxColors.border;
    canvas.drawRect(Rect.fromLTWH(0, size.height * 0.4, size.width, size.height * 0.2), base);
    if (p == null) return;
    final fill = Paint()..color = c;
    final w = size.width * math.max(0.02, p!.clamp(0.0, 1.0));
    canvas.drawRect(Rect.fromLTWH(0, size.height * 0.4, w, size.height * 0.2), fill);
  }

  @override
  bool shouldRepaint(_Spark old) => old.p != p || old.c != c;
}
