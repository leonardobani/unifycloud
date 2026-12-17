import 'dart:math' as math;

/// Shared human-readable formatting helpers for file sizes, timestamps, and
/// media durations across Explorer, Global Search, Home, Context Menus, and
/// QuickPeek.
abstract final class FileFormatUtils {
  static const List<String> _byteSuffixes = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];

  /// Formats a byte count into a human-readable string (e.g. `1.4 MB`).
  ///
  /// When [bytes] is `<= 0`, returns [nonPositivePlaceholder] (defaults to
  /// `'--'` for file rows; pass `'0 B'` for storage quota displays).
  static String formatBytes(
    int bytes, {
    String nonPositivePlaceholder = '--',
    bool integerForBytes = false,
  }) {
    if (bytes <= 0) return nonPositivePlaceholder;
    var index = 0;
    var value = bytes.toDouble();
    while (value >= 1024 && index < _byteSuffixes.length - 1) {
      value /= 1024;
      index++;
    }
    if (integerForBytes && index == 0) {
      return '$bytes B';
    }
    return '${value.toStringAsFixed(1)} ${_byteSuffixes[index]}';
  }

  /// Formats [dt] into a compact local timestamp (`dd/MM/yyyy HH:mm` by default,
  /// or `yyyy-MM-dd HH:mm` when [isoOrder] is `true`).
  static String formatDateTime(
    DateTime? dt, {
    bool isoOrder = false,
    String emptyPlaceholder = '--',
  }) {
    if (dt == null) return emptyPlaceholder;
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year;
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    if (isoOrder) {
      return '$y-$m-$d $h:$min';
    }
    return '$d/$m/$y $h:$min';
  }

  /// Formats a media [Duration] as `mm:ss` or `h:mm:ss`.
  static String formatDuration(Duration d) {
    final totalSeconds = math.max(0, d.inSeconds);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
  }
}
