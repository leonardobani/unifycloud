import '../../l10n/app_localizations.dart';
import 'cloud_error.dart';

enum TransferStatus {
  queued,
  running,
  completed,
  failed,
  cancelled;

  static TransferStatus fromString(String? val) {
    switch (val?.toLowerCase()) {
      case 'running':
        return TransferStatus.running;
      case 'completed':
        return TransferStatus.completed;
      case 'failed':
        return TransferStatus.failed;
      case 'cancelled':
        return TransferStatus.cancelled;
      case 'queued':
      default:
        return TransferStatus.queued;
    }
  }

  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case TransferStatus.queued:
        return l10n.queued;
      case TransferStatus.running:
        return l10n.running;
      case TransferStatus.completed:
        return l10n.completed;
      case TransferStatus.failed:
        return l10n.failed;
      case TransferStatus.cancelled:
        return l10n.cancelled;
    }
  }

  String get label {
    switch (this) {
      case TransferStatus.queued:
        return 'Queued';
      case TransferStatus.running:
        return 'Running';
      case TransferStatus.completed:
        return 'Completed';
      case TransferStatus.failed:
        return 'Failed';
      case TransferStatus.cancelled:
        return 'Cancelled';
    }
  }
}

class TransferJob {

  const TransferJob({
    required this.id,
    required this.srcRemote,
    required this.srcPath,
    required this.dstRemote,
    required this.dstPath,
    this.isMove = false,
    this.status = TransferStatus.queued,
    this.bytes = 0,
    this.totalBytes = 0,
    this.filesTransferred = 0,
    this.totalFiles = 0,
    this.checks = 0,
    this.errors = 0,
    this.percentage = 0,
    this.speed = 0.0,
    this.eta = 0,
    this.error,
    this.startTime,
    this.endTime,
  });

