import 'package:flutter/material.dart';

import '../core/models/capability.dart';
import '../core/theme/colors.dart';
import '../core/theme/typography.dart';

/// Bracketed monospace badge: [LIVE] [SHIZUKU] [N/A] [EXPERIMENTAL] [ESTIMATED].
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.label});

  final CapStatus status;
  final String? label;

  static Color colorOf(CapStatus s) => switch (s) {
    CapStatus.live => TxColors.primary,
    CapStatus.shizuku => TxColors.warning,
    CapStatus.experimental => TxColors.fps,
    CapStatus.estimated => TxColors.textMuted,
    CapStatus.na => TxColors.textDim,
  };

  @override
  Widget build(BuildContext context) {
    final c = colorOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TxRadius.sm),
        border: Border.all(color: c, width: 1),
      ),
      child: Text('[${label ?? status.label}]', style: TxText.labelSm.copyWith(color: c)),
    );
  }
}
