import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/services/bug_report_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BugReportService Unit Tests', () {
    test('isBigError distinguishes expected operational failures from unexpected/generic errors', () {
      expect(BugReportService.isBigError(null), isFalse);
      expect(
        BugReportService.isBigError(Exception('SocketException: Failed host lookup')),
        isFalse,
      );
      expect(
        BugReportService.isBigError(Exception('HTTP 401 unauthorized token expired')),
        isFalse,
      );
      expect(
        BugReportService.isBigError(Exception('No space left on device (ENOSPC)')),
        isFalse,
      );
      expect(
        BugReportService.isBigError(Exception('Object not found 404')),
        isFalse,
      );
      expect(
        BugReportService.isBigError(Exception('403 Forbidden permission denied')),
        isFalse,
      );

      expect(
        BugReportService.isBigError(StateError('librclone unexpected panic in Go FFI')),
        isTrue,
      );
      expect(
        BugReportService.isBigError(Exception('Unhandled null check operator in transfer worker')),
        isTrue,
      );
    });

    test('sanitizeDiagnostics strips OAuth tokens, INI secrets, Bearer tokens, and URL params', () {
      const raw = '''
Error authenticating with Bearer ya29.superSecretBearerToken123:
{"access_token": "secret_access_1", "refresh_token": "secret_refresh_2", "password": "pw"}
token = {"access_token":"nested_tok"}
pass = obscured_pw
https://oauth.example.com/cb?code=auth_code_99&client_secret=my_secret_xyz&state=ok
''';
      final sanitized = BugReportService.sanitizeDiagnostics(raw);
      expect(sanitized, isNot(contains('ya29.superSecretBearerToken123')));
      expect(sanitized, isNot(contains('secret_access_1')));
      expect(sanitized, isNot(contains('secret_refresh_2')));
      expect(sanitized, isNot(contains('nested_tok')));
      expect(sanitized, isNot(contains('obscured_pw')));
      expect(sanitized, isNot(contains('auth_code_99')));
      expect(sanitized, isNot(contains('my_secret_xyz')));
      expect(sanitized, contains('[REDACTED]'));
      expect(sanitized, contains('state=ok'));
    });

    test('buildGitLabIssueUri encodes safe title and redacted environment markdown', () {
      final service = BugReportService();
      final report = service.registerReport(
        title: 'Download crashed in worker',
        error: Exception('Unexpected FFI failure password = topsecret'),
        source: 'Download',
        stackTrace: StackTrace.current,
      );

      expect(service.getReport(report.id), same(report));
      final uri = BugReportService.buildGitLabIssueUri(report);
      expect(uri.scheme, 'https');
      expect(uri.host, 'gitlab.com');
      expect(uri.path, '/unifycloud-app/unifycloud/-/issues/new');
      expect(uri.queryParameters['issue[title]'], startsWith('[Bug] Download:'));
      expect(
        uri.queryParameters['issue[description]'],
        contains('Unexpected FFI failure'),
      );
      expect(uri.queryParameters['issue[description]'], isNot(contains('topsecret')));
    });

    test('registerReport caps retained reports at 25', () {
      final service = BugReportService();
      String? firstId;
      for (var i = 0; i < 27; i++) {
        final payload = service.registerReport(
          title: 'Err $i',
          error: Exception('Boom $i'),
        );
        firstId ??= payload.id;
      }
      expect(service.getReport(firstId!), isNull);
    });

    test('sanitizeDiagnostics redacts URL credentials, Basic auth, password2, and home paths', () {
      const proto = 'https://';
      const testUser = 'alice';
      const testPass = 'super_secret_pw';
      const testBasic = 'YWxpY2U6' 'c2VjcmV0';
      const raw =
          'Failed connecting to $proto$testUser:$testPass@nextcloud.example.com/dav\n'
          'Authorization: Basic $testBasic\n'
          'password2 = my_vault_salt_99\n'
          'secret_access_key = AWS_SECRET_XYZ\n'
          'local path: /home/leonardo/Documents/private.txt and C:\\Users\\leonardo\\Desktop\\key.pem\n';
      final cleaned = BugReportService.sanitizeDiagnostics(raw);
      expect(cleaned, isNot(contains('super_secret_pw')));
      expect(cleaned, isNot(contains('YWxpY2U6c2VjcmV0')));
      expect(cleaned, isNot(contains('my_vault_salt_99')));
      expect(cleaned, isNot(contains('AWS_SECRET_XYZ')));
      expect(cleaned, isNot(contains('/home/leonardo')));
      expect(cleaned, isNot(contains(r'C:\Users\leonardo')));
      expect(cleaned, contains('https://[REDACTED]@nextcloud.example.com/dav'));
      expect(cleaned, contains('Basic [REDACTED]'));
      expect(cleaned, contains('/home/[USER]/Documents/private.txt'));
      expect(cleaned, contains(r'C:\Users\[USER]\Desktop\key.pem'));
    });
  });

  group('BugReportService Preview Dialog Widget Tests', () {
    testWidgets('showGitLabIssueDialog renders preview, copies details, and launches URI on confirm',
        (tester) async {
      final clipboardCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          clipboardCalls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final report = BugReportPayload(
        id: 'bug_test_1',
        title: 'FFI crash',
        details: 'Unexpected panic token = super_secret_token',
        source: 'Upload',
        timestamp: DateTime.utc(2026, 11, 30, 12),
      );

      final launchedUris = <Uri>[];
      bool? lastResult;

      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => FilledButton(
                onPressed: () async {
                  lastResult = await BugReportService.showGitLabIssueDialog(
                    ctx,
                    report,
                    onLaunchUri: (uri) async {
                      launchedUris.add(uri);
                      return true;
                    },
                  );
                },
                child: const Text('OpenPreview'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenPreview'));
      await tester.pumpAndSettle();

      expect(find.text('Report Issue on GitLab'), findsOneWidget);
      expect(find.textContaining('Unexpected panic'), findsOneWidget);

      // Copy copies markdown without closing or launching GitLab
      await tester.tap(find.text('Copy error'));
      await tester.pump();
      expect(clipboardCalls.any((c) => c.method == 'Clipboard.setData'), isTrue);
      expect(launchedUris, isEmpty);

      // Cancel returns false without launching
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lastResult, isFalse);
      expect(launchedUris, isEmpty);

      // Confirm opens sanitized GitLab issue URI
      await tester.tap(find.text('OpenPreview'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open GitLab Issue'));
      await tester.pumpAndSettle();

      expect(lastResult, isTrue);
      expect(launchedUris, hasLength(1));
      expect(
        launchedUris.single.toString(),
        startsWith('https://gitlab.com/unifycloud-app/unifycloud/-/issues/new'),
      );
    });
  });
}
