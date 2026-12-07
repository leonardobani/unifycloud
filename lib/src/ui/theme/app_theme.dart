import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/device_mount.dart';
import '../../models/settings_models.dart';

class _ThemePalette {
  const _ThemePalette({
    required this.brightness,
    required this.colorScheme,
    required this.scaffoldBackground,
    required this.cardBackground,
    required this.border,
    required this.appBarForeground,
    required this.dialogBackground,
    required this.railIndicatorColor,
    required this.railSelectedIconColor,
    required this.railUnselectedIconColor,
    required this.navBarElevation,
    this.withInputTheme = false,
  });

  final Brightness brightness;
  final ColorScheme colorScheme;
  final Color scaffoldBackground;
  final Color cardBackground;
  final Color border;
  final Color appBarForeground;
  final Color dialogBackground;
  final Color railIndicatorColor;
  final Color railSelectedIconColor;
  final Color railUnselectedIconColor;
  final double navBarElevation;
  final bool withInputTheme;
}

class AppTheme {
  // Classic Modern Cloud Blue tokens (kept for backwards compatibility)
  static const primaryColor = Color(0xFF1E88E5); // Modern Cloud Blue
  static const secondaryColor = Color(0xFF26A69A); // Teal accent
  static const surfaceDark = Color(0xFF121820);
  static const backgroundDark = Color(0xFF0D1117);
  static const cardDark = Color(0xFF1A222D);

  static const surfaceLight = Color(0xFFFFFFFF);
  static const backgroundLight = Color(0xFFF8F9FA);
  static const cardLight = Color(0xFFFFFFFF);
  static const borderLight = Color(0xFFE2E8F0);
  static const borderDark = Color(0xFF2D3748);

  // UnifyCloud Logo palette tokens (sampled from unifycloudLogo.png)
  static const logoLavender = Color(0xFFD8BBFF);
  static const logoViolet = Color(0xFF6043C6);
  static const logoSkyBlue = Color(0xFF7C9AE0);
  static const logoCloudCyan = Color(0xFFBFEBF4);
  static const logoFolderGold = Color(0xFFFEFF82);
  static const logoFolderOlive = Color(0xFF706B00);
  static const logoBackgroundLight = Color(0xFFF6F1FF);
  static const logoSurfaceLight = Color(0xFFFDFBFF);
  static const logoCardLight = Color(0xFFFFFFFF);
  static const logoBorderLight = Color(0xFFDCD0F5);
  static const logoBackgroundDark = Color(0xFF100E18);
  static const logoSurfaceDark = Color(0xFF161322);
  static const logoCardDark = Color(0xFF1E1A2D);
  static const logoBorderDark = Color(0xFF362E52);

  // COSMIC DE Orange & Black palette tokens
  static const cosmicOrange = Color(0xFFFF7A1A);
  static const cosmicAmber = Color(0xFFFAA41A);
  static const cosmicBurntOrange = Color(0xFFB84300);
  static const cosmicBackgroundDark = Color(0xFF0B0B0D);
  static const cosmicSurfaceDark = Color(0xFF121216);
  static const cosmicCardDark = Color(0xFF19191F);
  static const cosmicBorderDark = Color(0xFF2D2D36);
  static const cosmicBackgroundLight = Color(0xFFFAF7F4);
  static const cosmicSurfaceLight = Color(0xFFFFFFFF);
  static const cosmicCardLight = Color(0xFFFFFFFF);
  static const cosmicBorderLight = Color(0xFFE6DDD5);

  static ThemeData? _cachedLogoLight;
  static ThemeData? _cachedLogoDark;
  static ThemeData? _cachedCosmicLight;
  static ThemeData? _cachedCosmicDark;
  static ThemeData? _cachedClassicLight;
  static ThemeData? _cachedClassicDark;

  /// Classic dark theme getter.
  static ThemeData get darkTheme => _cachedClassicDark ??= _buildClassicDark();

  /// Classic light theme getter.
  static ThemeData get lightTheme =>
      _cachedClassicLight ??= _buildClassicLight();

