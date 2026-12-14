/// Snapshot of `getPermissionStatus`. Re-read whenever the app resumes, because every grant
/// happens in a system screen outside TERMINUX.
class PermissionStatus {
  const PermissionStatus(this.raw);
  final Map<String, Object?> raw;

  static const empty = PermissionStatus({});

  bool get loaded => raw.isNotEmpty;
  bool get overlay => raw['overlay'] == true;
  bool get usage => raw['usage'] == true;
  bool get notifications => raw['notifications'] == true;
  bool get batteryUnrestricted => raw['batteryUnrestricted'] == true;

  /// "not_installed" | "not_running" | "unsupported" | "permission" | "connected".
  String get shizuku => (raw['shizuku'] ?? 'not_installed') as String;
  bool get oemKeepAliveRelevant => raw['oemKeepAliveRelevant'] == true;
  String get manufacturer => (raw['manufacturer'] ?? '') as String;

  int get requiredGranted => [overlay, usage, notifications].where((b) => b).length;
  static const requiredTotal = 3;
  bool get allRequired => requiredGranted == requiredTotal;

  /// Out of the 5 checklist items (3 required + battery + Shizuku).
  int get granted => requiredGranted + (batteryUnrestricted ? 1 : 0) + (shizuku == 'connected' ? 1 : 0);
}
