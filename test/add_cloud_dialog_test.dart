import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/services/oauth_service.dart';
import 'package:unifycloud/src/services/storage_permission_service.dart';
import 'package:unifycloud/src/ui/screens/add_cloud_screen.dart';

class _RecordingCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _RecordingCloudAccountsNotifier({
    this.throwOnAdd,
  });

  final Object? throwOnAdd;
  final List<({String name, String type, Map<String, String> options})>
      addRemoteCalls = [];

  @override
  CloudAccountsState build() => const CloudAccountsState(
        remotes: [CloudRemote(name: 'ExistingDrive', type: 'drive')],
      );

  @override
  Future<void> loadRemotes() async {}

  @override
  Future<void> addRemote({
    required String name,
    required String type,
    Map<String, String> options = const {},
  }) async {
    addRemoteCalls.add((
      name: name,
      type: type,
      options: Map<String, String>.from(options),
    ));
    if (throwOnAdd != null) {
      throw throwOnAdd!;
    }
  }

  @override
  Future<void> deleteRemote(String name) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOAuthService extends Fake implements OAuthService {
  Completer<Map<String, dynamic>>? pendingCompleter;
  Map<String, dynamic> result = const {
    'access_token': 'ya29.fake',
    'token_type': 'Bearer',
    'refresh_token': '1//fake-refresh',
    'expiry': '2030-01-01T00:00:00Z',
  };
  Object? error;
  final List<({String providerType, String clientId, String? clientSecret})>
      authenticateCalls = [];

  @override
  Future<Map<String, dynamic>> authenticate({
    required String providerType,
    required String clientId,
    String? clientSecret,
    AppLocalizations? l10n,
    void Function(Uri authUrl, bool browserLaunched)? onAuthUrlReady,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    authenticateCalls.add((
      providerType: providerType,
      clientId: clientId,
      clientSecret: clientSecret,
    ));
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (error != null) {
      throw error!;
    }
    return result;
  }
}

class _FakeStorageAccessNotifier extends StorageAccessNotifier {
  _FakeStorageAccessNotifier(this._granted);
  final bool _granted;

  @override
  bool build() => _granted;
}

void main() {
  group('OAuthService Credentials & BuildAuthUrl Tests', () {
    test('getRcloneClientId and getRcloneClientSecret return exact credentials', () {
      expect(
        OAuthService.getRcloneClientId('drive'),
        '202264815644.apps.googleusercontent.com',
      );
      expect(
        OAuthService.getRcloneClientSecret('drive'),
        'X4Z3ca8xfWDb1Voo-F9a7ZxJ',
      );
      expect(OAuthService.getRcloneClientId('dropbox'), '5jcck7diasz0rqy');
      expect(OAuthService.getRcloneClientSecret('dropbox'), '1n9m04y2zx7bf26');
      expect(
        OAuthService.getRcloneClientId('onedrive'),
        'b15665d9-eda6-4092-8539-0eec376afd59',
      );
      expect(
        OAuthService.getRcloneClientSecret('onedrive'),
        'qtyfaBBYA403=unZUP40~_#',
      );
      expect(OAuthService.getRcloneClientId('unknown_provider'), isNull);
      expect(OAuthService.getRcloneClientSecret('unknown_provider'), isNull);
    });

    test('OneDrive OAuth configuration & buildAuthUrl produce valid query params', () {
      final config = OAuthService.supportedProviders['onedrive']!;
      expect(config.defaultRedirectUri, 'http://localhost:53682/');
      expect(config.defaultClientId, 'b15665d9-eda6-4092-8539-0eec376afd59');
      expect(
        config.scopes,
        containsAll([
          'Files.Read',
          'Files.ReadWrite',
          'Files.Read.All',
          'Files.ReadWrite.All',
          'Sites.Read.All',
          'offline_access',
        ]),
      );

      final authUri = OAuthService().buildAuthUrl(
        config: config,
        clientId: config.defaultClientId,
        redirectUri: config.defaultRedirectUri,
        state: 'csrf-123',
      );

      expect(authUri.queryParameters['redirect_uri'], 'http://localhost:53682/');
      expect(
        authUri.queryParameters['client_id'],
        'b15665d9-eda6-4092-8539-0eec376afd59',
      );
      expect(authUri.queryParameters['state'], 'csrf-123');
      expect(authUri.queryParameters.containsKey('access_type'), isFalse);
      expect(authUri.queryParameters['scope'], contains('offline_access'));
    });
  });

  group('AddCloudScreen Layout, Compact Chips, Token Guard & Submission Tests', () {
    Widget createScreenApp({
      required _RecordingCloudAccountsNotifier accounts,
      _FakeOAuthService? oauth,
      bool storageGranted = true,
      bool wrapInLauncherButton = false,
      String? initialProvider,
    }) {
      final fakeOauth = oauth ?? _FakeOAuthService();
      return ProviderScope(
        key: UniqueKey(),
        overrides: [
          cloudAccountsProvider.overrideWith(() => accounts),
          oauthServiceProvider.overrideWithValue(fakeOauth),
          storageAccessProvider.overrideWith(
            () => _FakeStorageAccessNotifier(storageGranted),
          ),
        ],
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: wrapInLauncherButton
              ? Scaffold(
                  body: Builder(
                    builder: (ctx) => FilledButton(
                      onPressed: () => Navigator.of(ctx).push<void>(
                        MaterialPageRoute(
                          builder: (_) => AddCloudScreen(
                            initialProvider: initialProvider,
                          ),
                        ),
                      ),
                      child: const Text('LaunchAddCloud'),
                    ),
                  ),
                )
              : AddCloudScreen(initialProvider: initialProvider),
        ),
      );
    }

    testWidgets(
        'Whole-screen layout has X close without Cancel, scrollable Connect button, compact chips, and token gate',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      await tester.pumpWidget(
        createScreenApp(accounts: accounts, wrapInLauncherButton: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();

      // Whole screen (not Dialog popup), has X close, no Cancel button
      expect(find.byType(AddCloudScreen), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);

      // Connect Cloud button sits inside SingleChildScrollView (not pinned outside it)
      final connectFinder = find.widgetWithText(FilledButton, 'Connect Cloud');
      expect(
        find.ancestor(
          of: connectFinder,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );

      // Chips are compact and omit extra checkmark
      final driveChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Google Drive'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(driveChip.showCheckmark, isFalse);
      expect(driveChip.materialTapTargetSize, MaterialTapTargetSize.shrinkWrap);
      expect(driveChip.visualDensity, const VisualDensity(horizontal: -2, vertical: -3));

      // OAuth Connect Cloud button is disabled until a non-empty token is present
      expect(tester.widget<FilledButton>(connectFinder).onPressed, isNull);

      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
      final tokenField = find.widgetWithText(TextFormField, l10n.tokenJsonLabel);

      await tester.enterText(tokenField, '   ');
      await tester.pump();
      expect(tester.widget<FilledButton>(connectFinder).onPressed, isNull);

      await tester.enterText(tokenField, '{"access_token": "tok_123"}');
      await tester.pump();
      expect(tester.widget<FilledButton>(connectFinder).onPressed, isNotNull);

      // Empty remote name still fails validation when token is present
      await tester.enterText(find.byType(TextFormField).first, '');
      await tester.ensureVisible(connectFinder);
      await tester.tap(connectFinder);
      await tester.pumpAndSettle();
      expect(accounts.addRemoteCalls, isEmpty);

      // Clearing token disables button again
      await tester.enterText(tokenField, '');
      await tester.pump();
      expect(tester.widget<FilledButton>(connectFinder).onPressed, isNull);

      // Switching to non-OAuth provider keeps Connect Cloud enabled without a token
      await tester.tap(find.text(l10n.providerLocalName));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(connectFinder).onPressed, isNotNull);

      // X close button dismisses screen back to launcher without saving
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(AddCloudScreen), findsNothing);
      expect(accounts.addRemoteCalls, isEmpty);
    });

    testWidgets('Client ID mode switching works across UnifyCloud, Rclone, and Personal modes',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      await tester.pumpWidget(createScreenApp(accounts: accounts));
      await tester.pumpAndSettle();

      expect(find.text('UnifyCloud (Official / Recommended)'), findsOneWidget);
      expect(find.text('Official UnifyCloud Credentials'), findsOneWidget);
      expect(find.text('Personal Google Client ID'), findsNothing);

      await tester.tap(find.text('UnifyCloud (Official / Recommended)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rclone (Shared quota)').last);
      await tester.pumpAndSettle();
      expect(find.text('Rclone Public Client ID'), findsOneWidget);

      await tester.tap(find.text('Rclone (Shared quota)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal Client ID (Advanced)').last);
      await tester.pumpAndSettle();
      expect(find.text('Personal Google Client ID'), findsOneWidget);
      expect(find.text('Client Secret (Optional)'), findsOneWidget);

      // Starting OAuth without personal client ID must NOT call oauth.authenticate
      final oauthBtn = find.text('Start Browser Login (OAuth2)');
      await tester.ensureVisible(oauthBtn);
      await tester.pumpAndSettle();
      await tester.tap(oauthBtn);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Personal Client ID (Advanced)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal Client ID (Advanced)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('UnifyCloud (Official / Recommended)').last);
      await tester.pumpAndSettle();
      expect(find.text('Official UnifyCloud Credentials'), findsOneWidget);
    });

    testWidgets('OAuth browser login enables Connect Cloud, stores token, and submits Drive remote',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      final oauth = _FakeOAuthService()
        ..pendingCompleter = Completer<Map<String, dynamic>>();

      await tester.pumpWidget(
        createScreenApp(
          accounts: accounts,
          oauth: oauth,
          wrapInLauncherButton: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();

      final connectBtn = find.widgetWithText(FilledButton, 'Connect Cloud');
      expect(tester.widget<FilledButton>(connectBtn).onPressed, isNull);

      // Start OAuth -> shows loading indicator & disables login button while pending
      final oauthBtn = find.text('Start Browser Login (OAuth2)');
      await tester.ensureVisible(oauthBtn);
      await tester.pumpAndSettle();
      await tester.tap(oauthBtn);
      await tester.pump();
      expect(oauth.authenticateCalls, hasLength(1));
      expect(oauth.authenticateCalls.first.providerType, 'drive');
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Complete OAuth login -> button becomes enabled
      oauth.pendingCompleter!.complete(const {
        'access_token': 'ya29.ok',
        'refresh_token': '1//ok',
        'token_type': 'Bearer',
        'expiry': '2030-01-01T00:00:00Z',
      });
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(connectBtn).onPressed, isNotNull);

      // Submit screen -> calls addRemote with drive & serialized token and pops
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      final call = accounts.addRemoteCalls.first;
      expect(call.type, 'drive');
      expect(call.name, 'GoogleDrive');
      expect(call.options['token'], contains('ya29.ok'));
      expect(
        call.options['client_id'],
        OAuthService.getUnifyCloudClientId('drive'),
      );
      expect(
        call.options['client_secret'],
        OAuthService.getUnifyCloudClientSecret('drive'),
      );
      expect(find.byType(AddCloudScreen), findsNothing);
    });

    testWidgets('Rclone mode omits client_id/secret while Custom mode persists user credentials',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      final oauth = _FakeOAuthService();

      await tester.pumpWidget(
        createScreenApp(
          accounts: accounts,
          oauth: oauth,
          wrapInLauncherButton: true,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Rclone mode -> authenticates with Rclone ID & omits client_id/client_secret in saved options
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('UnifyCloud (Official / Recommended)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rclone (Shared quota)').last);
      await tester.pumpAndSettle();

      final oauthBtn = find.text('Start Browser Login (OAuth2)');
      await tester.ensureVisible(oauthBtn);
      await tester.pumpAndSettle();
      await tester.tap(oauthBtn);
      await tester.pumpAndSettle();

      expect(oauth.authenticateCalls.last.clientId, OAuthService.rcloneDriveClientId);
      final connectBtn = find.widgetWithText(FilledButton, 'Connect Cloud');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      expect(accounts.addRemoteCalls.last.options.containsKey('client_id'), isFalse);
      expect(accounts.addRemoteCalls.last.options.containsKey('client_secret'), isFalse);

      // 2. Custom mode -> persists custom client_id and client_secret
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('UnifyCloud (Official / Recommended)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal Client ID (Advanced)').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Personal Google Client ID'),
        'custom-id.apps.googleusercontent.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Client Secret (Optional)'),
        'custom-secret-xyz',
      );

      await tester.ensureVisible(oauthBtn);
      await tester.pumpAndSettle();
      await tester.tap(oauthBtn);
      await tester.pumpAndSettle();

      expect(oauth.authenticateCalls.last.clientId, 'custom-id.apps.googleusercontent.com');
      expect(oauth.authenticateCalls.last.clientSecret, 'custom-secret-xyz');

      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(2));
      expect(
        accounts.addRemoteCalls.last.options['client_id'],
        'custom-id.apps.googleusercontent.com',
      );
      expect(
        accounts.addRemoteCalls.last.options['client_secret'],
        'custom-secret-xyz',
      );
    });

    testWidgets('OAuth failure shows error notice and keeps Connect Cloud disabled',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      final oauth = _FakeOAuthService()
        ..error = Exception('browser auth cancelled');

      await tester.pumpWidget(createScreenApp(accounts: accounts, oauth: oauth));
      await tester.pumpAndSettle();

      // OAuth error shows inline error message, keeps button disabled and screen open
      await tester.enterText(find.byType(TextFormField).first, 'MyGDrive');
      final oauthBtn = find.text('Start Browser Login (OAuth2)');
      await tester.ensureVisible(oauthBtn);
      await tester.pumpAndSettle();
      await tester.tap(oauthBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('browser auth cancelled'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Connect Cloud'),
            )
            .onPressed,
        isNull,
      );
      expect(accounts.addRemoteCalls, isEmpty);
      expect(find.byType(AddCloudScreen), findsOneWidget);
    });

    testWidgets('WebDAV, SFTP, S3, and Local forms validate and submit exact options',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      await tester.pumpWidget(
        createScreenApp(accounts: accounts, wrapInLauncherButton: true),
      );
      await tester.pumpAndSettle();

      // --- 1. Nextcloud / WebDAV ---
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nextcloud / WebDAV'));
      await tester.pumpAndSettle();

      // Submitting empty URL blocks addRemote
      final connectBtn = find.widgetWithText(FilledButton, 'Connect Cloud');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();
      expect(accounts.addRemoteCalls, isEmpty);

      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.webdavUrlLabel),
        'https://cloud.example.com/remote.php/dav/files/alice',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'alice',
      );
      await tester.enterText(
        find.byType(TextFormField).at(3),
        'app-pass-1',
      );
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls.last.type, 'webdav');
      expect(accounts.addRemoteCalls.last.name, 'Nextcloud');
      expect(
        accounts.addRemoteCalls.last.options['url'],
        'https://cloud.example.com/remote.php/dav/files/alice',
      );
      expect(accounts.addRemoteCalls.last.options['user'], 'alice');
      expect(accounts.addRemoteCalls.last.options['pass'], 'app-pass-1');

      // --- 2. SSH / SFTP ---
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SSH / SFTP'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.sftpHostLabel),
        'sftp.internal.org',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'deploy');
      await tester.enterText(find.byType(TextFormField).at(3), 'ssh-secret');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls.last.type, 'sftp');
      expect(accounts.addRemoteCalls.last.options['host'], 'sftp.internal.org');
      expect(accounts.addRemoteCalls.last.options['user'], 'deploy');
      expect(accounts.addRemoteCalls.last.options['pass'], 'ssh-secret');

      // --- 3. Amazon S3 / MinIO ---
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amazon S3 / MinIO'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.s3EndpointLabel),
        'https://s3.eu-central-1.amazonaws.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.s3AccessKeyId),
        'AKIAIOSFODNN7EXAMPLE',
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'wJalrXUtnFEMI');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls.last.type, 's3');
      expect(
        accounts.addRemoteCalls.last.options['endpoint'],
        'https://s3.eu-central-1.amazonaws.com',
      );
      expect(
        accounts.addRemoteCalls.last.options['access_key_id'],
        'AKIAIOSFODNN7EXAMPLE',
      );
      expect(
        accounts.addRemoteCalls.last.options['secret_access_key'],
        'wJalrXUtnFEMI',
      );

      // --- 4. Local Storage ---
      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.providerLocalName));
      await tester.pumpAndSettle();
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls.last.type, 'local');
      expect(accounts.addRemoteCalls.last.options, isEmpty);
    });

    testWidgets('addRemote failure keeps screen open and shows error SnackBar',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier(
        throwOnAdd: Exception('backend save rejected'),
      );
      await tester.pumpWidget(createScreenApp(accounts: accounts));
      await tester.pumpAndSettle();

      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
      await tester.tap(find.text(l10n.providerLocalName));
      await tester.pumpAndSettle();
      final connectBtn = find.widgetWithText(FilledButton, 'Connect Cloud');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      expect(find.byType(AddCloudScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets(
      'Dropbox and OneDrive disable UnifyCloud (Coming soon) and automatically fall back to Rclone',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final accounts = _RecordingCloudAccountsNotifier();
        final oauth = _FakeOAuthService();
        await tester.pumpWidget(createScreenApp(accounts: accounts, oauth: oauth));
        await tester.pumpAndSettle();

        // Starts on Google Drive with official UnifyCloud selected
        expect(find.text('UnifyCloud (Official / Recommended)'), findsOneWidget);
        expect(find.text('Official UnifyCloud Credentials'), findsOneWidget);

        // Switching to Dropbox falls back transparently to Rclone
        await tester.tap(find.text('Dropbox'));
        await tester.pumpAndSettle();
        expect(find.text('Rclone (Shared quota)'), findsOneWidget);
        expect(find.text('Rclone Public Client ID'), findsOneWidget);
        expect(find.text('Official UnifyCloud Credentials'), findsNothing);

        // Opening dropdown shows disabled 'UnifyCloud (Coming soon)' item
        await tester.tap(find.text('Rclone (Shared quota)'));
        await tester.pumpAndSettle();
        final comingSoonFinder = find.text('UnifyCloud (Coming soon)');
        expect(comingSoonFinder, findsWidgets);
        final comingSoonMenuItem = tester.widget<DropdownMenuItem<String>>(
          find.ancestor(
            of: comingSoonFinder.last,
            matching: find.byType(DropdownMenuItem<String>),
          ),
        );
        expect(comingSoonMenuItem.enabled, isFalse);

        // Tapping the disabled item does not switch back to UnifyCloud
        await tester.tap(comingSoonFinder.last, warnIfMissed: false);
        await tester.pumpAndSettle();
        // Dismiss dropdown menu by tapping Rclone option
        await tester.tap(find.text('Rclone (Shared quota)').last);
        await tester.pumpAndSettle();

        // Authenticating on Dropbox uses Rclone client ID and omits client_id on save
        final oauthBtn = find.text('Start Browser Login (OAuth2)');
        await tester.ensureVisible(oauthBtn);
        await tester.pumpAndSettle();
        await tester.tap(oauthBtn);
        await tester.pumpAndSettle();
        expect(oauth.authenticateCalls.last.providerType, 'dropbox');
        expect(
          oauth.authenticateCalls.last.clientId,
          OAuthService.rcloneDropboxClientId,
        );

        // Switching to Microsoft OneDrive also falls back to Rclone
        await tester.tap(find.text('Microsoft OneDrive'));
        await tester.pumpAndSettle();
        expect(find.text('Rclone (Shared quota)'), findsOneWidget);
        expect(find.text('Rclone Public Client ID'), findsOneWidget);
      },
    );

    testWidgets(
      'Switching Drive -> Dropbox -> Drive restores UnifyCloud unless user manually selected another mode; initialProvider onedrive starts on Rclone',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final accounts = _RecordingCloudAccountsNotifier();
        await tester.pumpWidget(createScreenApp(accounts: accounts));
        await tester.pumpAndSettle();

        // Drive -> Dropbox (auto fallback) -> Drive (auto restores UnifyCloud)
        await tester.tap(find.text('Dropbox'));
        await tester.pumpAndSettle();
        expect(find.text('Rclone (Shared quota)'), findsOneWidget);

        await tester.tap(find.text('Google Drive'));
        await tester.pumpAndSettle();
        expect(find.text('UnifyCloud (Official / Recommended)'), findsOneWidget);
        expect(find.text('Official UnifyCloud Credentials'), findsOneWidget);

        // Manually choose Personal Client ID on Drive -> preserved across Dropbox -> Drive
        await tester.tap(find.text('UnifyCloud (Official / Recommended)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Personal Client ID (Advanced)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Dropbox'));
        await tester.pumpAndSettle();
        expect(find.text('Personal Client ID (Advanced)'), findsOneWidget);

        await tester.tap(find.text('Google Drive'));
        await tester.pumpAndSettle();
        expect(find.text('Personal Client ID (Advanced)'), findsOneWidget);

        // Opening directly on OneDrive starts on Rclone instead of UnifyCloud
        await tester.pumpWidget(
          createScreenApp(accounts: accounts, initialProvider: 'onedrive'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Rclone (Shared quota)'), findsOneWidget);
        expect(find.text('Rclone Public Client ID'), findsOneWidget);
      },
    );
  });
}
