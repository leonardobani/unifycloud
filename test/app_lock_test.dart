import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/app_lock_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/app_lock_service.dart';
import 'package:unifycloud/src/services/desktop_autostart_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/widgets/app_lock_gate.dart';
import 'package:unifycloud/src/ui/widgets/app_lock_screen.dart';
import 'package:unifycloud/src/ui/widgets/pin_setup_dialog.dart';

class FakeSecureStorage extends FlutterSecureStorage {
  FakeSecureStorage([Map<String, String>? initialData]) {
    if (initialData != null) {
      data.addAll(initialData);
    }
  }

  final Map<String, String> data = {};
  bool throwOnRead = false;
  bool throwOnDelete = false;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (throwOnRead) throw Exception('secure read error');
    return data[key];
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (throwOnDelete) throw Exception('secure delete error');
    data.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.clear();
  }
}

class FakeLocalAuthentication extends LocalAuthentication {
  FakeLocalAuthentication({
    this.isSupported = true,
    this.canCheck = true,
    this.biometrics = const [BiometricType.fingerprint],
    this.authResult = true,
    this.throwOnCheck = false,
    this.throwOnBiometrics = false,
    this.authException,
  });

  bool isSupported;
  bool canCheck;
  List<BiometricType> biometrics;
  bool authResult;
  bool throwOnCheck;
  bool throwOnBiometrics;
  Object? authException;
  int authenticateCalls = 0;
  String? lastReason;

  @override
  Future<bool> isDeviceSupported() async {
    if (throwOnCheck) throw Exception('device check failed');
    return isSupported;
  }

  @override
  Future<bool> get canCheckBiometrics async {
    if (throwOnCheck) throw Exception('canCheck failed');
    return canCheck;
  }

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async {
    if (throwOnBiometrics) throw Exception('biometrics failed');
    return biometrics;
  }

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object?> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    authenticateCalls++;
    lastReason = localizedReason;
    if (authException != null) throw authException!;
    return authResult;
  }
}

class _ThrowingVerifyAppLockService extends AppLockService {
  _ThrowingVerifyAppLockService() : super(storage: FakeSecureStorage());

  @override
  Future<bool> hasPin() async => true;

  @override
  Future<bool> verifyPin(String pin) async {
    throw StateError('keystore corrupted');
  }
}

class _FakeAutostart extends DesktopAutostartService {
  @override
  bool get isSupported => false;
}

class _FakeRcloneService extends Fake implements RcloneService {}

