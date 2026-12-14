import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/capability.dart';
import '../../core/platform/terminux_bridge.dart';
import '../../core/state/power_mode.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/panel.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/terminal_header.dart';

/// PROCS (spec §10.4). Power Mode: every process from `ps -A` (RSS, avg CPU, state), grouped.
/// Basic mode: today's apps from UsageStats (screen time, last used); RAM is shown as `--`.
/// TERMINUX never kills apps: the detail sheet links to the system App info page instead.
class ProcessesScreen extends StatefulWidget {
  const ProcessesScreen({super.key, required this.active, required this.onSettings});
  final bool active;
  final VoidCallback onSettings;

  @override
  State<ProcessesScreen> createState() => _ProcessesScreenState();
}

enum _Sort { ram, cpu, name, recent }

class _ProcessesScreenState extends State<ProcessesScreen> {
  final _b = TerminuxBridge.instance;
  Timer? _timer;
  bool _holding = false;
  String _mode = 'basic';
  bool _needsUsage = false;
  bool _binding = false;
  List<Map<String, Object?>>? _items;
  _Sort _sort = _Sort.ram;
  String _filter = 'all';
  String _query = '';
  bool _searching = false;
  final _collapsed = <String>{};

  @override
  void initState() {
    super.initState();
    PowerMode.instance.addListener(_onPower);
    _apply();
  }

  @override
  void didUpdateWidget(ProcessesScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _apply();
  }

  void _onPower() {
    if (!widget.active) return;
    _release();
    _apply();
  }

  void _apply() {
    if (widget.active) {
      if (PowerMode.instance.connected && !_holding) {
        _b.acquirePower();
        _holding = true;
      }
      _load();
      _timer ??= Timer.periodic(const Duration(seconds: 3), (_) => _load());
    } else {
      _timer?.cancel();
      _timer = null;
      _release();
    }
  }

  void _release() {
    if (_holding) {
      _b.releasePower();
      _holding = false;
    }
  }

  Future<void> _load() async {
    try {
      final r = await _b.getProcesses();
      if (!mounted) return;
      setState(() {
        _mode = (r['mode'] as String?) ?? 'basic';
        _needsUsage = r['needsUsage'] == true;
        _binding = r['binding'] == true;
        final items = r['items'] as List?;
        _items = items?.map((e) => Map<String, Object?>.from(e as Map)).toList();
        if (_mode == 'basic' && _sort != _Sort.recent && _sort != _Sort.name) _sort = _Sort.recent;
        if (_mode == 'power' && _sort == _Sort.recent) _sort = _Sort.ram;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    PowerMode.instance.removeListener(_onPower);
    _timer?.cancel();
    _release();
    super.dispose();
  }

  bool get _power => _mode == 'power';

  @override
  Widget build(BuildContext context) {
    final items = _visible();
    final groups = <String, List<Map<String, Object?>>>{'apps': [], 'background': [], 'system': []};
    for (final p in items) {
      groups[(p['group'] ?? 'apps') as String]?.add(p);
    }
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: TerminalHeader(
            route: 'ps -aux',
            title: 'PROCESSES',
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
          padding: const EdgeInsets.fromLTRB(TxSpace.page, TxSpace.md, TxSpace.page, 0),
          sliver: SliverList.list(
            children: [
              if (!_power) _basicBanner(),
              _toolbar(),
              const SizedBox(height: TxSpace.sm),
              if (_power || _filter == 'all') _columnsHeader(),
            ],
          ),
        ),
        if (_items == null)
          SliverToBoxAdapter(child: _empty())
        else
          for (final g in const ['apps', 'background', 'system'])
            if (groups[g]!.isNotEmpty) ...[
              SliverToBoxAdapter(child: _groupHeader(g, groups[g]!.length)),
              if (!_collapsed.contains(g))
                SliverList.builder(itemCount: groups[g]!.length, itemBuilder: (context, i) => _row(groups[g]![i])),
            ],
        const SliverToBoxAdapter(child: SizedBox(height: TxSpace.xl)),
      ],
    );
  }

  List<Map<String, Object?>> _visible() {
    var list = List<Map<String, Object?>>.from(_items ?? const []);
    if (_filter != 'all') {
      list = list.where((p) {
        if (_filter == 'fg') return p['group'] == 'apps';
        if (_filter == 'bg') return p['group'] == 'background';
        return p['group'] == 'system';
      }).toList();
    }
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list = list
          .where(
            (p) =>
                ((p['label'] ?? '') as String).toLowerCase().contains(q) ||
                ((p['name'] ?? p['pkg'] ?? '') as String).toLowerCase().contains(q),
          )
          .toList();
    }
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    double d(Object? v) => (v as num?)?.toDouble() ?? 0;
    switch (_sort) {
      case _Sort.ram:
        list.sort((a, b) => n(b['rssKb']).compareTo(n(a['rssKb'])));
      case _Sort.cpu:
        list.sort((a, b) => d(b['cpuPct']).compareTo(d(a['cpuPct'])));
      case _Sort.name:
        list.sort((a, b) => ((a['label'] ?? '') as String).toLowerCase().compareTo(((b['label'] ?? '') as String).toLowerCase()));
      case _Sort.recent:
        list.sort((a, b) => n(b['lastUsed']).compareTo(n(a['lastUsed'])));
    }
    return list;
  }