  /// Builds a complete Material 3 [ThemeData] for [preset] and [brightness].
  ///
  /// Static presets are memoized across rebuilds to avoid recreating full
  /// Material 3 [ThemeData] graphs on every Settings/MaterialApp rebuild.
  static ThemeData buildTheme({
    required AppThemePreset preset,
    required Brightness brightness,
    ColorScheme? dynamicColorScheme,
  }) {
    switch (preset) {
      case AppThemePreset.logo:
        return brightness == Brightness.dark
            ? (_cachedLogoDark ??= _buildLogoDark())
            : (_cachedLogoLight ??= _buildLogoLight());
      case AppThemePreset.cosmic:
        return brightness == Brightness.dark
            ? (_cachedCosmicDark ??= _buildCosmicDark())
            : (_cachedCosmicLight ??= _buildCosmicLight());
      case AppThemePreset.dynamic:
        if (dynamicColorScheme != null) {
          return _buildDynamicTheme(
            colorScheme: dynamicColorScheme.brightness == brightness
                ? dynamicColorScheme
                : ColorScheme.fromSeed(
                    seedColor: dynamicColorScheme.primary,
                    brightness: brightness,
                  ),
            brightness: brightness,
          );
        }
        return brightness == Brightness.dark
            ? (_cachedLogoDark ??= _buildLogoDark())
            : (_cachedLogoLight ??= _buildLogoLight());
      case AppThemePreset.classic:
        return brightness == Brightness.dark
            ? (_cachedClassicDark ??= _buildClassicDark())
            : (_cachedClassicLight ??= _buildClassicLight());
    }
  }

  static const List<Color> _logoLightSwatches = [
    logoViolet,
    Color(0xFF3E68BA),
    logoBackgroundLight,
  ];
  static const List<Color> _logoDarkSwatches = [
    logoLavender,
    Color(0xFF9ACDF0),
    logoBackgroundDark,
  ];
  static const List<Color> _cosmicLightSwatches = [
    cosmicBurntOrange,
    Color(0xFF8F5200),
    cosmicBackgroundLight,
  ];
  static const List<Color> _cosmicDarkSwatches = [
    cosmicOrange,
    cosmicAmber,
    cosmicBackgroundDark,
  ];

  /// Returns `[primary, secondary, background]` swatch colors for UI theme previews
  /// without rebuilding full [ThemeData] objects.
  static List<Color> previewSwatches(
    AppThemePreset preset,
    Brightness brightness, {
    ColorScheme? dynamicColorScheme,
  }) {
    final isDark = brightness == Brightness.dark;
    switch (preset) {
      case AppThemePreset.logo:
        return isDark ? _logoDarkSwatches : _logoLightSwatches;
      case AppThemePreset.cosmic:
        return isDark ? _cosmicDarkSwatches : _cosmicLightSwatches;
      case AppThemePreset.dynamic:
        if (dynamicColorScheme != null) {
          final cs = dynamicColorScheme.brightness == brightness
              ? dynamicColorScheme
              : ColorScheme.fromSeed(
                  seedColor: dynamicColorScheme.primary,
                  brightness: brightness,
                );
          return [
            cs.primary,
            cs.secondary,
            isDark ? cs.surfaceContainerLowest : cs.surfaceContainerLow,
          ];
        }
        return isDark ? _logoDarkSwatches : _logoLightSwatches;
      case AppThemePreset.classic:
        final theme = isDark ? darkTheme : lightTheme;
        return [
          theme.colorScheme.primary,
          theme.colorScheme.secondary,
          theme.scaffoldBackgroundColor,
        ];
    }
  }

