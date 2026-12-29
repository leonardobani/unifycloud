import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../utils/url_utils.dart';

/// Immutable diagnostic payload prepared for pre-filled GitLab bug reporting.
class BugReportPayload {
  const BugReportPayload({
    required this.id,
    required this.title,
    required this.details,
    this.source = 'UnifyCloud',
    this.stackTrace,
    required this.timestamp,
  });

  final String id;
  final String title;
  final String details;
  final String source;
  final String? stackTrace;
  final DateTime timestamp;
}

/// Riverpod provider exposing [BugReportService].
final bugReportServiceProvider = Provider<BugReportService>((ref) {
  return BugReportService();
});

/// Sanitizes error diagnostics and builds pre-filled GitLab issue reports.
class BugReportService {
  static const String appVersion = '2.1.1+6';
  static const String gitlabNewIssueUrl =
      'https://gitlab.com/unifycloud-app/unifycloud/-/issues/new';

  static final RegExp _jsonSecretPattern = RegExp(
    r'''"(access_token|refresh_token|id_token|client_secret|password|password2|pass|salt|secret_access_key|secret_key|access_key_id|private_key|key_pem|key_file_pass|cookie|set-cookie|authorization|x-goog-drive-resource-keys|x-auth-token|api_key|apikey|sas_url|token)"\s*:\s*("([^"\\]|\\.)*"|\{[^}]*\})''',
    caseSensitive: false,
  );
  static final RegExp _iniSecretPattern = RegExp(
    r'^(\s*(?:token|pass|password|password2|salt|client_secret|secret_access_key|secret_key|access_key_id|private_key|key_pem|key_file_pass|cookie|set-cookie|authorization|x-goog-drive-resource-keys|x-auth-token|api_key|apikey|sas_url)\s*=\s*)(.+)$',
    caseSensitive: false,
    multiLine: true,
  );
  static final RegExp _inlineSecretPattern = RegExp(
    r'(\b(?:token|pass|password|password2|salt|client_secret|secret_access_key|secret_key|access_key_id|private_key|key_pem|key_file_pass|cookie|set-cookie|authorization|x-goog-drive-resource-keys|x-auth-token|api_key|apikey|sas_url)\s*[=:]\s*)(?!(?:Bearer|Basic)\s+\[REDACTED\])([^\s,;&]+)',
    caseSensitive: false,
  );
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _basicAuthHeaderPattern = RegExp(
    r'Basic\s+[A-Za-z0-9+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _urlCredentialsPattern = RegExp(
    r'((?:https?|sftp|ftp|ftps|webdav|davs?)://)([^:@/\s]+):([^@/\s]+)@',
    caseSensitive: false,
  );
  static final RegExp _querySecretPattern = RegExp(
    r'([?&](?:access_token|refresh_token|client_secret|api_key|apikey|code|password|sig|signature|token)=)([^&\s]+)',
    caseSensitive: false,
  );
  static final RegExp _unixHomePathPattern = RegExp(
    r'(/(?:var/home|home|Users)/)([^/\s:,"' "'" r')]+)',
  );
  static final RegExp _windowsHomePathPattern = RegExp(
    r'([A-Za-z]:\\Users\\)([^\\\s:,"' "'" r')]+)',
  );

  final Map<String, BugReportPayload> _reports = {};
  int _nextId = 0;

  /// Returns whether [error] represents an unexpected/critical failure worthy
  /// of prompting to open a GitLab issue rather than an expected network/quota state.
  static bool isBigError(Object? error) {
    if (error == null) return false;
    final category = CloudErrorType.fromError(error);
    switch (category) {
      case CloudErrorType.network:
      case CloudErrorType.diskSpace:
      case CloudErrorType.authExpired:
      case CloudErrorType.notFound:
      case CloudErrorType.permissionDenied:
        return false;
      case CloudErrorType.generic:
        return true;
    }
  }

  /// Redacts OAuth tokens, passwords, salts, embedded URL credentials,
  /// bearer/basic auth headers, and local user home paths from [raw].
  static String sanitizeDiagnostics(String raw) {
    var clean = raw.replaceAllMapped(
      _urlCredentialsPattern,
      (m) => '${m.group(1)}[REDACTED]@',
    );
    clean = clean.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
    clean = clean.replaceAll(_basicAuthHeaderPattern, 'Basic [REDACTED]');
    clean = clean.replaceAllMapped(
      _jsonSecretPattern,
      (m) => '"${m.group(1)}": "[REDACTED]"',
    );
    clean = clean.replaceAllMapped(
      _iniSecretPattern,
      (m) => '${m.group(1)}[REDACTED]',
    );
    clean = clean.replaceAllMapped(
      _inlineSecretPattern,
      (m) => '${m.group(1)}[REDACTED]',
    );
    clean = clean.replaceAllMapped(
      _querySecretPattern,
      (m) => '${m.group(1)}[REDACTED]',
    );
    clean = clean.replaceAllMapped(
      _unixHomePathPattern,
      (m) => '${m.group(1)}[USER]',
    );
    clean = clean.replaceAllMapped(
      _windowsHomePathPattern,
      (m) => '${m.group(1)}[USER]',
    );
    return clean.trim();
  }

