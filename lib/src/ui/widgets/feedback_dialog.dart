import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../services/bug_report_service.dart';
import '../../utils/app_build_info.dart';
import '../../utils/url_utils.dart';
import '../screens/settings/settings_shared_widgets.dart';

/// Predefined feedback categories used to structure the email subject for
/// UnifyCloud's GitLab Service Desk inbox.
enum FeedbackTopic {
  feature,
  help,
  bug,
  other;

  String get subjectTag => switch (this) {
        FeedbackTopic.feature => '[Feature]',
        FeedbackTopic.help => '[Help]',
        FeedbackTopic.bug => '[Bug]',
        FeedbackTopic.other => '[Feedback]',
      };

  IconData get icon => switch (this) {
        FeedbackTopic.feature => Icons.lightbulb_outline_rounded,
        FeedbackTopic.help => Icons.help_outline_rounded,
        FeedbackTopic.bug => Icons.bug_report_outlined,
        FeedbackTopic.other => Icons.chat_bubble_outline_rounded,
      };

  String localizedLabel(AppLocalizations l10n) => switch (this) {
        FeedbackTopic.feature => l10n.feedbackTopicFeature,
        FeedbackTopic.help => l10n.feedbackTopicHelp,
        FeedbackTopic.bug => l10n.feedbackTopicBug,
        FeedbackTopic.other => l10n.feedbackTopicOther,
      };
}

/// Dialog enabling users to email UnifyCloud's GitLab Service Desk inbox to
/// suggest features, request help, report bugs, or share general feedback, with
/// a one-tap copy fallback when no local email client is configured.
class FeedbackDialog extends StatefulWidget {
  const FeedbackDialog({
    super.key,
    this.onLaunchMailto,
  });

  /// Optional launcher override for tests; defaults to [UrlUtils.openMailtoUri].
  final Future<bool> Function(Uri uri)? onLaunchMailto;

  static Future<void> show(
    BuildContext context, {
    Future<bool> Function(Uri uri)? onLaunchMailto,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => FeedbackDialog(onLaunchMailto: onLaunchMailto),
    );
  }

  /// Builds a properly encoded RFC 6068 `mailto:` URI targeting [supportEmail].
  static Uri buildFeedbackMailtoUri({
    required FeedbackTopic topic,
    required String topicLabel,
    required String bodyPrompt,
    String customSubject = '',
    bool includeDeviceInfo = true,
    String? buildMethodOverride,
    String? platformOverride,
    String? localeTag,
    String supportEmail = settingsSupportEmail,
  }) {
    final trimmedSubject = customSubject.trim();
    final subject = trimmedSubject.isNotEmpty
        ? '${topic.subjectTag} $trimmedSubject'
        : '${topic.subjectTag} $topicLabel';

    final bodyBuffer = StringBuffer(bodyPrompt);
    if (includeDeviceInfo) {
      final method =
          (buildMethodOverride ?? AppBuildInfo.detectBuildMethod()).trim();
      final versionTag = method.isNotEmpty
          ? 'UnifyCloud ${BugReportService.appVersion} ($method)'
          : 'UnifyCloud ${BugReportService.appVersion}';
      final platform =
          platformOverride ?? (kIsWeb ? 'web' : Platform.operatingSystem);

      bodyBuffer
        ..writeln()
        ..writeln()
        ..writeln()
        ..writeln('---')
        ..writeln('App: $versionTag')
        ..writeln('Platform: $platform');
      if (localeTag != null && localeTag.trim().isNotEmpty) {
        bodyBuffer.writeln('Locale: ${localeTag.trim()}');
      }
    }

    return UrlUtils.buildMailtoUri(
      to: supportEmail,
      subject: subject,
      body: bodyBuffer.toString(),
    );
  }

  @override
  State<FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<FeedbackDialog> {
  final TextEditingController _subjectController = TextEditingController();
  FeedbackTopic _selectedTopic = FeedbackTopic.feature;
  bool _includeDeviceInfo = true;
  bool _isLaunching = false;
  bool _launchFailed = false;
  bool _emailCopied = false;

  @override
  void dispose() {
    _subjectController.dispose();
    super.dispose();
  }

  Future<void> _copyEmailAddress(AppLocalizations l10n) async {
    await Clipboard.setData(const ClipboardData(text: settingsSupportEmail));
    if (!mounted) return;
    setState(() => _emailCopied = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.feedbackEmailCopied)),
    );
  }

  Future<void> _openEmailApp(AppLocalizations l10n) async {
    if (_isLaunching) return;
    setState(() {
      _isLaunching = true;
      _launchFailed = false;
    });

    final localeTag = Localizations.maybeLocaleOf(context)?.toLanguageTag();
    final uri = FeedbackDialog.buildFeedbackMailtoUri(
      topic: _selectedTopic,
      topicLabel: _selectedTopic.localizedLabel(l10n),
      bodyPrompt: l10n.feedbackEmailBodyPrompt,
      customSubject: _subjectController.text,
      includeDeviceInfo: _includeDeviceInfo,
      localeTag: localeTag,
    );

    final launcher = widget.onLaunchMailto ?? UrlUtils.openMailtoUri;
    final launched = await launcher(uri);

    if (!mounted) return;
    if (launched) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _isLaunching = false;
        _launchFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.mail_outline_rounded,
                      color: cs.onPrimaryContainer,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.feedbackDialogTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.feedbackDialogSubtitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                l10n.feedbackTopicLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: FeedbackTopic.values.map((topic) {
                  final isSelected = _selectedTopic == topic;
                  return ChoiceChip(
                    key: ValueKey('feedback_topic_${topic.name}'),
                    avatar: Icon(
                      topic.icon,
                      size: 16,
                      color: isSelected
                          ? cs.onSecondaryContainer
                          : cs.onSurfaceVariant,
                    ),
                    label: Text(topic.localizedLabel(l10n)),
                    selected: isSelected,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() => _selectedTopic = topic);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('feedback_subject_field'),
                controller: _subjectController,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _openEmailApp(l10n),
                decoration: InputDecoration(
                  labelText: l10n.feedbackSubjectLabel,
                  hintText: l10n.feedbackSubjectHint,
                  counterText: '',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const ValueKey('feedback_include_env_switch'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  l10n.feedbackIncludeDeviceInfo,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  l10n.feedbackIncludeDeviceInfoSubtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                value: _includeDeviceInfo,
                onChanged: (value) {
                  setState(() => _includeDeviceInfo = value);
                },
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.feedbackAddressLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const SelectableText(
                            settingsSupportEmail,
                            key: ValueKey('feedback_support_email_text'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('feedback_copy_email_button'),
                      tooltip: l10n.feedbackCopyEmailTooltip,
                      icon: Icon(
                        _emailCopied
                            ? Icons.check_rounded
                            : Icons.copy_rounded,
                        size: 18,
                        color: _emailCopied ? cs.primary : cs.onSurfaceVariant,
                      ),
                      onPressed: () => _copyEmailAddress(l10n),
                    ),
                  ],
                ),
              ),
              if (_launchFailed) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('feedback_launch_failed_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.errorContainer.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: cs.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.feedbackNoEmailAppError,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: cs.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    key: const ValueKey('feedback_dialog_close_button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.close),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('feedback_open_email_button'),
                    onPressed: _isLaunching ? null : () => _openEmailApp(l10n),
                    icon: _isLaunching
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.mail_outline_rounded, size: 18),
                    label: Text(l10n.feedbackOpenEmailApp),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