  static ThemeData _buildThemeData(_ThemePalette p) {
    final cs = p.colorScheme;
    final navIndicator = p.brightness == Brightness.dark
        ? cs.primary.withValues(alpha: 0.22)
        : cs.primary.withValues(alpha: 0.15);

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: cs,
      scaffoldBackgroundColor: p.scaffoldBackground,
      cardTheme: CardThemeData(
        color: p.cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          side: BorderSide(color: p.border),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.scaffoldBackground,
        foregroundColor: p.appBarForeground,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.scaffoldBackground,
        indicatorColor: p.railIndicatorColor,
        selectedIconTheme: IconThemeData(color: p.railSelectedIconColor),
        unselectedIconTheme: IconThemeData(color: p.railUnselectedIconColor),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surface,
        indicatorColor: navIndicator,
        elevation: p.navBarElevation,
      ),
      dividerTheme: DividerThemeData(
        color: p.border,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.dialogBackground,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.dialogBackground,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: p.withInputTheme
          ? InputDecorationTheme(
              border: OutlineInputBorder(
                borderRadius: const BorderRadius.all(Radius.circular(8)),
                borderSide: BorderSide(color: p.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: const BorderRadius.all(Radius.circular(8)),
                borderSide: BorderSide(color: p.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: const BorderRadius.all(Radius.circular(8)),
                borderSide: BorderSide(color: cs.primary, width: 1.5),
              ),
            )
          : null,
    );
  }

  static ThemeData _buildLogoLight() {
    final cs = ColorScheme.fromSeed(
      seedColor: logoViolet,
      secondary: const Color(0xFF3E68BA),
      tertiary: logoFolderOlive,
      surface: logoSurfaceLight,
    ).copyWith(
      primary: logoViolet,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFEBDDFF),
      onPrimaryContainer: const Color(0xFF220B57),
      secondary: const Color(0xFF3E68BA),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFD5EFF7),
      onSecondaryContainer: const Color(0xFF0A2A3B),
      tertiary: logoFolderOlive,
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFFAF99E),
      onTertiaryContainer: const Color(0xFF232200),
      outlineVariant: logoBorderLight,
    );

    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.light,
        colorScheme: cs,
        scaffoldBackground: logoBackgroundLight,
        cardBackground: logoCardLight,
        border: logoBorderLight,
        appBarForeground: const Color(0xFF1D182B),
        dialogBackground: logoSurfaceLight,
        railIndicatorColor: logoViolet.withValues(alpha: 0.14),
        railSelectedIconColor: logoViolet,
        railUnselectedIconColor: const Color(0xFF4B445E),
        navBarElevation: 2,
        withInputTheme: true,
      ),
    );
  }

  static ThemeData _buildLogoDark() {
    final cs = ColorScheme.fromSeed(
      seedColor: logoLavender,
      brightness: Brightness.dark,
      surface: logoSurfaceDark,
    ).copyWith(
      primary: logoLavender,
      onPrimary: const Color(0xFF26124A),
      primaryContainer: const Color(0xFF472C7A),
      onPrimaryContainer: const Color(0xFFF0E4FF),
      secondary: const Color(0xFF9ACDF0),
      onSecondary: const Color(0xFF072335),
      secondaryContainer: const Color(0xFF1E3E56),
      onSecondaryContainer: const Color(0xFFD5EFFA),
      tertiary: const Color(0xFFEDED78),
      onTertiary: const Color(0xFF282600),
      tertiaryContainer: const Color(0xFF434004),
      onTertiaryContainer: const Color(0xFFFEFF99),
      surface: logoSurfaceDark,
      onSurface: const Color(0xFFF3EEFF),
      onSurfaceVariant: const Color(0xFFC2B9D8),
      outlineVariant: logoBorderDark,
    );

    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.dark,
        colorScheme: cs,
        scaffoldBackground: logoBackgroundDark,
        cardBackground: logoCardDark,
        border: logoBorderDark,
        appBarForeground: Colors.white,
        dialogBackground: logoSurfaceDark,
        railIndicatorColor: const Color(0xFF472C7A),
        railSelectedIconColor: logoLavender,
        railUnselectedIconColor: const Color(0xFFB3AAC9),
        navBarElevation: 0,
        withInputTheme: true,
      ),
    );
  }

  static ThemeData _buildCosmicDark() {
    final cs = ColorScheme.fromSeed(
      seedColor: cosmicOrange,
      brightness: Brightness.dark,
      surface: cosmicSurfaceDark,
    ).copyWith(
      primary: cosmicOrange,
      onPrimary: const Color(0xFF140800),
      primaryContainer: const Color(0xFF3E1D06),
      onPrimaryContainer: const Color(0xFFFFD8BD),
      secondary: cosmicAmber,
      onSecondary: const Color(0xFF1A0F00),
      secondaryContainer: const Color(0xFF382608),
      onSecondaryContainer: const Color(0xFFFFE1AD),
      surface: cosmicSurfaceDark,
      surfaceContainerHighest: const Color(0xFF25252D),
      onSurface: const Color(0xFFF2F2F5),
      onSurfaceVariant: const Color(0xFFB5B5C0),
      outlineVariant: cosmicBorderDark,
    );

    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.dark,
        colorScheme: cs,
        scaffoldBackground: cosmicBackgroundDark,
        cardBackground: cosmicCardDark,
        border: cosmicBorderDark,
        appBarForeground: const Color(0xFFF5F5F7),
        dialogBackground: cosmicSurfaceDark,
        railIndicatorColor: const Color(0xFF3E1D06),
        railSelectedIconColor: cosmicOrange,
        railUnselectedIconColor: const Color(0xFFA2A2AE),
        navBarElevation: 0,
        withInputTheme: true,
      ),
    );
  }

  static ThemeData _buildCosmicLight() {
    final cs = ColorScheme.fromSeed(
      seedColor: cosmicBurntOrange,
      surface: cosmicSurfaceLight,
    ).copyWith(
      primary: cosmicBurntOrange,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFFFDFCC),
      onPrimaryContainer: const Color(0xFF381200),
      secondary: const Color(0xFF8F5200),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFFFE5C2),
      onSecondaryContainer: const Color(0xFF2E1800),
      surface: cosmicSurfaceLight,
      onSurface: const Color(0xFF1C1714),
      onSurfaceVariant: const Color(0xFF5D534B),
      outlineVariant: cosmicBorderLight,
    );

    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.light,
        colorScheme: cs,
        scaffoldBackground: cosmicBackgroundLight,
        cardBackground: cosmicCardLight,
        border: cosmicBorderLight,
        appBarForeground: const Color(0xFF1C1714),
        dialogBackground: cosmicSurfaceLight,
        railIndicatorColor: cosmicBurntOrange.withValues(alpha: 0.14),
        railSelectedIconColor: cosmicBurntOrange,
        railUnselectedIconColor: const Color(0xFF5D534B),
        navBarElevation: 2,
        withInputTheme: true,
      ),
    );
  }

  static ThemeData _buildDynamicTheme({
    required ColorScheme colorScheme,
    required Brightness brightness,
  }) {
    final isDark = brightness == Brightness.dark;
    final scaffoldBg = isDark
        ? colorScheme.surfaceContainerLowest
        : colorScheme.surfaceContainerLow;
    final cardBg = isDark
        ? colorScheme.surfaceContainer
        : colorScheme.surfaceContainerLowest;
    final dialogBg =
        isDark ? colorScheme.surfaceContainerHigh : colorScheme.surface;

    return _buildThemeData(
      _ThemePalette(
        brightness: brightness,
        colorScheme: colorScheme,
        scaffoldBackground: scaffoldBg,
        cardBackground: cardBg,
        border: colorScheme.outlineVariant,
        appBarForeground: colorScheme.onSurface,
        dialogBackground: dialogBg,
        railIndicatorColor: isDark
            ? colorScheme.primaryContainer
            : colorScheme.primary.withValues(alpha: 0.15),
        railSelectedIconColor:
            isDark ? colorScheme.onPrimaryContainer : colorScheme.primary,
        railUnselectedIconColor: colorScheme.onSurfaceVariant,
        navBarElevation: isDark ? 0 : 2,
        withInputTheme: true,
      ),
    );
  }

  static ThemeData _buildClassicDark() {
    final cs = ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.dark,
      surface: surfaceDark,
    );
    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.dark,
        colorScheme: cs,
        scaffoldBackground: backgroundDark,
        cardBackground: cardDark,
        border: borderDark,
        appBarForeground: Colors.white,
        dialogBackground: surfaceDark,
        railIndicatorColor: primaryColor,
        railSelectedIconColor: Colors.white,
        railUnselectedIconColor: cs.onSurfaceVariant,
        navBarElevation: 0,
      ),
    );
  }

  static ThemeData _buildClassicLight() {
    final cs = ColorScheme.fromSeed(
      seedColor: primaryColor,
      surface: surfaceLight,
    );
    return _buildThemeData(
      _ThemePalette(
        brightness: Brightness.light,
        colorScheme: cs,
        scaffoldBackground: backgroundLight,
        cardBackground: cardLight,
        border: borderLight,
        appBarForeground: const Color(0xFF1A1C1E),
        dialogBackground: surfaceLight,
        railIndicatorColor: primaryColor.withValues(alpha: 0.15),
        railSelectedIconColor: primaryColor,
        railUnselectedIconColor: const Color(0xFF43474E),
        navBarElevation: 2,
        withInputTheme: true,
      ),
    );
  }

  /// Color associated with each cloud provider.
  static Color getProviderColor(String type) {
    switch (type.toLowerCase()) {
      case 'drive':
        return const Color(0xFF4285F4);
      case 'dropbox':
        return const Color(0xFF0061FF);
      case 'onedrive':
        return const Color(0xFF0078D4);
      case 's3':
        return const Color(0xFFFF9900);
      case 'sftp':
        return const Color(0xFF4CAF50);
      case 'webdav':
        return const Color(0xFF9C27B0);
      case 'local':
        return const Color(0xFF607D8B);
      case 'crypt':
        return const Color(0xFF00BFA5); // Emerald / Teal security accent
      default:
        return primaryColor;
    }
  }

  /// Icon representing the current host device (phone/tablet on mobile, laptop on PC).
  ///
  /// Uses [MediaQuery.maybeSizeOf] `shortestSide >= 600` when [context] is
  /// provided on Android/iOS so rotating a phone into landscape keeps the phone
  /// icon. Pass [platform] or [isTablet] to override detection in unit tests.
  static IconData getDeviceIcon({
    BuildContext? context,
    TargetPlatform? platform,
    bool? isTablet,
  }) {
    final target = platform ?? defaultTargetPlatform;
    final size = context != null ? MediaQuery.maybeSizeOf(context) : null;
    final tablet = isTablet ?? (size != null && size.shortestSide >= 600);

    switch (target) {
      case TargetPlatform.android:
        return tablet
            ? Icons.tablet_android_outlined
            : Icons.smartphone_outlined;
      case TargetPlatform.iOS:
        return tablet ? Icons.tablet_mac_outlined : Icons.smartphone_outlined;
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.fuchsia:
        return Icons.laptop_outlined;
    }
  }

  /// Icon associated with each cloud provider.
  static IconData getProviderIcon(
    String type, {
    BuildContext? context,
    TargetPlatform? platform,
    bool? isTablet,
  }) {
    switch (type.toLowerCase()) {
      case 'drive':
        return Icons.add_to_drive;
      case 'dropbox':
        return Icons.inventory_2_outlined;
      case 'onedrive':
        return Icons.cloud_circle_outlined;
      case 's3':
        return Icons.storage_outlined;
      case 'sftp':
        return Icons.terminal_outlined;
      case 'webdav':
        return Icons.dns_outlined;
      case 'local':
        return getDeviceIcon(
          context: context,
          platform: platform,
          isTablet: isTablet,
        );
      case 'crypt':
        return Icons.lock_outline_rounded;
      default:
        return Icons.cloud_outlined;
    }
  }

  /// Icon associated with each [DeviceMountKind].
  static IconData getMountIcon(
    DeviceMountKind kind, {
    BuildContext? context,
    TargetPlatform? platform,
    bool? isTablet,
  }) {
    switch (kind) {
      case DeviceMountKind.internal:
        return getDeviceIcon(
          context: context,
          platform: platform,
          isTablet: isTablet,
        );
      case DeviceMountKind.usb:
        return Icons.usb_rounded;
      case DeviceMountKind.sdCard:
        return Icons.sd_storage_outlined;
      case DeviceMountKind.ssd:
        return Icons.memory_rounded;
      case DeviceMountKind.hdd:
        return Icons.storage_rounded;
      case DeviceMountKind.external:
        return Icons.disc_full_outlined;
    }
  }

  /// Accent color associated with each [DeviceMountKind].
  static Color getMountColor(DeviceMountKind kind) {
    switch (kind) {
      case DeviceMountKind.internal:
        return const Color(0xFF607D8B);
      case DeviceMountKind.usb:
        return const Color(0xFFFF7043);
      case DeviceMountKind.sdCard:
        return const Color(0xFF26A69A);
      case DeviceMountKind.ssd:
        return const Color(0xFF5C6BC0);
      case DeviceMountKind.hdd:
        return const Color(0xFF78909C);
      case DeviceMountKind.external:
        return const Color(0xFF8D6E63);
    }
  }
}
