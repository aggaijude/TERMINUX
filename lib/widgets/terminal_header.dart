import 'dart:async';

import 'package:flutter/material.dart';

import '../core/state/app_settings.dart';
import '../core/theme/colors.dart';
import '../core/theme/typography.dart';
import 'scanlines.dart';

/// `root@terminux:~$ <route>` prompt above a title with a blinking block cursor (1000 ms steps).
class TerminalHeader extends StatelessWidget {
  const TerminalHeader({super.key, required this.route, required this.title, this.trailing, this.subtitle});

  final String route;
  final String title;
  final Widget? trailing;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    return Scanlines(
      enabled: AppSettings.instance.scanlines,
      child: Container(
        padding: const EdgeInsets.fromLTRB(TxSpace.page, TxSpace.lg, TxSpace.page, TxSpace.md),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: TxColors.border)),
        ),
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
                      Text('root@terminux:~\$ $route', style: TxText.labelMd.copyWith(color: TxColors.primaryDim)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(title, style: TxText.headlineLg, overflow: TextOverflow.ellipsis),
                          ),
                          const _BlinkCursor(),
                        ],
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            if (subtitle != null) ...[const SizedBox(height: TxSpace.sm), subtitle!],
          ],
        ),
      ),
    );
  }
}

class _BlinkCursor extends StatefulWidget {
  const _BlinkCursor();
  @override
  State<_BlinkCursor> createState() => _BlinkCursorState();
}

class _BlinkCursorState extends State<_BlinkCursor> {
  bool _on = true;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() => _on = !_on));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Opacity(
      opacity: _on ? 1 : 0,
      child: Text('▌', style: TxText.headlineLg.copyWith(color: TxColors.primary)),
    ),
  );
}
