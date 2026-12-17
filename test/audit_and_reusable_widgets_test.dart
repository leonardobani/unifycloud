import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/app_localizations.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/quick_peek_models.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/local_cloud_doc_service.dart';
import 'package:unifycloud/src/services/quick_peek_video_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/settings/settings_shared_widgets.dart';
import 'package:unifycloud/src/ui/widgets/app_dialogs.dart';
import 'package:unifycloud/src/ui/widgets/cloud_badges.dart';
import 'package:unifycloud/src/ui/widgets/explorer_state_views.dart';
import 'package:unifycloud/src/ui/widgets/inline_alert_banner.dart';
import 'package:unifycloud/src/ui/widgets/storage_quota_progress_bar.dart';
import 'package:unifycloud/src/utils/file_format_utils.dart';

class _TrackingStreamRcloneService extends RcloneService {
  _TrackingStreamRcloneService() : super();

  final List<String> stoppedStreamIds = [];
  int stopAllCalls = 0;

  @override
  Future<MediaStreamInfo> startMediaStream(Map<String, dynamic> request) async {
    return const MediaStreamInfo(
      streamId: 'stream_test_42',
      url: 'http://127.0.0.1:44444/stream/token/video.mp4',
      size: 1024,
      mimeType: 'video/mp4',
      supportsRange: true,
    );
  }

  @override
  Future<bool> stopMediaStream(String streamId) async {
    stoppedStreamIds.add(streamId);
    return true;
  }

  @override
  Future<int> stopAllMediaStreams() async {
    stopAllCalls++;
    return 1;
  }
}

class _FailingVideoPlatform implements QuickPeekVideoPlatform {
  _FailingVideoPlatform(this.errorToThrow);

  final Object errorToThrow;
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast();
  bool canceled = false;

  @override
  Stream<Map<String, dynamic>> get events => _controller.stream;

  @override
  Future<({int playerId, int textureId})> create({
    required String uri,
    bool autoPlay = true,
  }) async {
    throw errorToThrow;
  }

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> disposePlayer(int playerId) async {}

  Future<void> close() => _controller.close();
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: child),
  );
}

