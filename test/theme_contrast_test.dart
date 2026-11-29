import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/theme/app_theme.dart';
import 'package:unifycloud/src/ui/widgets/breadcrumbs_bar.dart';
import 'package:unifycloud/src/ui/widgets/expandable_error_box.dart';
import 'package:unifycloud/src/ui/widgets/file_type_icon.dart';
import 'package:unifycloud/src/ui/widgets/transfer_panel.dart';

class CloudAccountsMock extends CloudAccountsNotifier {
  CloudAccountsMock(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;
}

class FileExplorerMock extends FileExplorerNotifier {
  FileExplorerMock(this._initial);
  final FileExplorerState _initial;

  @override
  FileExplorerState build() => _initial;
}

class SettingsMock extends SettingsNotifier {
  SettingsMock(this._initial);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;
}

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  group('AppTheme Tokens, Provider Mapping & WCAG Contrast Tests', () {
    test('AppTheme lightTheme and darkTheme specify M3 tokens & WCAG AA foreground contrast', () {
      final light = AppTheme.lightTheme;
      expect(light.useMaterial3, isTrue);
      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, AppTheme.backgroundLight);
      expect(light.cardTheme.color, AppTheme.cardLight);
      expect(light.colorScheme.surface, AppTheme.surfaceLight);
      expect(light.appBarTheme.backgroundColor, AppTheme.backgroundLight);
      expect(light.appBarTheme.foregroundColor, const Color(0xFF1A1C1E));
      expect(light.dividerTheme.color, AppTheme.borderLight);

      final dark = AppTheme.darkTheme;
      expect(dark.useMaterial3, isTrue);
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, AppTheme.backgroundDark);
      expect(dark.cardTheme.color, AppTheme.cardDark);
      expect(dark.colorScheme.surface, AppTheme.surfaceDark);
      expect(dark.appBarTheme.backgroundColor, AppTheme.backgroundDark);
      expect(dark.appBarTheme.foregroundColor, Colors.white);
      expect(dark.dividerTheme.color, AppTheme.borderDark);

      // WCAG AA text contrast checks (>= 4.5:1)
      expect(
        _contrastRatio(light.colorScheme.onSurface, AppTheme.backgroundLight),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(light.colorScheme.onSurfaceVariant, AppTheme.cardLight),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(dark.colorScheme.onSurface, AppTheme.backgroundDark),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(dark.colorScheme.onSurfaceVariant, AppTheme.cardDark),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          light.appBarTheme.foregroundColor!,
          light.appBarTheme.backgroundColor!,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          dark.appBarTheme.foregroundColor!,
          dark.appBarTheme.backgroundColor!,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('getProviderColor and getProviderIcon map every provider case-insensitively and fall back cleanly', () {
      final expectedColors = {
        'drive': const Color(0xFF4285F4),
        'dropbox': const Color(0xFF0061FF),
        'onedrive': const Color(0xFF0078D4),
        's3': const Color(0xFFFF9900),
        'sftp': const Color(0xFF4CAF50),
        'webdav': const Color(0xFF9C27B0),
        'local': const Color(0xFF607D8B),
        'crypt': const Color(0xFF00BFA5),
      };
      final expectedIcons = {
        'drive': Icons.add_to_drive,
        'dropbox': Icons.inventory_2_outlined,
        'onedrive': Icons.cloud_circle_outlined,
        's3': Icons.storage_outlined,
        'sftp': Icons.terminal_outlined,
        'webdav': Icons.dns_outlined,
        'local': Icons.laptop_outlined,
        'crypt': Icons.lock_outline_rounded,
      };

      for (final entry in expectedColors.entries) {
        expect(AppTheme.getProviderColor(entry.key), entry.value);
        expect(AppTheme.getProviderColor(entry.key.toUpperCase()), entry.value);
        expect(AppTheme.getProviderIcon(entry.key), expectedIcons[entry.key]);
        expect(
          AppTheme.getProviderIcon(entry.key.toUpperCase()),
          expectedIcons[entry.key],
        );
      }

      expect(AppTheme.getProviderColor('custom_unknown'), AppTheme.primaryColor);
      expect(AppTheme.getProviderIcon('custom_unknown'), Icons.cloud_outlined);
    });

    test('All theme presets (logo, cosmic, dynamic, classic) satisfy WCAG AA contrast in Light & Dark', () {
      final dynamicLight = ColorScheme.fromSeed(
        seedColor: const Color(0xFF00C853),
      );
      final dynamicDark = ColorScheme.fromSeed(
        seedColor: const Color(0xFF00C853),
        brightness: Brightness.dark,
      );

      for (final preset in AppThemePreset.values) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          final theme = AppTheme.buildTheme(
            preset: preset,
            brightness: brightness,
            dynamicColorScheme:
                brightness == Brightness.dark ? dynamicDark : dynamicLight,
          );
          expect(theme.useMaterial3, isTrue);
          expect(theme.brightness, brightness);

          final cardBg = theme.cardTheme.color!;
          final appBarBg = theme.appBarTheme.backgroundColor!;
          final appBarFg = theme.appBarTheme.foregroundColor!;

          expect(
            _contrastRatio(theme.colorScheme.onSurface, theme.scaffoldBackgroundColor),
            greaterThanOrEqualTo(4.5),
            reason: '$preset $brightness onSurface vs scaffold failed AA',
          );
          expect(
            _contrastRatio(theme.colorScheme.onSurfaceVariant, cardBg),
            greaterThanOrEqualTo(4.5),
            reason: '$preset $brightness onSurfaceVariant vs card failed AA',
          );
          expect(
            _contrastRatio(appBarFg, appBarBg),
            greaterThanOrEqualTo(4.5),
            reason: '$preset $brightness appBar foreground vs background failed AA',
          );
          expect(
            _contrastRatio(theme.colorScheme.onPrimary, theme.colorScheme.primary),
            greaterThanOrEqualTo(4.5),
            reason: '$preset $brightness onPrimary vs primary failed AA',
          );
        }
      }

      // Specific identity checks for Logo, COSMIC DE, and Dynamic fallback
      final logoDark = AppTheme.buildTheme(
        preset: AppThemePreset.logo,
        brightness: Brightness.dark,
      );
      expect(logoDark.colorScheme.primary, AppTheme.logoLavender);
      expect(logoDark.scaffoldBackgroundColor, AppTheme.logoBackgroundDark);

      final cosmicDark = AppTheme.buildTheme(
        preset: AppThemePreset.cosmic,
        brightness: Brightness.dark,
      );
      expect(cosmicDark.colorScheme.primary, AppTheme.cosmicOrange);
      expect(cosmicDark.scaffoldBackgroundColor, AppTheme.cosmicBackgroundDark);

      final dynamicFallbackDark = AppTheme.buildTheme(
        preset: AppThemePreset.dynamic,
        brightness: Brightness.dark,
      );
      expect(
        dynamicFallbackDark.colorScheme.primary,
        logoDark.colorScheme.primary,
      );

      final dynamicSwitched = AppTheme.buildTheme(
        preset: AppThemePreset.dynamic,
        brightness: Brightness.light,
        dynamicColorScheme: dynamicDark,
      );
      expect(dynamicSwitched.brightness, Brightness.light);
    });
  });

  group('Light & Dark Mode Widget Contrast Tests', () {
    const sampleAccounts = CloudAccountsState(
      remotes: [
        CloudRemote(
          name: 'MyDrive',
          type: 'drive',
          quota: StorageQuota(
            total: 15 * 1024 * 1024 * 1024,
            used: 5 * 1024 * 1024 * 1024,
            free: 10 * 1024 * 1024 * 1024,
          ),
        ),
      ],
    );

    for (final brightness in [Brightness.light, Brightness.dark]) {
      final theme =
          brightness == Brightness.light ? AppTheme.lightTheme : AppTheme.darkTheme;
      final label = brightness == Brightness.light ? 'Light' : 'Dark';

      testWidgets('HomeScreen renders free-space color appropriately in $label Mode',
          (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cloudAccountsProvider.overrideWith(() => CloudAccountsMock(sampleAccounts)),
            ],
            child: MaterialApp(
              theme: theme,
              locale: const Locale('it'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Panoramica Storage Aggregato'), findsOneWidget);
        final freeSpaceText = tester.widget<Text>(find.text('10.0 GB disponibili'));
        expect(
          freeSpaceText.style?.color,
          brightness == Brightness.dark
              ? const Color(0xFF69F0AE)
              : const Color(0xFF1B5E20),
        );
      });

      testWidgets('Core widgets use matching theme onSurfaceVariant in $label Mode',
          (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fileExplorerProvider.overrideWith(
                () => FileExplorerMock(
                  const FileExplorerState(
                    currentRemote: 'MyDrive',
                    currentPath: 'FolderA/FolderB',
                  ),
                ),
              ),
              settingsProvider.overrideWith(
                () => SettingsMock(
                  AppSettings(
                    themeMode: brightness == Brightness.dark
                        ? ThemeMode.dark
                        : ThemeMode.light,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: theme,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: const Scaffold(
                body: Column(
                  children: [
                    BreadcrumbsBar(),
                    ExpandableErrorBox(error: 'Detailed error trace 403 Forbidden'),
                    FileTypeIcon(fileName: 'unknown.xyz', isDir: false),
                    Expanded(child: FileExplorerScreen()),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final homeIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byType(BreadcrumbsBar).first,
            matching: find.byIcon(Icons.home_outlined),
          ),
        );
        expect(homeIcon.color, theme.colorScheme.onSurfaceVariant);

        final expandText = tester.widget<Text>(
          find.descendant(
            of: find.byType(ExpandableErrorBox),
            matching: find.text('Expand'),
          ),
        );
        expect(expandText.style?.color, theme.colorScheme.onSurfaceVariant);

        final genericIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byType(FileTypeIcon),
            matching: find.byIcon(Icons.insert_drive_file_outlined),
          ),
        );
        expect(genericIcon.color, theme.colorScheme.onSurfaceVariant);

        final emptyText = tester.widget<Text>(
          find.descendant(
            of: find.byType(FileExplorerScreen),
            matching: find.text('This folder is empty'),
          ),
        );
        expect(emptyText.style?.color, theme.colorScheme.onSurfaceVariant);
      });

      testWidgets('SettingsScreen and TransferSheet use theme tokens in $label Mode',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(
                () => SettingsMock(
                  AppSettings(
                    themeMode: brightness == Brightness.dark
                        ? ThemeMode.dark
                        : ThemeMode.light,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: theme,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: const Scaffold(
                body: Column(
                  children: [
                    Expanded(child: SettingsScreen()),
                    SizedBox(height: 300, child: TransferSheet()),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Appearance & Theme'), findsOneWidget);
        expect(find.text('Transfer Queue (0)'), findsOneWidget);
        final queueSubtitle = tester.widget<Text>(
          find.text('Downloads, uploads, and cloud copies will appear here.'),
        );
        expect(queueSubtitle.style?.color, theme.colorScheme.onSurfaceVariant);
      });
    }

    testWidgets('HomeScreen reflects active COSMIC DE orange primary instead of hardcoded blue',
        (tester) async {
      final cosmicDark = AppTheme.buildTheme(
        preset: AppThemePreset.cosmic,
        brightness: Brightness.dark,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(() => CloudAccountsMock(sampleAccounts)),
          ],
          child: MaterialApp(
            theme: cosmicDark,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final overviewIcon = tester.widget<Icon>(find.byIcon(Icons.pie_chart_outline));
      expect(overviewIcon.color, AppTheme.cosmicOrange);
      final pinIcon = tester.widget<Icon>(find.byIcon(Icons.push_pin_outlined));
      expect(pinIcon.color, AppTheme.cosmicOrange);
    });
  });
}