  Widget _basicBanner() => Padding(
    padding: const EdgeInsets.only(bottom: TxSpace.md),
    child: Panel(
      color: TxColors.warning.withValues(alpha: 0.06),
      borderColor: TxColors.warning.withValues(alpha: 0.5),
      child: Row(
        children: [
          const Icon(Icons.bolt_outlined, color: TxColors.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Basic mode: apps used today. Per-app RAM, CPU and all processes need Power Mode (Shizuku).',
              style: TxText.bodySm.copyWith(color: TxColors.text),
            ),
          ),
          const SizedBox(width: 8),
          TxButton('ENABLE', dense: true, color: TxColors.warning, onTap: () => showPowerSheet(context)),
        ],
      ),
    ),
  );

  Widget _toolbar() {
    final sorts = _power ? const [_Sort.ram, _Sort.cpu, _Sort.name] : const [_Sort.recent, _Sort.name];
    String sortName(_Sort s) => switch (s) {
      _Sort.ram => 'RAM',
      _Sort.cpu => 'CPU',
      _Sort.name => 'NAME',
      _Sort.recent => 'LAST USED',
    };
    final filters = _power
        ? const [('all', 'All'), ('fg', 'Apps'), ('bg', 'Background'), ('sys', 'System')]
        : const [('all', 'All'), ('fg', 'Apps'), ('sys', 'System')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _searching
                  ? TextField(
                      autofocus: true,
                      style: TxText.labelLg,
                      cursorColor: TxColors.primary,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixText: '\$ grep ',
                        prefixStyle: TxText.labelLg.copyWith(color: TxColors.primaryDim),
                        hintText: 'name or package',
                        hintStyle: TxText.labelLg.copyWith(color: TxColors.textDim),
                        border: InputBorder.none,
                      ),
                      onChanged: (v) => setState(() => _query = v.trim()),
                    )
                  : Wrap(
                      spacing: 6,
                      children: [
                        for (final s in sorts)
                          _chip('${sortName(s)}${_sort == s ? ' ▼' : ''}', _sort == s, () => setState(() => _sort = s)),
                      ],
                    ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(_searching ? Icons.close : Icons.search, size: 20, color: TxColors.textMuted),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query = '';
              }),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in filters) ...[
                _chip(f.$2, _filter == f.$1, () => setState(() => _filter = f.$1), color: TxColors.ram),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(String t, bool on, VoidCallback tap, {Color color = TxColors.primary}) => GestureDetector(
    onTap: tap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: on ? color.withValues(alpha: 0.12) : TxColors.surface,
        borderRadius: BorderRadius.circular(TxRadius.sm),
        border: Border.all(color: on ? color : TxColors.border),
      ),
      child: Text(t, style: TxText.labelMd.copyWith(color: on ? color : TxColors.textMuted)),
    ),
  );

  Widget _columnsHeader() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text('NAME', style: TxText.labelSm.copyWith(color: TxColors.textDim)),
        ),
        SizedBox(
          width: 62,
          child: Text(
            _power ? 'RAM' : 'TODAY',
            textAlign: TextAlign.right,
            style: TxText.labelSm.copyWith(color: TxColors.textDim),
          ),
        ),
        SizedBox(
          width: 56,
          child: Text(
            _power ? 'CPU avg' : 'USED',
            textAlign: TextAlign.right,
            style: TxText.labelSm.copyWith(color: TxColors.textDim),
          ),
        ),
        if (_power)
          SizedBox(
            width: 48,
            child: Text(
              'STATE',
              textAlign: TextAlign.right,
              style: TxText.labelSm.copyWith(color: TxColors.textDim),
            ),
          ),
      ],
    ),
  );

  Widget _groupHeader(String g, int n) {
    final name = switch (g) {
      'apps' => 'Apps',
      'background' => 'Background processes',
      _ => 'System',
    };
    final open = !_collapsed.contains(g);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => open ? _collapsed.add(g) : _collapsed.remove(g)),
      child: Container(
        margin: const EdgeInsets.fromLTRB(TxSpace.page, TxSpace.md, TxSpace.page, 4),
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: TxColors.border)),
        ),
        child: Row(
          children: [
            Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16, color: TxColors.primary),
            const SizedBox(width: 4),
            Text('$name ($n)', style: TxText.labelLg.copyWith(color: TxColors.primary)),
          ],
        ),
      ),
    );
  }

  Widget _row(Map<String, Object?> p) {
    final label = (p['label'] ?? '') as String;
    final pkg = p['pkg'] as String?;
    final sub = _power ? ((p['name'] ?? '') as String) : (pkg ?? '');
    final rss = (p['rssKb'] as num?)?.toInt();
    final cpu = (p['cpuPct'] as num?)?.toDouble();
    final state = (p['state'] ?? '') as String;
    final mutedStyle = TxText.labelMd.copyWith(color: TxColors.textMuted);
    return InkWell(
      onTap: pkg == null ? null : () => _openDetail(pkg, label),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: TxSpace.page + 4, vertical: 7),
        child: Row(
          children: [
            AppIcon(pkg: pkg, label: label, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TxText.labelLg, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    sub,
                    style: TxText.labelSm.copyWith(color: TxColors.textDim),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 62,
              child: Text(
                _power ? Fmt.kb(rss).replaceAll(' ', '') : Fmt.screenTime((p['foregroundMs'] as num?)?.toInt()),
                textAlign: TextAlign.right,
                style: TxText.labelLg.copyWith(color: _power ? TxColors.ram : TxColors.text),
              ),
            ),
            SizedBox(
              width: 56,
              child: Text(
                _power ? (cpu == null ? Fmt.na : '${cpu.toStringAsFixed(1)}%') : Fmt.ago((p['lastUsed'] as num?)?.toInt()),
                textAlign: TextAlign.right,
                style: mutedStyle,
              ),
            ),
            if (_power)
              SizedBox(
                width: 48,
                child: Text(
                  state,
                  textAlign: TextAlign.right,
                  style: TxText.labelSm.copyWith(color: state == 'RUN' ? TxColors.primary : TxColors.textDim),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    final String title;
    final String body;
    Widget? action;
    if (_binding) {
      title = 'Starting Power Mode…';
      body = 'Connecting to the Shizuku shell.';
    } else if (_needsUsage) {
      title = 'Usage access needed';
      body = 'Basic mode lists the apps you used today. Allow Usage access, or enable Power Mode to see every process.';
      action = TxButton(
        'ALLOW USAGE ACCESS',
        dense: true,
        onTap: () async {
          await _b.requestPermission('usage');
        },
      );
    } else {
      title = 'Loading…';
      body = '';
    }
    return Padding(
      padding: const EdgeInsets.all(TxSpace.page),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TxText.titleSm),
            if (body.isNotEmpty) ...[const SizedBox(height: 6), Text(body, style: TxText.bodySm)],
            if (action != null) ...[const SizedBox(height: TxSpace.md), action],
          ],
        ),
      ),
    );
  }

  void _openDetail(String pkg, String label) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: TxColors.elevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        side: BorderSide(color: TxColors.border),
      ),
      builder: (_) => AppDetailSheet(pkg: pkg, label: label),
    );
  }
}