void main() {
  group('FileFormatUtils', () {
    test('formats bytes, dates, and durations consistently', () {
      expect(FileFormatUtils.formatBytes(0), '--');
      expect(
        FileFormatUtils.formatBytes(0, nonPositivePlaceholder: '0 B'),
        '0 B',
      );
      expect(FileFormatUtils.formatBytes(1536), '1.5 KB');
      expect(FileFormatUtils.formatBytes(1024 * 1024 * 2), '2.0 MB');
      expect(StorageQuota.formatBytes(-1), '--');
      expect(StorageQuota.formatBytes(0), '0 B');
      expect(StorageQuota.formatBytes(2048), '2.0 KB');

      expect(FileFormatUtils.formatDateTime(null), '--');
      final dt = DateTime(2026, 12, 17, 9, 5);
      expect(FileFormatUtils.formatDateTime(dt), '17/12/2026 09:05');
      expect(
        FileFormatUtils.formatDateTime(dt, isoOrder: true),
        '2026-12-17 09:05',
      );

      expect(FileFormatUtils.formatDuration(const Duration(seconds: 65)), '01:05');
      expect(
        FileFormatUtils.formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('LocalCloudDocParser XML entity decoding', () {
    test('does not double-unescape &amp;quot; inside .webloc plists', () {
      const webloc = '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
  <dict>
    <key>URL</key>
    <string>https://docs.google.com/document/d/1AbCdEfGhIjKlMnOp/edit?usp=sharing&amp;a=1&amp;quot;x</string>
  </dict>
</plist>
''';
      final uri = LocalCloudDocParser.extractCloudWebUrlFromContent(
        content: webloc,
        fileName: 'notes.webloc',
      );
      expect(uri, isNotNull);
      expect(uri!.host, 'docs.google.com');
      expect(uri.toString(), contains('&a=1'));
      expect(uri.toString(), contains('&quot;x'));
    });
  });

  group('QuickPeekVideoController stream cleanup on create failure', () {
    test('immediately revokes Go loopback stream when native create fails', () async {
      final rclone = _TrackingStreamRcloneService();
      final opener = FileOpenerService(rcloneService: rclone);
      final platform = _FailingVideoPlatform(
        PlatformException(code: 'CREATE_FAILED', message: 'Codec missing'),
      );
      addTearDown(platform.close);

      final entry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'clip.mp4',
          path: 'Videos/clip.mp4',
          isDir: false,
          size: 1024,
        ),
        remote: 'MyDrive',
        currentPath: 'Videos',
        remoteType: 'drive',
      );

      final ctrl = QuickPeekVideoController(
        entry: entry,
        rcloneService: rclone,
        fileOpenerService: opener,
        platform: platform,
      );
      await ctrl.initialize();

      expect(ctrl.value.status, QuickPeekVideoStatus.error);
      expect(rclone.stoppedStreamIds, ['stream_test_42']);
      ctrl.dispose();
    });
  });

  group('Reusable Widgets', () {
    testWidgets('ExplorerStateViews render loading, error retry, and empty state',
        (tester) async {
      var retried = false;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              const ExplorerLoadingView(
                title: 'Loading MyDrive',
                subtitle: 'Reading directory',
              ),
              CloudErrorRetryView(
                error: 'network timeout',
                onRetry: () => retried = true,
              ),
              const EmptyStateView(
                icon: Icons.folder_open_outlined,
                title: 'Empty folder',
                subtitle: 'Drop files here',
              ),
            ],
          ),
        ),
      );

      expect(find.text('Loading MyDrive'), findsOneWidget);
      expect(find.text('Reading directory'), findsOneWidget);
      expect(find.text('Empty folder'), findsOneWidget);
      expect(find.text('Drop files here'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retried, isTrue);
    });

    testWidgets('CloudSourceBadge, SharedRoleBadge, InlineAlertBanner, and DismissibleWarningBanner',
        (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              const CloudSourceBadge(
                label: 'Google Drive',
                color: Colors.blue,
                icon: Icons.cloud,
                bordered: true,
              ),
              const SharedRoleBadge(canWrite: true),
              const SharedRoleBadge(canWrite: false),
              const InlineAlertBanner(
                tone: AlertBannerTone.error,
                message: 'Failed to open mail app',
              ),
              DismissibleWarningBanner(
                message: 'Trash truncated',
                dismissTooltip: 'Close',
                onDismiss: () => dismissed = true,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Google Drive'), findsOneWidget);
      expect(find.text('Editor'), findsOneWidget);
      expect(find.text('Viewer'), findsOneWidget);
      expect(find.text('Failed to open mail app'), findsOneWidget);
      expect(find.text('Trash truncated'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(dismissed, isTrue);
    });

    testWidgets('TextPromptDialog and DestructiveConfirmDialog return user choices',
        (tester) async {
      String? promptResult;
      bool? confirmResult;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    promptResult = await TextPromptDialog.show(
                      context,
                      title: 'Rename',
                      labelText: 'Name',
                      confirmLabel: 'Save',
                      initialText: 'old.txt',
                    );
                  },
                  child: const Text('Open Prompt'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    confirmResult = await DestructiveConfirmDialog.show(
                      context,
                      title: 'Delete file',
                      message: 'Are you sure?',
                      confirmLabel: 'Delete',
                      confirmButtonKey: const ValueKey('test_confirm_delete'),
                    );
                  },
                  child: const Text('Open Confirm'),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Prompt'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'new.txt');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(promptResult, 'new.txt');

      await tester.tap(find.text('Open Confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('test_confirm_delete')));
      await tester.pumpAndSettle();
      expect(confirmResult, isTrue);
    });

    testWidgets('StorageQuotaProgressBar and ValueDropdownSettingRow render and update',
        (tester) async {
      var selectedValue = 'a';
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                const StorageQuotaProgressBar(
                  leadingText: '9.5 GB / 10.0 GB',
                  trailingText: '512.0 MB free',
                  progress: 0.95,
                  barColor: Colors.blue,
                ),
                ValueDropdownSettingRow<String>(
                  dropdownKey: const ValueKey('test_value_dropdown'),
                  leadingIcon: Icons.tune,
                  title: 'Quality',
                  subtitleText: 'Choose quality',
                  value: selectedValue,
                  options: const ['a', 'b'],
                  labelOf: (v) => v == 'a' ? 'Option A' : 'Option B',
                  onChanged: (v) => setState(() => selectedValue = v),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('9.5 GB / 10.0 GB'), findsOneWidget);
      expect(find.text('512.0 MB free'), findsOneWidget);
      expect(find.text('Option A'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('test_value_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Option B').last);
      await tester.pumpAndSettle();
      expect(selectedValue, 'b');
    });
  });
}