  factory TransferJob.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic d) {
      if (d is String && d.isNotEmpty) {
        try {
          return DateTime.parse(d);
        } catch (_) {
          return null;
        }
      }
      return null;
    }

    return TransferJob(
      id: json['id'] as String? ?? '',
      srcRemote: json['src_remote'] as String? ?? '',
      srcPath: json['src_path'] as String? ?? '',
      dstRemote: json['dst_remote'] as String? ?? '',
      dstPath: json['dst_path'] as String? ?? '',
      isMove: json['is_move'] as bool? ?? false,
      status: TransferStatus.fromString(json['status'] as String?),
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      filesTransferred: (json['files_transferred'] as num?)?.toInt() ?? 0,
      totalFiles: (json['total_files'] as num?)?.toInt() ?? 0,
      checks: (json['checks'] as num?)?.toInt() ?? 0,
      errors: (json['errors'] as num?)?.toInt() ?? 0,
      percentage: (json['percentage'] as num?)?.toInt() ?? 0,
      speed: (json['speed'] as num?)?.toDouble() ?? 0.0,
      eta: (json['eta'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
      startTime: parseDate(json['start_time']),
      endTime: parseDate(json['end_time']),
    );
  }
  final String id;
  final String srcRemote;
  final String srcPath;
  final String dstRemote;
  final String dstPath;
  final bool isMove;
  final TransferStatus status;
  final int bytes;
  final int totalBytes;
  final int filesTransferred;
  final int totalFiles;
  final int checks;
  final int errors;
  final int percentage;
  final double speed;
  final int eta;
  final String? error;
  final DateTime? startTime;
  final DateTime? endTime;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'src_remote': srcRemote,
      'src_path': srcPath,
      'dst_remote': dstRemote,
      'dst_path': dstPath,
      'is_move': isMove,
      'status': status.name,
      'bytes': bytes,
      'total_bytes': totalBytes,
      if (filesTransferred > 0) 'files_transferred': filesTransferred,
      if (totalFiles > 0) 'total_files': totalFiles,
      if (checks > 0) 'checks': checks,
      if (errors > 0) 'errors': errors,
      'percentage': percentage,
      'speed': speed,
      'eta': eta,
      if (error != null) 'error': error,
      if (startTime != null) 'start_time': startTime!.toIso8601String(),
      if (endTime != null) 'end_time': endTime!.toIso8601String(),
    };
  }

  TransferJob copyWith({
    String? id,
    String? srcRemote,
    String? srcPath,
    String? dstRemote,
    String? dstPath,
    bool? isMove,
    TransferStatus? status,
    int? bytes,
    int? totalBytes,
    int? filesTransferred,
    int? totalFiles,
    int? checks,
    int? errors,
    int? percentage,
    double? speed,
    int? eta,
    String? error,
    DateTime? startTime,
    DateTime? endTime,
  }) {
    return TransferJob(
      id: id ?? this.id,
      srcRemote: srcRemote ?? this.srcRemote,
      srcPath: srcPath ?? this.srcPath,
      dstRemote: dstRemote ?? this.dstRemote,
      dstPath: dstPath ?? this.dstPath,
      isMove: isMove ?? this.isMove,
      status: status ?? this.status,
      bytes: bytes ?? this.bytes,
      totalBytes: totalBytes ?? this.totalBytes,
      filesTransferred: filesTransferred ?? this.filesTransferred,
      totalFiles: totalFiles ?? this.totalFiles,
      checks: checks ?? this.checks,
      errors: errors ?? this.errors,
      percentage: percentage ?? this.percentage,
      speed: speed ?? this.speed,
      eta: eta ?? this.eta,
      error: error ?? this.error,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
    );
  }

  static final RegExp _pathSepRegex = RegExp(r'[/\\]');

  String get fileName {
    final parts = srcPath.split(_pathSepRegex);
    return parts.isNotEmpty ? parts.last : srcPath;
  }

  bool get isActive =>
      status == TransferStatus.queued || status == TransferStatus.running;

  bool get isUpload => srcRemote.isEmpty && dstRemote.isNotEmpty;

  bool get isDownload => srcRemote.isNotEmpty && dstRemote.isEmpty;

  bool get isCloudToCloud => srcRemote.isNotEmpty && dstRemote.isNotEmpty;

  String get formattedSpeed {
    if (speed <= 0) return '0 B/s';
    if (speed < 1024) return '${speed.toStringAsFixed(0)} B/s';
    if (speed < 1024 * 1024) {
      return '${(speed / 1024).toStringAsFixed(1)} KB/s';
    }
    if (speed < 1024 * 1024 * 1024) {
      return '${(speed / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(speed / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB/s';
  }

  String get formattedProgress {
    String formatSize(int b) {
      if (b < 1024) return '$b B';
      if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
      if (b < 1024 * 1024 * 1024) {
        return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
      }
      return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }

    if (totalBytes > 0) {
      return '${formatSize(bytes)} / ${formatSize(totalBytes)}';
    }
    return formatSize(bytes);
  }

  String get formattedEta {
    if (eta <= 0 || !isActive) return '--';
    if (eta < 60) return '${eta}s';
    final mins = eta ~/ 60;
    final secs = eta % 60;
    if (mins < 60) return '${mins}m ${secs}s';
    final hours = mins ~/ 60;
    final remMins = mins % 60;
    return '${hours}h ${remMins}m';
  }

  /// Classifies the error cause if this transfer failed.
  CloudErrorType? get errorType =>
      error != null ? CloudErrorType.fromError(error) : null;

  /// Whether this failed transfer is eligible for retry (e.g. transient network glitch).
  bool get canRetry =>
      status == TransferStatus.failed &&
      (errorType == CloudErrorType.network || errorType == CloudErrorType.generic);

  /// Localized user-friendly error message.
  String? localizedErrorMessage(AppLocalizations l10n) =>
      error != null ? errorType?.localizedMessage(l10n) : null;

  /// User-friendly error message in English when no localization context is available.
  String? get friendlyErrorMessage =>
      error != null ? errorType?.userFriendlyMessage : null;
}