/// App detail bottom sheet (spec §10.5).
class AppDetailSheet extends StatefulWidget {
  const AppDetailSheet({super.key, required this.pkg, required this.label});
  final String pkg;
  final String label;

  @override
  State<AppDetailSheet> createState() => _AppDetailSheetState();
}

class _AppDetailSheetState extends State<AppDetailSheet> {
  Map<String, Object?>? _d;

  @override
  void initState() {
    super.initState();
    TerminuxBridge.instance
        .getAppDetail(widget.pkg)
        .then((d) {
          if (mounted) setState(() => _d = d);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final power = d?['mode'] == 'power';
    final mem = d?['mem'] is Map ? Map<String, Object?>.from(d!['mem'] as Map) : null;
    final usage = d?['usage'] is Map ? Map<String, Object?>.from(d!['usage'] as Map) : null;
    int? k(String key) => (mem?[key] as num?)?.toInt();
    final running = mem?['running'] == true;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(TxSpace.page, TxSpace.sm, TxSpace.page, TxSpace.page),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: TxColors.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: TxSpace.md),
            Row(
              children: [
                AppIcon(pkg: widget.pkg, label: widget.label, size: 44),
                const SizedBox(width: TxSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (d?['label'] ?? widget.label) as String,
                        style: TxText.headlineMd,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          widget.pkg,
                          if (mem?['pid'] != null) 'PID ${mem!['pid']}',
                          if (d?['version'] != null) 'v${d!['version']}',
                        ].join(' · '),
                        style: TxText.labelSm.copyWith(color: TxColors.textMuted),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
                if (power) StatusBadge(running ? CapStatus.live : CapStatus.na, label: running ? 'RUNNING' : 'NOT RUNNING'),
              ],
            ),
            const SizedBox(height: TxSpace.lg),
            if (d == null)
              const Padding(
                padding: EdgeInsets.all(TxSpace.lg),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else ...[
              KvGrid([
                ('Total PSS', power ? Fmt.kb(k('totalPssKb')) : Fmt.na),
                ('Private dirty', power ? Fmt.kb(k('privateDirtyKb')) : Fmt.na),
                ('Java heap', power ? Fmt.kb(k('javaHeapKb')) : Fmt.na),
                ('Native heap', power ? Fmt.kb(k('nativeHeapKb')) : Fmt.na),
                ('Screen time 24h', Fmt.screenTime((usage?['foregroundMs'] as num?)?.toInt())),
                ('Last used', Fmt.ago((usage?['lastUsed'] as num?)?.toInt())),
              ]),
              if (!power) ...[
                const SizedBox(height: TxSpace.sm),
                Row(
                  children: [
                    const StatusBadge(CapStatus.shizuku),
                    const SizedBox(width: 6),
                    Expanded(child: Text('Memory details need Power Mode.', style: TxText.bodySm)),
                  ],
                ),
              ],
            ],
            const SizedBox(height: TxSpace.lg),
            SizedBox(
              width: double.infinity,
              child: TxButton('OPEN SYSTEM APP INFO', filled: true, onTap: () => TerminuxBridge.instance.openAppInfo(widget.pkg)),
            ),
            const SizedBox(height: TxSpace.sm),
            Text(
              'Android doesn\'t allow apps to end other apps. Use Force stop in system settings.',
              style: TxText.bodySm,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
