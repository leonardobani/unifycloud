import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/ui/theme/app_theme.dart';
import 'package:unifycloud/src/ui/widgets/desktop_window_shell.dart';
import 'package:unifycloud/src/ui/widgets/unify_cloud_logo.dart';

class _FakeDesktopWindowController implements DesktopWindowController {
  _FakeDesktopWindowController();

  bool _isMaximized = false;
  bool _isFullScreen = false;
  bool _isFocused = true;
  final List<VoidCallback> _listeners = [];

  int minimizeCalls = 0;
  int toggleMaximizeCalls = 0;
  int closeCalls = 0;
  bool disposed = false;

  @override
  bool get isMaximized => _isMaximized;

  @override
  bool get isFullScreen => _isFullScreen;

  @override
  bool get isFocused => _isFocused;

  @override
  bool get useNativeWrappers => false;

  void update({bool? isMaximized, bool? isFullScreen, bool? isFocused}) {
    if (isMaximized != null) _isMaximized = isMaximized;
    if (isFullScreen != null) _isFullScreen = isFullScreen;
    if (isFocused != null) _isFocused = isFocused;
    for (final listener in List<VoidCallback>.of(_listeners)) {
      listener();
    }
  }

  @override
  VoidCallback addListener(VoidCallback onChanged) {
    _listeners.add(onChanged);
    return () => _listeners.remove(onChanged);
  }

  @override
  void minimize() => minimizeCalls++;

  @override
  void toggleMaximize() => toggleMaximizeCalls++;

  @override
  void close() => closeCalls++;

  @override
  void dispose() {
    disposed = true;
    _listeners.clear();
  }
}

Widget _buildTestApp({
  required DesktopWindowController controller,
  required TargetPlatform platform,
  required AppSettings settings,
  required ThemeData theme,
  bool enabled = true,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      settingsProvider.overrideWith(() => SettingsNotifier(settings)),
    ],
    child: MaterialApp(
      theme: theme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      builder: (context, child) => DesktopWindowShell(
        enabledOverride: enabled,
        platformOverride: platform,
        controllerOverride: controller,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const Scaffold(
        body: Center(child: Text('App Body')),
      ),
    ),
  );
}

void main() {
  group('AppSettings useCustomTitleBar serialization', () {
    test('defaults to true when absent from legacy saved JSON', () {
      const defaults = AppSettings();
      expect(defaults.useCustomTitleBar, isTrue);

      final parsed = AppSettings.fromJson(const {});
      expect(parsed.useCustomTitleBar, isTrue);
    });

    test('round-trips through toJson, fromJson, copyWith, ==, and hashCode', () {
      const enabled = AppSettings();
      final disabled = enabled.copyWith(useCustomTitleBar: false);

      expect(disabled.useCustomTitleBar, isFalse);
      expect(disabled == enabled, isFalse);
      expect(disabled.hashCode == enabled.hashCode, isFalse);

      final json = disabled.toJson();
      expect(json['use_custom_title_bar'], isFalse);

      final restored = AppSettings.fromJson(json);
      expect(restored.useCustomTitleBar, isFalse);
      expect(restored, equals(disabled));
      expect(restored.hashCode, equals(disabled.hashCode));
    });
  });

  group('DesktopWindowShell widget tests', () {
    testWidgets('renders themed title bar matching UnifyCloud Light scaffold background on Linux', (tester) async {
      final controller = _FakeDesktopWindowController();
      final lightTheme = AppTheme.buildTheme(
        preset: AppThemePreset.logo,
        brightness: Brightness.light,
      );

      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.linux,
          settings: const AppSettings(),
          theme: lightTheme,
        ),
      );
      await tester.pumpAndSettle();

      final titleBarMaterial = tester.widget<Material>(
        find.byKey(const ValueKey('desktop_title_bar')),
      );
      expect(titleBarMaterial.color, equals(lightTheme.scaffoldBackgroundColor));
      expect(find.byType(UnifyCloudLogo), findsNothing);
      expect(find.text('App Body'), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop_titlebar_minimize')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop_titlebar_maximize')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop_titlebar_close')), findsOneWidget);

      // Verify floating border is drawn on Linux when unmaximized.
      final borderBox = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('desktop_window_border')),
      );
      expect((borderBox.decoration as BoxDecoration).border, isNotNull);
    });

    testWidgets('matches COSMIC Dark theme on Windows', (tester) async {
      final controller = _FakeDesktopWindowController();
      final cosmicDark = AppTheme.buildTheme(
        preset: AppThemePreset.cosmic,
        brightness: Brightness.dark,
      );

      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.windows,
          settings: const AppSettings(),
          theme: cosmicDark,
        ),
      );
      await tester.pumpAndSettle();

      final titleBarMaterial = tester.widget<Material>(
        find.byKey(const ValueKey('desktop_title_bar')),
      );
      expect(titleBarMaterial.color, equals(cosmicDark.scaffoldBackgroundColor));
      expect(find.byKey(const ValueKey('desktop_window_border')), findsNothing);
    });

    testWidgets('Minimize, Maximize, and Close buttons invoke controller actions', (tester) async {
      final controller = _FakeDesktopWindowController();
      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.linux,
          settings: const AppSettings(),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('desktop_titlebar_minimize')));
      await tester.tap(find.byKey(const ValueKey('desktop_titlebar_maximize')));
      await tester.tap(find.byKey(const ValueKey('desktop_titlebar_close')));

      expect(controller.minimizeCalls, equals(1));
      expect(controller.toggleMaximizeCalls, equals(1));
      expect(controller.closeCalls, equals(1));
    });

    testWidgets('updates icon/tooltip and removes Linux border when maximized', (tester) async {
      final controller = _FakeDesktopWindowController();
      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.linux,
          settings: const AppSettings(),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Maximize'), findsOneWidget);
      expect(find.byIcon(Icons.crop_square_rounded), findsOneWidget);

      controller.update(isMaximized: true);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Restore'), findsOneWidget);
      expect(find.byIcon(Icons.filter_none_rounded), findsOneWidget);

      final borderBox = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('desktop_window_border')),
      );
      expect((borderBox.decoration as BoxDecoration).border, isNull);
    });

    testWidgets('hides DesktopTitleBar when entering fullscreen', (tester) async {
      final controller = _FakeDesktopWindowController();
      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.linux,
          settings: const AppSettings(),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop_title_bar')), findsOneWidget);

      controller.update(isFullScreen: true);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop_title_bar')), findsNothing);
      expect(find.text('App Body'), findsOneWidget);
    });

    testWidgets('macOS mode omits Flutter right-side controls while keeping drag bar', (tester) async {
      final controller = _FakeDesktopWindowController();
      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.macOS,
          settings: const AppSettings(),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('desktop_title_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop_titlebar_minimize')), findsNothing);
      expect(find.byKey(const ValueKey('desktop_titlebar_maximize')), findsNothing);
      expect(find.byKey(const ValueKey('desktop_titlebar_close')), findsNothing);
    });

    testWidgets('passes through directly on Android and when disabled in settings', (tester) async {
      final controller = _FakeDesktopWindowController();

      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.android,
          settings: const AppSettings(),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop_title_bar')), findsNothing);
      expect(find.text('App Body'), findsOneWidget);

      await tester.pumpWidget(
        _buildTestApp(
          controller: controller,
          platform: TargetPlatform.linux,
          settings: const AppSettings(useCustomTitleBar: false),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop_title_bar')), findsNothing);
      expect(find.text('App Body'), findsOneWidget);
    });
  });
}
