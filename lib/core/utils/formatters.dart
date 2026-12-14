/// Formatting helpers. Always '.' decimals (spec §11: Locale.US-like, stable widths).
/// Every helper returns `--` for null: an unavailable value is never shown as a number.
abstract final class Fmt {
  static const na = '--';

  static String pct(double? v, {int digits = 0}) => v == null ? na : '${v.toStringAsFixed(digits)}%';

  static String mb(int? v) {
    if (v == null) return na;
    if (v >= 1024) return '${(v / 1024).toStringAsFixed(1)} GB';
    return '$v MB';
  }

  static String ghz(double? mhz) => mhz == null ? na : '${(mhz / 1000).toStringAsFixed(1)} GHz';

  static String mhz(int? v) => v == null ? na : (v <= 0 ? 'OFF' : '$v');

  /// Set from Settings (°C / °F). Conversion only; the sampled value is always Celsius.
  static bool fahrenheit = false;

  static String tempC(double? c, {int digits = 1}) {
    if (c == null) return na;
    return fahrenheit ? '${(c * 9 / 5 + 32).toStringAsFixed(digits)}°F' : '${c.toStringAsFixed(digits)}°C';
  }

  static String duration(int? ms) {
    if (ms == null) return na;
    final s = ms ~/ 1000;
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return d > 0 ? '${d}d ${two(h)}:${two(m)}:${two(sec)}' : '${two(h)}:${two(m)}:${two(sec)}';
  }

  /// Foreground time like "1h 24m" / "12m" / "<1m".
  static String screenTime(int? ms) {
    if (ms == null) return na;
    final m = ms ~/ 60000;
    if (m < 1) return '<1m';
    if (m < 60) return '${m}m';
    return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
  }

  static String ago(int? epochMs) {
    if (epochMs == null || epochMs <= 0) return na;
    final d = DateTime.now().millisecondsSinceEpoch - epochMs;
    if (d < 60000) return 'now';
    if (d < 3600000) return '${d ~/ 60000}m ago';
    if (d < 86400000) return '${d ~/ 3600000}h ago';
    return '${d ~/ 86400000}d ago';
  }

  static String kb(int? kb) {
    if (kb == null) return na;
    if (kb >= 1024 * 1024) return '${(kb / 1048576).toStringAsFixed(1)} GB';
    if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(kb >= 102400 ? 0 : 1)} MB';
    return '$kb KB';
  }

  static String bytesPerSec(double? bps) {
    if (bps == null) return na;
    final k = bps / 1024;
    if (k < 1000) return '${k.toStringAsFixed(k < 10 ? 1 : 0)} KB/s';
    final m = k / 1024;
    return '${m.toStringAsFixed(m < 10 ? 1 : 0)} MB/s';
  }

  static String hz(double? v) => v == null ? na : '${v.round()} Hz';

  static String thermalStatus(int? s) => switch (s) {
    null => na,
    0 => 'NONE',
    1 => 'LIGHT',
    2 => 'MODERATE',
    3 => 'SEVERE',
    4 => 'CRITICAL',
    5 => 'EMERGENCY',
    6 => 'SHUTDOWN',
    _ => 'UNKNOWN',
  };

  static String plugged(int? p) => switch (p) {
    null => na,
    0 => 'on battery',
    1 => 'AC',
    2 => 'USB',
    4 => 'wireless',
    8 => 'dock',
    _ => 'plugged',
  };
}
