import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/device_info.dart';
import '../../core/platform/terminux_bridge.dart';
import '../../core/providers.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/typography.dart';
import '../../widgets/scanlines.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/power_mode.dart';
import '../../widgets/terminal_header.dart';

/// Spec §10.1: terminal boot log (typed, under 2 s, tap to skip), then the system access
/// checklist. Every status is re-read when the app resumes, since all grants happen in system
/// screens outside TERMINUX.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, required this.onLaunch, this.launchLabel = '> LAUNCH_'});

  final VoidCallback onLaunch;
  final String launchLabel;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _boot = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..forward();
  late final AppLifecycleListener _life;
  PermissionStatus _perms = PermissionStatus.empty;
  DeviceInfo? _device;

  TerminuxBridge get _bridge => ref.read(bridgeProvider);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _refresh);
    _refresh();
    _bridge.getDeviceInfo().then((d) {
      if (mounted) setState(() => _device = d);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _boot.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final p = await _bridge.getPermissions();
    if (mounted) setState(() => _perms = p);
  }

  Future<void> _request(String name) async {
    await _bridge.requestPermission(name);
    // Runtime prompts (notifications) resume the activity; settings screens resume on return.
    // This extra check covers launchers that don't pause the activity for the dialog.
    await Future<void>.delayed(const Duration(seconds: 1));
    await _refresh();
  }

  Future<void> _openOem() async {
    final r = await _bridge.openOemKeepAlive();
    if (!mounted) return;
    if (r != 'oem') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            r == 'appDetails'
                ? 'No autostart screen found on this device; opened App info instead.'
                : 'Could not open any settings screen.',
          ),
        ),
      );
    }
  }

  List<(String, Color)> _bootLines() {
    final d = _device;
    final p = _perms;
    return [
      ('> initializing terminux v${d?.appVersion.isNotEmpty == true ? d!.appVersion : '…'}...', TxColors.primary),
      ('> kernel: ${d?.kernel.isNotEmpty == true ? d!.kernel : '…'}', TxColors.textMuted),
      ('> device: ${d == null ? '…' : '${d.model} · Android ${d.androidVersion} · ${d.soc}'}', TxColors.textMuted),
      ('> checking system access...', TxColors.textMuted),
      if (!p.loaded)
        ('> …', TxColors.textMuted)
      else if (p.allRequired)
        ('> ${p.granted}/5 capabilities granted · ready', TxColors.primary)
      else
        ('> ${p.granted}/5 capabilities granted · awaiting user', TxColors.warning),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = _device;
    final p = _perms;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TerminalHeader(
              route: 'boot --init',
              title: 'TERMINUX',
              trailing: d == null
                  ? null
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        border: Border.all(color: TxColors.border),
                        borderRadius: BorderRadius.circular(TxRadius.sm),
                      ),
                      child: Text(
                        'v${d.appVersion}-${d.abi.split('-').first}',
                        style: TxText.labelSm.copyWith(color: TxColors.textMuted),
                      ),
                    ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(TxSpace.page),
                children: [
                  GestureDetector(
                    onTap: () => _boot.value = 1, // skip
                    child: _BootLog(animation: _boot, lines: _bootLines()),
                  ),
                  const SizedBox(height: TxSpace.md),
                  AnimatedBuilder(
                    animation: _boot,
                    builder: (_, child) => AnimatedOpacity(
                      opacity: _boot.isCompleted ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(ignoring: !_boot.isCompleted, child: child),
                    ),
                    child: _checklist(p),
                  ),
                ],
              ),
            ),
            _footer(p),
          ],
        ),
      ),
    );
  }

  Widget _checklist(PermissionStatus p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text('SYSTEM ACCESS CHECKLIST', style: TxText.labelLg.copyWith(color: TxColors.textMuted)),
          ),
          Text('${PermissionStatus.requiredTotal} REQUIRED', style: TxText.labelSm.copyWith(color: TxColors.textDim)),
        ],
      ),
      const SizedBox(height: TxSpace.sm),
      _AccessCard(
        title: '1. Display over other apps',
        body: 'Required for the system-wide floating HUD.',
        granted: p.overlay,
        tag: 'REQUIRED',
        tagColor: TxColors.warning,
        action: 'ALLOW ACCESS',
        onTap: () => _request('overlay'),
      ),
      _AccessCard(
        title: '2. Usage access',
        body: 'Required for the recently-used apps list and screen-time stats.',
        granted: p.usage,
        tag: 'REQUIRED',
        tagColor: TxColors.warning,
        action: 'ALLOW ACCESS',
        onTap: () => _request('usage'),
      ),
      _AccessCard(
        title: '3. Notifications',
        body: p.notifications || !p.loaded
            ? 'Required for the HUD\'s ongoing notification.'
            : 'Denied: the HUD still runs, but Android hides its notification, so you can\'t see '
                  'or tap it to open TERMINUX.',
        granted: p.notifications,
        tag: 'REQUIRED',
        tagColor: TxColors.warning,
        action: 'ALLOW',
        onTap: () => _request('notifications'),
      ),
      _AccessCard(
        title: '4. Battery: Unrestricted',
        body: 'Stops Android from killing the HUD in the background.',
        granted: p.batteryUnrestricted,
        tag: 'RECOMMENDED',
        tagColor: TxColors.ram,
        action: 'SET UNRESTRICTED',
        actionColor: TxColors.ram,
        onTap: () => _request('battery'),
      ),
      _AccessCard(
        title: '5. Shizuku "Power Mode"',
        body: switch (p.shizuku) {
          'connected' => 'Power Mode is on: CPU %, per-app RAM, all processes and FPS are unlocked.',
          'permission' => 'Shizuku is running. Tap ALLOW and accept the Shizuku prompt.',
          'not_running' => 'Shizuku is installed but not started. Open it and start it (wireless debugging or root).',
          'unsupported' => 'Your Shizuku is too old. Update it to v11+.',
          _ => 'Unlocks CPU %, per-app RAM, processes and FPS without root. Install Shizuku first.',
        },
        granted: p.shizuku == 'connected',
        tag: switch (p.shizuku) {
          'connected' => 'ACTIVE',
          'not_installed' => 'OPTIONAL',
          _ => 'SETUP',
        },
        tagColor: p.shizuku == 'not_installed' ? TxColors.textDim : TxColors.warning,
        action: switch (p.shizuku) {
          'permission' => 'ALLOW',
          'not_running' => 'OPEN SHIZUKU',
          'unsupported' => 'UPDATE',
          _ => 'GET SHIZUKU',
        },
        actionColor: TxColors.warning,
        onTap: () async {
          await PowerMode.instance.request();
          Future.delayed(const Duration(seconds: 2), _refresh);
        },
      ),
      if (p.oemKeepAliveRelevant)
        Container(
          margin: const EdgeInsets.only(top: TxSpace.xs),
          padding: const EdgeInsets.all(TxSpace.md),
          decoration: BoxDecoration(
            color: TxColors.elevated,
            border: Border.all(color: TxColors.border),
            borderRadius: BorderRadius.circular(TxRadius.md),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_cap(p.manufacturer)} users', style: TxText.labelMd.copyWith(color: TxColors.warning)),
                    const SizedBox(height: 2),
                    Text(
                      'Enable Autostart so the HUD survives reboot and background cleanup. '
                      'Android can\'t report this setting, so check it yourself.',
                      style: TxText.bodySm,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TxSpace.sm),
              _OutlineButton(label: 'Enable Autostart', color: TxColors.text, onTap: _openOem),
            ],
          ),
        ),
    ],
  );

  Widget _footer(PermissionStatus p) => Container(
    padding: const EdgeInsets.fromLTRB(TxSpace.page, TxSpace.sm, TxSpace.page, TxSpace.md),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: TxColors.border)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.loaded && !p.allRequired)
          Padding(
            padding: const EdgeInsets.only(bottom: TxSpace.sm),
            child: Text(
              '${PermissionStatus.requiredTotal - p.requiredGranted} required access missing. '
              'TERMINUX still works, with fewer features. You can grant it later from the HUD tab.',
              style: TxText.bodySm,
              textAlign: TextAlign.center,
            ),
          ),
        SizedBox(
          width: double.infinity,
          child: GestureDetector(
            onTap: widget.onLaunch,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: TxSpace.md),
              decoration: BoxDecoration(color: TxColors.primary, borderRadius: BorderRadius.circular(TxRadius.md)),
              alignment: Alignment.center,
              child: Text(
                widget.launchLabel,
                style: TxText.titleMd.copyWith(color: TxColors.onPrimary, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  static String _cap(String s) => s.isEmpty ? 'Device' : s[0].toUpperCase() + s.substring(1);
}

/// Types the boot lines character by character as [animation] goes 0 → 1.
class _BootLog extends StatelessWidget {
  const _BootLog({required this.animation, required this.lines});
  final Animation<double> animation;
  final List<(String, Color)> lines;

  @override
  Widget build(BuildContext context) {
    final total = lines.fold<int>(0, (n, l) => n + l.$1.length);
    return Container(
      decoration: BoxDecoration(
        color: TxColors.surface,
        border: Border.all(color: TxColors.border),
        borderRadius: BorderRadius.circular(TxRadius.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: Scanlines(
        enabled: AppSettings.instance.scanlines,
        child: Padding(
          padding: const EdgeInsets.all(TxSpace.md),
          child: AnimatedBuilder(
            animation: animation,
            builder: (_, _) {
              var budget = (animation.value * total).round();
              final out = <Widget>[];
              for (final (text, color) in lines) {
                if (budget <= 0) break;
                final shown = budget >= text.length ? text : text.substring(0, budget);
                budget -= text.length;
                out.add(
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(shown + (budget < 0 ? '▌' : ''), style: TxText.labelMd.copyWith(color: color)),
                  ),
                );
              }
              // Reserve the final height so the checklist below doesn't jump while typing.
              return Stack(
                children: [
                  Opacity(
                    opacity: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (t, _) in lines)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(t, style: TxText.labelMd),
                          ),
                      ],
                    ),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: out),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AccessCard extends StatelessWidget {
  const _AccessCard({
    required this.title,
    required this.body,
    required this.granted,
    required this.tag,
    required this.tagColor,
    required this.action,
    required this.onTap,
    this.actionColor = TxColors.primary,
  });

  final String title;
  final String body;
  final bool granted;
  final String tag;
  final Color tagColor;
  final String action;
  final Color actionColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeColor = granted ? TxColors.primary : tagColor;
    return Container(
      margin: const EdgeInsets.only(bottom: TxSpace.sm),
      padding: const EdgeInsets.all(TxSpace.md),
      decoration: BoxDecoration(
        color: TxColors.surface,
        border: Border.all(color: TxColors.border),
        borderRadius: BorderRadius.circular(TxRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(title, style: TxText.titleSm)),
              const SizedBox(width: TxSpace.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: badgeColor),
                  borderRadius: BorderRadius.circular(TxRadius.sm),
                ),
                child: Text('[${granted ? 'GRANTED' : tag}]', style: TxText.labelSm.copyWith(color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: TxSpace.xs),
          Text(body, style: TxText.bodySm),
          const SizedBox(height: TxSpace.sm),
          Align(
            alignment: Alignment.centerRight,
            child: granted
                ? _OutlineButton(label: 'VERIFIED', color: TxColors.textMuted, onTap: null)
                : _OutlineButton(label: action, color: actionColor, onTap: onTap),
          ),
        ],
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({required this.label, required this.color, required this.onTap});
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: TxSpace.md, vertical: 6),
      decoration: BoxDecoration(
        color: TxColors.elevated,
        border: Border.all(color: onTap == null ? TxColors.border : color.withValues(alpha: 0.7)),
        borderRadius: BorderRadius.circular(TxRadius.sm),
      ),
      child: Text(label, style: TxText.labelMd.copyWith(color: color)),
    ),
  );
}
