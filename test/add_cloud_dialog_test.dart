import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/provider_catalog.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/services/oauth_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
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

Future<void> _tapProviderCardOrTile(WidgetTester tester, String type) async {
  final card = find.byKey(ValueKey('provider_card_$type'));
  final tile = find.byKey(ValueKey('provider_tile_$type'));
  final target = card.evaluate().isNotEmpty ? card : tile;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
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
      expect(OAuthService.getRcloneClientId('pcloud'), 'DnONSzyJXpm');
      expect(OAuthService.getRcloneClientId('box'), 'd0374ba6pgmaguie02ge15sv1mllndho');
      expect(OAuthService.getRcloneClientId('yandex'), 'ac39b43b9eba4cae8ffb788c06d816a8');
      expect(
        OAuthService.getRcloneClientId('google photos'),
        '202264815644-rt1o1c9evjaotbpbab10m83i8cnjk077.apps.googleusercontent.com',
      );
      expect(
        OAuthService.getRcloneClientId('google cloud storage'),
        '202264815644.apps.googleusercontent.com',
      );
      expect(OAuthService.getRcloneClientId('kdrive'), 'EB9BE55E-C6EA-43BB-8719-262EE2BAED0E');
      expect(OAuthService.getRcloneClientSecret('kdrive'), isNull);
      expect(OAuthService.getRcloneClientId('unknown_provider'), isNull);
      expect(OAuthService.getRcloneClientSecret('unknown_provider'), isNull);
    });

    test('supportsBrowserOAuth covers expanded provider catalog accurately', () {
      for (final type in const [
        'drive',
        'dropbox',
        'onedrive',
        'pcloud',
        'box',
        'yandex',
        'google photos',
        'google cloud storage',
        'kdrive',
        'putio',
        'premiumizeme',
        'zoho',
      ]) {
        expect(OAuthService.supportsBrowserOAuth(type), isTrue, reason: type);
      }
      for (final type in const ['mega', 'protondrive', 'webdav', 's3', 'sftp', 'ftp', 'smb', 'local', 'crypt']) {
        expect(OAuthService.supportsBrowserOAuth(type), isFalse, reason: type);
      }
    });

    test('OneDrive and expanded provider buildAuthUrl produce valid query params', () {
      final service = OAuthService();
      final oneDrive = service.buildAuthUrl(
        config: OAuthService.supportedProviders['onedrive']!,
        clientId: OAuthService.rcloneOneDriveClientId,
        redirectUri: 'http://localhost:53682/',
        state: 's1',
        codeChallenge: 'c1',
      );
      expect(oneDrive.host, 'login.microsoftonline.com');
      expect(oneDrive.queryParameters['access_type'], isNull);
      expect(oneDrive.queryParameters['prompt'], 'consent');

      final pcloud = service.buildAuthUrl(
        config: OAuthService.supportedProviders['pcloud']!,
        clientId: OAuthService.rclonePcloudClientId,
        redirectUri: 'http://localhost:53682/',
        state: 'p1',
      );
      expect(pcloud.host, 'my.pcloud.com');
      expect(pcloud.queryParameters['prompt'], isNull);
      expect(pcloud.queryParameters['access_type'], isNull);

      final gphotos = service.buildAuthUrl(
        config: OAuthService.supportedProviders['google photos']!,
        clientId: OAuthService.rcloneGooglePhotosClientId,
        redirectUri: 'http://127.0.0.1:53682/',
        state: 'gp1',
      );
      expect(gphotos.host, 'accounts.google.com');
      expect(gphotos.queryParameters['access_type'], 'offline');
      expect(gphotos.queryParameters['scope'], contains('photoslibrary'));
    });
  });

  group('AddCloudScreen 2-Step Picker, Guided OAuth & Provider Forms', () {
    Widget createScreenApp({
      required _RecordingCloudAccountsNotifier accounts,
      _FakeOAuthService? oauth,
      bool storageGranted = true,
      bool wrapInLauncherButton = false,
      String? initialProvider,
      List<RcloneBackendInfo> dynamicBackends = const [],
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
          supportedBackendsProvider.overrideWith(
            (ref) async => dynamicBackends,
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
      'Step 1 shows searchable categorized picker, Popular grid, aliases (R2/NAS), and Change pill returns from Step 2',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final accounts = _RecordingCloudAccountsNotifier();
        await tester.pumpWidget(createScreenApp(accounts: accounts));
        await tester.pumpAndSettle();

        // Step 1 renders search field, categories, and popular cards
        expect(find.byKey(const ValueKey('provider_search_field')), findsOneWidget);
        expect(find.text('Popular providers'), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_card_drive')), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_card_mega')), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_card_protondrive')), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_card_pcloud')), findsOneWidget);
        // Virtual backend is NOT in Popular grid
        expect(find.byKey(const ValueKey('provider_card_union')), findsNothing);

        // Search alias "r2" finds S3
        await tester.enterText(
          find.byKey(const ValueKey('provider_search_field')),
          'r2',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('provider_tile_s3')), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_tile_mega')), findsNothing);

        // Search "union" finds virtual union backend
        await tester.enterText(
          find.byKey(const ValueKey('provider_search_field')),
          'union',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('provider_tile_union')), findsOneWidget);

        // Search "zzz-nonexistent" shows empty state
        await tester.enterText(
          find.byKey(const ValueKey('provider_search_field')),
          'zzz-nonexistent',
        );
        await tester.pumpAndSettle();
        expect(find.text('No providers match your search'), findsOneWidget);

        // Clear search and tap Local & Virtual category chip
        await tester.enterText(
          find.byKey(const ValueKey('provider_search_field')),
          '',
        );
        await tester.pumpAndSettle();
        final localVirtualChip = find.byKey(const ValueKey('provider_category_localVirtual'));
        await tester.ensureVisible(localVirtualChip);
        await tester.pumpAndSettle();
        await tester.tap(localVirtualChip);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('provider_tile_union')), findsOneWidget);
        expect(find.byKey(const ValueKey('provider_tile_local')), findsOneWidget);

        // Select MEGA via search -> opens Step 2 -> Change returns to Step 1
        final allChip = find.byKey(const ValueKey('provider_category_all'));
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();
        await _tapProviderCardOrTile(tester, 'mega');
        expect(find.byKey(const ValueKey('mega_user_field')), findsOneWidget);
        expect(find.byKey(const ValueKey('change_provider_button')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('change_provider_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('provider_search_field')), findsOneWidget);
      },
    );

    testWidgets(
      'Guided OAuth step shows full-width FilledButton, Required->Connected badge, collapsible manual token JSON, and explicit Connect confirm',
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
        await _tapProviderCardOrTile(tester, 'drive');

        // Screen has X close, no Cancel button
        expect(find.byIcon(Icons.close), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);

        // Before login: Step 2 badge is Required, Sign in CTA is a FilledButton, Connect Cloud is disabled
        expect(find.text('Required'), findsOneWidget);
        expect(find.text('Complete Step 2 (Sign in) to continue.'), findsOneWidget);

        final oauthBtnFinder = find.byKey(const ValueKey('start_oauth_button'));
        expect(oauthBtnFinder, findsOneWidget);
        expect(tester.widget<FilledButton>(oauthBtnFinder).onPressed, isNotNull);

        final connectBtn = find.byKey(const ValueKey('connect_cloud_button'));
        expect(tester.widget<FilledButton>(connectBtn).onPressed, isNull);

        // Token JSON field is collapsed inside ExpansionTile until opened
        final l10n =
            AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
        expect(find.widgetWithText(TextFormField, l10n.tokenJsonLabel), findsNothing);
        await tester.tap(find.byKey(const ValueKey('manual_token_expansion')));
        await tester.pumpAndSettle();
        final tokenField = find.widgetWithText(TextFormField, l10n.tokenJsonLabel);
        expect(tokenField, findsOneWidget);

        // Whitespace keeps Connect disabled; valid JSON enables it; clearing disables it
        await tester.enterText(tokenField, '   ');
        await tester.pump();
        expect(tester.widget<FilledButton>(connectBtn).onPressed, isNull);
        await tester.enterText(tokenField, '{"access_token": "tok_123"}');
        await tester.pump();
        expect(find.text('Connected'), findsOneWidget);
        expect(tester.widget<FilledButton>(connectBtn).onPressed, isNotNull);
        await tester.enterText(tokenField, '');
        await tester.pump();
        expect(tester.widget<FilledButton>(connectBtn).onPressed, isNull);

        // Start OAuth -> completes -> Connected badge + Re-authenticate + explicit Connect Cloud
        await tester.ensureVisible(oauthBtnFinder);
        await tester.tap(oauthBtnFinder);
        await tester.pump();
        expect(oauth.authenticateCalls, hasLength(1));

        oauth.pendingCompleter!.complete(const {
          'access_token': 'ya29.ok',
          'refresh_token': '1//ok',
          'token_type': 'Bearer',
          'expiry': '2030-01-01T00:00:00Z',
        });
        await tester.pumpAndSettle();

        expect(find.text('Connected'), findsOneWidget);
        expect(find.text('Re-authenticate'), findsOneWidget);
        expect(tester.widget<FilledButton>(connectBtn).onPressed, isNotNull);
        // Must NOT auto-submit before user confirms Connect Cloud
        expect(accounts.addRemoteCalls, isEmpty);

        await tester.ensureVisible(connectBtn);
        await tester.tap(connectBtn);
        await tester.pumpAndSettle();

        expect(accounts.addRemoteCalls, hasLength(1));
        expect(accounts.addRemoteCalls.first.type, 'drive');
        expect(accounts.addRemoteCalls.first.options['token'], contains('ya29.ok'));
        expect(find.byType(AddCloudScreen), findsNothing);
      },
    );

    testWidgets('MEGA form validates email/password and submits optional 2FA', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      await tester.pumpWidget(
        createScreenApp(accounts: accounts, wrapInLauncherButton: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('LaunchAddCloud'));
      await tester.pumpAndSettle();
      await _tapProviderCardOrTile(tester, 'mega');

      final connectBtn = find.byKey(const ValueKey('connect_cloud_button'));
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();
      expect(accounts.addRemoteCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('mega_user_field')),
        'alice@mega.nz',
      );
      await tester.enterText(
        find.byKey(const ValueKey('mega_pass_field')),
        'MegaPass123!',
      );
      await tester.enterText(
        find.byKey(const ValueKey('mega_2fa_field')),
        '654321',
      );

      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      final call = accounts.addRemoteCalls.first;
      expect(call.type, 'mega');
      expect(call.name, 'Mega');
      expect(call.options, {
        'user': 'alice@mega.nz',
        'pass': 'MegaPass123!',
        '2fa': '654321',
      });
    });

    testWidgets('Dynamic schema backend renders required/password/bool/advanced options and submits exact values', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      const b2Schema = RcloneBackendInfo(
        name: 'b2',
        description: 'Backblaze B2',
        options: [
          RcloneBackendOption(
            name: 'account',
            help: 'Account ID or Application Key ID.',
            required: true,
          ),
          RcloneBackendOption(
            name: 'key',
            help: 'Application Key.',
            required: true,
            isPassword: true,
          ),
          RcloneBackendOption(
            name: 'hard_delete',
            help: 'Permanently delete files.',
            valueType: 'bool',
            defaultValue: 'false',
            advanced: true,
          ),
        ],
      );

      await tester.pumpWidget(
        createScreenApp(
          accounts: accounts,
          initialProvider: 'b2',
          dynamicBackends: const [b2Schema],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dyn_opt_account')), findsOneWidget);
      expect(find.byKey(const ValueKey('dyn_opt_key')), findsOneWidget);
      // Advanced option hidden until expanded
      expect(find.byKey(const ValueKey('dyn_opt_hard_delete')), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('dyn_opt_account')), 'keyId123');
      await tester.enterText(find.byKey(const ValueKey('dyn_opt_key')), 'secretKey456');

      await tester.tap(find.byKey(const ValueKey('dynamic_advanced_options')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dyn_opt_hard_delete')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('connect_cloud_button')));
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      expect(accounts.addRemoteCalls.first.type, 'b2');
      expect(accounts.addRemoteCalls.first.options, {
        'account': 'keyId123',
        'key': 'secretKey456',
        'hard_delete': 'true',
      });
    });

    testWidgets(
      'Dropbox and OneDrive disable UnifyCloud (Coming soon) and automatically fall back to Rclone',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final accounts = _RecordingCloudAccountsNotifier();
        final oauth = _FakeOAuthService();
        await tester.pumpWidget(
          createScreenApp(
            accounts: accounts,
            oauth: oauth,
            initialProvider: 'dropbox',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rclone (Shared quota)'), findsOneWidget);
        expect(find.text('Rclone Public Client ID'), findsOneWidget);
        expect(find.text('Official UnifyCloud Credentials'), findsNothing);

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

        await tester.tap(find.text('Rclone (Shared quota)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('start_oauth_button')));
        await tester.pumpAndSettle();
        expect(oauth.authenticateCalls.last.providerType, 'dropbox');
        expect(
          oauth.authenticateCalls.last.clientId,
          OAuthService.rcloneDropboxClientId,
        );
      },
    );

    testWidgets('OAuth failure shows error notice and keeps Connect Cloud disabled', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier();
      final oauth = _FakeOAuthService()
        ..error = Exception('browser auth cancelled');

      await tester.pumpWidget(
        createScreenApp(
          accounts: accounts,
          oauth: oauth,
          initialProvider: 'drive',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('start_oauth_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('browser auth cancelled'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('connect_cloud_button')))
            .onPressed,
        isNull,
      );
      expect(accounts.addRemoteCalls, isEmpty);
    });

    testWidgets('addRemote failure keeps screen open and shows error SnackBar', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _RecordingCloudAccountsNotifier(
        throwOnAdd: Exception('backend save rejected'),
      );
      await tester.pumpWidget(
        createScreenApp(accounts: accounts, initialProvider: 'local'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('connect_cloud_button')));
      await tester.pumpAndSettle();

      expect(accounts.addRemoteCalls, hasLength(1));
      expect(find.byType(AddCloudScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });
}