class _FakeSecureConfigService extends Fake implements SecureConfigService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLockService Tests', () {
    late FakeSecureStorage fakeStorage;
    late FakeLocalAuthentication fakeAuth;
    late AppLockService service;

    setUp(() {
      fakeStorage = FakeSecureStorage();
      fakeAuth = FakeLocalAuthentication();
      service = AppLockService(storage: fakeStorage, localAuth: fakeAuth);
    });

    test('hasPin handles empty, whitespace, stored, and throwing storage',
        () async {
      expect(await service.hasPin(), isFalse);
      fakeStorage.data[AppLockService.pinStorageKey] = '   ';
      expect(await service.hasPin(), isFalse);
      fakeStorage.data[AppLockService.pinStorageKey] = 'stored-hash';
      expect(await service.hasPin(), isTrue);
      fakeStorage.throwOnRead = true;
      expect(await service.hasPin(), isFalse);
    });

    test('savePin hashes with salted PBKDF2-SHA256, trims input, and uses distinct salts',
        () async {
      await service.savePin(' 123456 ');
      final hash1 = fakeStorage.data[AppLockService.pinStorageKey]!;
      final parts1 = hash1.split(r'$');
      expect(parts1, hasLength(4));
      expect(parts1[0], 'pbkdf2_sha256');
      expect(parts1[1], '100000');
      expect(parts1[2], isNotEmpty);
      expect(parts1[3], isNotEmpty);

      await service.savePin('123456');
      final hash2 = fakeStorage.data[AppLockService.pinStorageKey]!;
      expect(hash2, isNot(equals(hash1)));
      expect(await service.verifyPin('123456'), isTrue);
      expect(await service.verifyPin(' 123456 '), isTrue);
      expect(await service.verifyPin('654321'), isFalse);
    });

    test('savePin rejects non-6-digit PINs', () async {
      for (final invalid in ['', '12345', '1234567', '12ab56', 'abcdef']) {
        await expectLater(
          service.savePin(invalid),
          throwsA(isA<ArgumentError>()),
        );
      }
      expect(await service.hasPin(), isFalse);
    });

    test('verifyPin handles malformed hashes, non-6-digit input, and read errors',
        () async {
      expect(await service.verifyPin('12345'), isFalse);
      expect(await service.verifyPin('123456'), isFalse);

      for (final malformed in [
        'pbkdf2_sha256\$0\$c2FsdA==\$aGFzaA==',
        'pbkdf2_sha256\$notanint\$c2FsdA==\$aGFzaA==',
        'pbkdf2_sha256\$1000\$!!!invalid-base64!!!\$aGFzaA==',
        'unknown\$1000\$salt',
      ]) {
        fakeStorage.data[AppLockService.pinStorageKey] = malformed;
        expect(await service.verifyPin('123456'), isFalse);
      }

      fakeStorage.throwOnRead = true;
      expect(await service.verifyPin('123456'), isFalse);
    });

    test('verifyPin accepts legacy plaintext PIN and migrates to hashed format',
        () async {
      fakeStorage.data[AppLockService.pinStorageKey] = '987654';
      expect(await service.verifyPin('000000'), isFalse);
      expect(fakeStorage.data[AppLockService.pinStorageKey], '987654');

      expect(await service.verifyPin('987654'), isTrue);
      final migrated = fakeStorage.data[AppLockService.pinStorageKey]!;
      expect(migrated, startsWith(r'pbkdf2_sha256$100000$'));
      expect(await service.verifyPin('987654'), isTrue);
    });

    test('clearPin deletes stored PIN and swallows storage errors', () async {
      await service.savePin('123456');
      await service.clearPin();
      expect(await service.hasPin(), isFalse);

      fakeStorage.throwOnDelete = true;
      await service.clearPin();
    });

    test('Biometric capability and authentication handle unsupported & error branches',
        () async {
      expect(await service.canCheckBiometrics(), isTrue);
      expect(
        await service.getAvailableBiometrics(),
        const [BiometricType.fingerprint],
      );

      fakeAuth.isSupported = false;
      expect(await service.canCheckBiometrics(), isFalse);
      expect(await service.authenticateWithBiometrics(), isFalse);
      expect(fakeAuth.authenticateCalls, 0);

      fakeAuth.isSupported = true;
      fakeAuth.canCheck = false;
      expect(await service.canCheckBiometrics(), isFalse);

      fakeAuth.canCheck = true;
      fakeAuth.authResult = true;
      expect(
        await service.authenticateWithBiometrics(reason: 'Unlock now'),
        isTrue,
      );
      expect(fakeAuth.authenticateCalls, 1);
      expect(fakeAuth.lastReason, 'Unlock now');

      fakeAuth.authException = PlatformException(code: 'AuthFailed');
      expect(await service.authenticateWithBiometrics(), isFalse);

      fakeAuth.authException = StateError('unexpected');
      expect(await service.authenticateWithBiometrics(), isFalse);

      fakeAuth.throwOnCheck = true;
      fakeAuth.throwOnBiometrics = true;
      expect(await service.canCheckBiometrics(), isFalse);
      expect(await service.getAvailableBiometrics(), isEmpty);
    });
  });

  group('AppLockState & AppLockNotifier Logic Tests', () {
    test('localizedErrorMessage resolves every AppLockErrorType and null fallback',
        () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      expect(
        const AppLockState(
          errorType: AppLockErrorType.incorrectPin,
        ).localizedErrorMessage(l10n),
        l10n.pinIncorrect,
      );
      expect(
        const AppLockState(
          errorType: AppLockErrorType.tooManyAttempts,
          lockoutRemainingSeconds: 45,
        ).localizedErrorMessage(l10n),
        l10n.pinTooManyAttempts(45),
      );
      expect(
        const AppLockState(
          errorType: AppLockErrorType.verificationFailed,
          errorDetail: 'io_err',
        ).localizedErrorMessage(l10n),
        l10n.pinVerificationError('io_err'),
      );
      expect(
        const AppLockState(
          errorMessage: 'Custom fallback',
        ).localizedErrorMessage(l10n),
        'Custom fallback',
      );
    });

    test('Lifecycle auto-lock respects immediate, non-zero timeout, and disabled states',
        () async {
      final storage = FakeSecureStorage();
      final auth = FakeLocalAuthentication();
      final lockService = AppLockService(storage: storage, localAuth: auth);
      await lockService.savePin('123456');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(appLockEnabled: true, autoLockTimeoutMinutes: 5),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(appLockProvider).isLocked, isTrue);
      notifier.unlock();
      expect(container.read(appLockProvider).isLocked, isFalse);

      // Resumed without prior pause does nothing
      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isFalse);

      // Pause/inactive followed immediately by resume within 5min stays unlocked & clears lastPausedAt
      notifier.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(container.read(appLockProvider).lastPausedAt, isNotNull);
      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isFalse);
      expect(container.read(appLockProvider).lastPausedAt, isNull);

      // Backdate lastPausedAt past 5min timeout -> resume locks app
      notifier.state = notifier.state.copyWith(
        lastPausedAt: () => DateTime.now().subtract(const Duration(minutes: 6)),
      );
      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isTrue);
      expect(container.read(appLockProvider).lastPausedAt, isNull);

      // Immediate timeout (0 min) locks on paused -> resumed
      await container.read(settingsProvider.notifier).setAutoLockTimeoutMinutes(0);
      await Future<void>.delayed(Duration.zero);
      container.read(appLockProvider.notifier).unlock();
      container.read(appLockProvider.notifier).didChangeAppLifecycleState(AppLifecycleState.paused);
      container.read(appLockProvider.notifier).didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isTrue);

      // Disabled appLockEnabled ignores lifecycle events
      await container.read(settingsProvider.notifier).setAppLockEnabled(false);
      await Future<void>.delayed(Duration.zero);
      container.read(appLockProvider.notifier).didChangeAppLifecycleState(AppLifecycleState.paused);
      container.read(appLockProvider.notifier).didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isFalse);
    });

    test('Exponential backoff escalates cooldown 30s -> 60s and resets on valid PIN',
        () async {
      final storage = FakeSecureStorage();
      final lockService = AppLockService(
        storage: storage,
        localAuth: FakeLocalAuthentication(),
      );
      await lockService.savePin('123456');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(appLockEnabled: true)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      for (var i = 1; i <= 4; i++) {
        expect(await notifier.verifyPin('000000'), isFalse);
        expect(container.read(appLockProvider).failedAttempts, i);
        expect(
          container.read(appLockProvider).errorType,
          AppLockErrorType.incorrectPin,
        );
        expect(container.read(appLockProvider).isLockedOut, isFalse);
      }

      // 5th failure triggers 30s lockout
      expect(await notifier.verifyPin('000000'), isFalse);
      expect(container.read(appLockProvider).failedAttempts, 5);
      expect(container.read(appLockProvider).isLockedOut, isTrue);
      expect(
        container.read(appLockProvider).errorType,
        AppLockErrorType.tooManyAttempts,
      );
      expect(container.read(appLockProvider).lockoutRemainingSeconds, 30);

      // Trying even the RIGHT pin while locked out returns false
      expect(await notifier.verifyPin('123456'), isFalse);
      expect(container.read(appLockProvider).isLocked, isTrue);

      // Simulate lockout expired -> 6th failure doubles cooldown to 60s
      notifier.state = notifier.state.copyWith(
        lockoutUntil: () => DateTime.now().subtract(const Duration(seconds: 1)),
      );
      expect(await notifier.verifyPin('000000'), isFalse);
      expect(container.read(appLockProvider).failedAttempts, 6);
      expect(container.read(appLockProvider).lockoutRemainingSeconds, 60);

      // Clear lockout and verify valid PIN resets attempts & unlocks
      notifier.state = notifier.state.copyWith(lockoutUntil: () => null);
      expect(await notifier.verifyPin('123456'), isTrue);
      expect(container.read(appLockProvider).isLocked, isFalse);
      expect(container.read(appLockProvider).failedAttempts, 0);
      expect(container.read(appLockProvider).errorType, isNull);
    });

    test('verifyPin reports verificationFailed when service throws & biometrics respects settings',
        () async {
      final storage = FakeSecureStorage();
      final auth = FakeLocalAuthentication(authResult: false);
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(_ThrowingVerifyAppLockService()),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(appLockEnabled: true),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      expect(await notifier.verifyPin('123456'), isFalse);
      expect(
        container.read(appLockProvider).errorType,
        AppLockErrorType.verificationFailed,
      );
      expect(container.read(appLockProvider).errorDetail, contains('keystore corrupted'));

      // Biometrics container check
      final lockService = AppLockService(storage: storage, localAuth: auth);
      final bioContainer = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(appLockEnabled: true, useBiometrics: false),
            ),
          ),
        ],
      );
      addTearDown(bioContainer.dispose);
      final bioNotifier = bioContainer.read(appLockProvider.notifier);
      await bioNotifier.refreshCapabilities();

      // useBiometrics=false blocks prompt
      expect(await bioNotifier.authenticateWithBiometrics(), isFalse);
      expect(auth.authenticateCalls, 0);

      // Enable biometrics & wait for rebuild capabilities refresh, then fail once and succeed
      await bioContainer.read(settingsProvider.notifier).setUseBiometrics(true);
      await bioContainer.read(appLockProvider.notifier).refreshCapabilities();
      expect(
        await bioContainer.read(appLockProvider.notifier).authenticateWithBiometrics(),
        isFalse,
      );
      expect(bioContainer.read(appLockProvider).isAuthenticating, isFalse);
      expect(auth.authenticateCalls, 1);

      auth.authResult = true;
      expect(
        await bioContainer.read(appLockProvider.notifier).authenticateWithBiometrics(),
        isTrue,
      );
      expect(bioContainer.read(appLockProvider).isLocked, isFalse);
    });

    testWidgets('AppLockGate blocks access when locked and records pointer activity when unlocked',
        (tester) async {
      final storage = FakeSecureStorage();
      final lockService = AppLockService(
        storage: storage,
        localAuth: FakeLocalAuthentication(isSupported: false, canCheck: false),
      );
      await lockService.savePin('123456');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(appLockEnabled: true, autoLockTimeoutMinutes: 1),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: AppLockGate(child: Scaffold(body: Text('Dashboard'))),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(AppLockScreen), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);

      container.read(appLockProvider.notifier).unlock();
      await tester.pump();
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.byType(AppLockScreen), findsNothing);

      // Advance past 1m via FakeAsync clock in pump
      await tester.pump(const Duration(seconds: 40));
      await tester.tap(find.text('Dashboard'));
      await tester.pump(const Duration(seconds: 40));
      expect(container.read(appLockProvider).isLocked, isFalse);

      // Advance 61s more without activity -> verify gate locks back to AppLockScreen
      await tester.pump(const Duration(seconds: 61));
      expect(container.read(appLockProvider).isLocked, isTrue);
      expect(find.byType(AppLockScreen), findsOneWidget);
    });
  });

  group('AppLockScreen, PinSetupDialog & SettingsScreen AppLock UI Tests', () {
    testWidgets(
        'AppLockScreen updates PIN indicator dots, backspace, keyboard, wrong PIN error, and biometric button',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = FakeSecureStorage();
      final auth = FakeLocalAuthentication(
        authResult: false,
      );
      final lockService = AppLockService(storage: storage, localAuth: auth);
      await lockService.savePin('654321');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(appLockEnabled: true),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: AppLockScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      int filledDotCount() {
        final primary = Theme.of(tester.element(find.byType(AppLockScreen)))
            .colorScheme
            .primary;
        return tester
            .widgetList<Container>(find.byType(Container))
            .where((c) {
              final d = c.decoration;
              return d is BoxDecoration &&
                  d.shape == BoxShape.circle &&
                  d.color == primary;
            })
            .length;
      }

      expect(filledDotCount(), 0);

      // Tap keypad digits 1, 2, 3 -> 3 filled dots
      await tester.tap(find.text('1'));
      await tester.pump();
      await tester.tap(find.text('2'));
      await tester.pump();
      await tester.tap(find.text('3'));
      await tester.pump();
      expect(filledDotCount(), 3);

      // Backspace removes 1 digit -> 2 filled dots
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pump();
      expect(filledDotCount(), 2);

      // Enter wrong remaining digits (4, 5, 6, 0) -> auto-submits 6 digits -> pinIncorrect & dots cleared
      await tester.tap(find.text('4'));
      await tester.pump();
      await tester.tap(find.text('5'));
      await tester.pump();
      await tester.tap(find.text('6'));
      await tester.pump();
      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();

      expect(container.read(appLockProvider).isLocked, isTrue);
      expect(find.text('Incorrect PIN. Try again.'), findsOneWidget);
      expect(filledDotCount(), 0);

      // Biometric unlock button succeeds when authResult flips to true
      auth.authResult = true;
      await tester.tap(find.text('Unlock with Biometrics'));
      await tester.pumpAndSettle();
      expect(container.read(appLockProvider).isLocked, isFalse);
    });

    testWidgets('PinSetupDialog supports setup, change, and verify modes strictly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Setup mode: button disabled while <6 digits, mismatch shows error, match saves
      String? savedPin;
      bool? setupResult;
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Builder(
            builder: (ctx) => FilledButton(
              onPressed: () async {
                setupResult = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => PinSetupDialog(
                    mode: PinDialogMode.setup,
                    onSaveNewPin: (p) async => savedPin = p,
                  ),
                );
              },
              child: const Text('OpenSetup'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenSetup'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue')).onPressed,
        isNull,
      );

      for (final d in ['1', '1', '2', '2', '3', '3']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Enter mismatched confirm PIN
      for (final d in ['9', '9', '9', '9', '9', '9']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('PINs do not match. Try again.'), findsOneWidget);

      // Re-enter matching confirm PIN via keyboard & keypad
      for (final d in ['1', '1', '2', '2', '3', '3']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(savedPin, '112233');
      expect(setupResult, isTrue);

      // 2. Change mode: old PIN verified (rejects wrong, accepts right), then sets new PIN
      String? changedPin;
      bool? changeResult;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Builder(
            builder: (ctx) => FilledButton(
              onPressed: () async {
                changeResult = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => PinSetupDialog(
                    mode: PinDialogMode.change,
                    onVerifyOldPin: (pin) async => pin == '112233',
                    onSaveNewPin: (pin) async => changedPin = pin,
                  ),
                );
              },
              child: const Text('OpenChange'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenChange'));
      await tester.pumpAndSettle();

      // Wrong old PIN
      for (final d in ['0', '0', '0', '0', '0', '0']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect PIN. Try again.'), findsOneWidget);

      // Right old PIN
      for (final d in ['1', '1', '2', '2', '3', '3']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // New PIN
      for (final d in ['7', '7', '8', '8', '9', '9']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Confirm new PIN + backspace check
      await tester.tap(find.text('0'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pump();
      for (final d in ['7', '7', '8', '8', '9', '9']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(changedPin, '778899');
      expect(changeResult, isTrue);

      // 3. Verify mode: pops true on valid PIN without save callback
      bool? verifyResult;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Builder(
            builder: (ctx) => FilledButton(
              onPressed: () async {
                verifyResult = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => PinSetupDialog(
                    mode: PinDialogMode.verify,
                    onVerifyOldPin: (pin) async => pin == '778899',
                  ),
                );
              },
              child: const Text('OpenVerify'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenVerify'));
      await tester.pumpAndSettle();
      for (final d in ['7', '7', '8', '8', '9', '9']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(verifyResult, isTrue);
    });

    testWidgets(
        'SettingsScreen App Lock toggle enables PIN, updates biometrics & timeout, changes PIN, and disables cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = FakeSecureStorage();
      final auth = FakeLocalAuthentication();
      final lockService = AppLockService(storage: storage, localAuth: auth);
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Security category in Settings
      await tester.tap(
        find.byKey(const ValueKey('settings_category_security')),
      );
      await tester.pumpAndSettle();

      // Enable App Lock -> opens setup dialog
      final appLockTile = find.text('App Lock (PIN / Biometrics)');
      await tester.ensureVisible(appLockTile);
      await tester.tap(appLockTile);
      await tester.pumpAndSettle();

      for (final d in ['1', '2', '3', '4', '5', '6']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      for (final d in ['1', '2', '3', '4', '5', '6']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).appLockEnabled, isTrue);
      expect(await lockService.verifyPin('123456'), isTrue);
      expect(find.text('Change PIN'), findsOneWidget);

      // Toggle biometric switch off
      await tester.tap(find.text('Biometric Authentication'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).useBiometrics, isFalse);

      // Change Auto Lock timeout to 15 minutes
      await tester.tap(find.text('Immediately'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('After 15 minutes').last);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).autoLockTimeoutMinutes, 15);

      // Disable App Lock -> verifies PIN -> clears PIN
      await tester.tap(appLockTile);
      await tester.pumpAndSettle();
      for (final d in ['1', '2', '3', '4', '5', '6']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).appLockEnabled, isFalse);
      expect(await lockService.hasPin(), isFalse);
    });

    test('savePin and verifyPin work end-to-end inside a background Isolate', () async {
      final storage = FakeSecureStorage();
      final service = AppLockService(
        storage: storage,
        localAuth: FakeLocalAuthentication(),
        useIsolate: true,
      );
      await service.savePin('246810');
      expect(await service.verifyPin('246810'), isTrue);
      expect(await service.verifyPin('000000'), isFalse);
    });

    test('toggling unrelated settings does not relock an unlocked session or wipe persisted lockout', () async {
      final storage = FakeSecureStorage();
      final lockService = AppLockService(
        storage: storage,
        localAuth: FakeLocalAuthentication(isSupported: false, canCheck: false),
      );
      await lockService.savePin('123456');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(appLockEnabled: true)),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Fail PIN 5 times -> triggers persisted lockout
      for (var i = 0; i < 5; i++) {
        await container.read(appLockProvider.notifier).verifyPin('999999');
      }
      expect(container.read(appLockProvider).isLockedOut, isTrue);

      // Simulate restart with a new ProviderContainer sharing storage -> lockout persists!
      final restarted = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(_FakeAutostart()),
          appLockServiceProvider.overrideWithValue(lockService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(appLockEnabled: true)),
          ),
        ],
      );
      addTearDown(restarted.dispose);
      await restarted.read(appLockProvider.notifier).refreshCapabilities();
      expect(restarted.read(appLockProvider).failedAttempts, 5);
      expect(restarted.read(appLockProvider).isLockedOut, isTrue);

      // Unlocking clears persisted lockout; toggling theme/language stays unlocked
      restarted.read(appLockProvider.notifier).unlock();
      expect(restarted.read(appLockProvider).isLocked, isFalse);

      await restarted.read(settingsProvider.notifier).setThemeMode(ThemeMode.dark);
      await restarted.read(settingsProvider.notifier).setLanguage('it');
      expect(restarted.read(appLockProvider).isLocked, isFalse);
    });
  });
}