  /// Builds a concise, sanitized GitLab issue title.
  static String buildIssueTitle(BugReportPayload report) {
    final sanitized = sanitizeDiagnostics(report.title)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final prefix = '[Bug] ${report.source}: ';
    final maxSummaryLen = 110 - prefix.length;
    final summary = sanitized.length > maxSummaryLen
        ? '${sanitized.substring(0, maxSummaryLen.clamp(10, 110))}...'
        : sanitized;
    return '$prefix$summary';
  }

  /// Builds sanitized Markdown diagnostics for a GitLab issue description.
  static String buildIssueDescription(BugReportPayload report) {
    final sanitizedError = sanitizeDiagnostics(report.details);
    final clippedError = sanitizedError.length > 1400
        ? '${sanitizedError.substring(0, 1400)}\n... (truncated)'
        : sanitizedError;

    final buffer = StringBuffer()
      ..writeln('### Environment')
      ..writeln('- App: UnifyCloud $appVersion')
      ..writeln(
        '- Platform: ${Platform.operatingSystem} (${Platform.operatingSystemVersion})',
      )
      ..writeln('- Source: ${report.source}')
      ..writeln('- Timestamp: ${report.timestamp.toUtc().toIso8601String()}')
      ..writeln()
      ..writeln('### Error Details')
      ..writeln('```text')
      ..writeln(clippedError)
      ..writeln('```');

    final stack = report.stackTrace?.trim();
    if (stack != null && stack.isNotEmpty) {
      final sanitizedStack = sanitizeDiagnostics(stack);
      final lines = sanitizedStack.split('\n').take(12).join('\n');
      final clippedStack =
          lines.length > 900 ? '${lines.substring(0, 900)}\n...' : lines;
      buffer
        ..writeln()
        ..writeln('### Stack Trace')
        ..writeln('```text')
        ..writeln(clippedStack)
        ..writeln('```');
    }

    buffer
      ..writeln()
      ..writeln('### Steps to Reproduce')
      ..writeln('1. ')
      ..writeln('2. ');

    return buffer.toString();
  }

  /// Builds the pre-filled GitLab `-/issues/new` URI with safe diagnostics.
  static Uri buildGitLabIssueUri(BugReportPayload report) {
    return Uri.parse(gitlabNewIssueUrl).replace(
      queryParameters: {
        'issue[title]': buildIssueTitle(report),
        'issue[description]': buildIssueDescription(report),
      },
    );
  }

  /// Registers a diagnostic report in memory so notification taps can retrieve it.
  BugReportPayload registerReport({
    required String title,
    required Object error,
    String source = 'UnifyCloud',
    StackTrace? stackTrace,
  }) {
    _nextId++;
    final id = 'bug_${_nextId}_${DateTime.now().millisecondsSinceEpoch}';
    final payload = BugReportPayload(
      id: id,
      title: title,
      details: sanitizeDiagnostics(error.toString()),
      source: source,
      stackTrace: stackTrace?.toString(),
      timestamp: DateTime.now(),
    );
    _reports[id] = payload;
    if (_reports.length > 25) {
      _reports.remove(_reports.keys.first);
    }
    return payload;
  }

  /// Looks up a previously registered report by its [id].
  BugReportPayload? getReport(String id) => _reports[id];

  /// Shows a preview/confirmation dialog with redacted diagnostics before opening GitLab.
  static Future<bool> showGitLabIssueDialog(
    BuildContext context,
    BugReportPayload report, {
    Future<bool> Function(Uri uri)? onLaunchUri,
  }) async {
    final l10n = context.l10n;
    final uri = buildGitLabIssueUri(report);
    final previewBody = buildIssueDescription(report);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colorScheme = theme.colorScheme;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.bug_report_outlined, color: colorScheme.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.reportIssueTitle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.reportIssuePrivacyNote,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 220),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        previewBody,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: previewBody));
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(l10n.errorDetailsCopied)),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: Text(l10n.copyError),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(l10n.openGitLabIssue),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return false;
    if (onLaunchUri != null) {
      return onLaunchUri(uri);
    }
    return UrlUtils.openWebUrl(uri);
  }
}
