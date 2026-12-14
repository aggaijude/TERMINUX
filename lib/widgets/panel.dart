import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/models/capability.dart';
import '../core/platform/terminux_bridge.dart';
import '../core/state/power_mode.dart';
import '../core/theme/colors.dart';
import '../core/theme/typography.dart';
import 'status_badge.dart';

/// Bordered surface card used across screens.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(TxSpace.md),
    this.color,
    this.borderColor,
    this.onTap,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? TxColors.surface,
        borderRadius: BorderRadius.circular(TxRadius.lg),
        border: Border.all(color: borderColor ?? TxColors.border),
      ),
      child: child,
    );
    return onTap == null ? box : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: box);
  }
}

/// Uppercase section label with optional trailing widget.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, TxSpace.lg, 2, TxSpace.sm),
    child: Row(
      children: [
        Expanded(
          child: Text(text.toUpperCase(), style: TxText.labelMd.copyWith(color: TxColors.textMuted, letterSpacing: 1)),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Two-column key/value table (monospace values).
class KvGrid extends StatelessWidget {
  const KvGrid(this.rows, {super.key, this.columns = 2});
  final List<(String, String)> rows;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = (c.maxWidth - (columns - 1) * TxSpace.sm) / columns;
      return Wrap(
        spacing: TxSpace.sm,
        runSpacing: TxSpace.sm,
        children: [
          for (final r in rows)
            SizedBox(
              width: w,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: TxColors.surface,
                  borderRadius: BorderRadius.circular(TxRadius.md),
                  border: Border.all(color: TxColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.$1,
                      style: TxText.labelSm.copyWith(color: TxColors.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(r.$2, style: TxText.titleSm, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Outlined mono button.
class TxButton extends StatelessWidget {
  const TxButton(
    this.label, {
    super.key,
    required this.onTap,
    this.color = TxColors.primary,
    this.filled = false,
    this.dense = false,
  });
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final bool filled;
  final bool dense;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 14, vertical: dense ? 6 : 10),
      decoration: BoxDecoration(
        color: filled ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(TxRadius.md),
        border: Border.all(color: onTap == null ? TxColors.border : color),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TxText.labelLg.copyWith(
          color: filled ? TxColors.onPrimary : (onTap == null ? TxColors.textDim : color),
          letterSpacing: 1,
        ),
      ),
    ),
  );
}

/// Header chip showing BASIC / POWER MODE; tapping it opens the Power Mode sheet.
class PowerChip extends StatelessWidget {
  const PowerChip({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PowerMode.instance,
    builder: (context, _) {
      final p = PowerMode.instance;
      final c = p.connected ? TxColors.warning : TxColors.textMuted;
      return GestureDetector(
        onTap: () => showPowerSheet(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: p.connected ? TxColors.warning.withValues(alpha: 0.1) : null,
            borderRadius: BorderRadius.circular(TxRadius.sm),
            border: Border.all(color: c),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(p.connected ? Icons.bolt : Icons.bolt_outlined, size: 13, color: c),
              const SizedBox(width: 3),
              Text(p.label, style: TxText.labelSm.copyWith(color: c)),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showPowerSheet(BuildContext context) {
  PowerMode.instance.refresh();
  return showModalBottomSheet(
    context: context,
    backgroundColor: TxColors.elevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      side: BorderSide(color: TxColors.border),
    ),
    builder: (context) => ListenableBuilder(
      listenable: PowerMode.instance,
      builder: (context, _) {
        final p = PowerMode.instance;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(TxSpace.page),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('POWER MODE', style: TxText.headlineMd),
                    const Spacer(),
                    StatusBadge(p.connected ? CapStatus.live : CapStatus.shizuku, label: p.connected ? 'ACTIVE' : 'SHIZUKU'),
                  ],
                ),
                const SizedBox(height: TxSpace.sm),
                Text(p.explain, style: TxText.bodyMd),
                const SizedBox(height: TxSpace.md),
                Text(
                  'Shizuku runs a small helper with shell (adb) rights. TERMINUX only reads system stats through it: '
                  'it never kills, changes or installs anything. You can revoke it any time in the Shizuku app.',
                  style: TxText.bodySm,
                ),
                const SizedBox(height: TxSpace.lg),
                SizedBox(
                  width: double.infinity,
                  child: TxButton(p.action, filled: !p.connected, onTap: p.connected ? null : () => p.request()),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// App icon loaded from the native side (LRU-cached there and here).
class AppIcon extends StatefulWidget {
  const AppIcon({super.key, required this.pkg, required this.label, this.size = 32});
  final String? pkg;
  final String label;
  final double size;

  static final _cache = <String, Uint8List?>{};

  @override
  State<AppIcon> createState() => _AppIconState();
}

class _AppIconState extends State<AppIcon> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(AppIcon old) {
    super.didUpdateWidget(old);
    if (old.pkg != widget.pkg) _load();
  }

  void _load() {
    final pkg = widget.pkg;
    _bytes = null;
    if (pkg == null) return;
    if (AppIcon._cache.containsKey(pkg)) {
      _bytes = AppIcon._cache[pkg];
      return;
    }
    TerminuxBridge.instance
        .getAppIcon(pkg)
        .then((b) {
          if (AppIcon._cache.length > 120) AppIcon._cache.remove(AppIcon._cache.keys.first);
          AppIcon._cache[pkg] = b;
          if (mounted && widget.pkg == pkg) setState(() => _bytes = b);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    if (_bytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(TxRadius.md),
        child: Image.memory(_bytes!, width: s, height: s, gaplessPlayback: true, filterQuality: FilterQuality.medium),
      );
    }
    final letters = widget.label.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final initials = letters.isEmpty ? '?' : letters.substring(0, letters.length >= 2 ? 2 : 1).toUpperCase();
    return Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: TxColors.surfaceTint,
        borderRadius: BorderRadius.circular(TxRadius.md),
        border: Border.all(color: TxColors.border),
      ),
      child: Text(initials, style: TxText.labelMd.copyWith(color: TxColors.primary)),
    );
  }
}

/// Opens Settings (gear) – used in tab headers.
class SettingsGear extends StatelessWidget {
  const SettingsGear({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: 'Settings',
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.settings_outlined, color: TxColors.textMuted, size: 20),
  );
}
