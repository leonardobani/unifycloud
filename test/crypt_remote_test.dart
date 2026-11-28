import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/ui/screens/add_cloud_screen.dart';
import 'package:unifycloud/src/ui/theme/app_theme.dart';

class _RecordingCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _RecordingCloudAccountsNotifier(this._mockRemotes);
  final List<CloudRemote> _mockRemotes;
  final List<({String name, String type, Map<String, String> options})>
      addRemoteCalls = [];

  @override
  CloudAccountsState build() => CloudAccountsState(remotes: _mockRemotes);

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
  }

  @override
  Future<void> deleteRemote(String name) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('CloudRemote Crypt Model Tests', () {
    test('isCrypt returns true for crypt type (case-insensitive) and JSON roundtrips', () {
      const r1 = CloudRemote(name: 'MyVault', type: 'crypt');
      const r2 = CloudRemote(name: 'MyVault2', type: 'CRYPT');
      const r3 = CloudRemote(name: 'MyDrive', type: 'drive');

      expect(r1.isCrypt, isTrue);
      expect(r2.isCrypt, isTrue);
      expect(r3.isCrypt, isFalse);

      final parsed = CloudRemote.fromJson({
        'name': 'SecureVault',
        'type': 'crypt',
        'remote': 'GoogleDrive:secret_data',
      });
      expect(parsed.name, 'SecureVault');
      expect(parsed.type, 'crypt');
      expect(parsed.remote, 'GoogleDrive:secret_data');
      expect(parsed.isCrypt, isTrue);
      expect(parsed.toJson()['remote'], 'GoogleDrive:secret_data');

      final renamed = parsed.copyWith(name: 'VaultRenamed');
      expect(renamed.remote, 'GoogleDrive:secret_data');
      final retargeted = parsed.copyWith(remote: 'Dropbox:new_vault');
      expect(retargeted.remote, 'Dropbox:new_vault');
    });

    test('AppTheme returns crypt emerald color and lock icon', () {
      expect(AppTheme.getProviderColor('crypt'), const Color(0xFF00BFA5));
      expect(AppTheme.getProviderIcon('crypt'), Icons.lock_outline_rounded);
    });
  });

  group('AddCloudScreen Crypt UI, Validation & Submission Tests', () {
    Widget createScreenApp({
      String? initialProvider,
      String? initialTargetRemote,
      List<CloudRemote>? existingRemotes,
      _RecordingCloudAccountsNotifier? recorder,
      bool wrapInLauncher = false,
    }) {
      final usedRecorder = recorder ??
          _RecordingCloudAccountsNotifier(
            existingRemotes ??
                const [
                  CloudRemote(name: 'GoogleDrive', type: 'drive'),
                  CloudRemote(name: 'DiscoLocale', type: 'local'),
                  CloudRemote(name: 'ExistingCrypt', type: 'crypt'),
                ],
          );

      return ProviderScope(
        key: UniqueKey(),
        overrides: [
          cloudAccountsProvider.overrideWith(() => usedRecorder),
        ],
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: wrapInLauncher
              ? Scaffold(
                  body: Builder(
                    builder: (ctx) => FilledButton(
                      onPressed: () => Navigator.of(ctx).push<void>(
                        MaterialPageRoute(
                          builder: (_) => AddCloudScreen(
                            initialProvider: initialProvider,
                            initialTargetRemote: initialTargetRemote,
                          ),
                        ),
                      ),
                      child: const Text('LaunchCrypt'),
                    ),
                  ),
                )
              : AddCloudScreen(
                  initialProvider: initialProvider,
                  initialTargetRemote: initialTargetRemote,
                ),
        ),
      );
    }

    testWidgets('Selecting Crypt updates default name and displays AES-256 vault fields',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(createScreenApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('E2E Encryption (Crypt)'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'EncryptedVault'), findsOneWidget);
      expect(
        find.text('Client-Side End-to-End Encryption (AES-256)'),
        findsOneWidget,
      );
      expect(find.text('Destination Cloud *'), findsOneWidget);
      expect(find.text('Destination Path or Folder'), findsOneWidget);
      expect(find.text('Encryption Password (Master Password) *'), findsOneWidget);
      expect(find.text('Confirm Password *'), findsOneWidget);
      expect(find.text('Salt / Secondary Password (Optional)'), findsOneWidget);
      expect(find.text('File Name Encryption'), findsOneWidget);
      expect(find.text('Also encrypt folder names'), findsOneWidget);
      // Existing crypt remote must not be offered as target of another crypt vault
      expect(find.text('ExistingCrypt (crypt)'), findsNothing);
    });

    testWidgets(
        'initialTargetRemote preselects target, password/mismatch validation blocks submit, and visibility toggles obscureText',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final recorder = _RecordingCloudAccountsNotifier(const [
        CloudRemote(name: 'GoogleDrive', type: 'drive'),
        CloudRemote(name: 'DiscoLocale', type: 'local'),
      ]);

      await tester.pumpWidget(
        createScreenApp(
          initialProvider: 'crypt',
          initialTargetRemote: 'DiscoLocale',
          recorder: recorder,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('DiscoLocale (local)'), findsOneWidget);

      // Empty password fails validation
      final connectBtn = find.widgetWithText(FilledButton, 'Connect Cloud');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();
      expect(find.text('Enter the encryption password'), findsOneWidget);
      expect(recorder.addRemoteCalls, isEmpty);

      // Password visibility toggles obscureText
      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
      final passField = find.widgetWithText(
        TextFormField,
        l10n.vaultMasterPasswordLabel,
      );
      final confirmField = find.widgetWithText(
        TextFormField,
        l10n.vaultConfirmPasswordRequired,
      );
      final saltField = find.widgetWithText(
        TextFormField,
        l10n.vaultSaltOptionalLabel,
      );

      final passToggle = find.descendant(
        of: passField,
        matching: find.byType(IconButton),
      );
      await tester.ensureVisible(passToggle);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: passField, matching: find.byType(TextField)),
            )
            .obscureText,
        isTrue,
      );
      await tester.tap(passToggle);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: passField, matching: find.byType(TextField)),
            )
            .obscureText,
        isFalse,
      );

      // Mismatched confirm password fails validation
      await tester.ensureVisible(passField);
      await tester.enterText(passField, 'StrongMaster123!');
      await tester.ensureVisible(confirmField);
      await tester.enterText(confirmField, 'Different123!');
      await tester.ensureVisible(saltField);
      await tester.enterText(saltField, 'OptionalSalt');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();
      expect(find.text(l10n.vaultPasswordsDoNotMatch), findsOneWidget);
      expect(recorder.addRemoteCalls, isEmpty);
    });

    testWidgets(
        'Filename encryption off disables folder switch, and valid vault submission sends exact crypt options',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final recorder = _RecordingCloudAccountsNotifier(const [
        CloudRemote(name: 'GoogleDrive', type: 'drive'),
      ]);

      await tester.pumpWidget(
        createScreenApp(
          initialProvider: 'crypt',
          initialTargetRemote: 'GoogleDrive',
          recorder: recorder,
          wrapInLauncher: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('LaunchCrypt'));
      await tester.pumpAndSettle();

      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;

      // Switching file name encryption to 'off' disables directory encryption switch
      final encDropdown = find.text(l10n.encryptStandard);
      await tester.ensureVisible(encDropdown);
      await tester.pumpAndSettle();
      await tester.tap(encDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.encryptOff).last);
      await tester.pumpAndSettle();

      final folderSwitch = find.widgetWithText(
        SwitchListTile,
        l10n.encryptFolderNames,
      );
      await tester.ensureVisible(folderSwitch);
      await tester.pumpAndSettle();
      final disabledSwitch = tester.widget<SwitchListTile>(folderSwitch);
      expect(disabledSwitch.onChanged, isNull);

      // Switch to 'obfuscate' -> folder switch enabled, turn it false
      await tester.ensureVisible(find.text(l10n.encryptOff));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.encryptOff));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.encryptObscure).last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(l10n.encryptFolderNames));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.encryptFolderNames));
      await tester.pumpAndSettle();

      // Enter vault path, master password, confirm, and optional salt
      final pathField = find.widgetWithText(
        TextFormField,
        l10n.vaultTargetPathLabel,
      );
      await tester.ensureVisible(pathField);
      await tester.enterText(pathField, '/vault_data');
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, l10n.vaultMasterPasswordLabel),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.vaultMasterPasswordLabel),
        'TopSecretVault99',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, l10n.vaultConfirmPasswordRequired),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.vaultConfirmPasswordRequired),
        'TopSecretVault99',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, l10n.vaultSaltOptionalLabel),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.vaultSaltOptionalLabel),
        'PepperSalt42',
      );

      final connectBtn = find.widgetWithText(FilledButton, l10n.connectCloud);
      await tester.ensureVisible(connectBtn);
      await tester.pumpAndSettle();
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(recorder.addRemoteCalls, hasLength(1));
      final call = recorder.addRemoteCalls.first;
      expect(call.name, 'EncryptedVault');
      expect(call.type, 'crypt');
      expect(call.options['remote'], 'GoogleDrive:vault_data');
      expect(call.options['password'], 'TopSecretVault99');
      expect(call.options['password2'], 'PepperSalt42');
      expect(call.options['filename_encryption'], 'obfuscate');
      expect(call.options['directory_name_encryption'], 'false');
      expect(find.byType(AddCloudScreen), findsNothing);
    });

    testWidgets('Empty available remotes blocks crypt submission safely',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final recorder = _RecordingCloudAccountsNotifier(const []);
      await tester.pumpWidget(
        createScreenApp(
          initialProvider: 'crypt',
          recorder: recorder,
        ),
      );
      await tester.pumpAndSettle();

      final l10n =
          AppLocalizations.of(tester.element(find.byType(AddCloudScreen)))!;
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.vaultMasterPasswordLabel),
        'Pass123',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.vaultConfirmPasswordRequired),
        'Pass123',
      );
      final connectBtn = find.widgetWithText(FilledButton, l10n.connectCloud);
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(recorder.addRemoteCalls, isEmpty);
      expect(find.byType(AddCloudScreen), findsOneWidget);
    });
  });
}
