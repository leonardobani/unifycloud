import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_it.dart';
import 'app_localizations_pl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('it'),
    Locale('pl'),
  ];

  /// Application title
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud'**
  String get appTitle;

  /// Localized message for home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// Localized message for explorer.
  ///
  /// In en, this message translates to:
  /// **'Explorer'**
  String get explorer;

  /// Localized message for sync.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get sync;

  /// Localized message for settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// Localized message for cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// Localized message for confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// Localized message for delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// Localized message for save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// Localized message for close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// Localized message for edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// Localized message for create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// Localized message for retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// Localized message for copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// Localized message for move.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get move;

  /// Localized message for rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// Localized message for download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// Localized message for upload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get upload;

  /// Localized message for share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// Localized message for details.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get details;

  /// Localized message for search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// Localized message for change.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get change;

  /// Localized message for reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// Localized message for done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// Localized message for loading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading;

  /// Localized message for success.
  ///
  /// In en, this message translates to:
  /// **'Operation completed'**
  String get success;

  /// Localized message for error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// Localized message for settings title.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Localized message for reset defaults tooltip.
  ///
  /// In en, this message translates to:
  /// **'Restore Default Settings'**
  String get resetDefaultsTooltip;

  /// Localized message for reset dialog title.
  ///
  /// In en, this message translates to:
  /// **'Reset Settings'**
  String get resetDialogTitle;

  /// Localized message for reset dialog content.
  ///
  /// In en, this message translates to:
  /// **'Do you want to reset all preferences (theme, language, folders, display) to factory defaults?'**
  String get resetDialogContent;

  /// Localized message for reset success snackbar.
  ///
  /// In en, this message translates to:
  /// **'Settings restored to default values'**
  String get resetSuccessSnackbar;

  /// Localized message for appearance and theme.
  ///
  /// In en, this message translates to:
  /// **'Appearance & Theme'**
  String get appearanceAndTheme;

  /// Localized message for choose visual theme subtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose visual theme for UnifyCloud interface:'**
  String get chooseVisualThemeSubtitle;

  /// Localized message for theme system.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// Localized message for theme light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// Localized message for theme dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// Subtitle above color theme preset selector in Settings.
  ///
  /// In en, this message translates to:
  /// **'Choose your preferred color palette:'**
  String get themeStyleSubtitle;

  /// Display name for the default logo-derived color theme.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud'**
  String get themeLogoName;

  /// Short color description for the logo theme.
  ///
  /// In en, this message translates to:
  /// **'Lavender, sky blue & gold'**
  String get themeLogoDesc;

  /// Display name for the COSMIC DE orange-black theme.
  ///
  /// In en, this message translates to:
  /// **'Cosmic'**
  String get themeCosmicName;

  /// Short color description for the COSMIC DE theme.
  ///
  /// In en, this message translates to:
  /// **'Orange & obsidian black'**
  String get themeCosmicDesc;

  /// Display name for the dynamic system/device wallpaper theme.
  ///
  /// In en, this message translates to:
  /// **'Follow Device'**
  String get themeDynamicName;

  /// Short description for the dynamic phone theme.
  ///
  /// In en, this message translates to:
  /// **'Device wallpaper & accent'**
  String get themeDynamicDesc;

  /// Display name for the classic blue theme.
  ///
  /// In en, this message translates to:
  /// **'Classic Blue'**
  String get themeClassicName;

  /// Short color description for the classic blue theme.
  ///
  /// In en, this message translates to:
  /// **'Original cloud blue & teal'**
  String get themeClassicDesc;

  /// Localized message for language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// Localized message for language subtitle.
  ///
  /// In en, this message translates to:
  /// **'Select application interface language'**
  String get languageSubtitle;

  /// Localized message for lang english.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get langEnglish;

  /// Localized message for lang italian.
  ///
  /// In en, this message translates to:
  /// **'Italiano'**
  String get langItalian;

  /// Localized message for lang system.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get langSystem;

  /// Localized message for files and exploration.
  ///
  /// In en, this message translates to:
  /// **'Files & Exploration'**
  String get filesAndExploration;

  /// Localized message for show hidden files.
  ///
  /// In en, this message translates to:
  /// **'Show hidden files'**
  String get showHiddenFiles;

  /// Localized message for show hidden files subtitle.
  ///
  /// In en, this message translates to:
  /// **'Display files and folders starting with a dot'**
  String get showHiddenFilesSubtitle;

  /// Localized message for confirm before delete.
  ///
  /// In en, this message translates to:
  /// **'Confirm before deleting'**
  String get confirmBeforeDelete;

  /// Localized message for confirm before delete subtitle.
  ///
  /// In en, this message translates to:
  /// **'Ask for confirmation before permanently deleting files'**
  String get confirmBeforeDeleteSubtitle;

  /// Localized message for default download folder.
  ///
  /// In en, this message translates to:
  /// **'Default Download Folder'**
  String get defaultDownloadFolder;

  /// Localized message for default download folder system.
  ///
  /// In en, this message translates to:
  /// **'System default download directory'**
  String get defaultDownloadFolderSystem;

  /// Localized message for restore default path.
  ///
  /// In en, this message translates to:
  /// **'Restore default path'**
  String get restoreDefaultPath;

  /// Localized message for custom download folder dialog prompt.
  ///
  /// In en, this message translates to:
  /// **'Select a folder using the system picker or enter the desired path manually:'**
  String get customDownloadFolderDialogPrompt;

  /// Localized message for folder path.
  ///
  /// In en, this message translates to:
  /// **'Folder path'**
  String get folderPath;

  /// Localized message for folder path hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. /home/user/Downloads'**
  String get folderPathHint;

  /// Localized message for browse with system picker.
  ///
  /// In en, this message translates to:
  /// **'Browse with system picker'**
  String get browseWithSystemPicker;

  /// Error snackbar when opening file picker fails
  ///
  /// In en, this message translates to:
  /// **'Unable to open system picker: {error}'**
  String errorOpenPicker(String error);

  /// Localized message for restore default.
  ///
  /// In en, this message translates to:
  /// **'Restore default'**
  String get restoreDefault;

  /// Localized message for max concurrent transfers.
  ///
  /// In en, this message translates to:
  /// **'Concurrent Transfers'**
  String get maxConcurrentTransfers;

  /// Localized message for max concurrent transfers subtitle.
  ///
  /// In en, this message translates to:
  /// **'Maximum number of simultaneous active file transfers'**
  String get maxConcurrentTransfersSubtitle;

  /// Localized message for dual pane mode.
  ///
  /// In en, this message translates to:
  /// **'Dual-Pane Commander Mode'**
  String get dualPaneMode;

  /// Localized message for dual pane mode subtitle.
  ///
  /// In en, this message translates to:
  /// **'Show two side-by-side panes on wide screens and tablets'**
  String get dualPaneModeSubtitle;

  /// Localized message for community and support.
  ///
  /// In en, this message translates to:
  /// **'Community & Support'**
  String get communityAndSupport;

  /// Localized message for open source description.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud is free and open-source software built to unify your cloud data without trackers or proprietary intermediaries.'**
  String get openSourceDescription;

  /// Localized message for support developer.
  ///
  /// In en, this message translates to:
  /// **'Support the Developer'**
  String get supportDeveloper;

  /// Localized message for support developer subtitle.
  ///
  /// In en, this message translates to:
  /// **'Buy a coffee to support independent development'**
  String get supportDeveloperSubtitle;

  /// Localized message for view source on git lab.
  ///
  /// In en, this message translates to:
  /// **'View Code on GitLab'**
  String get viewSourceOnGitLab;

  /// Localized message for view source on git lab subtitle.
  ///
  /// In en, this message translates to:
  /// **'Official repository, bug reports, and contributions'**
  String get viewSourceOnGitLabSubtitle;

  /// Error snackbar when opening browser fails
  ///
  /// In en, this message translates to:
  /// **'Unable to open browser. Repository: {url}'**
  String errorOpenBrowser(String url);

  /// Localized message for support dialog title.
  ///
  /// In en, this message translates to:
  /// **'Support UnifyCloud'**
  String get supportDialogTitle;

  /// Localized message for support dialog description1.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud is a free and open-source project designed to give you full control over your cloud files.'**
  String get supportDialogDescription1;

  /// Localized message for support dialog description2.
  ///
  /// In en, this message translates to:
  /// **'If you find this application helpful, consider buying a coffee or donating to support continuous development and new features!'**
  String get supportDialogDescription2;

  /// Localized message for support kofi title.
  ///
  /// In en, this message translates to:
  /// **'Buy a coffee on Ko-fi'**
  String get supportKofiTitle;

  /// Localized message for support liberapay title.
  ///
  /// In en, this message translates to:
  /// **'Donate on Liberapay'**
  String get supportLiberapayTitle;

  /// Localized message for support paypal title.
  ///
  /// In en, this message translates to:
  /// **'Donate via PayPal'**
  String get supportPaypalTitle;

  /// Localized message for security and encryption.
  ///
  /// In en, this message translates to:
  /// **'Security & Encryption'**
  String get securityAndEncryption;

  /// Localized message for security architecture description.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud employs a Zero-Plaintext architecture. All OAuth tokens and credentials are securely protected in the system Keychain/Keystore and injected exclusively into Go engine RAM memory.'**
  String get securityArchitectureDescription;

  /// Localized message for app lock.
  ///
  /// In en, this message translates to:
  /// **'App Lock (PIN / Biometrics)'**
  String get appLock;

  /// Localized message for app lock subtitle.
  ///
  /// In en, this message translates to:
  /// **'Require PIN or fingerprint to access'**
  String get appLockSubtitle;

  /// Localized message for app lock active subtitle.
  ///
  /// In en, this message translates to:
  /// **'Active at startup and after inactivity'**
  String get appLockActiveSubtitle;

  /// Localized message for app lock enabled snackbar.
  ///
  /// In en, this message translates to:
  /// **'App Lock enabled successfully'**
  String get appLockEnabledSnackbar;

  /// Localized message for app lock disabled snackbar.
  ///
  /// In en, this message translates to:
  /// **'App Lock disabled'**
  String get appLockDisabledSnackbar;

  /// Localized message for change pin.
  ///
  /// In en, this message translates to:
  /// **'Change PIN'**
  String get changePin;

  /// Localized message for change pin subtitle.
  ///
  /// In en, this message translates to:
  /// **'Set a new 6-digit security PIN'**
  String get changePinSubtitle;

  /// Localized message for pin changed snackbar.
  ///
  /// In en, this message translates to:
  /// **'Security PIN updated successfully'**
  String get pinChangedSnackbar;

  /// Localized message for biometric auth.
  ///
  /// In en, this message translates to:
  /// **'Biometric Authentication'**
  String get biometricAuth;

  /// Localized message for biometric auth subtitle.
  ///
  /// In en, this message translates to:
  /// **'Use fingerprint or biometric sensor if available'**
  String get biometricAuthSubtitle;

  /// Localized message for biometric not available.
  ///
  /// In en, this message translates to:
  /// **'Not available or not configured on this device'**
  String get biometricNotAvailable;

  /// Localized message for auto lock.
  ///
  /// In en, this message translates to:
  /// **'Auto Lock'**
  String get autoLock;

  /// Localized message for auto lock subtitle.
  ///
  /// In en, this message translates to:
  /// **'Background inactivity timeout before locking'**
  String get autoLockSubtitle;

  /// Localized message for lock immediately.
  ///
  /// In en, this message translates to:
  /// **'Immediately'**
  String get lockImmediately;

  /// Localized message for lock after1 minute.
  ///
  /// In en, this message translates to:
  /// **'After 1 minute'**
  String get lockAfter1Minute;

  /// Localized message for lock after5 minutes.
  ///
  /// In en, this message translates to:
  /// **'After 5 minutes'**
  String get lockAfter5Minutes;

  /// Localized message for lock after15 minutes.
  ///
  /// In en, this message translates to:
  /// **'After 15 minutes'**
  String get lockAfter15Minutes;

  /// Localized message for lock after30 minutes.
  ///
  /// In en, this message translates to:
  /// **'After 30 minutes'**
  String get lockAfter30Minutes;

  /// Localized message for sync cloud accounts.
  ///
  /// In en, this message translates to:
  /// **'Sync Cloud Accounts'**
  String get syncCloudAccounts;

  /// Localized message for sync cloud accounts subtitle.
  ///
  /// In en, this message translates to:
  /// **'Reload configurations from secure storage'**
  String get syncCloudAccountsSubtitle;

  /// Localized message for sync cloud accounts success.
  ///
  /// In en, this message translates to:
  /// **'Cloud accounts reloaded successfully'**
  String get syncCloudAccountsSuccess;

  /// Localized message for clear all credentials.
  ///
  /// In en, this message translates to:
  /// **'Clear All Credentials'**
  String get clearAllCredentials;

  /// Localized message for clear all credentials subtitle.
  ///
  /// In en, this message translates to:
  /// **'Removes encrypted configuration and disconnects all clouds'**
  String get clearAllCredentialsSubtitle;

  /// Localized message for clear credentials dialog title.
  ///
  /// In en, this message translates to:
  /// **'Warning: Reset Credentials'**
  String get clearCredentialsDialogTitle;

  /// Localized message for clear credentials dialog content.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete all saved credentials? You will need to reconnect your cloud accounts.'**
  String get clearCredentialsDialogContent;

  /// Localized message for clear credentials success.
  ///
  /// In en, this message translates to:
  /// **'Credentials deleted successfully'**
  String get clearCredentialsSuccess;

  /// Localized message for about unify cloud.
  ///
  /// In en, this message translates to:
  /// **'About UnifyCloud'**
  String get aboutUnifyCloud;

  /// Localized message for app version.
  ///
  /// In en, this message translates to:
  /// **'App Version: 2.1.1'**
  String get appVersion;

  /// Localized message for developer info.
  ///
  /// In en, this message translates to:
  /// **'Developer: Leonardo Bani (@leonardobani)'**
  String get developerInfo;

  /// Localized message for engine info.
  ///
  /// In en, this message translates to:
  /// **'Engine: Rclone v1.76.1 CGO (Go 1.26+ / C FFI)'**
  String get engineInfo;

  /// Localized message for framework info.
  ///
  /// In en, this message translates to:
  /// **'Framework: Flutter (Material 3 Responsive)'**
  String get frameworkInfo;

  /// Localized message for license info.
  ///
  /// In en, this message translates to:
  /// **'License: GNU General Public License v3.0 (GPL-3.0)'**
  String get licenseInfo;

  /// Localized message for copyright info.
  ///
  /// In en, this message translates to:
  /// **'Copyright: © 2026 Leonardo Bani'**
  String get copyrightInfo;

  /// Localized label for the project website link.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get websiteLink;

  /// Localized label for the project wiki link.
  ///
  /// In en, this message translates to:
  /// **'Wiki'**
  String get wikiLink;

  /// Tooltip for button that collapses the navigation sidebar to icons only.
  ///
  /// In en, this message translates to:
  /// **'Collapse sidebar'**
  String get collapseSidebar;

  /// Tooltip for button that expands the navigation sidebar to show labels.
  ///
  /// In en, this message translates to:
  /// **'Expand sidebar'**
  String get expandSidebar;

  /// Settings toggle label to show or hide quick shortcuts in the wide-screen navigation sidebar.
  ///
  /// In en, this message translates to:
  /// **'Sidebar Quick Shortcuts'**
  String get showSidebarShortcuts;

  /// Settings toggle subtitle explaining sidebar quick shortcuts.
  ///
  /// In en, this message translates to:
  /// **'Show quick actions (Search, Add Cloud, Commander Mode, Settings) in the wide-screen sidebar'**
  String get showSidebarShortcutsSubtitle;

  /// Description text inside the sidebar quick shortcuts picker dialog.
  ///
  /// In en, this message translates to:
  /// **'Choose which quick shortcuts appear in the wide-screen navigation sidebar.'**
  String get sidebarShortcutsDialogDescription;

  /// Summary text when all sidebar quick shortcuts are disabled.
  ///
  /// In en, this message translates to:
  /// **'None (hidden)'**
  String get sidebarShortcutsNone;

  /// Localized message for storage overview.
  ///
  /// In en, this message translates to:
  /// **'Storage Overview'**
  String get storageOverview;

  /// Localized message for connected clouds.
  ///
  /// In en, this message translates to:
  /// **'Connected Clouds'**
  String get connectedClouds;

  /// Localized message for no clouds configured.
  ///
  /// In en, this message translates to:
  /// **'No cloud accounts configured'**
  String get noCloudsConfigured;

  /// Localized message for no clouds description.
  ///
  /// In en, this message translates to:
  /// **'Connect your first cloud storage account to start managing and syncing files.'**
  String get noCloudsDescription;

  /// Localized message for add cloud.
  ///
  /// In en, this message translates to:
  /// **'Add Cloud'**
  String get addCloud;

  /// Localized message for used.
  ///
  /// In en, this message translates to:
  /// **'used'**
  String get used;

  /// Localized message for free.
  ///
  /// In en, this message translates to:
  /// **'free'**
  String get free;

  /// Localized message for total.
  ///
  /// In en, this message translates to:
  /// **'total'**
  String get total;

  /// Localized message for manage accounts.
  ///
  /// In en, this message translates to:
  /// **'Manage Accounts'**
  String get manageAccounts;

  /// Localized message for view files.
  ///
  /// In en, this message translates to:
  /// **'View Files'**
  String get viewFiles;

  /// Localized message for create vault here.
  ///
  /// In en, this message translates to:
  /// **'Create Encrypted Vault here...'**
  String get createVaultHere;

  /// Localized message for disconnect account.
  ///
  /// In en, this message translates to:
  /// **'Disconnect account'**
  String get disconnectAccount;

  /// Localized message for disconnect confirm title.
  ///
  /// In en, this message translates to:
  /// **'Disconnect account?'**
  String get disconnectConfirmTitle;

  /// Localized message for disconnect confirm content.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to disconnect this account? Remote files will remain intact.'**
  String get disconnectConfirmContent;

  /// Localized message for all files.
  ///
  /// In en, this message translates to:
  /// **'All Files'**
  String get allFiles;

  /// Localized message for empty folder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get emptyFolder;

  /// Localized message for empty folder subtitle.
  ///
  /// In en, this message translates to:
  /// **'Upload files or create a subfolder to get started.'**
  String get emptyFolderSubtitle;

  /// Localized message for upload file.
  ///
  /// In en, this message translates to:
  /// **'Upload file'**
  String get uploadFile;

  /// Localized message for upload folder.
  ///
  /// In en, this message translates to:
  /// **'Upload entire folder'**
  String get uploadFolder;

  /// Localized message for new folder.
  ///
  /// In en, this message translates to:
  /// **'New Folder'**
  String get newFolder;

  /// Localized message for new folder prompt.
  ///
  /// In en, this message translates to:
  /// **'Enter the name for the new folder:'**
  String get newFolderPrompt;

  /// Localized message for folder name hint.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get folderNameHint;

  /// Localized message for select all.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// Localized message for clear selection.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get clearSelection;

  /// Localized message for delete selected.
  ///
  /// In en, this message translates to:
  /// **'Delete selected'**
  String get deleteSelected;

  /// Localized message for delete selected prompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete the selected items?'**
  String get deleteSelectedPrompt;

  /// Localized message for delete item prompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this item?'**
  String get deleteItemPrompt;

  /// Localized message for share link.
  ///
  /// In en, this message translates to:
  /// **'Share Link'**
  String get shareLink;

  /// Localized message for create share link.
  ///
  /// In en, this message translates to:
  /// **'Create shareable link'**
  String get createShareLink;

  /// Localized message for copy share link.
  ///
  /// In en, this message translates to:
  /// **'Copy Link'**
  String get copyShareLink;

  /// Localized message for copied to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// Localized message for transfers.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get transfers;

  /// Localized message for active transfers.
  ///
  /// In en, this message translates to:
  /// **'Active Transfers'**
  String get activeTransfers;

  /// Localized message for completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get completed;

  /// Localized message for failed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get failed;

  /// Localized message for queued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get queued;

  /// Localized message for cancel transfer.
  ///
  /// In en, this message translates to:
  /// **'Cancel transfer'**
  String get cancelTransfer;

  /// Localized message for clear completed.
  ///
  /// In en, this message translates to:
  /// **'Clear completed'**
  String get clearCompleted;

  /// Localized message for sync rules title.
  ///
  /// In en, this message translates to:
  /// **'Backup & Sync Rules'**
  String get syncRulesTitle;

  /// Localized message for new rule.
  ///
  /// In en, this message translates to:
  /// **'New Rule'**
  String get newRule;

  /// Localized message for no sync rules.
  ///
  /// In en, this message translates to:
  /// **'No synchronization rules configured'**
  String get noSyncRules;

  /// Localized message for no sync rules subtitle.
  ///
  /// In en, this message translates to:
  /// **'Create an automated rule to sync local folders with your cloud storage.'**
  String get noSyncRulesSubtitle;

  /// Localized message for rule name.
  ///
  /// In en, this message translates to:
  /// **'Rule Name'**
  String get ruleName;

  /// Localized message for source path.
  ///
  /// In en, this message translates to:
  /// **'Source Folder'**
  String get sourcePath;

  /// Localized message for destination cloud.
  ///
  /// In en, this message translates to:
  /// **'Destination Cloud'**
  String get destinationCloud;

  /// Localized message for destination path.
  ///
  /// In en, this message translates to:
  /// **'Remote Path'**
  String get destinationPath;

  /// Localized message for direction.
  ///
  /// In en, this message translates to:
  /// **'Direction'**
  String get direction;

  /// Localized message for frequency.
  ///
  /// In en, this message translates to:
  /// **'Frequency'**
  String get frequency;

  /// Localized message for run now.
  ///
  /// In en, this message translates to:
  /// **'Run Now'**
  String get runNow;

  /// Localized message for sync in progress.
  ///
  /// In en, this message translates to:
  /// **'Synchronization in progress...'**
  String get syncInProgress;

  /// Localized message for sync success.
  ///
  /// In en, this message translates to:
  /// **'Synchronization completed'**
  String get syncSuccess;

  /// Localized message for sync failed.
  ///
  /// In en, this message translates to:
  /// **'Synchronization failed'**
  String get syncFailed;

  /// Localized message for add cloud dialog title.
  ///
  /// In en, this message translates to:
  /// **'Connect New Cloud'**
  String get addCloudDialogTitle;

  /// Localized message for select provider.
  ///
  /// In en, this message translates to:
  /// **'Select Cloud Provider'**
  String get selectProvider;

  /// Localized message for account name label.
  ///
  /// In en, this message translates to:
  /// **'Account Name / Alias'**
  String get accountNameLabel;

  /// Localized message for connect button.
  ///
  /// In en, this message translates to:
  /// **'Connect Account'**
  String get connectButton;

  /// Localized message for vault title.
  ///
  /// In en, this message translates to:
  /// **'E2E Encryption (Crypt)'**
  String get vaultTitle;

  /// Localized message for vault password.
  ///
  /// In en, this message translates to:
  /// **'Vault Password'**
  String get vaultPassword;

  /// Localized message for vault confirm password.
  ///
  /// In en, this message translates to:
  /// **'Confirm Password'**
  String get vaultConfirmPassword;

  /// Localized message for vault salt.
  ///
  /// In en, this message translates to:
  /// **'Salt / Secondary Password (Optional)'**
  String get vaultSalt;

  /// Localized message for encrypt file names.
  ///
  /// In en, this message translates to:
  /// **'Encrypt file names'**
  String get encryptFileNames;

  /// Localized message for encrypt dir names.
  ///
  /// In en, this message translates to:
  /// **'Encrypt directory names'**
  String get encryptDirNames;

  /// Localized message for lang spanish.
  ///
  /// In en, this message translates to:
  /// **'Español'**
  String get langSpanish;

  /// Localized message for lang french.
  ///
  /// In en, this message translates to:
  /// **'Français'**
  String get langFrench;

  /// Localized message for lang arabic.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get langArabic;

  /// Localized message for lang polish.
  ///
  /// In en, this message translates to:
  /// **'Polski'**
  String get langPolish;

  /// Localized message for select language.
  ///
  /// In en, this message translates to:
  /// **'Select Language'**
  String get selectLanguage;

  /// Localized message for search language hint.
  ///
  /// In en, this message translates to:
  /// **'Search language or country...'**
  String get searchLanguageHint;

  /// Localized message for current language.
  ///
  /// In en, this message translates to:
  /// **'Current Language'**
  String get currentLanguage;

  /// Localized message for system default with locale.
  ///
  /// In en, this message translates to:
  /// **'System Default ({locale})'**
  String systemDefaultWithLocale(String locale);

  /// Localized message for refresh clouds tooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh cloud configurations'**
  String get refreshCloudsTooltip;

  /// Localized message for storage overview aggregated.
  ///
  /// In en, this message translates to:
  /// **'Aggregated Storage Overview'**
  String get storageOverviewAggregated;

  /// Localized message for ram encryption active.
  ///
  /// In en, this message translates to:
  /// **'RAM Encryption Active'**
  String get ramEncryptionActive;

  /// Localized message for connected accounts count.
  ///
  /// In en, this message translates to:
  /// **'Connected Cloud Accounts: {count}'**
  String connectedAccountsCount(int count);

  /// Localized message for no clouds configured hint.
  ///
  /// In en, this message translates to:
  /// **'No cloud accounts configured. Tap \"+ Connect New Cloud\" below.'**
  String get noCloudsConfiguredHint;

  /// Localized message for percent used.
  ///
  /// In en, this message translates to:
  /// **'{percent}% used'**
  String percentUsed(String percent);

  /// Localized message for available space.
  ///
  /// In en, this message translates to:
  /// **'{space} available'**
  String availableSpace(String space);

  /// Localized message for calculating quota.
  ///
  /// In en, this message translates to:
  /// **'Calculating storage quotas or unlimited space...'**
  String get calculatingQuota;

  /// Localized message for sync and backup.
  ///
  /// In en, this message translates to:
  /// **'Sync & Backup'**
  String get syncAndBackup;

  /// Localized message for no rules configured.
  ///
  /// In en, this message translates to:
  /// **'No rules configured'**
  String get noRulesConfigured;

  /// Localized message for active rules count.
  ///
  /// In en, this message translates to:
  /// **'{active}/{total} active rules'**
  String activeRulesCount(int active, int total);

  /// Localized message for manage.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get manage;

  /// Localized message for connected clouds count.
  ///
  /// In en, this message translates to:
  /// **'Connected Clouds ({count})'**
  String connectedCloudsCount(int count);

  /// Localized message for connect new cloud.
  ///
  /// In en, this message translates to:
  /// **'Connect New Cloud'**
  String get connectNewCloud;

  /// Localized message for no cloud providers connected.
  ///
  /// In en, this message translates to:
  /// **'No Cloud Providers Connected'**
  String get noCloudProvidersConnected;

  /// Localized message for connect cloud description.
  ///
  /// In en, this message translates to:
  /// **'Connect Google Drive, Dropbox, OneDrive, SFTP or WebDAV to start syncing and exploring your files.'**
  String get connectCloudDescription;

  /// Localized message for add first cloud.
  ///
  /// In en, this message translates to:
  /// **'Add First Cloud'**
  String get addFirstCloud;

  /// Localized message for vault on remote.
  ///
  /// In en, this message translates to:
  /// **'VAULT ON {remote}'**
  String vaultOnRemote(String remote);

  /// Localized message for disconnect cloud title.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Cloud'**
  String get disconnectCloudTitle;

  /// Localized message for disconnect cloud prompt.
  ///
  /// In en, this message translates to:
  /// **'Do you want to disconnect \"{name}\"? Credentials will be removed from encrypted storage.'**
  String disconnectCloudPrompt(String name);

  /// Localized message for disconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get disconnect;

  /// Localized message for free space.
  ///
  /// In en, this message translates to:
  /// **'{space} free'**
  String freeSpace(String space);

  /// Localized message for storage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get storage;

  /// Localized message for available.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get available;

  /// Localized message for explore files.
  ///
  /// In en, this message translates to:
  /// **'Explore Files'**
  String get exploreFiles;

  /// Localized message for pane left.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get paneLeft;

  /// Localized message for pane right.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get paneRight;

  /// Localized message for folder name.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get folderName;

  /// Localized message for error creating folder.
  ///
  /// In en, this message translates to:
  /// **'Error creating folder: {error}'**
  String errorCreatingFolder(String error);

  /// Localized message for move action.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get moveAction;

  /// Localized message for copy action.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyAction;

  /// Localized message for transfer batch started.
  ///
  /// In en, this message translates to:
  /// **'{action} of {count} items to [{remote}] started...'**
  String transferBatchStarted(String action, int count, String remote);

  /// Localized message for error transferring.
  ///
  /// In en, this message translates to:
  /// **'Error during transfer: {error}'**
  String errorTransferring(String error);

  /// Localized message for item copied to clipboard.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" copied to clipboard'**
  String itemCopiedToClipboard(String name);

  /// Localized message for items copied to clipboard.
  ///
  /// In en, this message translates to:
  /// **'{count} items copied to clipboard'**
  String itemsCopiedToClipboard(int count);

  /// Localized message for item cut to clipboard.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" cut (ready to move)'**
  String itemCutToClipboard(String name);

  /// Localized message for items cut to clipboard.
  ///
  /// In en, this message translates to:
  /// **'{count} items cut (ready to move)'**
  String itemsCutToClipboard(int count);

  /// Localized message for no files selected for download.
  ///
  /// In en, this message translates to:
  /// **'No files selected for download.'**
  String get noFilesSelectedForDownload;

  /// Localized message for downloading items.
  ///
  /// In en, this message translates to:
  /// **'Downloading {count} items...'**
  String downloadingItems(int count);

  /// Localized message for items downloaded success.
  ///
  /// In en, this message translates to:
  /// **'{count} items downloaded to \"{path}\"'**
  String itemsDownloadedSuccess(int count, String path);

  /// Localized message for error starting download.
  ///
  /// In en, this message translates to:
  /// **'Error starting download: {error}'**
  String errorStartingDownload(String error);

  /// Localized message for delete items confirm title.
  ///
  /// In en, this message translates to:
  /// **'Delete {count} selected items?'**
  String deleteItemsConfirmTitle(int count);

  /// Localized message for delete items confirm prompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to permanently delete {count} selected items from the cloud?'**
  String deleteItemsConfirmPrompt(int count);

  /// Localized message for items deleted success.
  ///
  /// In en, this message translates to:
  /// **'{count} items deleted'**
  String itemsDeletedSuccess(int count);

  /// Localized message for error deleting.
  ///
  /// In en, this message translates to:
  /// **'Error during deletion: {error}'**
  String errorDeleting(String error);

  /// Localized message for upload completed success.
  ///
  /// In en, this message translates to:
  /// **'Upload completed successfully'**
  String get uploadCompletedSuccess;

  /// Localized message for error uploading.
  ///
  /// In en, this message translates to:
  /// **'Error during upload: {error}'**
  String errorUploading(String error);

  /// Localized message for folder upload completed success.
  ///
  /// In en, this message translates to:
  /// **'Folder upload completed successfully'**
  String get folderUploadCompletedSuccess;

  /// Localized message for error folder uploading.
  ///
  /// In en, this message translates to:
  /// **'Error uploading folder: {error}'**
  String errorFolderUploading(String error);

  /// Localized message for files already in directory.
  ///
  /// In en, this message translates to:
  /// **'Files are already in this folder.'**
  String get filesAlreadyInDirectory;

  /// Localized message for drag drop transfer started.
  ///
  /// In en, this message translates to:
  /// **'{action} of {count} items to [{remote}] started...'**
  String dragDropTransferStarted(String action, int count, String remote);

  /// Localized message for error drag drop.
  ///
  /// In en, this message translates to:
  /// **'Error during drag-and-drop transfer: {error}'**
  String errorDragDrop(String error);

  /// Localized message for close selection.
  ///
  /// In en, this message translates to:
  /// **'Close selection'**
  String get closeSelection;

  /// Localized message for items selected count.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String itemsSelectedCount(int count);

  /// Localized message for deselect all.
  ///
  /// In en, this message translates to:
  /// **'Deselect all'**
  String get deselectAll;

  /// Localized message for copy to remote.
  ///
  /// In en, this message translates to:
  /// **'Copy to {remote}'**
  String copyToRemote(String remote);

  /// Localized message for move to remote.
  ///
  /// In en, this message translates to:
  /// **'Move to {remote}'**
  String moveToRemote(String remote);

  /// Localized message for more actions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get moreActions;

  /// Localized message for download selected.
  ///
  /// In en, this message translates to:
  /// **'Download selected'**
  String get downloadSelected;

  /// Localized message for copy to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy to clipboard'**
  String get copyToClipboard;

  /// Localized message for cut to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Cut to clipboard'**
  String get cutToClipboard;

  /// Localized message for select cloud.
  ///
  /// In en, this message translates to:
  /// **'Select Cloud'**
  String get selectCloud;

  /// Localized message for close search.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get closeSearch;

  /// Localized message for upload from device.
  ///
  /// In en, this message translates to:
  /// **'Upload from device'**
  String get uploadFromDevice;

  /// Localized message for more options.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get moreOptions;

  /// Localized message for view grid.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get viewGrid;

  /// Localized message for view list.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get viewList;

  /// Localized message for multi selection.
  ///
  /// In en, this message translates to:
  /// **'Multiple selection'**
  String get multiSelection;

  /// Localized message for sort name asc.
  ///
  /// In en, this message translates to:
  /// **'Name (A-Z)'**
  String get sortNameAsc;

  /// Localized message for sort name desc.
  ///
  /// In en, this message translates to:
  /// **'Name (Z-A)'**
  String get sortNameDesc;

  /// Localized message for sort size desc.
  ///
  /// In en, this message translates to:
  /// **'Size (Large -> Small)'**
  String get sortSizeDesc;

  /// Localized message for sort size asc.
  ///
  /// In en, this message translates to:
  /// **'Size (Small -> Large)'**
  String get sortSizeAsc;

  /// Localized message for sort date desc.
  ///
  /// In en, this message translates to:
  /// **'Date (Newest first)'**
  String get sortDateDesc;

  /// Localized message for disable dual pane.
  ///
  /// In en, this message translates to:
  /// **'Disable Commander (Single Pane)'**
  String get disableDualPane;

  /// Localized message for enable dual pane.
  ///
  /// In en, this message translates to:
  /// **'Enable Commander (Dual Pane)'**
  String get enableDualPane;

  /// Localized message for items in clipboard.
  ///
  /// In en, this message translates to:
  /// **'{count} items in clipboard'**
  String itemsInClipboard(int count);

  /// Localized message for paste here.
  ///
  /// In en, this message translates to:
  /// **'Paste here'**
  String get pasteHere;

  /// Localized message for no results.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get noResults;

  /// Localized message for no matching results.
  ///
  /// In en, this message translates to:
  /// **'No files or folders match \"{query}\"'**
  String noMatchingResults(String query);

  /// Localized message for select acloud.
  ///
  /// In en, this message translates to:
  /// **'Select a Cloud'**
  String get selectACloud;

  /// Localized message for select cloud description.
  ///
  /// In en, this message translates to:
  /// **'Select a cloud provider from the menu above to view and explore your remote files.'**
  String get selectCloudDescription;

  /// Localized message for options for item.
  ///
  /// In en, this message translates to:
  /// **'Options for {name}'**
  String optionsForItem(String name);

  /// Localized message for select.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get select;

  /// Localized message for open with system app.
  ///
  /// In en, this message translates to:
  /// **'Open with system app'**
  String get openWithSystemApp;

  /// Localized message for download to local.
  ///
  /// In en, this message translates to:
  /// **'Download to local'**
  String get downloadToLocal;

  /// Localized message for cut.
  ///
  /// In en, this message translates to:
  /// **'Cut (Move)'**
  String get cut;

  /// Localized message for copy path.
  ///
  /// In en, this message translates to:
  /// **'Copy path'**
  String get copyPath;

  /// Localized message for info.
  ///
  /// In en, this message translates to:
  /// **'Information'**
  String get info;

  /// Localized message for generating share link.
  ///
  /// In en, this message translates to:
  /// **'Generating share link for \"{name}\"...'**
  String generatingShareLink(String name);

  /// Localized message for error public link.
  ///
  /// In en, this message translates to:
  /// **'Public link error: {error}'**
  String errorPublicLink(String error);

  /// Localized message for no link generated.
  ///
  /// In en, this message translates to:
  /// **'No link generated by provider.'**
  String get noLinkGenerated;

  /// Localized message for error downloading.
  ///
  /// In en, this message translates to:
  /// **'Error downloading: {error}'**
  String errorDownloading(String error);

  /// Localized message for rename folder title.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get renameFolderTitle;

  /// Localized message for rename file title.
  ///
  /// In en, this message translates to:
  /// **'Rename file'**
  String get renameFileTitle;

  /// Localized message for error renaming.
  ///
  /// In en, this message translates to:
  /// **'Error renaming: {error}'**
  String errorRenaming(String error);

  /// Localized message for path copied to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Path copied to clipboard'**
  String get pathCopiedToClipboard;

  /// Localized message for item details path.
  ///
  /// In en, this message translates to:
  /// **'Path: {path}'**
  String itemDetailsPath(String path);

  /// Localized message for item details type.
  ///
  /// In en, this message translates to:
  /// **'Type: {type}'**
  String itemDetailsType(String type);

  /// Localized message for item details size.
  ///
  /// In en, this message translates to:
  /// **'Size: {size}'**
  String itemDetailsSize(String size);

  /// Localized message for item details modified.
  ///
  /// In en, this message translates to:
  /// **'Modified date: {date}'**
  String itemDetailsModified(String date);

  /// Localized message for folder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get folder;

  /// Localized message for file.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get file;

  /// Localized message for select cloud first left.
  ///
  /// In en, this message translates to:
  /// **'Select a cloud in the left pane first.'**
  String get selectCloudFirstLeft;

  /// Localized message for select cloud first right.
  ///
  /// In en, this message translates to:
  /// **'Select a cloud in the right pane first.'**
  String get selectCloudFirstRight;

  /// Localized message for select destination cloud left.
  ///
  /// In en, this message translates to:
  /// **'Select a destination cloud in the left pane first.'**
  String get selectDestinationCloudLeft;

  /// Localized message for select destination cloud right.
  ///
  /// In en, this message translates to:
  /// **'Select a destination cloud in the right pane first.'**
  String get selectDestinationCloudRight;

  /// Localized message for no files to transfer.
  ///
  /// In en, this message translates to:
  /// **'No files present or selected to transfer.'**
  String get noFilesToTransfer;

  /// Localized message for transfer started.
  ///
  /// In en, this message translates to:
  /// **'{action} of {count} items from [{src}] to [{dst}] started...'**
  String transferStarted(String action, int count, String src, String dst);

  /// Localized message for swap panes tooltip.
  ///
  /// In en, this message translates to:
  /// **'Swap panes (<->)'**
  String get swapPanesTooltip;

  /// Localized message for refresh both panes tooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh both panes'**
  String get refreshBothPanesTooltip;

  /// Localized message for copy right.
  ///
  /// In en, this message translates to:
  /// **'Copy to right ->'**
  String get copyRight;

  /// Localized message for move right.
  ///
  /// In en, this message translates to:
  /// **'Move to right ->'**
  String get moveRight;

  /// Localized message for copy left.
  ///
  /// In en, this message translates to:
  /// **'<- Copy to left'**
  String get copyLeft;

  /// Localized message for move left.
  ///
  /// In en, this message translates to:
  /// **'<- Move to left'**
  String get moveLeft;

  /// Localized message for copy right with count.
  ///
  /// In en, this message translates to:
  /// **'Copy right ({count}) ->'**
  String copyRightWithCount(int count);

  /// Localized message for move right with count.
  ///
  /// In en, this message translates to:
  /// **'Move right ({count}) ->'**
  String moveRightWithCount(int count);

  /// Localized message for copy left with count.
  ///
  /// In en, this message translates to:
  /// **'<- Copy left ({count})'**
  String copyLeftWithCount(int count);

  /// Localized message for move left with count.
  ///
  /// In en, this message translates to:
  /// **'<- Move left ({count})'**
  String moveLeftWithCount(int count);

  /// Localized message for delete rule title.
  ///
  /// In en, this message translates to:
  /// **'Delete Rule'**
  String get deleteRuleTitle;

  /// Localized message for delete rule prompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete sync rule \"{name}\"? Files on your device and in the cloud will not be deleted.'**
  String deleteRulePrompt(String name);

  /// Localized message for sync all.
  ///
  /// In en, this message translates to:
  /// **'Sync All'**
  String get syncAll;

  /// Localized message for new rule tooltip.
  ///
  /// In en, this message translates to:
  /// **'New rule'**
  String get newRuleTooltip;

  /// Localized message for backup banner title.
  ///
  /// In en, this message translates to:
  /// **'Continuous Backup & Cloud Sync'**
  String get backupBannerTitle;

  /// Localized message for backup banner subtitle.
  ///
  /// In en, this message translates to:
  /// **'Configure scheduled synchronizations between local folders and cloud remotes.'**
  String get backupBannerSubtitle;

  /// Localized message for no active rules.
  ///
  /// In en, this message translates to:
  /// **'No Active Rules'**
  String get noActiveRules;

  /// Localized message for no active rules subtitle.
  ///
  /// In en, this message translates to:
  /// **'Create your first rule to run automatic backups from your phone to Google Drive, Dropbox, SFTP or any other cloud.'**
  String get noActiveRulesSubtitle;

  /// Localized message for create new rule.
  ///
  /// In en, this message translates to:
  /// **'Create New Rule'**
  String get createNewRule;

  /// Localized message for rule options tooltip.
  ///
  /// In en, this message translates to:
  /// **'Rule options'**
  String get ruleOptionsTooltip;

  /// Localized message for sync now.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// Localized message for status waiting.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get statusWaiting;

  /// Localized message for status in progress.
  ///
  /// In en, this message translates to:
  /// **'In progress...'**
  String get statusInProgress;

  /// Localized message for status completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// Localized message for status failed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get statusFailed;

  /// Localized message for edit rule title.
  ///
  /// In en, this message translates to:
  /// **'Edit Backup Rule'**
  String get editRuleTitle;

  /// Localized message for new rule title.
  ///
  /// In en, this message translates to:
  /// **'New Synchronization Rule'**
  String get newRuleTitle;

  /// Localized message for rule dialog subtitle.
  ///
  /// In en, this message translates to:
  /// **'Configure automatic backup between a local folder and the cloud.'**
  String get ruleDialogSubtitle;

  /// Localized message for rule name optional.
  ///
  /// In en, this message translates to:
  /// **'Rule Name (optional)'**
  String get ruleNameOptional;

  /// Localized message for rule name hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. DCIM Photo Backup or Work Documents'**
  String get ruleNameHint;

  /// Localized message for source local folder.
  ///
  /// In en, this message translates to:
  /// **'Local Source Folder'**
  String get sourceLocalFolder;

  /// Localized message for source local folder hint.
  ///
  /// In en, this message translates to:
  /// **'/storage/emulated/0/DCIM or /home/user/Pictures'**
  String get sourceLocalFolderHint;

  /// Localized message for browse folders.
  ///
  /// In en, this message translates to:
  /// **'Browse folders'**
  String get browseFolders;

  /// Localized message for select local folder error.
  ///
  /// In en, this message translates to:
  /// **'Please enter or select a local folder'**
  String get selectLocalFolderError;

  /// Localized message for no clouds configured sync.
  ///
  /// In en, this message translates to:
  /// **'No cloud configured. Configure a cloud account from Home before continuing.'**
  String get noCloudsConfiguredSync;

  /// Localized message for remote destination path.
  ///
  /// In en, this message translates to:
  /// **'Remote Destination Path'**
  String get remoteDestinationPath;

  /// Localized message for sync mode.
  ///
  /// In en, this message translates to:
  /// **'Sync Mode'**
  String get syncMode;

  /// Localized message for sync mode copy.
  ///
  /// In en, this message translates to:
  /// **'Incremental Backup'**
  String get syncModeCopy;

  /// Localized message for sync mode copy desc.
  ///
  /// In en, this message translates to:
  /// **'Uploads new and modified files, preserving existing cloud files.'**
  String get syncModeCopyDesc;

  /// Localized message for sync mode sync.
  ///
  /// In en, this message translates to:
  /// **'Mirror Synchronization'**
  String get syncModeSync;

  /// Localized message for sync mode sync desc.
  ///
  /// In en, this message translates to:
  /// **'Makes the remote destination identical to the local folder (deletions locally are deleted on cloud).'**
  String get syncModeSyncDesc;

  /// Localized message for sync frequency.
  ///
  /// In en, this message translates to:
  /// **'Execution Frequency'**
  String get syncFrequency;

  /// Localized message for freq manual.
  ///
  /// In en, this message translates to:
  /// **'Manual (on demand only)'**
  String get freqManual;

  /// Localized message for freq15 min.
  ///
  /// In en, this message translates to:
  /// **'Every 15 minutes'**
  String get freq15Min;

  /// Localized message for freq30 min.
  ///
  /// In en, this message translates to:
  /// **'Every 30 minutes'**
  String get freq30Min;

  /// Localized message for freq hourly.
  ///
  /// In en, this message translates to:
  /// **'Every hour'**
  String get freqHourly;

  /// Localized message for freq6 hours.
  ///
  /// In en, this message translates to:
  /// **'Every 6 hours'**
  String get freq6Hours;

  /// Localized message for freq12 hours.
  ///
  /// In en, this message translates to:
  /// **'Every 12 hours'**
  String get freq12Hours;

  /// Localized message for freq daily.
  ///
  /// In en, this message translates to:
  /// **'Every day (24 hours)'**
  String get freqDaily;

  /// Localized message for activate rule immediately.
  ///
  /// In en, this message translates to:
  /// **'Activate rule immediately'**
  String get activateRuleImmediately;

  /// Localized message for activate rule immediately desc.
  ///
  /// In en, this message translates to:
  /// **'Sync will run in background according to the specified interval'**
  String get activateRuleImmediatelyDesc;

  /// Localized message for update rule.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateRule;

  /// Localized message for save rule.
  ///
  /// In en, this message translates to:
  /// **'Save Rule'**
  String get saveRule;

  /// Localized message for select cloud provider.
  ///
  /// In en, this message translates to:
  /// **'Select Cloud Provider:'**
  String get selectCloudProvider;

  /// Localized message for cloud account name.
  ///
  /// In en, this message translates to:
  /// **'Cloud Account Name'**
  String get cloudAccountName;

  /// Localized message for cloud account name hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. GoogleDrive, WorkDropbox (no spaces)'**
  String get cloudAccountNameHint;

  /// Localized message for enter name error.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get enterNameError;

  /// Localized message for no spaces or colons.
  ///
  /// In en, this message translates to:
  /// **'Spaces and \":\" are not allowed'**
  String get noSpacesOrColons;

  /// Localized message for oauth mode.
  ///
  /// In en, this message translates to:
  /// **'Client ID Mode (OAuth2)'**
  String get oauthMode;

  /// Localized message for oauth official.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud (Official / Recommended)'**
  String get oauthOfficial;

  /// Disabled OAuth mode option shown when official UnifyCloud credentials are not yet available for the selected provider.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud (Coming soon)'**
  String get oauthOfficialComingSoon;

  /// Localized message for oauth rclone.
  ///
  /// In en, this message translates to:
  /// **'Rclone (Shared quota)'**
  String get oauthRclone;

  /// Localized message for oauth custom.
  ///
  /// In en, this message translates to:
  /// **'Personal Client ID (Advanced)'**
  String get oauthCustom;

  /// Localized message for official oauth title.
  ///
  /// In en, this message translates to:
  /// **'Official UnifyCloud Credentials'**
  String get officialOauthTitle;

  /// Localized message for official oauth desc.
  ///
  /// In en, this message translates to:
  /// **'Pre-configured credentials to connect immediately with dedicated quota and maximum speed.'**
  String get officialOauthDesc;

  /// Localized message for rclone oauth desc.
  ///
  /// In en, this message translates to:
  /// **'Shared open-source Rclone keys. May encounter rate-limits or temporary Google 403 errors.'**
  String get rcloneOauthDesc;

  /// Localized message for custom client id.
  ///
  /// In en, this message translates to:
  /// **'Client ID'**
  String get customClientId;

  /// Localized message for custom client secret.
  ///
  /// In en, this message translates to:
  /// **'Client Secret'**
  String get customClientSecret;

  /// Localized message for select vault destination.
  ///
  /// In en, this message translates to:
  /// **'Select destination cloud for Vault'**
  String get selectVaultDestination;

  /// Localized message for vault password required.
  ///
  /// In en, this message translates to:
  /// **'Vault encryption password is required'**
  String get vaultPasswordRequired;

  /// Localized message for vault passwords do not match.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get vaultPasswordsDoNotMatch;

  /// Localized message for error adding remote.
  ///
  /// In en, this message translates to:
  /// **'Error adding remote: {error}'**
  String errorAddingRemote(String error);

  /// Localized message for file name encryption.
  ///
  /// In en, this message translates to:
  /// **'File Name Encryption'**
  String get fileNameEncryption;

  /// Localized message for encrypt standard.
  ///
  /// In en, this message translates to:
  /// **'Standard (Fully encrypted file names - Recommended)'**
  String get encryptStandard;

  /// Localized message for encrypt obscure.
  ///
  /// In en, this message translates to:
  /// **'Simple Obfuscation (Preserves extensions)'**
  String get encryptObscure;

  /// Localized message for encrypt off.
  ///
  /// In en, this message translates to:
  /// **'Disabled (Visible file names)'**
  String get encryptOff;

  /// Localized message for encrypt folder names.
  ///
  /// In en, this message translates to:
  /// **'Also encrypt folder names'**
  String get encryptFolderNames;

  /// Localized message for encrypt folder names desc.
  ///
  /// In en, this message translates to:
  /// **'Completely conceals directory structure on the cloud'**
  String get encryptFolderNamesDesc;

  /// Localized message for connect cloud.
  ///
  /// In en, this message translates to:
  /// **'Connect Cloud'**
  String get connectCloud;

  /// Localized message for reopen auth.
  ///
  /// In en, this message translates to:
  /// **'Reopen'**
  String get reopenAuth;

  /// Localized message for link copied to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard!'**
  String get linkCopiedToClipboard;

  /// Localized message for error open browser generic.
  ///
  /// In en, this message translates to:
  /// **'Unable to open browser: {error}'**
  String errorOpenBrowserGeneric(String error);

  /// Localized message for shareable link title.
  ///
  /// In en, this message translates to:
  /// **'Shareable Link'**
  String get shareableLinkTitle;

  /// Localized message for share link access description.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this link will be able to access {item}:'**
  String shareLinkAccessDescription(String item);

  /// Localized message for open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// Localized message for active transfers count.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 active transfer} other{{count} active transfers}}'**
  String activeTransfersCount(int count);

  /// Localized message for transfers queue count.
  ///
  /// In en, this message translates to:
  /// **'Transfer Queue ({count})'**
  String transfersQueueCount(int count);

  /// Localized message for no transfers in progress.
  ///
  /// In en, this message translates to:
  /// **'No transfers in progress'**
  String get noTransfersInProgress;

  /// Localized message for transfers empty subtitle.
  ///
  /// In en, this message translates to:
  /// **'All downloaded or uploaded files will appear here'**
  String get transfersEmptySubtitle;

  /// Localized message for cancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get cancelled;

  /// Localized message for app locked title.
  ///
  /// In en, this message translates to:
  /// **'Application Locked'**
  String get appLockedTitle;

  /// Localized message for unlock with biometrics.
  ///
  /// In en, this message translates to:
  /// **'Unlock with Biometrics'**
  String get unlockWithBiometrics;

  /// Localized message for pin must be6 digits.
  ///
  /// In en, this message translates to:
  /// **'PIN must be exactly 6 digits'**
  String get pinMustBe6Digits;

  /// Localized message for pin incorrect.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN. Try again.'**
  String get pinIncorrect;

  /// Localized message for pins do not match.
  ///
  /// In en, this message translates to:
  /// **'PINs do not match. Try again.'**
  String get pinsDoNotMatch;

  /// Localized message for pin step old.
  ///
  /// In en, this message translates to:
  /// **'Enter your current PIN to continue.'**
  String get pinStepOld;

  /// Localized message for pin step new.
  ///
  /// In en, this message translates to:
  /// **'Enter your new 6-digit security PIN.'**
  String get pinStepNew;

  /// Localized message for pin step confirm.
  ///
  /// In en, this message translates to:
  /// **'Re-enter the new PIN to confirm.'**
  String get pinStepConfirm;

  /// Localized message for pin step verify.
  ///
  /// In en, this message translates to:
  /// **'Enter your PIN to confirm the operation.'**
  String get pinStepVerify;

  /// Localized message for pin title setup.
  ///
  /// In en, this message translates to:
  /// **'Setup Security PIN'**
  String get pinTitleSetup;

  /// Localized message for pin title change.
  ///
  /// In en, this message translates to:
  /// **'Change Security PIN'**
  String get pinTitleChange;

  /// Localized message for pin title verify.
  ///
  /// In en, this message translates to:
  /// **'Security Verification'**
  String get pinTitleVerify;

  /// Localized message for pin continue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get pinContinue;

  /// Localized message for error details.
  ///
  /// In en, this message translates to:
  /// **'Error Details'**
  String get errorDetails;

  /// Localized message for error details copied.
  ///
  /// In en, this message translates to:
  /// **'Error details copied to clipboard'**
  String get errorDetailsCopied;

  /// Localized message for collapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get collapse;

  /// Localized message for expand.
  ///
  /// In en, this message translates to:
  /// **'Expand'**
  String get expand;

  /// Localized message for copy error.
  ///
  /// In en, this message translates to:
  /// **'Copy error'**
  String get copyError;

  /// Localized message for error network.
  ///
  /// In en, this message translates to:
  /// **'No connection or unstable network. Check your internet connection and try again.'**
  String get errorNetwork;

  /// Localized message for error disk space.
  ///
  /// In en, this message translates to:
  /// **'Insufficient storage space or disk full. Free up memory to continue.'**
  String get errorDiskSpace;

  /// Localized message for error auth expired.
  ///
  /// In en, this message translates to:
  /// **'Session or token expired/revoked. Reconnect your account.'**
  String get errorAuthExpired;

  /// Localized message for error not found.
  ///
  /// In en, this message translates to:
  /// **'Item or folder not found on cloud provider.'**
  String get errorNotFound;

  /// Localized message for error permission denied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied for this operation on cloud.'**
  String get errorPermissionDenied;

  /// Localized message for error generic.
  ///
  /// In en, this message translates to:
  /// **'An error occurred during the operation.'**
  String get errorGeneric;

  /// Localized message for desktop and system.
  ///
  /// In en, this message translates to:
  /// **'Desktop & System'**
  String get desktopAndSystem;

  /// Localized message for desktop and system subtitle.
  ///
  /// In en, this message translates to:
  /// **'Startup behavior, background execution, and system tray'**
  String get desktopAndSystemSubtitle;

  /// Localized message for autostart on boot.
  ///
  /// In en, this message translates to:
  /// **'Start on system boot'**
  String get autostartOnBoot;

  /// Localized message for autostart on boot subtitle.
  ///
  /// In en, this message translates to:
  /// **'Automatically launch UnifyCloud in the background on login'**
  String get autostartOnBootSubtitle;

  /// Localized message for minimize to tray.
  ///
  /// In en, this message translates to:
  /// **'Minimize to system tray'**
  String get minimizeToTray;

  /// Localized message for minimize to tray subtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep UnifyCloud running in the background when the window is closed'**
  String get minimizeToTraySubtitle;

  /// Localized message for tray status idle.
  ///
  /// In en, this message translates to:
  /// **'Idle (No active transfers)'**
  String get trayStatusIdle;

  /// Localized message for tray status active.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 active transfer ({speed})} other{{count} active transfers ({speed})}}'**
  String trayStatusActive(int count, String speed);

  /// Localized message for tray show window.
  ///
  /// In en, this message translates to:
  /// **'Show UnifyCloud'**
  String get trayShowWindow;

  /// Localized message for tray hide window.
  ///
  /// In en, this message translates to:
  /// **'Hide to system tray'**
  String get trayHideWindow;

  /// Localized message for tray quit.
  ///
  /// In en, this message translates to:
  /// **'Quit UnifyCloud'**
  String get trayQuit;

  /// Localized message for tray tooltip.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud - Cloud Storage Manager'**
  String get trayTooltip;

  /// Localized message for tray status line.
  ///
  /// In en, this message translates to:
  /// **'Status: {status}'**
  String trayStatusLine(String status);

  /// Localized message for bg notification initial title.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud Transfers'**
  String get bgNotificationInitialTitle;

  /// Localized message for bg notification initial content.
  ///
  /// In en, this message translates to:
  /// **'Managing transfers in background...'**
  String get bgNotificationInitialContent;

  /// Localized message for bg notification progress content.
  ///
  /// In en, this message translates to:
  /// **'{speed} • {percentage}% completed'**
  String bgNotificationProgressContent(String speed, int percentage);

  /// Localized message for bg notification idle content.
  ///
  /// In en, this message translates to:
  /// **'All transfers have been completed.'**
  String get bgNotificationIdleContent;

  /// Localized message for pin title confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm PIN Code'**
  String get pinTitleConfirm;

  /// Localized message for pin title enter current.
  ///
  /// In en, this message translates to:
  /// **'Enter Current PIN'**
  String get pinTitleEnterCurrent;

  /// Localized message for pin title new.
  ///
  /// In en, this message translates to:
  /// **'New PIN Code'**
  String get pinTitleNew;

  /// Localized message for pin title confirm new.
  ///
  /// In en, this message translates to:
  /// **'Confirm New PIN'**
  String get pinTitleConfirmNew;

  /// Localized message for pin step setup new.
  ///
  /// In en, this message translates to:
  /// **'Create a 6-digit numeric code to protect the app.'**
  String get pinStepSetupNew;

  /// Localized message for pin step setup confirm.
  ///
  /// In en, this message translates to:
  /// **'Re-enter the PIN code to confirm it.'**
  String get pinStepSetupConfirm;

  /// Localized message for pin too many attempts.
  ///
  /// In en, this message translates to:
  /// **'Too many failed attempts. Try again in {seconds}s.'**
  String pinTooManyAttempts(int seconds);

  /// Localized message for pin verification error.
  ///
  /// In en, this message translates to:
  /// **'Verification error: {error}'**
  String pinVerificationError(String error);

  /// Localized message for biometric auth reason.
  ///
  /// In en, this message translates to:
  /// **'Authenticate to access UnifyCloud'**
  String get biometricAuthReason;

  /// Localized message for sync rules count.
  ///
  /// In en, this message translates to:
  /// **'Synchronization Rules ({count})'**
  String syncRulesCount(int count);

  /// Localized message for no sync rules empty desc.
  ///
  /// In en, this message translates to:
  /// **'Create a rule to back up local folders, mirror a remote folder to your device, or keep both sides mirrored in two directions — on a schedule, daily at a set time, or on demand.'**
  String get noSyncRulesEmptyDesc;

  /// Localized message for never synced.
  ///
  /// In en, this message translates to:
  /// **'Never synced'**
  String get neverSynced;

  /// Localized message for last sync now.
  ///
  /// In en, this message translates to:
  /// **'Last sync: just now'**
  String get lastSyncNow;

  /// Localized message for last sync minutes ago.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {minutes} min ago'**
  String lastSyncMinutesAgo(int minutes);

  /// Localized message for last sync hours ago.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {hours} hr ago'**
  String lastSyncHoursAgo(int hours);

  /// Localized message for last sync date.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {date}'**
  String lastSyncDate(String date);

  /// Localized message for local folder not found.
  ///
  /// In en, this message translates to:
  /// **'Local folder not found: {path}'**
  String localFolderNotFound(String path);

  /// Localized message for select destination cloud error.
  ///
  /// In en, this message translates to:
  /// **'Select a destination cloud'**
  String get selectDestinationCloudError;

  /// Localized message for remote destination path hint.
  ///
  /// In en, this message translates to:
  /// **'Backup/Photos or /'**
  String get remoteDestinationPathHint;

  /// Localized message for enter destination path error.
  ///
  /// In en, this message translates to:
  /// **'Enter a destination path'**
  String get enterDestinationPathError;

  /// Localized message for activate rule manual only desc.
  ///
  /// In en, this message translates to:
  /// **'When disabled, the rule can only be started manually.'**
  String get activateRuleManualOnlyDesc;

  /// Localized message for preset photos dcim.
  ///
  /// In en, this message translates to:
  /// **'Photos (DCIM)'**
  String get presetPhotosDcim;

  /// Localized message for preset pictures.
  ///
  /// In en, this message translates to:
  /// **'Pictures'**
  String get presetPictures;

  /// Localized message for preset documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get presetDocuments;

  /// Localized message for preset downloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get presetDownloads;

  /// Localized message for default backup rule name.
  ///
  /// In en, this message translates to:
  /// **'Backup {name}'**
  String defaultBackupRuleName(String name);

  /// Localized message for default sync rule name.
  ///
  /// In en, this message translates to:
  /// **'Sync {name}'**
  String defaultSyncRuleName(String name);

  /// Localized message for folder fallback name.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get folderFallbackName;

  /// Localized message for provider local name.
  ///
  /// In en, this message translates to:
  /// **'Local Disk'**
  String get providerLocalName;

  /// Localized message for provider crypt name.
  ///
  /// In en, this message translates to:
  /// **'E2E Encryption (Crypt)'**
  String get providerCryptName;

  /// Localized message for provider subtitle drive.
  ///
  /// In en, this message translates to:
  /// **'OAuth2 cloud storage'**
  String get providerSubtitleDrive;

  /// Localized message for provider subtitle dropbox.
  ///
  /// In en, this message translates to:
  /// **'File sync and share'**
  String get providerSubtitleDropbox;

  /// Localized message for provider subtitle one drive.
  ///
  /// In en, this message translates to:
  /// **'Personal and business storage'**
  String get providerSubtitleOneDrive;

  /// Localized message for provider subtitle webdav.
  ///
  /// In en, this message translates to:
  /// **'Self-hosted or corporate cloud'**
  String get providerSubtitleWebdav;

  /// Localized message for provider subtitle sftp.
  ///
  /// In en, this message translates to:
  /// **'Secure remote server'**
  String get providerSubtitleSftp;

  /// Localized message for provider subtitle s3.
  ///
  /// In en, this message translates to:
  /// **'Object storage bucket'**
  String get providerSubtitleS3;

  /// Localized message for provider subtitle local.
  ///
  /// In en, this message translates to:
  /// **'Local system folder'**
  String get providerSubtitleLocal;

  /// Localized message for provider subtitle crypt.
  ///
  /// In en, this message translates to:
  /// **'Encrypt files and names with AES-256 on any cloud'**
  String get providerSubtitleCrypt;

  /// Localized message for no unify cloud client id.
  ///
  /// In en, this message translates to:
  /// **'No UnifyCloud Client ID available for this provider. Use Rclone or a personal Client ID.'**
  String get noUnifyCloudClientId;

  /// Localized message for no rclone client id.
  ///
  /// In en, this message translates to:
  /// **'No Rclone Client ID available for this provider. Use a personal Client ID.'**
  String get noRcloneClientId;

  /// Localized message for enter client id for oauth.
  ///
  /// In en, this message translates to:
  /// **'Enter the Client ID to start OAuth2 login'**
  String get enterClientIdForOauth;

  /// Localized message for oauth starting local server.
  ///
  /// In en, this message translates to:
  /// **'Starting local login server...'**
  String get oauthStartingLocalServer;

  /// Localized message for oauth browser opened.
  ///
  /// In en, this message translates to:
  /// **'Browser opened. Waiting for authorization...'**
  String get oauthBrowserOpened;

  /// Localized message for oauth browser not supported.
  ///
  /// In en, this message translates to:
  /// **'Automatic opening not supported. Open or copy the link below in your browser:'**
  String get oauthBrowserNotSupported;

  /// Localized message for oauth completed success.
  ///
  /// In en, this message translates to:
  /// **'Authentication completed successfully!'**
  String get oauthCompletedSuccess;

  /// Localized message for oauth error prefix.
  ///
  /// In en, this message translates to:
  /// **'OAuth Error: {error}'**
  String oauthErrorPrefix(String error);

  /// Localized message for official oauth action desc.
  ///
  /// In en, this message translates to:
  /// **'Fast verified login with dedicated credentials for UnifyCloud. Click \"Start Browser Login\" to authenticate without manual setup.'**
  String get officialOauthActionDesc;

  /// Localized message for rclone oauth title.
  ///
  /// In en, this message translates to:
  /// **'Rclone Public Client ID'**
  String get rcloneOauthTitle;

  /// Localized message for rclone oauth warning desc.
  ///
  /// In en, this message translates to:
  /// **'May experience slowdowns or rate limits due to shared quotas.'**
  String get rcloneOauthWarningDesc;

  /// Localized message for custom oauth guide info.
  ///
  /// In en, this message translates to:
  /// **'Create your own IDs independently: see docs/oauth_setup_guide.md for a step-by-step guide.'**
  String get customOauthGuideInfo;

  /// Localized message for custom google client id label.
  ///
  /// In en, this message translates to:
  /// **'Personal Google Client ID'**
  String get customGoogleClientIdLabel;

  /// Localized message for custom oauth client id label.
  ///
  /// In en, this message translates to:
  /// **'Personal Client ID (OAuth2)'**
  String get customOauthClientIdLabel;

  /// Localized message for custom google client id hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. xxxxx.apps.googleusercontent.com'**
  String get customGoogleClientIdHint;

  /// Localized message for enter your client id error.
  ///
  /// In en, this message translates to:
  /// **'Enter your Client ID'**
  String get enterYourClientIdError;

  /// Localized message for custom client secret optional.
  ///
  /// In en, this message translates to:
  /// **'Client Secret (Optional)'**
  String get customClientSecretOptional;

  /// Localized message for authenticating.
  ///
  /// In en, this message translates to:
  /// **'Authenticating...'**
  String get authenticating;

  /// Localized message for start browser login.
  ///
  /// In en, this message translates to:
  /// **'Start Browser Login (OAuth2)'**
  String get startBrowserLogin;

  /// Localized message for browser launched or copy.
  ///
  /// In en, this message translates to:
  /// **'Browser launched (or copy the link below)'**
  String get browserLaunchedOrCopy;

  /// Localized message for copy link to complete login.
  ///
  /// In en, this message translates to:
  /// **'Copy the link to complete login in your browser'**
  String get copyLinkToCompleteLogin;

  /// Localized message for copy link and paste hint.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard! Paste it into your browser.'**
  String get copyLinkAndPasteHint;

  /// Localized message for token json label.
  ///
  /// In en, this message translates to:
  /// **'Token JSON (generated or pasted)'**
  String get tokenJsonLabel;

  /// Localized message for webdav url label.
  ///
  /// In en, this message translates to:
  /// **'WebDAV / Nextcloud URL'**
  String get webdavUrlLabel;

  /// Localized message for s3 endpoint label.
  ///
  /// In en, this message translates to:
  /// **'S3 Endpoint'**
  String get s3EndpointLabel;

  /// Localized message for sftp host label.
  ///
  /// In en, this message translates to:
  /// **'SFTP Host / Server'**
  String get sftpHostLabel;

  /// Localized message for required field error.
  ///
  /// In en, this message translates to:
  /// **'Required field'**
  String get requiredFieldError;

  /// Localized message for s3 access key id.
  ///
  /// In en, this message translates to:
  /// **'Access Key ID'**
  String get s3AccessKeyId;

  /// Localized message for username label.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get usernameLabel;

  /// Localized message for s3 secret access key.
  ///
  /// In en, this message translates to:
  /// **'Secret Access Key'**
  String get s3SecretAccessKey;

  /// Localized message for password label.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordLabel;

  /// Localized message for local provider info.
  ///
  /// In en, this message translates to:
  /// **'The local provider lets you browse and copy files to/from your device\'s filesystem.'**
  String get localProviderInfo;

  /// Localized message for e2e encryption title.
  ///
  /// In en, this message translates to:
  /// **'Client-Side End-to-End Encryption (AES-256)'**
  String get e2eEncryptionTitle;

  /// Localized message for e2e encryption desc.
  ///
  /// In en, this message translates to:
  /// **'Files and their names are encrypted on your device before being uploaded to the destination cloud. Not even the cloud provider can read them.'**
  String get e2eEncryptionDesc;

  /// Localized message for no target cloud for vault.
  ///
  /// In en, this message translates to:
  /// **'No destination cloud available. Connect another cloud first (e.g. Google Drive, OneDrive, or Local Disk) to create an encrypted Vault on it.'**
  String get noTargetCloudForVault;

  /// Localized message for vault target cloud label.
  ///
  /// In en, this message translates to:
  /// **'Destination Cloud *'**
  String get vaultTargetCloudLabel;

  /// Localized message for vault target cloud helper.
  ///
  /// In en, this message translates to:
  /// **'The cloud where encrypted files will be stored'**
  String get vaultTargetCloudHelper;

  /// Localized message for vault target path label.
  ///
  /// In en, this message translates to:
  /// **'Destination Path or Folder'**
  String get vaultTargetPathLabel;

  /// Localized message for vault target path hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. vault or secret_data'**
  String get vaultTargetPathHint;

  /// Localized message for vault target path helper.
  ///
  /// In en, this message translates to:
  /// **'Folder on the remote cloud where encrypted files will be saved (optional)'**
  String get vaultTargetPathHelper;

  /// Localized message for vault master password label.
  ///
  /// In en, this message translates to:
  /// **'Encryption Password (Master Password) *'**
  String get vaultMasterPasswordLabel;

  /// Localized message for vault master password helper.
  ///
  /// In en, this message translates to:
  /// **'Keep it safe: without this password files cannot be recovered'**
  String get vaultMasterPasswordHelper;

  /// Localized message for vault enter password error.
  ///
  /// In en, this message translates to:
  /// **'Enter the encryption password'**
  String get vaultEnterPasswordError;

  /// Localized message for vault confirm password required.
  ///
  /// In en, this message translates to:
  /// **'Confirm Password *'**
  String get vaultConfirmPasswordRequired;

  /// Localized message for vault confirm password error.
  ///
  /// In en, this message translates to:
  /// **'Confirm the password'**
  String get vaultConfirmPasswordError;

  /// Localized message for vault salt optional label.
  ///
  /// In en, this message translates to:
  /// **'Salt / Secondary Password (Optional)'**
  String get vaultSaltOptionalLabel;

  /// Localized message for vault salt helper.
  ///
  /// In en, this message translates to:
  /// **'Adds extra protection against brute-force attacks'**
  String get vaultSaltHelper;

  /// Localized message for oauth port occupied.
  ///
  /// In en, this message translates to:
  /// **'Port {port} is already in use by another process. Close any open Rclone or browser sessions and try again.'**
  String oauthPortOccupied(int port);

  /// Localized message for oauth html success title.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud - Authenticated'**
  String get oauthHtmlSuccessTitle;

  /// Localized message for oauth html success heading.
  ///
  /// In en, this message translates to:
  /// **'Authentication successful!'**
  String get oauthHtmlSuccessHeading;

  /// Localized message for oauth html success body.
  ///
  /// In en, this message translates to:
  /// **'You can close this tab and return to the UnifyCloud application.'**
  String get oauthHtmlSuccessBody;

  /// Localized message for oauth html error title.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud - Error'**
  String get oauthHtmlErrorTitle;

  /// Localized message for oauth html error heading.
  ///
  /// In en, this message translates to:
  /// **'Authentication error'**
  String get oauthHtmlErrorHeading;

  /// Localized message for oauth invalid state.
  ///
  /// In en, this message translates to:
  /// **'Invalid OAuth state parameter.'**
  String get oauthInvalidState;

  /// Localized message for oauth invalid code.
  ///
  /// In en, this message translates to:
  /// **'Invalid authorization code.'**
  String get oauthInvalidCode;

  /// Localized message for folder download unsupported.
  ///
  /// In en, this message translates to:
  /// **'Direct folder download is not supported. Select individual files.'**
  String get folderDownloadUnsupported;

  /// Localized message for downloading single item.
  ///
  /// In en, this message translates to:
  /// **'Starting download for \"{name}\"...'**
  String downloadingSingleItem(String name);

  /// Localized message for downloading multiple items.
  ///
  /// In en, this message translates to:
  /// **'Starting download for {count} files...'**
  String downloadingMultipleItems(int count);

  /// Localized message for files added to download queue.
  ///
  /// In en, this message translates to:
  /// **'{count} files added to download queue.'**
  String filesAddedToDownloadQueue(int count);

  /// Localized message for files added to download queue with skipped.
  ///
  /// In en, this message translates to:
  /// **'{count} files added to download queue ({dirs} folders excluded).'**
  String filesAddedToDownloadQueueWithSkipped(int count, int dirs);

  /// Localized message for delete single folder title.
  ///
  /// In en, this message translates to:
  /// **'Delete folder?'**
  String get deleteSingleFolderTitle;

  /// Localized message for delete single file title.
  ///
  /// In en, this message translates to:
  /// **'Delete file?'**
  String get deleteSingleFileTitle;

  /// Localized message for delete single item prompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to permanently delete \"{name}\"?'**
  String deleteSingleItemPrompt(String name);

  /// Localized message for item deleted success.
  ///
  /// In en, this message translates to:
  /// **'Item deleted'**
  String get itemDeletedSuccess;

  /// Localized message for sort date asc.
  ///
  /// In en, this message translates to:
  /// **'Date (Oldest first)'**
  String get sortDateAsc;

  /// Localized message for sort by tooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortByTooltip;

  /// Localized message for files added to upload queue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file added to upload queue} other{{count} files added to upload queue}}'**
  String filesAddedToUploadQueue(int count);

  /// Localized message for folder added to upload queue.
  ///
  /// In en, this message translates to:
  /// **'Folder added to upload ({count} files queued)'**
  String folderAddedToUploadQueue(int count);

  /// Localized message for drag drop in progress.
  ///
  /// In en, this message translates to:
  /// **'{action} of {count} items from [{src}] to [{dst}] in progress...'**
  String dragDropInProgress(String action, int count, String src, String dst);

  /// Localized message for copy selected.
  ///
  /// In en, this message translates to:
  /// **'Copy selected'**
  String get copySelected;

  /// Localized message for cut selected.
  ///
  /// In en, this message translates to:
  /// **'Cut selected'**
  String get cutSelected;

  /// Localized message for search files hint.
  ///
  /// In en, this message translates to:
  /// **'Search files or folders...'**
  String get searchFilesHint;

  /// Localized message for e2e active tooltip.
  ///
  /// In en, this message translates to:
  /// **'End-to-End Encryption active (AES-256)\nFiles and folders encrypted client-side'**
  String get e2eActiveTooltip;

  /// Localized message for disable dual pane tooltip.
  ///
  /// In en, this message translates to:
  /// **'Disable dual pane'**
  String get disableDualPaneTooltip;

  /// Localized message for enable dual pane tooltip.
  ///
  /// In en, this message translates to:
  /// **'Enable dual pane (Commander)'**
  String get enableDualPaneTooltip;

  /// Localized message for drop to copy to.
  ///
  /// In en, this message translates to:
  /// **'Drop to copy to [{remote}]'**
  String dropToCopyTo(String remote);

  /// Localized message for destination fallback.
  ///
  /// In en, this message translates to:
  /// **'destination'**
  String get destinationFallback;

  /// Localized message for clipboard banner single.
  ///
  /// In en, this message translates to:
  /// **'{action}: \"{name}\" from [{remote}]'**
  String clipboardBannerSingle(String action, String name, String remote);

  /// Localized message for clipboard banner multiple.
  ///
  /// In en, this message translates to:
  /// **'{action}: {count} items from [{remote}]'**
  String clipboardBannerMultiple(String action, int count, String remote);

  /// Localized message for transfer started single.
  ///
  /// In en, this message translates to:
  /// **'Transfer started for \"{name}\"'**
  String transferStartedSingle(String name);

  /// Localized message for transfers started count.
  ///
  /// In en, this message translates to:
  /// **'{count} transfers started'**
  String transfersStartedCount(int count);

  /// Localized message for no cloud selected title.
  ///
  /// In en, this message translates to:
  /// **'No Cloud Selected'**
  String get noCloudSelectedTitle;

  /// Localized message for no cloud selected subtitle.
  ///
  /// In en, this message translates to:
  /// **'Select a cloud from the menu above.'**
  String get noCloudSelectedSubtitle;

  /// Localized message for loading files from remote.
  ///
  /// In en, this message translates to:
  /// **'Loading files from {remote}...'**
  String loadingFilesFromRemote(String remote);

  /// Localized message for loading folder.
  ///
  /// In en, this message translates to:
  /// **'Loading {folder}...'**
  String loadingFolder(String folder);

  /// Localized message for reading directory.
  ///
  /// In en, this message translates to:
  /// **'Reading directory...'**
  String get readingDirectory;

  /// Localized message for download started saved to.
  ///
  /// In en, this message translates to:
  /// **'Download started: saving to {path}'**
  String downloadStartedSavedTo(String path);

  /// Localized message for no cloud selected.
  ///
  /// In en, this message translates to:
  /// **'No cloud selected.'**
  String get noCloudSelected;

  /// Localized message for no link returned by provider.
  ///
  /// In en, this message translates to:
  /// **'No link returned by provider.'**
  String get noLinkReturnedByProvider;

  /// Localized message for public links not supported.
  ///
  /// In en, this message translates to:
  /// **'This cloud provider does not support creating public links.'**
  String get publicLinksNotSupported;

  /// Localized message for error creating share link.
  ///
  /// In en, this message translates to:
  /// **'Error creating link: {error}'**
  String errorCreatingShareLink(String error);

  /// Localized message for new name label.
  ///
  /// In en, this message translates to:
  /// **'New name'**
  String get newNameLabel;

  /// Localized message for item details size with bytes.
  ///
  /// In en, this message translates to:
  /// **'Size: {size} ({bytes} bytes)'**
  String itemDetailsSizeWithBytes(String size, int bytes);

  /// Localized message for share link access file.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this link will be able to access this file:'**
  String get shareLinkAccessFile;

  /// Localized message for share link access folder.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this link will be able to access this folder:'**
  String get shareLinkAccessFolder;

  /// Localized message for invalid url or browser.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL or unable to open browser.'**
  String get invalidUrlOrBrowser;

  /// Localized message for no app to open file.
  ///
  /// In en, this message translates to:
  /// **'No application installed to open \"{name}\".'**
  String noAppToOpenFile(String name);

  /// Localized message for permission denied open file.
  ///
  /// In en, this message translates to:
  /// **'Permission denied to open file with system app.'**
  String get permissionDeniedOpenFile;

  /// Localized message for no default app found.
  ///
  /// In en, this message translates to:
  /// **'No default application found to open this file.'**
  String get noDefaultAppFound;

  /// Localized message for unable to open file.
  ///
  /// In en, this message translates to:
  /// **'Unable to open file: {error}'**
  String unableToOpenFile(String error);

  /// Localized message for downloading for external open.
  ///
  /// In en, this message translates to:
  /// **'Downloading \"{name}\" to open externally...'**
  String downloadingForExternalOpen(String name);

  /// Localized message for error opening file.
  ///
  /// In en, this message translates to:
  /// **'Error opening file: {error}'**
  String errorOpeningFile(String error);

  /// Localized message for select files to upload.
  ///
  /// In en, this message translates to:
  /// **'Select files to upload to Cloud'**
  String get selectFilesToUpload;

  /// Localized message for select folder to upload.
  ///
  /// In en, this message translates to:
  /// **'Select folder to upload to Cloud'**
  String get selectFolderToUpload;

  /// Localized message for copy right compact.
  ///
  /// In en, this message translates to:
  /// **'Copy ->'**
  String get copyRightCompact;

  /// Localized message for copy right count compact.
  ///
  /// In en, this message translates to:
  /// **'Copy ({count}) ->'**
  String copyRightCountCompact(int count);

  /// Localized message for move right compact.
  ///
  /// In en, this message translates to:
  /// **'Move ->'**
  String get moveRightCompact;

  /// Localized message for move right count compact.
  ///
  /// In en, this message translates to:
  /// **'Move ({count}) ->'**
  String moveRightCountCompact(int count);

  /// Localized message for copy left compact.
  ///
  /// In en, this message translates to:
  /// **'<- Copy'**
  String get copyLeftCompact;

  /// Localized message for copy left count compact.
  ///
  /// In en, this message translates to:
  /// **'<- Copy ({count})'**
  String copyLeftCountCompact(int count);

  /// Localized message for move left compact.
  ///
  /// In en, this message translates to:
  /// **'<- Move'**
  String get moveLeftCompact;

  /// Localized message for move left count compact.
  ///
  /// In en, this message translates to:
  /// **'<- Move ({count})'**
  String moveLeftCountCompact(int count);

  /// Localized message for clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// Localized message for no recent transfers.
  ///
  /// In en, this message translates to:
  /// **'No recent transfers'**
  String get noRecentTransfers;

  /// Localized message for recent transfers subtitle.
  ///
  /// In en, this message translates to:
  /// **'Downloads, uploads, and cloud copies will appear here.'**
  String get recentTransfersSubtitle;

  /// Localized message for completed with progress.
  ///
  /// In en, this message translates to:
  /// **'Completed • {progress}'**
  String completedWithProgress(String progress);

  /// Localized message for transfer failed error.
  ///
  /// In en, this message translates to:
  /// **'Error: {error}'**
  String transferFailedError(String error);

  /// Localized message for transfer failed fallback.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed'**
  String get transferFailedFallback;

  /// Localized message for cancelled by user.
  ///
  /// In en, this message translates to:
  /// **'Cancelled by user'**
  String get cancelledByUser;

  /// Localized message for local location.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get localLocation;

  /// Localized message for move to badge.
  ///
  /// In en, this message translates to:
  /// **'Move to'**
  String get moveToBadge;

  /// Localized message for copy to badge.
  ///
  /// In en, this message translates to:
  /// **'Copy to'**
  String get copyToBadge;

  /// Localized message for copied exclamation.
  ///
  /// In en, this message translates to:
  /// **'Copied!'**
  String get copiedExclamation;

  /// Localized message for running.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get running;

  /// Prompt shown in the upload dialog asking whether to upload a file or folder.
  ///
  /// In en, this message translates to:
  /// **'Choose what you would like to upload:'**
  String get uploadChooseTypePrompt;

  /// Title for configuring what long-pressing an item in Explorer does.
  ///
  /// In en, this message translates to:
  /// **'Long press action'**
  String get longPressActionTitle;

  /// Long press option to toggle item multi-selection.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get longPressActionSelect;

  /// Description for the select long press action.
  ///
  /// In en, this message translates to:
  /// **'Long-pressing an item toggles multi-selection.'**
  String get longPressActionSelectDesc;

  /// Long press option to drag and move an item.
  ///
  /// In en, this message translates to:
  /// **'Move (Drag)'**
  String get longPressActionMove;

  /// Description for the move long press action.
  ///
  /// In en, this message translates to:
  /// **'Long-pressing an item lets you drag it into a folder or opposite pane to move it.'**
  String get longPressActionMoveDesc;

  /// Long press option to open the item context menu.
  ///
  /// In en, this message translates to:
  /// **'Actions menu'**
  String get longPressActionMenu;

  /// Description for the context menu long press action.
  ///
  /// In en, this message translates to:
  /// **'Long-pressing an item opens its actions menu (open, download, rename, delete).'**
  String get longPressActionMenuDesc;

  /// Long press option to cut the item to the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Cut'**
  String get longPressActionCut;

  /// Description for the cut long press action.
  ///
  /// In en, this message translates to:
  /// **'Long-pressing an item cuts it to the clipboard so you can paste-move it elsewhere.'**
  String get longPressActionCutDesc;

  /// Header for the pinned files and folders card on the Home screen.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinnedFavorites;

  /// Minimal hint shown in the pinned card on Home when no items are pinned yet.
  ///
  /// In en, this message translates to:
  /// **'Pin files or folders from Explorer to keep them here.'**
  String get noPinnedFavoritesHint;

  /// Explorer action to pin a file or folder to the Home screen.
  ///
  /// In en, this message translates to:
  /// **'Pin to Home'**
  String get pinToHome;

  /// Action to remove a pinned file or folder from the Home screen.
  ///
  /// In en, this message translates to:
  /// **'Unpin from Home'**
  String get unpinFromHome;

  /// Snackbar feedback after pinning an item to Home.
  ///
  /// In en, this message translates to:
  /// **'Pinned \"{name}\" to Home'**
  String pinnedToHomeFeedback(String name);

  /// Snackbar feedback after removing a pinned item from Home.
  ///
  /// In en, this message translates to:
  /// **'Removed \"{name}\" from Home'**
  String unpinnedFromHomeFeedback(String name);

  /// Action to open a pinned file's parent folder in Explorer.
  ///
  /// In en, this message translates to:
  /// **'Open folder in Explorer'**
  String get openContainingFolder;

  /// Error shown when tapping a pinned item whose remote is no longer configured.
  ///
  /// In en, this message translates to:
  /// **'Cloud \"{remote}\" is no longer connected'**
  String remoteNotConnected(String remote);

  /// Title shown when Android storage permission is needed to list local files.
  ///
  /// In en, this message translates to:
  /// **'All files access required'**
  String get androidStoragePermissionTitle;

  /// Explanation shown when Android storage permission is missing.
  ///
  /// In en, this message translates to:
  /// **'Android hides local files until \"All files access\" is granted for UnifyCloud. Folders remain visible, but files won\'t appear.'**
  String get androidStoragePermissionDesc;

  /// Button label to grant Android all files access.
  ///
  /// In en, this message translates to:
  /// **'Grant Access'**
  String get grantPermission;

  /// Tooltip and menu label to manually refresh the current folder.
  ///
  /// In en, this message translates to:
  /// **'Refresh folder'**
  String get refreshCurrentFolder;

  /// Label for cross-cloud global search mode.
  ///
  /// In en, this message translates to:
  /// **'Global search'**
  String get globalSearch;

  /// Scope toggle label for searching only the current folder.
  ///
  /// In en, this message translates to:
  /// **'Current folder'**
  String get currentFolderScope;

  /// Hint text for the global search input field.
  ///
  /// In en, this message translates to:
  /// **'Search across clouds (e.g. report or *.pdf)...'**
  String get globalSearchHint;

  /// Action tooltip/button to start searching.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchAction;

  /// Button label to cancel an in-progress global search.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopSearch;

  /// Filter chip label representing all connected cloud remotes.
  ///
  /// In en, this message translates to:
  /// **'All clouds'**
  String get allClouds;

  /// Prefix for file type filter chip.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get fileTypeFilter;

  /// File type preset for all files.
  ///
  /// In en, this message translates to:
  /// **'All types'**
  String get fileTypeAll;

  /// File type preset for documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get fileTypeDocuments;

  /// File type preset for images.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get fileTypeImages;

  /// File type preset for videos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get fileTypeVideos;

  /// File type preset for audio files.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get fileTypeAudio;

  /// File type preset for archive files.
  ///
  /// In en, this message translates to:
  /// **'Archives'**
  String get fileTypeArchives;

  /// File type preset option for custom file extensions.
  ///
  /// In en, this message translates to:
  /// **'Custom (.ext)'**
  String get fileTypeCustom;

  /// Dialog title for entering custom file extensions.
  ///
  /// In en, this message translates to:
  /// **'Custom extensions'**
  String get customExtensionsTitle;

  /// Hint text for custom file extensions input.
  ///
  /// In en, this message translates to:
  /// **'e.g. .pdf, .docx, .log'**
  String get customExtensionsHint;

  /// Prefix for file size filter chip.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get sizeFilter;

  /// Size filter preset for any file size.
  ///
  /// In en, this message translates to:
  /// **'Any size'**
  String get sizeAny;

  /// Size filter preset under 1 MB.
  ///
  /// In en, this message translates to:
  /// **'< 1 MB'**
  String get sizeUnder1Mb;

  /// Size filter preset from 1 to 100 MB.
  ///
  /// In en, this message translates to:
  /// **'1–100 MB'**
  String get size1To100Mb;

  /// Size filter preset over 100 MB.
  ///
  /// In en, this message translates to:
  /// **'> 100 MB'**
  String get sizeOver100Mb;

  /// Size filter preset over 1 GB.
  ///
  /// In en, this message translates to:
  /// **'> 1 GB'**
  String get sizeOver1Gb;

  /// Prefix for max folder depth filter chip.
  ///
  /// In en, this message translates to:
  /// **'Depth'**
  String get depthFilter;

  /// Depth filter option for unlimited depth.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get depthUnlimited;

  /// Depth filter option showing max folder depth.
  ///
  /// In en, this message translates to:
  /// **'Max depth {depth}'**
  String depthLevel(int depth);

  /// Filter chip label to include folders in search results.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get includeFoldersChip;

  /// Live search progress message while scanning a specific remote.
  ///
  /// In en, this message translates to:
  /// **'Scanning {remote} • {files} files, {dirs} folders'**
  String scanningProgress(String remote, int files, int dirs);

  /// Live search progress message while scanning clouds.
  ///
  /// In en, this message translates to:
  /// **'Scanning clouds • {files} files, {dirs} folders'**
  String scanningAllProgress(int files, int dirs);

  /// Summary of completed global search results.
  ///
  /// In en, this message translates to:
  /// **'{count} results ({files} files, {dirs} folders scanned)'**
  String searchResultsSummary(int count, int files, int dirs);

  /// Notice shown when search results reached the maximum cap.
  ///
  /// In en, this message translates to:
  /// **'Showing first {count} results. Refine your query or filters to narrow results.'**
  String searchTruncatedNotice(int count);

  /// Title for non-fatal per-remote search warnings.
  ///
  /// In en, this message translates to:
  /// **'Partial warnings ({count})'**
  String searchWarningsTitle(int count);

  /// Initial prompt shown in Global Search before running a search.
  ///
  /// In en, this message translates to:
  /// **'Enter a name, glob pattern (e.g. *.pdf), or select filters to search across all connected clouds.'**
  String get globalSearchEmptyPrompt;

  /// Empty state shown when global search completes with zero matches.
  ///
  /// In en, this message translates to:
  /// **'No files matched your global search.'**
  String get globalSearchNoResults;

  /// Badge shown when global search was stopped by the user.
  ///
  /// In en, this message translates to:
  /// **'Search stopped'**
  String get searchCancelledLabel;

  /// Action label to open a file or folder.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openAction;

  /// Notification channel name for ongoing uploads and downloads.
  ///
  /// In en, this message translates to:
  /// **'Active Transfers'**
  String get notifChannelTransfersName;

  /// Notification channel description for ongoing transfers.
  ///
  /// In en, this message translates to:
  /// **'Persistent progress notifications while uploading or downloading files.'**
  String get notifChannelTransfersDesc;

  /// Notification channel name for finished uploads and downloads.
  ///
  /// In en, this message translates to:
  /// **'Completed Transfers'**
  String get notifChannelResultsName;

  /// Notification channel description for completed transfers.
  ///
  /// In en, this message translates to:
  /// **'Summary alerts when file transfers finish.'**
  String get notifChannelResultsDesc;

  /// Notification channel name for transfer or runtime failures.
  ///
  /// In en, this message translates to:
  /// **'Errors & Bug Reports'**
  String get notifChannelErrorsName;

  /// Notification channel description for errors.
  ///
  /// In en, this message translates to:
  /// **'Alerts for failed transfers and unexpected errors.'**
  String get notifChannelErrorsDesc;

  /// Progress notification title for a single download.
  ///
  /// In en, this message translates to:
  /// **'Downloading {fileName}'**
  String notifDownloadingSingle(String fileName);

  /// Progress notification title for multiple downloads.
  ///
  /// In en, this message translates to:
  /// **'Downloading {count} files'**
  String notifDownloadingMultiple(int count);

  /// Progress notification title for a single upload.
  ///
  /// In en, this message translates to:
  /// **'Uploading {fileName}'**
  String notifUploadingSingle(String fileName);

  /// Progress notification title for multiple uploads.
  ///
  /// In en, this message translates to:
  /// **'Uploading {count} files'**
  String notifUploadingMultiple(int count);

  /// Completion notification title for a single downloaded file.
  ///
  /// In en, this message translates to:
  /// **'Downloaded {fileName}'**
  String notifDownloadCompletedSingle(String fileName);

  /// Completion notification title for multiple downloaded files.
  ///
  /// In en, this message translates to:
  /// **'Downloaded {count} files'**
  String notifDownloadCompletedMultiple(int count);

  /// Completion notification title for a single uploaded file.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {fileName}'**
  String notifUploadCompletedSingle(String fileName);

  /// Completion notification title for multiple uploaded files.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {count} files'**
  String notifUploadCompletedMultiple(int count);

  /// Completion notification title for mixed transfers.
  ///
  /// In en, this message translates to:
  /// **'{count} transfers completed'**
  String notifTransfersCompletedSummary(int count);

  /// Notification title when a transfer fails.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed: {fileName}'**
  String transferFailedNotificationTitle(String fileName);

  /// Notification title for critical uncaught exceptions.
  ///
  /// In en, this message translates to:
  /// **'Unexpected UnifyCloud error'**
  String get criticalErrorNotificationTitle;

  /// Prefix shown inside error notification body prompting user to open a GitLab issue.
  ///
  /// In en, this message translates to:
  /// **'Tap to report on GitLab'**
  String get notifTapToReportIssue;

  /// Short button label to report an error on GitLab.
  ///
  /// In en, this message translates to:
  /// **'Report Issue'**
  String get reportIssue;

  /// Title of the bug report preview dialog.
  ///
  /// In en, this message translates to:
  /// **'Report Issue on GitLab'**
  String get reportIssueTitle;

  /// Privacy explanation inside the GitLab bug report preview dialog.
  ///
  /// In en, this message translates to:
  /// **'Review the redacted diagnostics below before opening GitLab. Tokens, passwords, and salts are stripped automatically.'**
  String get reportIssuePrivacyNote;

  /// Primary action button opening GitLab new issue page.
  ///
  /// In en, this message translates to:
  /// **'Open GitLab Issue'**
  String get openGitLabIssue;

  /// Settings section title for notification preferences.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsTitle;

  /// Settings switch title for upload/download notifications.
  ///
  /// In en, this message translates to:
  /// **'Transfer notifications'**
  String get transferNotificationsTitle;

  /// Settings switch subtitle for upload/download notifications.
  ///
  /// In en, this message translates to:
  /// **'Show completion summaries for uploads and downloads'**
  String get transferNotificationsSubtitle;

  /// Settings switch title for critical error notifications.
  ///
  /// In en, this message translates to:
  /// **'Error & bug report alerts'**
  String get errorNotificationsTitle;

  /// Settings switch subtitle for error notifications.
  ///
  /// In en, this message translates to:
  /// **'Notify on transfer failures and unexpected crashes with GitLab reporting'**
  String get errorNotificationsSubtitle;

  /// Settings switch title for folder sync progress and completion notifications.
  ///
  /// In en, this message translates to:
  /// **'Sync & backup notifications'**
  String get syncNotificationsTitle;

  /// Settings switch subtitle for sync notifications.
  ///
  /// In en, this message translates to:
  /// **'Show ongoing progress and summaries for manual and scheduled syncs'**
  String get syncNotificationsSubtitle;

  /// Notification channel name for folder synchronization tasks.
  ///
  /// In en, this message translates to:
  /// **'Sync & Backup'**
  String get notifChannelSyncName;

  /// Notification channel description for folder synchronization tasks.
  ///
  /// In en, this message translates to:
  /// **'Shows ongoing progress and results for scheduled and manual sync rules'**
  String get notifChannelSyncDesc;

  /// Progress notification title when a sync rule is running.
  ///
  /// In en, this message translates to:
  /// **'Syncing: {ruleName}'**
  String notifSyncInProgressTitle(String ruleName);

  /// Completion notification title when a sync rule finishes cleanly.
  ///
  /// In en, this message translates to:
  /// **'Sync completed: {ruleName}'**
  String notifSyncCompletedTitle(String ruleName);

  /// Notification title when a sync rule fails.
  ///
  /// In en, this message translates to:
  /// **'Sync failed: {ruleName}'**
  String notifSyncFailedTitle(String ruleName);

  /// Notification title when a cloud remote OAuth session expires or fails authentication.
  ///
  /// In en, this message translates to:
  /// **'Sign-in expired: {remoteName}'**
  String notifAuthExpiredTitle(String remoteName);

  /// Notification body shown when a cloud account needs re-authentication.
  ///
  /// In en, this message translates to:
  /// **'Cloud session expired or access was revoked. Tap to review connected clouds.'**
  String get notifAuthExpiredBody;

  /// Error notification title when multi-file deletion fails unexpectedly.
  ///
  /// In en, this message translates to:
  /// **'Batch delete failed'**
  String get explorerBatchDeleteErrorTitle;

  /// Error notification title when renaming a cloud item fails unexpectedly.
  ///
  /// In en, this message translates to:
  /// **'Rename failed'**
  String get explorerRenameErrorTitle;

  /// Error notification title when the rclone engine or config storage fails during launch.
  ///
  /// In en, this message translates to:
  /// **'Startup backend error'**
  String get startupErrorNotificationTitle;

  /// Section title on Home for mounted device storage volumes.
  ///
  /// In en, this message translates to:
  /// **'Device Disks'**
  String get deviceDisksTitle;

  /// Section header showing count of mounted device disks.
  ///
  /// In en, this message translates to:
  /// **'Device Disks ({count})'**
  String deviceDisksCount(int count);

  /// Empty state text when no local/external disks are detected.
  ///
  /// In en, this message translates to:
  /// **'No mounted device disks detected'**
  String get noDeviceDisksDetected;

  /// Tooltip for refreshing mounted device disks.
  ///
  /// In en, this message translates to:
  /// **'Refresh device disks'**
  String get refreshDisksTooltip;

  /// Badge label for internal storage disk.
  ///
  /// In en, this message translates to:
  /// **'Internal'**
  String get mountKindInternal;

  /// Badge label for USB removable drive.
  ///
  /// In en, this message translates to:
  /// **'USB'**
  String get mountKindUsb;

  /// Badge label for SD card storage.
  ///
  /// In en, this message translates to:
  /// **'SD Card'**
  String get mountKindSdCard;

  /// Badge label for solid-state drive.
  ///
  /// In en, this message translates to:
  /// **'SSD'**
  String get mountKindSsd;

  /// Badge label for hard disk drive.
  ///
  /// In en, this message translates to:
  /// **'HDD'**
  String get mountKindHdd;

  /// Badge label for generic external storage volume.
  ///
  /// In en, this message translates to:
  /// **'External'**
  String get mountKindExternal;

  /// Text field label for choosing a local mount or folder root in AddCloudScreen.
  ///
  /// In en, this message translates to:
  /// **'Mount / Folder Path'**
  String get localMountRootLabel;

  /// Helper label above mount quick-select chips in AddCloudScreen.
  ///
  /// In en, this message translates to:
  /// **'Choose detected mount or custom folder'**
  String get chooseMountOrFolder;

  /// Section header inside Explorer disk chooser for cloud remotes.
  ///
  /// In en, this message translates to:
  /// **'Cloud Accounts'**
  String get cloudAccountsSection;

  /// Section header inside Explorer disk chooser for mounted device disks.
  ///
  /// In en, this message translates to:
  /// **'Device Disks'**
  String get deviceDisksSection;

  /// Settings switch title for showing non-editable, read-only, and system partitions.
  ///
  /// In en, this message translates to:
  /// **'Show read-only & system disks'**
  String get showAllDeviceMountsTitle;

  /// Settings switch subtitle for showing read-only and system mounts.
  ///
  /// In en, this message translates to:
  /// **'Include non-editable, read-only, and system partitions in Device Disks'**
  String get showAllDeviceMountsSubtitle;

  /// Badge shown on mounted disks that are read-only or non-editable.
  ///
  /// In en, this message translates to:
  /// **'Read-only'**
  String get readOnlyBadge;

  /// Dialog title for choosing one or more cloud accounts or device disks to search.
  ///
  /// In en, this message translates to:
  /// **'Select drives to search'**
  String get selectDrivesToSearchTitle;

  /// Label representing all connected cloud accounts and device disks in Global Search.
  ///
  /// In en, this message translates to:
  /// **'All drives'**
  String get allDrives;

  /// Chip label showing number of selected drives in Global Search.
  ///
  /// In en, this message translates to:
  /// **'{count} drives'**
  String selectedDrivesCount(int count);

  /// Primary confirm button label for applying filter selections.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// Error shown when an in-progress sync rule is recovered after app termination.
  ///
  /// In en, this message translates to:
  /// **'Sync was interrupted when the app closed. Tap Sync now to resume.'**
  String get syncInterruptedByRestart;

  /// Error shown when polling an active sync job fails repeatedly.
  ///
  /// In en, this message translates to:
  /// **'Lost connection to the background sync job.'**
  String get syncProgressLost;

  /// Error shown when a sync rule targets a removable/device disk that is currently unavailable.
  ///
  /// In en, this message translates to:
  /// **'Destination disk is not connected or mounted.'**
  String get syncDestinationDiskNotConnected;

  /// Error shown when a sync rule targets a read-only device disk.
  ///
  /// In en, this message translates to:
  /// **'Destination disk is read-only and cannot be used for backup.'**
  String get syncDestinationDiskReadOnly;

  /// Fallback label when a device disk destination is currently unplugged.
  ///
  /// In en, this message translates to:
  /// **'Disconnected disk'**
  String get syncDeviceDiskOffline;

  /// File count progress label shown on active sync rules.
  ///
  /// In en, this message translates to:
  /// **'{done}/{total} files'**
  String syncFilesProgress(int done, int total);

  /// Status label shown while an active sync rule is enumerating files.
  ///
  /// In en, this message translates to:
  /// **'Scanning files...'**
  String get syncScanningFiles;

  /// Section title for choosing sync direction.
  ///
  /// In en, this message translates to:
  /// **'Sync Direction'**
  String get syncDirection;

  /// Sync direction from local folder to remote/external disk.
  ///
  /// In en, this message translates to:
  /// **'Local → Remote'**
  String get syncDirLocalToRemote;

  /// Reverse sync direction from remote/external disk to local folder.
  ///
  /// In en, this message translates to:
  /// **'Remote → Local'**
  String get syncDirRemoteToLocal;

  /// Bidirectional mirror sync keeping both folders identical.
  ///
  /// In en, this message translates to:
  /// **'Two-Way Mirror'**
  String get syncDirBidirectional;

  /// Description for local to remote sync direction.
  ///
  /// In en, this message translates to:
  /// **'Copy or mirror changes from this device to the cloud or external disk.'**
  String get syncDirLocalToRemoteDesc;

  /// Description for remote to local reverse sync direction.
  ///
  /// In en, this message translates to:
  /// **'Download or mirror changes from the cloud or disk so your local folder matches it.'**
  String get syncDirRemoteToLocalDesc;

  /// Description for two-way bidirectional mirror sync.
  ///
  /// In en, this message translates to:
  /// **'Keep both folders truly mirrored: edits, new files, and deletions sync both ways across devices.'**
  String get syncDirBidirectionalDesc;

  /// Mode label for bidirectional mirror sync.
  ///
  /// In en, this message translates to:
  /// **'Two-Way Mirror'**
  String get syncModeBisync;

  /// Description for bidirectional mirror sync mode.
  ///
  /// In en, this message translates to:
  /// **'Edits and deletions sync in both directions. If the same file changes on both sides, the newer version is kept and the older copy is saved as a conflict file.'**
  String get syncModeBisyncDesc;

  /// Description for copy mode when syncing remote to local.
  ///
  /// In en, this message translates to:
  /// **'Downloads new and modified files from the remote without deleting existing local files.'**
  String get syncModeCopyReverseDesc;

  /// Description for mirror sync mode when syncing remote to local.
  ///
  /// In en, this message translates to:
  /// **'Makes the local folder identical to the remote folder (files removed on remote are deleted locally).'**
  String get syncModeSyncReverseDesc;

  /// Field label for the local folder in a sync rule.
  ///
  /// In en, this message translates to:
  /// **'Local Folder'**
  String get localFolderLabel;

  /// Dropdown label for selecting a cloud account or device disk.
  ///
  /// In en, this message translates to:
  /// **'Cloud / Device Disk'**
  String get remoteLocationLabel;

  /// Field label for the remote folder path.
  ///
  /// In en, this message translates to:
  /// **'Remote Folder Path'**
  String get remoteFolderPathLabel;

  /// Hint text for remote folder path when mirroring from remote to local.
  ///
  /// In en, this message translates to:
  /// **'e.g. Documents (leave empty for root)'**
  String get remoteFolderPathHintReverse;

  /// Informational banner shown when Two-Way Mirror is selected.
  ///
  /// In en, this message translates to:
  /// **'First run merges both folders safely without deleting files. Subsequent runs mirror edits and deletions in both directions.'**
  String get bidirectionalConflictHint;

  /// Sync frequency option to trigger once per day at a user-selected clock time.
  ///
  /// In en, this message translates to:
  /// **'Daily at a set time'**
  String get freqDailyAt;

  /// Badge showing a daily scheduled sync rule and its configured time of day.
  ///
  /// In en, this message translates to:
  /// **'Daily at {time}'**
  String freqDailyAtTime(String time);

  /// Label for the time-of-day picker when dailyAt frequency is chosen.
  ///
  /// In en, this message translates to:
  /// **'Scheduled time of day'**
  String get syncScheduledTimeLabel;

  /// Subtitle under the scheduled time picker tile.
  ///
  /// In en, this message translates to:
  /// **'Tap to choose when the rule runs each day'**
  String get syncScheduledTimeHint;

  /// Desktop tray status showing active sync jobs with progress details.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Syncing ({detail})} other{Syncing {count} rules ({detail})}}'**
  String trayStatusSyncing(int count, String detail);

  /// Desktop tray status showing active sync jobs when speed/progress detail is not yet available.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Syncing in progress} other{Syncing {count} rules}}'**
  String trayStatusSyncingSimple(int count);

  /// Settings row title controlling background speculative subfolder prefetching.
  ///
  /// In en, this message translates to:
  /// **'Preload subfolders'**
  String get navigationPrefetchTitle;

  /// Option disabling background subfolder prefetching.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get prefetchModeOff;

  /// Default balanced background subfolder prefetching mode.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get prefetchModeBalanced;

  /// Aggressive background subfolder prefetching mode with deeper lookahead.
  ///
  /// In en, this message translates to:
  /// **'Aggressive'**
  String get prefetchModeAggressive;

  /// Description shown when subfolder preloading is off.
  ///
  /// In en, this message translates to:
  /// **'Load folders only when opened (visited folders stay cached in RAM).'**
  String get prefetchModeOffDesc;

  /// Description shown when subfolder preloading is balanced.
  ///
  /// In en, this message translates to:
  /// **'Preloads visible subfolders and hovered folders in RAM for instant navigation.'**
  String get prefetchModeBalancedDesc;

  /// Description shown when subfolder preloading is aggressive.
  ///
  /// In en, this message translates to:
  /// **'Preloads more subfolders and nested levels ahead of time for the fastest browsing.'**
  String get prefetchModeAggressiveDesc;

  /// Settings section title for configuring file preview cache cleanup.
  ///
  /// In en, this message translates to:
  /// **'Preview Cache Policy'**
  String get previewCacheTitle;

  /// Explanation of preview cache cleanup and encrypted vault isolation.
  ///
  /// In en, this message translates to:
  /// **'Choose how downloaded file previews are cleaned up. Encrypted vault previews are always isolated and wiped on lock or exit.'**
  String get previewCacheSubtitle;

  /// Segmented button option to evict cached previews after a time duration.
  ///
  /// In en, this message translates to:
  /// **'Time period'**
  String get previewCacheTriggerTime;

  /// Segmented button option to evict cached previews once a disk size limit is reached.
  ///
  /// In en, this message translates to:
  /// **'Cache size'**
  String get previewCacheTriggerSize;

  /// Row label for selecting the preview cache retention duration.
  ///
  /// In en, this message translates to:
  /// **'Keep previews for'**
  String get previewCacheMaxAgeTitle;

  /// Row subtitle for time-based preview cache eviction.
  ///
  /// In en, this message translates to:
  /// **'Delete cached previews older than the chosen duration'**
  String get previewCacheMaxAgeSubtitle;

  /// Row label for selecting the maximum preview cache size.
  ///
  /// In en, this message translates to:
  /// **'Maximum cache size'**
  String get previewCacheMaxSizeTitle;

  /// Row subtitle for size-based preview cache eviction.
  ///
  /// In en, this message translates to:
  /// **'Remove oldest previews once the cache exceeds this limit'**
  String get previewCacheMaxSizeSubtitle;

  /// Dropdown option to enter a custom numeric preview cache limit.
  ///
  /// In en, this message translates to:
  /// **'Custom...'**
  String get previewCacheCustomOption;

  /// Dialog title for entering a custom preview cache retention duration in hours.
  ///
  /// In en, this message translates to:
  /// **'Custom preview retention'**
  String get previewCacheCustomAgeDialogTitle;

  /// Input field label/hint for custom preview retention in hours.
  ///
  /// In en, this message translates to:
  /// **'Hours (1–720)'**
  String get previewCacheCustomAgeHint;

  /// Validation error for custom preview retention duration.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number between 1 and 720 hours.'**
  String get previewCacheCustomAgeError;

  /// Dialog title for entering a custom preview cache size limit in MB.
  ///
  /// In en, this message translates to:
  /// **'Custom cache size limit'**
  String get previewCacheCustomSizeDialogTitle;

  /// Input field label/hint for custom preview cache size in megabytes.
  ///
  /// In en, this message translates to:
  /// **'Megabytes (25–10240)'**
  String get previewCacheCustomSizeHint;

  /// Validation error for custom preview cache size limit.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number between 25 and 10240 MB.'**
  String get previewCacheCustomSizeError;

  /// Button label to immediately clear the downloaded preview cache.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get previewCacheClearButton;

  /// Snackbar confirmation after clearing the preview cache.
  ///
  /// In en, this message translates to:
  /// **'Preview cache cleared'**
  String get previewCacheClearedFeedback;

  /// Formatted hour duration for preview cache retention.
  ///
  /// In en, this message translates to:
  /// **'{hours, plural, =1{1 hour} other{{hours} hours}}'**
  String previewCacheHoursValue(int hours);

  /// Formatted day duration for preview cache retention.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}'**
  String previewCacheDaysValue(int days);

  /// Formatted megabyte size limit for preview cache.
  ///
  /// In en, this message translates to:
  /// **'{mb} MB'**
  String previewCacheMbValue(int mb);

  /// Formatted gigabyte size limit for preview cache.
  ///
  /// In en, this message translates to:
  /// **'{gb} GB'**
  String previewCacheGbValue(String gb);

  /// Snackbar error shown when enabling or disabling desktop autostart fails or is denied by the OS portal.
  ///
  /// In en, this message translates to:
  /// **'Could not update launch-at-startup setting. Check desktop background permissions and try again.'**
  String get autostartUpdateFailed;

  /// Category title for storage, download folder, prefetch, and preview cache settings.
  ///
  /// In en, this message translates to:
  /// **'Storage, Downloads & Cache'**
  String get settingsStorageAndCache;

  /// Category subtitle for Storage, Downloads & Cache settings.
  ///
  /// In en, this message translates to:
  /// **'Download folder, subfolder preloading, and preview cache'**
  String get settingsStorageAndCacheSubtitle;

  /// Category subtitle for Files & Exploration settings.
  ///
  /// In en, this message translates to:
  /// **'Hidden files, mounts, dual-pane, shortcuts, and gestures'**
  String get settingsFilesCategorySubtitle;

  /// Category subtitle for Notifications settings.
  ///
  /// In en, this message translates to:
  /// **'Transfer, sync, and error alert preferences'**
  String get settingsNotificationsCategorySubtitle;

  /// Category subtitle for Security & Encryption settings.
  ///
  /// In en, this message translates to:
  /// **'App Lock, PIN, biometrics, and cloud credentials'**
  String get settingsSecurityCategorySubtitle;

  /// Category subtitle for About UnifyCloud settings.
  ///
  /// In en, this message translates to:
  /// **'Version, license, wiki, website, and support'**
  String get settingsAboutCategorySubtitle;

  /// Placeholder hint text in the Settings search bar.
  ///
  /// In en, this message translates to:
  /// **'Search settings...'**
  String get settingsSearchHint;

  /// Empty state label when a Settings search query yields no matches.
  ///
  /// In en, this message translates to:
  /// **'No settings match your search'**
  String get settingsSearchEmpty;

  /// Sub-card header for Theme mode and color preset inside the Appearance settings section.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsThemeCardTitle;

  /// Sub-card header for download path and subfolder preloading inside the Storage settings section.
  ///
  /// In en, this message translates to:
  /// **'Downloads & Performance'**
  String get settingsStorageDownloadsCardTitle;

  /// Sub-card header for cloud account sync and credential wipe actions inside the Security settings section.
  ///
  /// In en, this message translates to:
  /// **'Cloud Accounts & Credentials'**
  String get settingsSecurityAccountsCardTitle;

  /// Settings row title controlling visual file thumbnails (miniatures) for photos, PDFs, and media.
  ///
  /// In en, this message translates to:
  /// **'File thumbnails'**
  String get fileThumbnailsTitle;

  /// Option disabling all file thumbnails.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get thumbnailModeOff;

  /// Option enabling thumbnails on Wi-Fi and local storage while pausing remote fetches on mobile data.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi & local only'**
  String get thumbnailModeWifiAndLocal;

  /// Option enabling lightweight file thumbnails on all networks including mobile data.
  ///
  /// In en, this message translates to:
  /// **'Always'**
  String get thumbnailModeAlways;

  /// Subtitle when file thumbnails are disabled.
  ///
  /// In en, this message translates to:
  /// **'Shows file icons only. Saves mobile data and battery.'**
  String get thumbnailModeOffDesc;

  /// Subtitle when file thumbnails are enabled for Wi-Fi and local files only.
  ///
  /// In en, this message translates to:
  /// **'Loads lightweight previews (~15–30 KB) for photos, PDFs, and media without full downloads. Paused on mobile data.'**
  String get thumbnailModeWifiAndLocalDesc;

  /// Subtitle when file thumbnails are always enabled.
  ///
  /// In en, this message translates to:
  /// **'Loads lightweight previews (~15–30 KB) for photos, PDFs, and media on all connections, including mobile data.'**
  String get thumbnailModeAlwaysDesc;

  /// Label for per-cloud Shared with me virtual source and Home card button.
  ///
  /// In en, this message translates to:
  /// **'Shared with me'**
  String get sharedWithMe;

  /// Section heading for Shared with me entries in dropdowns and Global Search scope picker.
  ///
  /// In en, this message translates to:
  /// **'Shared with me'**
  String get sharedWithMeSection;

  /// Display title for a cloud account's Shared with me source.
  ///
  /// In en, this message translates to:
  /// **'{remote} · Shared'**
  String sharedRemoteTitle(String remote);

  /// Metadata label indicating who shared a file or folder.
  ///
  /// In en, this message translates to:
  /// **'Shared by {owner}'**
  String sharedByUser(String owner);

  /// Read-only permission badge for a shared item.
  ///
  /// In en, this message translates to:
  /// **'Viewer'**
  String get sharedViewerBadge;

  /// Write permission badge for a shared item.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get sharedEditorBadge;

  /// Empty state shown when a Shared with me folder has no items.
  ///
  /// In en, this message translates to:
  /// **'No files or folders shared with you here'**
  String get sharedEmptyFolder;

  /// Action to copy a shared file into one of the user's own connected clouds.
  ///
  /// In en, this message translates to:
  /// **'Copy to My Cloud'**
  String get copyToMyCloud;

  /// Dropdown label for choosing the destination cloud when copying a shared file.
  ///
  /// In en, this message translates to:
  /// **'Destination Cloud'**
  String get copyToMyCloudDestinationLabel;

  /// Hint text for the optional destination subfolder path when copying a shared file.
  ///
  /// In en, this message translates to:
  /// **'Optional subfolder (leave empty for root)'**
  String get copyToMyCloudFolderHint;

  /// Feedback snackbar when copying a shared file to a user's own cloud starts.
  ///
  /// In en, this message translates to:
  /// **'Copying \"{item}\" to {remote}'**
  String copyToMyCloudStarted(String item, String remote);

  /// Action to open a Google Workspace or Microsoft Office document in its native web app.
  ///
  /// In en, this message translates to:
  /// **'Open in web app'**
  String get openInWebApp;

  /// Action to open a shared item's web URL in the default browser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get openInBrowser;

  /// Override action to download/export a cloud document and open it in a local app.
  ///
  /// In en, this message translates to:
  /// **'Download & open locally'**
  String get downloadAndOpenLocally;

  /// Settings switch title controlling whether Google Workspace and Microsoft Office files open in their native web apps by default.
  ///
  /// In en, this message translates to:
  /// **'Open in native web apps'**
  String get openInNativeWebAppsTitle;

  /// Settings switch description explaining native web app opening behavior.
  ///
  /// In en, this message translates to:
  /// **'Open Google Docs, Sheets, Slides, and Microsoft Office files directly in Google Workspace or Microsoft 365 web apps across your clouds and Shared with me. Turn off to download or export locally.'**
  String get openInNativeWebAppsDesc;

  /// Fallback message when a link-only shared item cannot be downloaded directly.
  ///
  /// In en, this message translates to:
  /// **'Direct download is not available for this shared item. Opening in browser instead.'**
  String get sharedDownloadNotSupported;

  /// Shown when trying to copy a shared file to a cloud but no writable destination cloud is configured.
  ///
  /// In en, this message translates to:
  /// **'Connect a cloud account first to copy shared files.'**
  String get noDestinationCloudAvailable;

  /// Settings tile title for configuring which categories and individual drives are searched by default in Global Search.
  ///
  /// In en, this message translates to:
  /// **'Default global search scope'**
  String get defaultSearchScopeTitle;

  /// Subtitle/description explaining default global search scope configuration.
  ///
  /// In en, this message translates to:
  /// **'Choose which categories and individual drives are searched by default'**
  String get defaultSearchScopeDesc;

  /// Short summary label for connected cloud accounts category in default global search scope.
  ///
  /// In en, this message translates to:
  /// **'Clouds'**
  String get defaultSearchScopeCategoryClouds;

  /// Short summary label for Shared with me category in default global search scope.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get defaultSearchScopeCategoryShared;

  /// Short summary label for local device disks category in default global search scope.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get defaultSearchScopeCategoryLocal;

  /// Summary shown when no categories or drives are included in default global search scope.
  ///
  /// In en, this message translates to:
  /// **'None selected'**
  String get defaultSearchScopeNone;

  /// Suffix indicating how many individual per-drive overrides are set in default global search scope.
  ///
  /// In en, this message translates to:
  /// **'{count} custom'**
  String defaultSearchScopeCustomOverrides(int count);

  /// Label for the default scope option in Global Search drive picker.
  ///
  /// In en, this message translates to:
  /// **'Default scope'**
  String get defaultSearchScopeDefaultOption;

  /// Tooltip/button label to open default global search scope preferences.
  ///
  /// In en, this message translates to:
  /// **'Configure default scope'**
  String get configureDefaultSearchScope;

  /// Live progress banner shown when Global Search is scanning multiple drives concurrently.
  ///
  /// In en, this message translates to:
  /// **'Scanning {count} drives in parallel… ({files} files, {dirs} folders)'**
  String scanningMultipleDrivesProgress(int count, int files, int dirs);

  /// Tooltip and dialog title for opening a cloud link (Google Drive, OneDrive, Dropbox, Nextcloud) in UnifyCloud.
  ///
  /// In en, this message translates to:
  /// **'Open cloud link'**
  String get openCloudLink;

  /// Helper description inside the Open Cloud Link dialog.
  ///
  /// In en, this message translates to:
  /// **'Paste a Google Drive, OneDrive / SharePoint, Dropbox, or Nextcloud link to open it directly in UnifyCloud.'**
  String get openCloudLinkSubtitle;

  /// Placeholder text inside the Open Cloud Link URL input field.
  ///
  /// In en, this message translates to:
  /// **'https://drive.google.com/... or https://1drv.ms/...'**
  String get openCloudLinkHint;

  /// Tooltip/label for pasting a URL from the system clipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get pasteFromClipboard;

  /// Dropdown label for choosing which connected cloud account to resolve a link with.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get cloudLinkAccountLabel;

  /// Default dropdown option that tries matching connected accounts automatically.
  ///
  /// In en, this message translates to:
  /// **'Auto-detect'**
  String get cloudLinkAutoDetectAccount;

  /// Progress text shown while resolving a pasted or deep-linked cloud URL.
  ///
  /// In en, this message translates to:
  /// **'Resolving link…'**
  String get resolvingCloudLink;

  /// Validation error when pasted text does not contain a valid HTTP/HTTPS URL.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid http:// or https:// cloud link.'**
  String get cloudLinkInvalidUrl;

  /// Error shown when a pasted URL does not belong to any supported cloud provider.
  ///
  /// In en, this message translates to:
  /// **'This link is not from a supported cloud provider (Google Drive, OneDrive / SharePoint, Dropbox, or a connected Nextcloud server).'**
  String get cloudLinkUnsupportedUrl;

  /// Error shown when no account of the detected cloud provider is connected.
  ///
  /// In en, this message translates to:
  /// **'Connect a {provider} account to open this link in UnifyCloud, or open it in your browser.'**
  String cloudLinkNoAccount(String provider);

  /// Error shown when the cloud provider returns 401/403 for the link.
  ///
  /// In en, this message translates to:
  /// **'Your connected account doesn\'t have permission to access this link. Try another account or open it in your browser.'**
  String get cloudLinkAccessDenied;

  /// Error shown when the cloud provider returns 404 for the link.
  ///
  /// In en, this message translates to:
  /// **'This file or folder could not be found, or access is restricted.'**
  String get cloudLinkNotFound;

  /// Action button to launch AddCloudScreen when a link's provider is not connected yet.
  ///
  /// In en, this message translates to:
  /// **'Connect cloud'**
  String get connectCloudAction;

  /// Primary action button in the resolved cloud link sheet to download/export and open a file with the local system viewer.
  ///
  /// In en, this message translates to:
  /// **'Open locally'**
  String get openLocallyAction;

  /// Settings toggle title controlling whether tapping photos opens the built-in QuickPeek viewer.
  ///
  /// In en, this message translates to:
  /// **'Built-in photo QuickPeek'**
  String get photoQuickPeekTitle;

  /// Settings toggle description for built-in photo QuickPeek.
  ///
  /// In en, this message translates to:
  /// **'Open photos in an instant full-screen viewer inside UnifyCloud with swipe navigation, pinch-to-zoom, and quick actions. Turn off to open photos directly with external apps.'**
  String get photoQuickPeekDesc;

  /// Settings dropdown title for Photo QuickPeek image resolution strategy.
  ///
  /// In en, this message translates to:
  /// **'QuickPeek image quality'**
  String get quickPeekQualityTitle;

  /// Settings dropdown subtitle for Photo QuickPeek image resolution strategy.
  ///
  /// In en, this message translates to:
  /// **'Choose whether QuickPeek loads full-resolution originals right away or fast HD previews on supported clouds.'**
  String get quickPeekQualityDesc;

  /// QuickPeek quality option to load full-resolution originals immediately.
  ///
  /// In en, this message translates to:
  /// **'Full original'**
  String get quickPeekQualityOriginal;

  /// QuickPeek quality option to load screen-sized server HD previews first.
  ///
  /// In en, this message translates to:
  /// **'Fast HD preview (Data Saver)'**
  String get quickPeekQualityHdPreview;

  /// Button label to preview a photo inside the built-in QuickPeek viewer.
  ///
  /// In en, this message translates to:
  /// **'QuickPeek'**
  String get quickPeekAction;

  /// Short pill badge indicating the photo is currently showing an HD preview and can be upgraded to full resolution.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get quickPeekPreviewBadge;

  /// Short badge indicating the photo is showing the full-resolution original.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get quickPeekOriginalBadge;

  /// Action to upgrade an HD preview to the full-resolution original file.
  ///
  /// In en, this message translates to:
  /// **'Load full resolution'**
  String get quickPeekLoadOriginal;

  /// Status text shown while upgrading an HD preview to the full original.
  ///
  /// In en, this message translates to:
  /// **'Loading full resolution…'**
  String get quickPeekLoadingOriginal;

  /// Tooltip for rotating the viewed photo 90 degrees clockwise.
  ///
  /// In en, this message translates to:
  /// **'Rotate 90°'**
  String get quickPeekRotateTooltip;

  /// Title of the Photo Info bottom sheet inside QuickPeek.
  ///
  /// In en, this message translates to:
  /// **'Photo details'**
  String get quickPeekInfoTitle;

  /// Metadata row label for decoded pixel dimensions.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get quickPeekResolutionLabel;

  /// Metadata row label for the cloud account or local disk source.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get quickPeekSourceLabel;

  /// Metadata row label for the photo file path.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get quickPeekPathLabel;

  /// Metadata row label for file size.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get quickPeekSizeLabel;

  /// Metadata row label for modified or shared timestamp.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get quickPeekModifiedLabel;

  /// Metadata row label for owner of a shared photo.
  ///
  /// In en, this message translates to:
  /// **'Shared by'**
  String get quickPeekSharedByLabel;

  /// Metadata row label for MIME type or image format.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get quickPeekMimeTypeLabel;

  /// Metadata row label indicating whether HD preview or full original is loaded.
  ///
  /// In en, this message translates to:
  /// **'Loaded quality'**
  String get quickPeekQualityLabel;

  /// Snackbar confirmation after copying a photo's path.
  ///
  /// In en, this message translates to:
  /// **'Path copied to clipboard'**
  String get quickPeekPathCopied;

  /// Tooltip/action to copy the photo's full path.
  ///
  /// In en, this message translates to:
  /// **'Copy path'**
  String get quickPeekCopyPath;

  /// Title shown in QuickPeek when an image format cannot be decoded in-app.
  ///
  /// In en, this message translates to:
  /// **'Preview not available for this format'**
  String get quickPeekUnsupportedTitle;

  /// Description shown in QuickPeek when an image format cannot be decoded in-app.
  ///
  /// In en, this message translates to:
  /// **'Open the photo in an external app or download it to view it on your device.'**
  String get quickPeekUnsupportedDesc;

  /// Title shown in QuickPeek when fetching a photo fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load photo'**
  String get quickPeekLoadError;

  /// Menu action to jump to the folder containing a photo opened from Global Search.
  ///
  /// In en, this message translates to:
  /// **'Open containing folder'**
  String get quickPeekOpenContainingFolder;

  /// Menu action to place the current photo on the Explorer clipboard for pasting elsewhere.
  ///
  /// In en, this message translates to:
  /// **'Copy to clipboard'**
  String get quickPeekCopyToClipboard;

  /// Tooltip for desktop previous photo navigation arrow.
  ///
  /// In en, this message translates to:
  /// **'Previous photo'**
  String get quickPeekPreviousTooltip;

  /// Tooltip for desktop next photo navigation arrow.
  ///
  /// In en, this message translates to:
  /// **'Next photo'**
  String get quickPeekNextTooltip;

  /// Short badge indicating the photo belongs to an encrypted Crypt E2E vault.
  ///
  /// In en, this message translates to:
  /// **'E2E Vault'**
  String get quickPeekVaultBadge;

  /// Dropdown option to open eligible docs in native web apps only on cloud accounts and Shared with me.
  ///
  /// In en, this message translates to:
  /// **'Only cloud'**
  String get nativeWebAppModeCloudOnly;

  /// Subtitle explaining the Only cloud native web app mode.
  ///
  /// In en, this message translates to:
  /// **'Open Google Docs, Sheets, Slides, and Microsoft Office files in native web apps on connected clouds and Shared with me; local files open with local apps.'**
  String get nativeWebAppModeCloudOnlyDesc;

  /// Dropdown option to open eligible docs in native web apps both on clouds and for local/downloaded cloud shortcuts and synced/downloaded docs.
  ///
  /// In en, this message translates to:
  /// **'Cloud and local'**
  String get nativeWebAppModeCloudAndLocal;

  /// Subtitle explaining the Cloud and local native web app mode.
  ///
  /// In en, this message translates to:
  /// **'Open Google Docs, Sheets, Slides, and Microsoft Office files in native web apps on connected clouds, Shared with me, and for downloaded/synced local files (.gdoc, .gsheet, .gslides, etc.).'**
  String get nativeWebAppModeCloudAndLocalDesc;

  /// Dropdown option to disable automatic native web app opening and always use local apps.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get nativeWebAppModeOff;

  /// Subtitle explaining the Off native web app mode.
  ///
  /// In en, this message translates to:
  /// **'Always download, export, and open documents with local system apps.'**
  String get nativeWebAppModeOffDesc;

  /// Title for the interactive Quick Guide tutorial and Settings replay entry.
  ///
  /// In en, this message translates to:
  /// **'Quick Setup & Guide'**
  String get quickGuideTitle;

  /// Subtitle for the Quick Guide replay tile in Settings -> About.
  ///
  /// In en, this message translates to:
  /// **'Replay the interactive setup wizard and feature overview'**
  String get quickGuideSettingsSubtitle;

  /// Button label to skip the Quick Guide modal.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get quickGuideSkip;

  /// Button label to go to the previous Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get quickGuideBack;

  /// Button label to go to the next Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get quickGuideNext;

  /// Button label to finish the Quick Guide modal.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get quickGuideDone;

  /// Primary CTA on the final Quick Guide page to open Add Cloud.
  ///
  /// In en, this message translates to:
  /// **'Connect a Cloud'**
  String get quickGuideConnectCloud;

  /// Short header step label for Quick Guide page 1.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get quickGuideStepWelcome;

  /// Title of Quick Guide page 1.
  ///
  /// In en, this message translates to:
  /// **'Welcome to UnifyCloud'**
  String get quickGuidePage1Title;

  /// Friendly plain-language introduction on Quick Guide page 1.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud brings all your cloud drives and local disks together in one simple, private app. Pick your preferred language below to get started.'**
  String get quickGuidePage1Body;

  /// Page 1 overview card 1 title explaining unified cloud and local browsing.
  ///
  /// In en, this message translates to:
  /// **'All your files in one place'**
  String get quickGuideIntroUnifiedTitle;

  /// Page 1 overview card 1 plain-language description.
  ///
  /// In en, this message translates to:
  /// **'Connect Google Drive, OneDrive, Dropbox, SFTP, WebDAV, and your local disks to browse, move, or search files everywhere at once.'**
  String get quickGuideIntroUnifiedDesc;

  /// Page 1 overview card 2 title explaining backup and sync.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup & sync'**
  String get quickGuideIntroSyncTitle;

  /// Page 1 overview card 2 plain-language description.
  ///
  /// In en, this message translates to:
  /// **'Keep folders on your device and in the cloud up to date automatically, or run safe one-way backups on your schedule.'**
  String get quickGuideIntroSyncDesc;

  /// Page 1 overview card 3 title explaining QuickPeek, App Lock, and encrypted vaults.
  ///
  /// In en, this message translates to:
  /// **'Built-in previews & privacy'**
  String get quickGuideIntroPrivacyTitle;

  /// Page 1 overview card 3 plain-language description.
  ///
  /// In en, this message translates to:
  /// **'View photos and videos right inside the app, lock access with a PIN, and create encrypted vaults for your most private files.'**
  String get quickGuideIntroPrivacyDesc;

  /// Body copy of the Files & Exploration Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Customize how you browse clouds and local disks, preview photos and videos in-app, and open cloud documents.'**
  String get quickGuideFilesBody;

  /// Body copy of the Storage, Downloads & Cache Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Choose where downloads are saved and balance browsing speed, visual thumbnails, and automatic preview cache cleanup.'**
  String get quickGuideStorageBody;

  /// Caption showing the active preview cache limit on the Storage Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Current limit: {limit} (adjust anytime in Settings)'**
  String quickGuidePreviewCacheCurrentLimit(String limit);

  /// Body copy of the Notifications Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Stay informed when background transfers complete, scheduled sync rules finish, or an error needs your attention.'**
  String get quickGuideNotificationsBody;

  /// Button label on the Notifications Quick Guide page to trigger the OS notification permission prompt.
  ///
  /// In en, this message translates to:
  /// **'Allow Notifications'**
  String get quickGuideAllowNotifications;

  /// Helper message inviting the user to allow OS notifications during the tutorial.
  ///
  /// In en, this message translates to:
  /// **'Grant notification permission so alerts for transfers, syncs, and errors can reach you.'**
  String get quickGuideNotificationsPermissionPrompt;

  /// Confirmation badge shown on the Notifications Quick Guide page once permission is granted.
  ///
  /// In en, this message translates to:
  /// **'Notification permission enabled'**
  String get quickGuideNotificationsPermissionGranted;

  /// Body copy of the Desktop & System Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Integrate UnifyCloud smoothly with your desktop so background sync and transfers keep running in the system tray.'**
  String get quickGuideDesktopBody;

  /// Body copy of the Security & Encryption Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud keeps your credentials encrypted on your device and supports client-side encrypted vaults. Optionally protect the app with a local PIN.'**
  String get quickGuideSecurityBody;

  /// Privacy highlight badge on the Security Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Zero-Plaintext • Credentials stay encrypted on your device'**
  String get quickGuidePrivacyBadge;

  /// Feature highlight for E2E encrypted vaults on the Security Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'E2E Encrypted Vaults: Layer AES-256 encryption on top of any connected cloud.'**
  String get quickGuideVaultHighlight;

  /// Feature highlight for Sync modes on the Notifications Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'Smart Sync: Copy (safe backup), Mirror, or Two-Way Sync manually or on a schedule.'**
  String get quickGuideSyncHighlight;

  /// Title of the final Quick Guide page covering active development, help, and donations.
  ///
  /// In en, this message translates to:
  /// **'Active Development & Support'**
  String get quickGuideAboutTitle;

  /// Introductory body copy on the final Quick Guide page.
  ///
  /// In en, this message translates to:
  /// **'You\'re all set! You can adjust any of these preferences or replay this guide anytime in Settings.'**
  String get quickGuideAboutBody;

  /// Card heading on the final Quick Guide page encouraging users to reach out.
  ///
  /// In en, this message translates to:
  /// **'Need help or have an idea?'**
  String get quickGuideContactCardTitle;

  /// Card description on the final Quick Guide page about active development and contacting support.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud is under active development. If you need help, spot a bug, or want to suggest a feature, please don\'t hesitate to contact us.'**
  String get quickGuideContactCardBody;

  /// Card heading on the final Quick Guide page inviting optional donations.
  ///
  /// In en, this message translates to:
  /// **'Free & open-source — support development'**
  String get quickGuideDonateCardTitle;

  /// Card description on the final Quick Guide page explaining the app is free and accepts voluntary donations.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud is completely free with no ads or paywalls. If you enjoy using it and want to support ongoing development, consider making a donation.'**
  String get quickGuideDonateCardBody;

  /// Settings row title for selecting which media types open in QuickPeek on tap.
  ///
  /// In en, this message translates to:
  /// **'Built-in QuickPeek viewer'**
  String get quickPeekViewerTitle;

  /// Settings row description for QuickPeek media type selection.
  ///
  /// In en, this message translates to:
  /// **'Choose which file types open inside UnifyCloud\'s instant viewer instead of external apps.'**
  String get quickPeekViewerDesc;

  /// Chip label for Photos in QuickPeek settings.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get quickPeekTypePhotos;

  /// Chip label for Videos in QuickPeek settings.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get quickPeekTypeVideos;

  /// Summary shown when all QuickPeek media types are turned off.
  ///
  /// In en, this message translates to:
  /// **'Off (always use external apps)'**
  String get quickPeekDisabledSummary;

  /// Title shown when native video playback is unavailable or codec is unsupported.
  ///
  /// In en, this message translates to:
  /// **'In-app video playback unavailable'**
  String get quickPeekVideoUnavailableTitle;

  /// Description shown when native video playback is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Open this video in your system media player or download it to your device.'**
  String get quickPeekVideoUnavailableDesc;

  /// Tooltip/label for video playback speed selector.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get quickPeekVideoSpeed;

  /// Tooltip for toggling video looping.
  ///
  /// In en, this message translates to:
  /// **'Loop video'**
  String get quickPeekVideoLoop;

  /// Tooltip for muting video audio.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get quickPeekVideoMute;

  /// Tooltip for unmuting video audio.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get quickPeekVideoUnmute;

  /// Metadata row label for video duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get quickPeekDurationLabel;

  /// Metadata row label for video playback source (Live stream / Local / Cached).
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get quickPeekPlaybackLabel;

  /// Simple button label in Settings -> About that opens the Donate dialog.
  ///
  /// In en, this message translates to:
  /// **'Donate'**
  String get donateButton;

  /// Animated thank-you heading at the top of the Donate dialog.
  ///
  /// In en, this message translates to:
  /// **'Thank you for supporting UnifyCloud!'**
  String get donateDialogThanksTitle;

  /// Warm thank-you message in the Donate dialog.
  ///
  /// In en, this message translates to:
  /// **'UnifyCloud is free, open-source, and built independently. Every contribution helps keep development active and ad-free.'**
  String get donateDialogThanksMessage;

  /// Badge explaining Ko-fi's primary donation style.
  ///
  /// In en, this message translates to:
  /// **'Best for one-time'**
  String get donateKofiBadge;

  /// Short description of what Ko-fi is best used for.
  ///
  /// In en, this message translates to:
  /// **'Ideal for a quick single tip (also supports monthly memberships) with 0% platform fee on tips.'**
  String get donateKofiDescription;

  /// Supported payment methods on Ko-fi.
  ///
  /// In en, this message translates to:
  /// **'PayPal, Credit/Debit Cards, Apple Pay & Google Pay'**
  String get donateKofiPayments;

  /// Badge explaining Liberapay's primary donation style.
  ///
  /// In en, this message translates to:
  /// **'Best for recurring'**
  String get donateLiberapayBadge;

  /// Short description of what Liberapay is best used for.
  ///
  /// In en, this message translates to:
  /// **'Non-profit open-source funding platform built for recurring weekly, monthly, or yearly donations.'**
  String get donateLiberapayDescription;

  /// Supported payment methods on Liberapay.
  ///
  /// In en, this message translates to:
  /// **'Credit/Debit Cards (Stripe), SEPA Direct Debit (EUR) & PayPal'**
  String get donateLiberapayPayments;

  /// Label prefix for supported payment methods on each donation card.
  ///
  /// In en, this message translates to:
  /// **'Payment methods'**
  String get donatePaymentMethodsLabel;

  /// Button label in Settings -> About that opens the Contact & Feedback email dialog.
  ///
  /// In en, this message translates to:
  /// **'Feedback & Help'**
  String get feedbackButton;

  /// Title of the Contact & Feedback email dialog.
  ///
  /// In en, this message translates to:
  /// **'Contact & Feedback'**
  String get feedbackDialogTitle;

  /// Subtitle explaining how the GitLab Service Desk email works.
  ///
  /// In en, this message translates to:
  /// **'Suggest a feature, request help, report a bug, or share anything else. Your email opens a ticket directly on GitLab — no account required.'**
  String get feedbackDialogSubtitle;

  /// Section label above the feedback topic chips.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get feedbackTopicLabel;

  /// Topic chip for suggesting a new feature.
  ///
  /// In en, this message translates to:
  /// **'Feature Idea'**
  String get feedbackTopicFeature;

  /// Topic chip for requesting support or help.
  ///
  /// In en, this message translates to:
  /// **'Request Help'**
  String get feedbackTopicHelp;

  /// Topic chip for reporting a bug.
  ///
  /// In en, this message translates to:
  /// **'Bug Report'**
  String get feedbackTopicBug;

  /// Topic chip for general feedback or other inquiries.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get feedbackTopicOther;

  /// Label for the optional email subject text field.
  ///
  /// In en, this message translates to:
  /// **'Subject (optional)'**
  String get feedbackSubjectLabel;

  /// Placeholder hint for the optional email subject text field.
  ///
  /// In en, this message translates to:
  /// **'Brief summary of your message'**
  String get feedbackSubjectHint;

  /// Switch label to append non-personal app version, build channel, and OS to the pre-filled email body.
  ///
  /// In en, this message translates to:
  /// **'Include app version & platform'**
  String get feedbackIncludeDeviceInfo;

  /// Helper subtitle explaining what environment metadata is appended.
  ///
  /// In en, this message translates to:
  /// **'Adds version, build channel, and OS to help us assist you (no personal data).'**
  String get feedbackIncludeDeviceInfoSubtitle;

  /// Opening prompt line in the pre-filled email body.
  ///
  /// In en, this message translates to:
  /// **'Write your message here:'**
  String get feedbackEmailBodyPrompt;

  /// Label above the copyable GitLab Service Desk email address box.
  ///
  /// In en, this message translates to:
  /// **'Direct email address'**
  String get feedbackAddressLabel;

  /// Tooltip for the button that copies the support email address.
  ///
  /// In en, this message translates to:
  /// **'Copy email address'**
  String get feedbackCopyEmailTooltip;

  /// Confirmation snackbar shown when the support email address is copied.
  ///
  /// In en, this message translates to:
  /// **'Email address copied to clipboard'**
  String get feedbackEmailCopied;

  /// Primary CTA button label to launch the default mail client.
  ///
  /// In en, this message translates to:
  /// **'Open Email App'**
  String get feedbackOpenEmailApp;

  /// Inline fallback message shown when launching mailto: fails.
  ///
  /// In en, this message translates to:
  /// **'Could not open an email app automatically. Copy the address above to send from your preferred email client or webmail.'**
  String get feedbackNoEmailAppError;

  /// Short label for a drive's primary/private files section in the Explorer section switcher.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get driveSectionPrivate;

  /// Short label for a drive's Shared with me section in the Explorer section switcher.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get driveSectionShared;

  /// Short label for a drive's Trash / Recycle Bin section in the Explorer section switcher.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get driveSectionTrash;

  /// Dropdown option enabling Dual-Pane Commander Mode whenever screen width is at least 600px.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get dualPaneModeAlways;

  /// Dropdown option enabling Dual-Pane Commander Mode automatically only in landscape orientation (600px+).
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get dualPaneModeLandscapeOnly;

  /// Dropdown option disabling Dual-Pane Commander Mode (always single-pane).
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get dualPaneModeOff;

  /// Description shown when Dual-Pane Commander Mode is set to Yes.
  ///
  /// In en, this message translates to:
  /// **'Show two side-by-side panes whenever the screen is wide enough (600px+ in portrait or landscape).'**
  String get dualPaneModeAlwaysDesc;

  /// Description shown when Dual-Pane Commander Mode is set to Landscape.
  ///
  /// In en, this message translates to:
  /// **'Activate two side-by-side panes automatically in landscape mode (600px+); use single pane in portrait.'**
  String get dualPaneModeLandscapeOnlyDesc;

  /// Description shown when Dual-Pane Commander Mode is set to No.
  ///
  /// In en, this message translates to:
  /// **'Always stay in classic single-pane explorer mode.'**
  String get dualPaneModeOffDesc;

  /// Empty state message shown when a drive's Trash has no items.
  ///
  /// In en, this message translates to:
  /// **'Trash is empty'**
  String get trashEmptyMessage;

  /// Action button to permanently empty a drive's Trash.
  ///
  /// In en, this message translates to:
  /// **'Empty Trash'**
  String get trashEmptyButton;

  /// Confirmation dialog title before permanently emptying Trash.
  ///
  /// In en, this message translates to:
  /// **'Empty Trash?'**
  String get trashEmptyConfirmTitle;

  /// Confirmation dialog message before permanently emptying Trash.
  ///
  /// In en, this message translates to:
  /// **'All items in \"{remote}\" Trash will be permanently deleted. This action cannot be undone.'**
  String trashEmptyConfirmPrompt(String remote);

  /// Snackbar shown after emptying Trash.
  ///
  /// In en, this message translates to:
  /// **'Trash emptied'**
  String get trashEmptiedSuccess;

  /// Action label to restore a trashed item.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreFromTrash;

  /// Snackbar shown after restoring an item from Trash.
  ///
  /// In en, this message translates to:
  /// **'Restored \"{name}\"'**
  String trashRestoredSuccess(String name);

  /// Error snackbar shown when restoring an item from Trash fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to restore \"{name}\": {error}'**
  String trashRestoreFailed(String name, String error);

  /// Action label to permanently delete an item from Trash.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get deletePermanently;

  /// Confirmation dialog title before permanently deleting a single Trash item.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently?'**
  String get trashDeleteConfirmTitle;

  /// Confirmation dialog message before permanently deleting a single Trash item.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" will be permanently deleted and cannot be recovered.'**
  String trashDeleteConfirmPrompt(String name);

  /// Snackbar shown after permanently deleting an item from Trash.
  ///
  /// In en, this message translates to:
  /// **'Permanently deleted \"{name}\"'**
  String trashDeletedPermanentlySuccess(String name);

  /// Summary count shown in the Trash header bar.
  ///
  /// In en, this message translates to:
  /// **'{count} items in Trash'**
  String trashItemsCount(int count);

  /// Informational banner shown in Dropbox Trash explaining automatic retention.
  ///
  /// In en, this message translates to:
  /// **'Dropbox removes deleted files automatically after the retention period. Individual items can be restored here.'**
  String get trashDropboxRetentionNote;

  /// Informational banner shown in OneDrive Trash explaining tracked deletions and web Recycle Bin access.
  ///
  /// In en, this message translates to:
  /// **'OneDrive tracks items deleted in UnifyCloud or synced since connection. Open Recycle Bin in browser to view older items or empty trash.'**
  String get trashOneDrivePersonalNote;

  /// Action button to open the cloud provider's web Recycle Bin in the default browser.
  ///
  /// In en, this message translates to:
  /// **'Open Recycle Bin in browser'**
  String get openTrashInBrowser;

  /// Tooltip for the minimize button in the custom desktop title bar.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get windowMinimizeTooltip;

  /// Tooltip for the maximize button in the custom desktop title bar.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get windowMaximizeTooltip;

  /// Tooltip for the restore button in the custom desktop title bar when the window is maximized.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get windowRestoreTooltip;

  /// Tooltip for the close button in the custom desktop title bar.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get windowCloseTooltip;

  /// Toggle label in Desktop settings to use the theme-integrated custom title bar.
  ///
  /// In en, this message translates to:
  /// **'Custom integrated title bar'**
  String get customTitleBar;

  /// Subtitle explaining the custom integrated desktop title bar toggle.
  ///
  /// In en, this message translates to:
  /// **'Blend the window title bar with UnifyCloud\'s theme. Disable to use the native system title bar.'**
  String get customTitleBarSubtitle;

  /// Placeholder text inside the cloud provider search input.
  ///
  /// In en, this message translates to:
  /// **'Search 65+ providers (e.g. MEGA, R2, Proton, SMB)...'**
  String get providerSearchHint;

  /// Filter chip showing all cloud providers.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get providerCategoryAll;

  /// Filter chip showing popular cloud providers.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get providerCategoryPopular;

  /// Filter chip showing general cloud storage providers.
  ///
  /// In en, this message translates to:
  /// **'Cloud Storage'**
  String get providerCategoryCloudStorage;

  /// Filter chip showing encrypted and privacy-focused providers.
  ///
  /// In en, this message translates to:
  /// **'Privacy & E2E'**
  String get providerCategoryPrivacy;

  /// Filter chip showing S3/B2/Azure/GCS object storage providers.
  ///
  /// In en, this message translates to:
  /// **'Object Storage'**
  String get providerCategoryObjectStorage;

  /// Filter chip showing WebDAV, SFTP, FTP, SMB, Seafile protocols.
  ///
  /// In en, this message translates to:
  /// **'NAS & Protocols'**
  String get providerCategoryProtocols;

  /// Filter chip showing local disk and virtual/meta rclone backends.
  ///
  /// In en, this message translates to:
  /// **'Local & Virtual'**
  String get providerCategoryLocalVirtual;

  /// Section header above the popular cloud providers quick-pick grid.
  ///
  /// In en, this message translates to:
  /// **'Popular providers'**
  String get popularProviders;

  /// Section header above the full list of rclone providers.
  ///
  /// In en, this message translates to:
  /// **'All supported providers'**
  String get allSupportedProviders;

  /// Empty state shown when provider search yields no matches.
  ///
  /// In en, this message translates to:
  /// **'No providers match your search'**
  String get noProvidersMatchSearch;

  /// Button to return from Step 2 configuration to Step 1 provider picker.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get changeProvider;

  /// Heading for Step 1 of connecting a cloud account.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get stepAccountName;

  /// Heading and primary filled button label for OAuth2 sign-in step.
  ///
  /// In en, this message translates to:
  /// **'Sign in with {provider}'**
  String stepSignInTitle(String provider);

  /// Heading for Step 2 non-OAuth credentials/connection fields.
  ///
  /// In en, this message translates to:
  /// **'Connection details'**
  String get stepConnectionDetails;

  /// Status pill indicating an authorization step is still required.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get stepRequiredBadge;

  /// Status pill indicating OAuth2 authorization succeeded.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get stepConnectedBadge;

  /// Button label to re-run OAuth2 login after already signed in.
  ///
  /// In en, this message translates to:
  /// **'Re-authenticate'**
  String get oauthReauthenticate;

  /// Helper hint explaining why Connect Cloud is disabled before OAuth completes.
  ///
  /// In en, this message translates to:
  /// **'Complete Step 2 (Sign in) to continue.'**
  String get oauthCompleteStepHint;

  /// Expandable section title for manually pasting an OAuth token JSON.
  ///
  /// In en, this message translates to:
  /// **'Advanced: Paste token JSON manually'**
  String get manualTokenJsonToggle;

  /// Expandable section title for advanced rclone backend options.
  ///
  /// In en, this message translates to:
  /// **'Advanced options'**
  String get advancedOptions;

  /// Label for optional two-factor authentication code input.
  ///
  /// In en, this message translates to:
  /// **'2FA code (optional)'**
  String get twoFactorCodeOptional;

  /// Helper text under optional 2FA input.
  ///
  /// In en, this message translates to:
  /// **'Leave blank if 2FA is not enabled on your account.'**
  String get twoFactorCodeHelper;

  /// Label for email input field.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get emailAddressLabel;

  /// Label for Proton Drive two-password mode mailbox password.
  ///
  /// In en, this message translates to:
  /// **'Mailbox password (optional)'**
  String get mailboxPasswordOptional;

  /// Label for WebDAV vendor or S3 provider preset dropdown.
  ///
  /// In en, this message translates to:
  /// **'Vendor / Preset'**
  String get vendorLabel;

  /// Label for optional server port input.
  ///
  /// In en, this message translates to:
  /// **'Port (optional)'**
  String get portOptionalLabel;

  /// Label for optional S3 region input.
  ///
  /// In en, this message translates to:
  /// **'Region (optional)'**
  String get regionOptionalLabel;

  /// Label for optional SMB domain input.
  ///
  /// In en, this message translates to:
  /// **'Domain (optional)'**
  String get domainOptionalLabel;

  /// Title for the opt-in managed Trash toggle.
  ///
  /// In en, this message translates to:
  /// **'Managed Trash for unsupported remotes'**
  String get managedTrashTitle;

  /// Subtitle explaining the opt-in managed Trash toggle.
  ///
  /// In en, this message translates to:
  /// **'Move deleted items on SFTP, FTP, SMB, S3, B2, Generic WebDAV, Koofr, and Crypt vaults into a hidden .unifycloud_trash/ folder instead of deleting immediately'**
  String get managedTrashSubtitle;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ar',
    'en',
    'es',
    'fr',
    'it',
    'pl',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'it':
      return AppLocalizationsIt();
    case 'pl':
      return AppLocalizationsPl();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
