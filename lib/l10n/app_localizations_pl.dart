// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Polish (`pl`).
class AppLocalizationsPl extends AppLocalizations {
  AppLocalizationsPl([String locale = 'pl']) : super(locale);

  @override
  String get appTitle => 'UnifyCloud';

  @override
  String get home => 'Strona główna';

  @override
  String get explorer => 'Eksplorator';

  @override
  String get sync => 'Synchronizacja';

  @override
  String get settings => 'Ustawienia';

  @override
  String get cancel => 'Anuluj';

  @override
  String get confirm => 'Potwierdź';

  @override
  String get delete => 'Usuń';

  @override
  String get save => 'Zapisz';

  @override
  String get close => 'Zamknij';

  @override
  String get edit => 'Edytuj';

  @override
  String get create => 'Utwórz';

  @override
  String get retry => 'Ponów';

  @override
  String get copy => 'Kopiuj';

  @override
  String get move => 'Przenieś';

  @override
  String get rename => 'Zmień nazwę';

  @override
  String get download => 'Pobierz';

  @override
  String get upload => 'Prześlij';

  @override
  String get share => 'Udostępnij';

  @override
  String get details => 'Szczegóły';

  @override
  String get search => 'Szukaj';

  @override
  String get change => 'Zmień';

  @override
  String get reset => 'Zresetuj';

  @override
  String get done => 'Gotowe';

  @override
  String get loading => 'Ładowanie...';

  @override
  String get success => 'Operacja zakończona sukcesem';

  @override
  String get error => 'Błąd';

  @override
  String get settingsTitle => 'Ustawienia';

  @override
  String get resetDefaultsTooltip => 'Przywróć ustawienia domyślne';

  @override
  String get resetDialogTitle => 'Zresetować ustawienia?';

  @override
  String get resetDialogContent =>
      'Czy na pewno chcesz przywrócić wszystkie ustawienia do wartości domyślnych?';

  @override
  String get resetSuccessSnackbar => 'Przywrócono ustawienia domyślne';

  @override
  String get appearanceAndTheme => 'Wygląd i motyw';

  @override
  String get chooseVisualThemeSubtitle => 'Wybierz motyw wizualny aplikacji:';

  @override
  String get themeSystem => 'Systemowy';

  @override
  String get themeLight => 'Jasny';

  @override
  String get themeDark => 'Ciemny';

  @override
  String get themeStyleSubtitle => 'Wybierz preferowaną paletę kolorów:';

  @override
  String get themeLogoName => 'UnifyCloud';

  @override
  String get themeLogoDesc => 'Lawenda, błękit i złoto';

  @override
  String get themeCosmicName => 'Cosmic';

  @override
  String get themeCosmicDesc => 'Pomarańczowy i czerń obsydianu';

  @override
  String get themeDynamicName => 'Motyw urządzenia';

  @override
  String get themeDynamicDesc => 'Tapeta i kolor systemu';

  @override
  String get themeClassicName => 'Klasyczny niebieski';

  @override
  String get themeClassicDesc => 'Oryginalny błękit i morski';

  @override
  String get language => 'Język';

  @override
  String get languageSubtitle => 'Wybierz język interfejsu aplikacji';

  @override
  String get langEnglish => 'English';

  @override
  String get langItalian => 'Italiano';

  @override
  String get langSystem => 'Domyślny systemowy';

  @override
  String get filesAndExploration => 'Pliki i przeglądanie';

  @override
  String get showHiddenFiles => 'Pokaż ukryte pliki';

  @override
  String get showHiddenFilesSubtitle =>
      'Wyświetlaj pliki i foldery zaczynające się od kropki';

  @override
  String get confirmBeforeDelete => 'Potwierdź przed usunięciem';

  @override
  String get confirmBeforeDeleteSubtitle =>
      'Wyświetlaj monit przed trwałym usunięciem';

  @override
  String get defaultDownloadFolder => 'Domyślny folder pobierania';

  @override
  String get defaultDownloadFolderSystem =>
      'Katalog Pobrane w systemie (domyślny)';

  @override
  String get restoreDefaultPath => 'Przywróć domyślną ścieżkę';

  @override
  String get customDownloadFolderDialogPrompt =>
      'Wybierz folder za pomocą selektora lub wpisz ścieżkę ręcznie:';

  @override
  String get folderPath => 'Ścieżka folderu';

  @override
  String get folderPathHint => 'np. /home/uzytkownik/Pobrane';

  @override
  String get browseWithSystemPicker => 'Przeglądaj w systemie';

  @override
  String errorOpenPicker(String error) {
    return 'Nie można otworzyć selektora plików: $error';
  }

  @override
  String get restoreDefault => 'Przywróć domyślne';

  @override
  String get maxConcurrentTransfers => 'Jednoczesne transfery';

  @override
  String get maxConcurrentTransfersSubtitle =>
      'Maksymalna liczba jednoczesnych transferów plików';

  @override
  String get dualPaneMode => 'Tryb dwóch paneli (Tablet/Pulpit)';

  @override
  String get dualPaneModeSubtitle =>
      'Pokaż dwa panele obok siebie na dużych ekranach';

  @override
  String get communityAndSupport => 'Społeczność i wsparcie';

  @override
  String get openSourceDescription =>
      'UnifyCloud to darmowe oprogramowanie open source na licencji GPL-3.0.';

  @override
  String get supportDeveloper => 'Wesprzyj twórcę';

  @override
  String get supportDeveloperSubtitle =>
      'Postaw kawę, aby wesprzeć niezależny rozwój';

  @override
  String get viewSourceOnGitLab => 'Zobacz kod na GitLabie';

  @override
  String get viewSourceOnGitLabSubtitle =>
      'Oficjalne repozytorium, zgłoszenia i wkład';

  @override
  String errorOpenBrowser(String url) {
    return 'Nie można otworzyć przeglądarki. Repozytorium: $url';
  }

  @override
  String get supportDialogTitle => 'Wesprzyj UnifyCloud';

  @override
  String get supportDialogDescription1 =>
      'UnifyCloud to projekt open source tworzony z pasją, dający pełną kontrolę nad Twoimi danymi w chmurze.';

  @override
  String get supportDialogDescription2 =>
      'Możesz przekazać darowiznę lub wesprzeć rozwój przez:';

  @override
  String get supportKofiTitle => 'Postaw kawę na Ko-fi';

  @override
  String get supportLiberapayTitle => 'Liberapay (Cyklicznie)';

  @override
  String get supportPaypalTitle => 'PayPal (Bezpośrednio)';

  @override
  String get securityAndEncryption => 'Bezpieczeństwo i szyfrowanie';

  @override
  String get securityArchitectureDescription =>
      'UnifyCloud korzysta z lokalnego szyfrowania. Twoje poświadczenia są bezpiecznie przechowywane w pęku kluczy.';

  @override
  String get appLock => 'Blokada aplikacji';

  @override
  String get appLockSubtitle => 'Zabezpiecz aplikację kodem PIN';

  @override
  String get appLockActiveSubtitle => 'PIN aktywny – dotknij, aby zmienić';

  @override
  String get appLockEnabledSnackbar => 'Pomyślnie włączono blokadę aplikacji';

  @override
  String get appLockDisabledSnackbar => 'Blokada aplikacji wyłączona';

  @override
  String get changePin => 'Zmień PIN';

  @override
  String get changePinSubtitle => 'Ustaw nowy 6-cyfrowy kod PIN zabezpieczeń';

  @override
  String get pinChangedSnackbar => 'Kod PIN został pomyślnie zmieniony';

  @override
  String get biometricAuth => 'Uwierzytelnianie biometryczne';

  @override
  String get biometricAuthSubtitle =>
      'Użyj odcisku palca lub rozpoznawania twarzy';

  @override
  String get biometricNotAvailable =>
      'Biometria niedostępna lub nieskonfigurowana na tym urządzeniu';

  @override
  String get autoLock => 'Automatyczna blokada';

  @override
  String get autoLockSubtitle => 'Czas bezczynności w tle przed zablokowaniem';

  @override
  String get lockImmediately => 'Natychmiast';

  @override
  String get lockAfter1Minute => 'Po 1 minucie';

  @override
  String get lockAfter5Minutes => 'Po 5 minutach';

  @override
  String get lockAfter15Minutes => 'Po 15 minutach';

  @override
  String get lockAfter30Minutes => 'Po 30 minutach';

  @override
  String get syncCloudAccounts => 'Synchronizuj konta chmurowe';

  @override
  String get syncCloudAccountsSubtitle =>
      'Odśwież konfiguracje z bezpiecznego magazynu';

  @override
  String get syncCloudAccountsSuccess =>
      'Pomyślnie zsynchronizowano konta chmurowe';

  @override
  String get clearAllCredentials => 'Wyczyść wszystkie poświadczenia';

  @override
  String get clearAllCredentialsSubtitle =>
      'Usuwa zaszyfrowaną konfigurację i odłącza wszystkie chmury';

  @override
  String get clearCredentialsDialogTitle => 'Ostrzeżenie: Reset poświadczeń';

  @override
  String get clearCredentialsDialogContent =>
      'Czy na pewno chcesz usunąć wszystkie zapisane konta? Konieczne będzie ponowne zalogowanie.';

  @override
  String get clearCredentialsSuccess => 'Pomyślnie wyczyszczono poświadczenia';

  @override
  String get aboutUnifyCloud => 'O UnifyCloud';

  @override
  String get appVersion => 'Wersja aplikacji: 2.1.1';

  @override
  String get developerInfo => 'Twórca: Leonardo Bani (@leonardobani)';

  @override
  String get engineInfo => 'Silnik: Rclone v1.76.1 CGO (Go 1.26+ / C FFI)';

  @override
  String get frameworkInfo => 'Framework: Flutter (Material 3 Responsive)';

  @override
  String get licenseInfo =>
      'Licencja: GNU General Public License v3.0 (GPL-3.0)';

  @override
  String get copyrightInfo => 'Prawa autorskie: © 2026 Leonardo Bani';

  @override
  String get websiteLink => 'Strona WWW';

  @override
  String get wikiLink => 'Wiki';

  @override
  String get collapseSidebar => 'Zwiń pasek boczny';

  @override
  String get expandSidebar => 'Rozwiń pasek boczny';

  @override
  String get showSidebarShortcuts => 'Szybkie skróty paska bocznego';

  @override
  String get showSidebarShortcutsSubtitle =>
      'Pokaż szybkie akcje (Szukaj, Dodaj chmurę, Tryb Commander, Ustawienia) na pasku bocznym';

  @override
  String get sidebarShortcutsDialogDescription =>
      'Wybierz, które szybkie skróty mają być wyświetlane na pasku bocznym.';

  @override
  String get sidebarShortcutsNone => 'Brak (ukryte)';

  @override
  String get storageOverview => 'Przegląd pamięci';

  @override
  String get connectedClouds => 'Połączone chmury';

  @override
  String get noCloudsConfigured => 'Brak skonfigurowanych chmur';

  @override
  String get noCloudsDescription =>
      'Połącz swoje pierwsze konto w chmurze, aby zarządzać plikami i je synchronizować.';

  @override
  String get addCloud => 'Dodaj chmurę';

  @override
  String get used => 'zajęte';

  @override
  String get free => 'wolne';

  @override
  String get total => 'łącznie';

  @override
  String get manageAccounts => 'Zarządzaj kontami';

  @override
  String get viewFiles => 'Pokaż pliki';

  @override
  String get createVaultHere => 'Utwórz zaszyfrowany skarbiec...';

  @override
  String get disconnectAccount => 'Odłącz konto';

  @override
  String get disconnectConfirmTitle => 'Odłączyć konto?';

  @override
  String get disconnectConfirmContent =>
      'Czy na pewno chcesz odłączyć to konto? Zdalne pliki pozostaną nienaruszone.';

  @override
  String get allFiles => 'Wszystkie pliki';

  @override
  String get emptyFolder => 'Pusty folder';

  @override
  String get emptyFolderSubtitle =>
      'Prześlij pliki lub utwórz folder, aby rozpocząć';

  @override
  String get uploadFile => 'Prześlij plik';

  @override
  String get uploadFolder => 'Prześlij folder';

  @override
  String get newFolder => 'Nowy folder';

  @override
  String get newFolderPrompt => 'Wprowadź nazwę nowego folderu:';

  @override
  String get folderNameHint => 'Nazwa folderu';

  @override
  String get selectAll => 'Zaznacz wszystko';

  @override
  String get clearSelection => 'Wyczyść zaznaczenie';

  @override
  String get deleteSelected => 'Usuń zaznaczone';

  @override
  String get deleteSelectedPrompt =>
      'Czy na pewno chcesz usunąć zaznaczone elementy?';

  @override
  String get deleteItemPrompt => 'Czy na pewno chcesz usunąć ten element?';

  @override
  String get shareLink => 'Link udostępniania';

  @override
  String get createShareLink => 'Utwórz link do udostępnienia';

  @override
  String get copyShareLink => 'Kopiuj link';

  @override
  String get copiedToClipboard => 'Skopiowano do schowka';

  @override
  String get transfers => 'Transfery';

  @override
  String get activeTransfers => 'Aktywne transfery';

  @override
  String get completed => 'Ukończone';

  @override
  String get failed => 'Nieudane';

  @override
  String get queued => 'W kolejce';

  @override
  String get cancelTransfer => 'Anuluj transfer';

  @override
  String get clearCompleted => 'Wyczyść ukończone';

  @override
  String get syncRulesTitle => 'Reguły synchronizacji';

  @override
  String get newRule => 'Nowa reguła';

  @override
  String get noSyncRules => 'Brak skonfigurowanych reguł synchronizacji';

  @override
  String get noSyncRulesSubtitle =>
      'Brak reguł. Utwórz regułę, aby zautomatyzować kopie zapasowe.';

  @override
  String get ruleName => 'Nazwa reguły';

  @override
  String get sourcePath => 'Folder źródłowy';

  @override
  String get destinationCloud => 'Chmura docelowa';

  @override
  String get destinationPath => 'Ścieżka docelowa';

  @override
  String get direction => 'Kierunek';

  @override
  String get frequency => 'Częstotliwość';

  @override
  String get runNow => 'Uruchom teraz';

  @override
  String get syncInProgress => 'Synchronizacja w toku...';

  @override
  String get syncSuccess => 'Synchronizacja zakończona';

  @override
  String get syncFailed => 'Synchronizacja nie powiodła się';

  @override
  String get addCloudDialogTitle => 'Połącz nową chmurę';

  @override
  String get selectProvider => 'Wybierz dostawcę';

  @override
  String get accountNameLabel => 'Nazwa konta';

  @override
  String get connectButton => 'Połącz';

  @override
  String get vaultTitle => 'Zaszyfrowany skarbiec';

  @override
  String get vaultPassword => 'Hasło skarbca';

  @override
  String get vaultConfirmPassword => 'Potwierdź hasło';

  @override
  String get vaultSalt => 'Sól kryptograficzna (opcjonalnie)';

  @override
  String get encryptFileNames => 'Szyfruj nazwy plików';

  @override
  String get encryptDirNames => 'Szyfruj nazwy folderów';

  @override
  String get langSpanish => 'Español';

  @override
  String get langFrench => 'Français';

  @override
  String get langArabic => 'العربية';

  @override
  String get langPolish => 'Polski';

  @override
  String get selectLanguage => 'Wybierz język';

  @override
  String get searchLanguageHint => 'Szukaj języka lub kraju...';

  @override
  String get currentLanguage => 'Bieżący język';

  @override
  String systemDefaultWithLocale(String locale) {
    return 'Domyślny systemowy ($locale)';
  }

  @override
  String get refreshCloudsTooltip => 'Odśwież skonfigurowane chmury';

  @override
  String get storageOverviewAggregated => 'Zbiorczy przegląd pamięci';

  @override
  String get ramEncryptionActive => 'Szyfrowanie RAM aktywne';

  @override
  String connectedAccountsCount(int count) {
    return 'Połączone konta chmurowe: $count';
  }

  @override
  String get noCloudsConfiguredHint =>
      'Brak skonfigurowanych chmur. Dotknij „+ Połącz nową chmurę” poniżej.';

  @override
  String percentUsed(String percent) {
    return '$percent% zajęte';
  }

  @override
  String availableSpace(String space) {
    return '$space dostępne';
  }

  @override
  String get calculatingQuota => 'Obliczanie limitu pamięci...';

  @override
  String get syncAndBackup => 'Synchronizacja i kopia zapasowa';

  @override
  String get noRulesConfigured => 'Brak reguł';

  @override
  String activeRulesCount(int active, int total) {
    return '$active/$total aktywnych reguł';
  }

  @override
  String get manage => 'Zarządzaj';

  @override
  String connectedCloudsCount(int count) {
    return 'Połączone chmury ($count)';
  }

  @override
  String get connectNewCloud => 'Połącz nową chmurę';

  @override
  String get noCloudProvidersConnected => 'Brak połączonych dostawców chmury';

  @override
  String get connectCloudDescription =>
      'Połącz Google Drive, Dropbox, OneDrive, SFTP lub WebDAV, aby synchronizować pliki.';

  @override
  String get addFirstCloud => 'Dodaj pierwszą chmurę';

  @override
  String vaultOnRemote(String remote) {
    return 'SKARBIEC NA $remote';
  }

  @override
  String get disconnectCloudTitle => 'Odłącz chmurę';

  @override
  String disconnectCloudPrompt(String name) {
    return 'Czy na pewno chcesz odłączyć „$name”? Poświadczenia zostaną usunięte.';
  }

  @override
  String get disconnect => 'Odłącz';

  @override
  String freeSpace(String space) {
    return '$space wolne';
  }

  @override
  String get storage => 'Pamięć';

  @override
  String get available => 'Dostępne';

  @override
  String get exploreFiles => 'Przeglądaj pliki';

  @override
  String get paneLeft => 'Lewy';

  @override
  String get paneRight => 'Prawy';

  @override
  String get folderName => 'Nazwa folderu';

  @override
  String errorCreatingFolder(String error) {
    return 'Błąd podczas tworzenia folderu: $error';
  }

  @override
  String get moveAction => 'Przenieś';

  @override
  String get copyAction => 'Kopiuj';

  @override
  String transferBatchStarted(String action, int count, String remote) {
    return 'Rozpoczęto $action $count elementów do [$remote]...';
  }

  @override
  String errorTransferring(String error) {
    return 'Błąd transferu: $error';
  }

  @override
  String itemCopiedToClipboard(String name) {
    return '„$name” skopiowano do schowka';
  }

  @override
  String itemsCopiedToClipboard(int count) {
    return 'Skopiowano $count elementów do schowka';
  }

  @override
  String itemCutToClipboard(String name) {
    return '„$name” wycięto (gotowe do przeniesienia)';
  }

  @override
  String itemsCutToClipboard(int count) {
    return 'Wycięto $count elementów (gotowe do przeniesienia)';
  }

  @override
  String get noFilesSelectedForDownload => 'Nie wybrano plików do pobrania';

  @override
  String downloadingItems(int count) {
    return 'Pobieranie $count elementów...';
  }

  @override
  String itemsDownloadedSuccess(int count, String path) {
    return 'Pobrano $count elementów do „$path”';
  }

  @override
  String errorStartingDownload(String error) {
    return 'Błąd podczas rozpoczynania pobierania: $error';
  }

  @override
  String deleteItemsConfirmTitle(int count) {
    return 'Usunąć $count zaznaczonych elementów?';
  }

  @override
  String deleteItemsConfirmPrompt(int count) {
    return 'Czy na pewno chcesz trwale usunąć $count zaznaczonych elementów z chmury?';
  }

  @override
  String itemsDeletedSuccess(int count) {
    return 'Usunięto $count elementów';
  }

  @override
  String errorDeleting(String error) {
    return 'Błąd podczas usuwania: $error';
  }

  @override
  String get uploadCompletedSuccess => 'Przesyłanie zakończone pomyślnie';

  @override
  String errorUploading(String error) {
    return 'Błąd podczas przesyłania: $error';
  }

  @override
  String get folderUploadCompletedSuccess =>
      'Przesyłanie folderu zakończone pomyślnie';

  @override
  String errorFolderUploading(String error) {
    return 'Błąd podczas przesyłania folderu: $error';
  }

  @override
  String get filesAlreadyInDirectory => 'Pliki znajdują się już w tym katalogu';

  @override
  String dragDropTransferStarted(String action, int count, String remote) {
    return 'Rozpoczęto $action $count elementów do [$remote]...';
  }

  @override
  String errorDragDrop(String error) {
    return 'Błąd transferu przeciągnij i upuść: $error';
  }

  @override
  String get closeSelection => 'Zamknij zaznaczenie';

  @override
  String itemsSelectedCount(int count) {
    return 'Zaznaczono: $count';
  }

  @override
  String get deselectAll => 'Odznacz wszystko';

  @override
  String copyToRemote(String remote) {
    return 'Kopiuj do $remote';
  }

  @override
  String moveToRemote(String remote) {
    return 'Przenieś do $remote';
  }

  @override
  String get moreActions => 'Więcej działań';

  @override
  String get downloadSelected => 'Pobierz zaznaczone';

  @override
  String get copyToClipboard => 'Kopiuj do schowka';

  @override
  String get cutToClipboard => 'Wytnij do schowka';

  @override
  String get selectCloud => 'Wybierz chmurę';

  @override
  String get closeSearch => 'Zamknij wyszukiwanie';

  @override
  String get uploadFromDevice => 'Prześlij z urządzenia';

  @override
  String get moreOptions => 'Więcej opcji';

  @override
  String get viewGrid => 'Widok siatki';

  @override
  String get viewList => 'Widok listy';

  @override
  String get multiSelection => 'Wielokrotny wybór';

  @override
  String get sortNameAsc => 'Nazwa (A-Z)';

  @override
  String get sortNameDesc => 'Nazwa (Z-A)';

  @override
  String get sortSizeDesc => 'Rozmiar (malejąco)';

  @override
  String get sortSizeAsc => 'Rozmiar (rosnąco)';

  @override
  String get sortDateDesc => 'Ostatnio zmodyfikowane';

  @override
  String get disableDualPane => 'Wyłącz dwa panele';

  @override
  String get enableDualPane => 'Włącz dwa panele';

  @override
  String itemsInClipboard(int count) {
    return '$count elementów w schowku';
  }

  @override
  String get pasteHere => 'Wklej tutaj';

  @override
  String get noResults => 'Nie znaleziono wyników';

  @override
  String noMatchingResults(String query) {
    return 'Brak plików pasujących do „$query”';
  }

  @override
  String get selectACloud => 'Wybierz chmurę';

  @override
  String get selectCloudDescription =>
      'Wybierz konto w chmurze z menu powyżej, aby rozpocząć przeglądanie.';

  @override
  String optionsForItem(String name) {
    return 'Opcje dla $name';
  }

  @override
  String get select => 'Wybierz';

  @override
  String get openWithSystemApp => 'Otwórz w aplikacji systemowej';

  @override
  String get downloadToLocal => 'Pobierz na urządzenie';

  @override
  String get cut => 'Wytnij';

  @override
  String get copyPath => 'Kopiuj ścieżkę';

  @override
  String get info => 'Informacje';

  @override
  String generatingShareLink(String name) {
    return 'Generowanie linku do „$name”...';
  }

  @override
  String errorPublicLink(String error) {
    return 'Błąd publicznego linku: $error';
  }

  @override
  String get noLinkGenerated => 'Serwer nie wygenerował linku';

  @override
  String errorDownloading(String error) {
    return 'Błąd pobierania: $error';
  }

  @override
  String get renameFolderTitle => 'Zmień nazwę folderu';

  @override
  String get renameFileTitle => 'Zmień nazwę pliku';

  @override
  String errorRenaming(String error) {
    return 'Błąd zmiany nazwy: $error';
  }

  @override
  String get pathCopiedToClipboard => 'Ścieżka skopiowana do schowka';

  @override
  String itemDetailsPath(String path) {
    return 'Ścieżka: $path';
  }

  @override
  String itemDetailsType(String type) {
    return 'Typ: $type';
  }

  @override
  String itemDetailsSize(String size) {
    return 'Rozmiar: $size';
  }

  @override
  String itemDetailsModified(String date) {
    return 'Zmodyfikowano: $date';
  }

  @override
  String get folder => 'Folder';

  @override
  String get file => 'Plik';

  @override
  String get selectCloudFirstLeft =>
      'Najpierw wybierz chmurę dla lewego panelu';

  @override
  String get selectCloudFirstRight =>
      'Najpierw wybierz chmurę dla prawego panelu';

  @override
  String get selectDestinationCloudLeft =>
      'Wybierz chmurę docelową w lewym panelu';

  @override
  String get selectDestinationCloudRight =>
      'Wybierz chmurę docelową w prawym panelu';

  @override
  String get noFilesToTransfer => 'Brak plików do przesłania';

  @override
  String transferStarted(String action, int count, String src, String dst) {
    return 'Rozpoczęto $action $count elementów z [$src] do [$dst]...';
  }

  @override
  String get swapPanesTooltip => 'Zamień panele miejscami';

  @override
  String get refreshBothPanesTooltip => 'Odśwież oba panele';

  @override
  String get copyRight => 'Kopiuj w prawo ->';

  @override
  String get moveRight => 'Przenieś w prawo ->';

  @override
  String get copyLeft => '<- Kopiuj w lewo';

  @override
  String get moveLeft => '<- Przenieś w lewo';

  @override
  String copyRightWithCount(int count) {
    return 'Kopiuj w prawo ($count) ->';
  }

  @override
  String moveRightWithCount(int count) {
    return 'Przenieś w prawo ($count) ->';
  }

  @override
  String copyLeftWithCount(int count) {
    return '<- Kopiuj w lewo ($count)';
  }

  @override
  String moveLeftWithCount(int count) {
    return '<- Przenieś w lewo ($count)';
  }

  @override
  String get deleteRuleTitle => 'Usuń regułę';

  @override
  String deleteRulePrompt(String name) {
    return 'Czy na pewno chcesz usunąć regułę „$name”? Pliki nie zostaną usunięte.';
  }

  @override
  String get syncAll => 'Synchronizuj wszystko';

  @override
  String get newRuleTooltip => 'Dodaj nową regułę';

  @override
  String get backupBannerTitle => 'Kopia zapasowa i synchronizacja';

  @override
  String get backupBannerSubtitle =>
      'Automatycznie odzwierciedlaj pliki w wybranych lokalizacjach';

  @override
  String get noActiveRules => 'Brak aktywnych reguł synchronizacji';

  @override
  String get noActiveRulesSubtitle =>
      'Utwórz regułę, aby automatycznie synchronizować foldery według harmonogramu.';

  @override
  String get createNewRule => 'Utwórz nową regułę';

  @override
  String get ruleOptionsTooltip => 'Opcje reguły';

  @override
  String get syncNow => 'Synchronizuj teraz';

  @override
  String get statusWaiting => 'Oczekiwanie';

  @override
  String get statusInProgress => 'W toku...';

  @override
  String get statusCompleted => 'Zakończono';

  @override
  String get statusFailed => 'Niepowodzenie';

  @override
  String get editRuleTitle => 'Edytuj regułę synchronizacji';

  @override
  String get newRuleTitle => 'Nowa reguła synchronizacji';

  @override
  String get ruleDialogSubtitle =>
      'Zdefiniuj źródło, cel i częstotliwość synchronizacji';

  @override
  String get ruleNameOptional => 'Nazwa reguły (opcjonalnie)';

  @override
  String get ruleNameHint => 'np. Automatyczna kopia dokumentów';

  @override
  String get sourceLocalFolder => 'Lokalny folder źródłowy';

  @override
  String get sourceLocalFolderHint => 'Wybierz folder lokalny...';

  @override
  String get browseFolders => 'Przeglądaj';

  @override
  String get selectLocalFolderError => 'Wybierz lokalny folder źródłowy';

  @override
  String get noCloudsConfiguredSync =>
      'Brak skonfigurowanych chmur. Skonfiguruj konto w chmurze na stronie głównej przed kontynuowaniem.';

  @override
  String get remoteDestinationPath => 'Ścieżka docelowa w chmurze';

  @override
  String get syncMode => 'Tryb';

  @override
  String get syncModeCopy => 'Kopiowanie (tylko nowe/zaktualizowane)';

  @override
  String get syncModeCopyDesc =>
      'Kopiuje nowe i zaktualizowane pliki do celu bez usuwania żadnych plików docelowych.';

  @override
  String get syncModeSync => 'Synchronizacja (lustro)';

  @override
  String get syncModeSyncDesc =>
      'Ujednolica cel ze źródłem. Usuwa pliki w miejscu docelowym, jeśli zostały usunięte w źródle.';

  @override
  String get syncFrequency => 'Częstotliwość synchronizacji';

  @override
  String get freqManual => 'Tylko ręcznie';

  @override
  String get freq15Min => 'Co 15 minut';

  @override
  String get freq30Min => 'Co 30 minut';

  @override
  String get freqHourly => 'Co godzinę';

  @override
  String get freq6Hours => 'Co 6 godzin';

  @override
  String get freq12Hours => 'Co 12 godzin';

  @override
  String get freqDaily => 'Codziennie';

  @override
  String get activateRuleImmediately => 'Aktywuj regułę natychmiast';

  @override
  String get activateRuleImmediatelyDesc =>
      'Gdy wyłączona, reguła nie będzie uruchamiać się automatycznie';

  @override
  String get updateRule => 'Zaktualizuj regułę';

  @override
  String get saveRule => 'Zapisz regułę';

  @override
  String get selectCloudProvider => 'Wybierz dostawcę';

  @override
  String get cloudAccountName => 'Nazwa konta';

  @override
  String get cloudAccountNameHint => 'np. Mój dysk prywatny';

  @override
  String get enterNameError => 'Wprowadź nazwę konta';

  @override
  String get noSpacesOrColons =>
      'Nazwa nie może zawierać spacji ani dwukropków';

  @override
  String get oauthMode => 'Tryb uwierzytelniania OAuth';

  @override
  String get oauthOfficial => 'Oficjalna aplikacja (Zalecane)';

  @override
  String get oauthOfficialComingSoon => 'UnifyCloud (Wkrótce)';

  @override
  String get oauthRclone => 'Rclone (Współdzielony limit)';

  @override
  String get oauthCustom => 'Własny Client ID i Secret';

  @override
  String get officialOauthTitle => 'Oficjalne OAuth UnifyCloud';

  @override
  String get officialOauthDesc =>
      'Używa oficjalnych poświadczeń API do szybkiej i bezpiecznej konfiguracji w przeglądarce.';

  @override
  String get rcloneOauthDesc =>
      'Używa domyślnych publicznych poświadczeń Rclone. Może podlegać globalnym limitom API.';

  @override
  String get customClientId => 'Własny identyfikator klienta';

  @override
  String get customClientSecret => 'Własny sekret klienta';

  @override
  String get selectVaultDestination => 'Wybierz docelową chmurę dla skarbca';

  @override
  String get vaultPasswordRequired => 'Wprowadź hasło do skarbca';

  @override
  String get vaultPasswordsDoNotMatch => 'Hasła nie są identyczne';

  @override
  String errorAddingRemote(String error) {
    return 'Błąd podczas dodawania konta: $error';
  }

  @override
  String get fileNameEncryption => 'Szyfrowanie nazw plików';

  @override
  String get encryptStandard => 'Standardowe (Zalecane – pełne szyfrowanie)';

  @override
  String get encryptObscure => 'Zaciemnianie (Obfuscate)';

  @override
  String get encryptOff => 'Wyłączone (pozostaw czytelne nazwy)';

  @override
  String get encryptFolderNames => 'Szyfruj nazwy folderów';

  @override
  String get encryptFolderNamesDesc =>
      'Ukrywa również nazwy folderów wewnątrz skarbca';

  @override
  String get connectCloud => 'Połącz chmurę';

  @override
  String get reopenAuth => 'Otwórz ponownie';

  @override
  String get linkCopiedToClipboard => 'Link skopiowano do schowka';

  @override
  String errorOpenBrowserGeneric(String error) {
    return 'Nie można otworzyć przeglądarki: $error';
  }

  @override
  String get shareableLinkTitle => 'Link do udostępnienia';

  @override
  String shareLinkAccessDescription(String item) {
    return 'Każdy, kto ma ten link, uzyska dostęp do $item:';
  }

  @override
  String get open => 'Otwórz';

  @override
  String activeTransfersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aktywnych transferów',
      many: '$count aktywnych transferów',
      few: '$count aktywne transfery',
      one: '1 aktywny transfer',
    );
    return '$_temp0';
  }

  @override
  String transfersQueueCount(int count) {
    return 'Kolejka transferów ($count)';
  }

  @override
  String get noTransfersInProgress => 'Brak aktywnych transferów';

  @override
  String get transfersEmptySubtitle =>
      'Transfery plików będą widoczne tutaj w czasie rzeczywistym.';

  @override
  String get cancelled => 'Anulowano';

  @override
  String get appLockedTitle => 'Aplikacja zablokowana';

  @override
  String get unlockWithBiometrics => 'Odblokuj biometrią';

  @override
  String get pinMustBe6Digits => 'Kod PIN musi składać się z dokładnie 6 cyfr';

  @override
  String get pinIncorrect => 'Nieprawidłowy PIN';

  @override
  String get pinsDoNotMatch => 'Kody PIN nie są zgodne. Spróbuj ponownie.';

  @override
  String get pinStepOld => 'Wprowadź bieżący PIN';

  @override
  String get pinStepNew => 'Wprowadź nowy PIN';

  @override
  String get pinStepConfirm => 'Potwierdź nowy PIN';

  @override
  String get pinStepVerify => 'Wprowadź swój PIN';

  @override
  String get pinTitleSetup => 'Ustaw kod PIN zabezpieczeń';

  @override
  String get pinTitleChange => 'Zmień PIN';

  @override
  String get pinTitleVerify => 'Weryfikacja bezpieczeństwa';

  @override
  String get pinContinue => 'Kontynuuj';

  @override
  String get errorDetails => 'Szczegóły błędu';

  @override
  String get errorDetailsCopied => 'Szczegóły błędu skopiowano do schowka';

  @override
  String get collapse => 'Zwiń';

  @override
  String get expand => 'Rozwiń szczegóły';

  @override
  String get copyError => 'Kopiuj błąd';

  @override
  String get errorNetwork => 'Błąd sieci. Sprawdź połączenie z internetem.';

  @override
  String get errorDiskSpace =>
      'Niewystarczająca ilość miejsca na dysku urządzenia.';

  @override
  String get errorAuthExpired =>
      'Sesja wygasła lub poświadczenia zostały cofnięte. Zaloguj się ponownie.';

  @override
  String get errorNotFound => 'Żądany plik lub folder nie został odnaleziony.';

  @override
  String get errorPermissionDenied =>
      'Odmowa dostępu. Brak wystarczających uprawnień.';

  @override
  String get errorGeneric => 'Wystąpił nieoczekiwany błąd chmury.';

  @override
  String get desktopAndSystem => 'Pulpit i system';

  @override
  String get desktopAndSystemSubtitle =>
      'Autostart, działanie w tle i zasobnik systemowy';

  @override
  String get autostartOnBoot => 'Uruchamiaj przy starcie systemu';

  @override
  String get autostartOnBootSubtitle =>
      'Automatycznie uruchamiaj UnifyCloud w tle po zalogowaniu';

  @override
  String get minimizeToTray => 'Minimalizuj do zasobnika systemowego';

  @override
  String get minimizeToTraySubtitle =>
      'Utrzymuj UnifyCloud uruchomiony w tle po zamknięciu okna';

  @override
  String get trayStatusIdle => 'Bezczynny (brak aktywnych transferów)';

  @override
  String trayStatusActive(int count, String speed) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aktywnych transferów ($speed)',
      many: '$count aktywnych transferów ($speed)',
      few: '$count aktywne transfery ($speed)',
      one: '1 aktywny transfer ($speed)',
    );
    return '$_temp0';
  }

  @override
  String get trayShowWindow => 'Pokaż UnifyCloud';

  @override
  String get trayHideWindow => 'Schowaj do zasobnika';

  @override
  String get trayQuit => 'Zakończ UnifyCloud';

  @override
  String get trayTooltip => 'UnifyCloud - Menedżer chmur';

  @override
  String trayStatusLine(String status) {
    return 'Status: $status';
  }

  @override
  String get bgNotificationInitialTitle => 'Transfery UnifyCloud';

  @override
  String get bgNotificationInitialContent => 'Zarządzanie transferami w tle...';

  @override
  String bgNotificationProgressContent(String speed, int percentage) {
    return '$speed • $percentage% ukończono';
  }

  @override
  String get bgNotificationIdleContent =>
      'Wszystkie transfery zostały zakończone.';

  @override
  String get pinTitleConfirm => 'Potwierdź kod PIN';

  @override
  String get pinTitleEnterCurrent => 'Wprowadź aktualny PIN';

  @override
  String get pinTitleNew => 'Nowy kod PIN';

  @override
  String get pinTitleConfirmNew => 'Potwierdź nowy PIN';

  @override
  String get pinStepSetupNew =>
      'Utwórz 6-cyfrowy kod numeryczny, aby chronić aplikację.';

  @override
  String get pinStepSetupConfirm =>
      'Wpisz kod PIN ponownie, aby go potwierdzić.';

  @override
  String pinTooManyAttempts(int seconds) {
    return 'Zbyt wiele nieudanych prób. Spróbuj ponownie za $seconds s.';
  }

  @override
  String pinVerificationError(String error) {
    return 'Błąd podczas weryfikacji: $error';
  }

  @override
  String get biometricAuthReason =>
      'Uwierzytelnij się, aby uzyskać dostęp do UnifyCloud';

  @override
  String syncRulesCount(int count) {
    return 'Reguły synchronizacji ($count)';
  }

  @override
  String get noSyncRulesEmptyDesc =>
      'Utwórz regułę, aby tworzyć kopie lokalnych folderów, odzwierciedlać zdalny folder na urządzeniu lub utrzymywać dwukierunkowe lustro — cyklicznie, codziennie o ustalonej godzinie lub na żądanie.';

  @override
  String get neverSynced => 'Nigdy nie synchronizowano';

  @override
  String get lastSyncNow => 'Ostatnia synchr.: przed chwilą';

  @override
  String lastSyncMinutesAgo(int minutes) {
    return 'Ostatnia synchr.: $minutes min temu';
  }

  @override
  String lastSyncHoursAgo(int hours) {
    return 'Ostatnia synchr.: $hours godz. temu';
  }

  @override
  String lastSyncDate(String date) {
    return 'Ostatnia synchr.: $date';
  }

  @override
  String localFolderNotFound(String path) {
    return 'Nie znaleziono folderu lokalnego: $path';
  }

  @override
  String get selectDestinationCloudError => 'Wybierz chmurę docelową';

  @override
  String get remoteDestinationPathHint => 'Backup/Zdjęcia lub /';

  @override
  String get enterDestinationPathError => 'Wprowadź ścieżkę docelową';

  @override
  String get activateRuleManualOnlyDesc =>
      'Gdy wyłączona, regułę można uruchomić tylko ręcznie.';

  @override
  String get presetPhotosDcim => 'Zdjęcia (DCIM)';

  @override
  String get presetPictures => 'Obrazy';

  @override
  String get presetDocuments => 'Dokumenty';

  @override
  String get presetDownloads => 'Pobrane';

  @override
  String defaultBackupRuleName(String name) {
    return 'Kopia $name';
  }

  @override
  String defaultSyncRuleName(String name) {
    return 'Synchronizacja $name';
  }

  @override
  String get folderFallbackName => 'Folder';

  @override
  String get providerLocalName => 'Dysk lokalny';

  @override
  String get providerCryptName => 'Szyfrowanie E2E (Crypt)';

  @override
  String get providerSubtitleDrive => 'Chmura OAuth2';

  @override
  String get providerSubtitleDropbox => 'Synchronizacja i udostępnianie plików';

  @override
  String get providerSubtitleOneDrive => 'Pamięć osobista i firmowa';

  @override
  String get providerSubtitleWebdav => 'Własna chmura lub firmowa';

  @override
  String get providerSubtitleSftp => 'Bezpieczny serwer zdalny';

  @override
  String get providerSubtitleS3 => 'Zasobnik pamięci obiektowej';

  @override
  String get providerSubtitleLocal => 'Lokalny folder systemowy';

  @override
  String get providerSubtitleCrypt =>
      'Szyfruj pliki i nazwy w AES-256 w dowolnej chmurze';

  @override
  String get noUnifyCloudClientId =>
      'Brak Client ID UnifyCloud dla tego dostawcy. Użyj Rclone lub własnego Client ID.';

  @override
  String get noRcloneClientId =>
      'Brak Client ID Rclone dla tego dostawcy. Użyj własnego Client ID.';

  @override
  String get enterClientIdForOauth =>
      'Wprowadź Client ID, aby rozpocząć logowanie OAuth2';

  @override
  String get oauthStartingLocalServer =>
      'Uruchamianie lokalnego serwera logowania...';

  @override
  String get oauthBrowserOpened =>
      'Przeglądarka otwarta. Oczekiwanie na autoryzację...';

  @override
  String get oauthBrowserNotSupported =>
      'Automatyczne otwieranie nie jest obsługiwane. Otwórz lub skopiuj poniższy link w przeglądarce:';

  @override
  String get oauthCompletedSuccess => 'Uwierzytelnianie zakończone pomyślnie!';

  @override
  String oauthErrorPrefix(String error) {
    return 'Błąd OAuth: $error';
  }

  @override
  String get officialOauthActionDesc =>
      'Szybkie zweryfikowane logowanie z dedykowanymi poświadczeniami UnifyCloud. Kliknij „Rozpocznij logowanie w przeglądarce” bez ręcznej konfiguracji.';

  @override
  String get rcloneOauthTitle => 'Publiczny Client ID Rclone';

  @override
  String get rcloneOauthWarningDesc =>
      'Mogą wystąpić spowolnienia lub limity zapytań.';

  @override
  String get customOauthGuideInfo =>
      'Utwórz własne identyfikatory: sprawdź przewodnik krok po kroku w docs/oauth_setup_guide.md.';

  @override
  String get customGoogleClientIdLabel => 'Własny Client ID Google';

  @override
  String get customOauthClientIdLabel => 'Własny Client ID (OAuth2)';

  @override
  String get customGoogleClientIdHint => 'np. xxxxx.apps.googleusercontent.com';

  @override
  String get enterYourClientIdError => 'Wprowadź swój Client ID';

  @override
  String get customClientSecretOptional => 'Client Secret (Opcjonalnie)';

  @override
  String get authenticating => 'Uwierzytelnianie...';

  @override
  String get startBrowserLogin =>
      'Rozpocznij logowanie w przeglądarce (OAuth2)';

  @override
  String get browserLaunchedOrCopy =>
      'Przeglądarka uruchomiona (lub skopiuj link poniżej)';

  @override
  String get copyLinkToCompleteLogin =>
      'Skopiuj link, aby dokończyć logowanie w przeglądarce';

  @override
  String get copyLinkAndPasteHint =>
      'Link skopiowany do schowka! Wklej go w przeglądarce.';

  @override
  String get tokenJsonLabel => 'Token JSON (wygenerowany lub wklejony)';

  @override
  String get webdavUrlLabel => 'URL WebDAV / Nextcloud';

  @override
  String get s3EndpointLabel => 'Punkt końcowy S3';

  @override
  String get sftpHostLabel => 'Host / Serwer SFTP';

  @override
  String get requiredFieldError => 'Pole wymagane';

  @override
  String get s3AccessKeyId => 'Access Key ID';

  @override
  String get usernameLabel => 'Nazwa użytkownika';

  @override
  String get s3SecretAccessKey => 'Secret Access Key';

  @override
  String get passwordLabel => 'Hasło';

  @override
  String get localProviderInfo =>
      'Lokalny dostawca pozwala przeglądać i kopiować pliki do i z systemu plików urządzenia.';

  @override
  String get e2eEncryptionTitle =>
      'Szyfrowanie End-to-End po stronie klienta (AES-256)';

  @override
  String get e2eEncryptionDesc =>
      'Pliki i ich nazwy są szyfrowane na urządzeniu przed wysłaniem do chmury docelowej. Nawet dostawca chmury nie może ich odczytać.';

  @override
  String get noTargetCloudForVault =>
      'Brak dostępnej chmury docelowej. Połącz najpierw inną chmurę (np. Google Drive, OneDrive lub Dysk lokalny), aby utworzyć na niej zaszyfrowany skarbiec.';

  @override
  String get vaultTargetCloudLabel => 'Chmura docelowa *';

  @override
  String get vaultTargetCloudHelper =>
      'Chmura, w której będą przechowywane zaszyfrowane pliki';

  @override
  String get vaultTargetPathLabel => 'Ścieżka lub folder docelowy';

  @override
  String get vaultTargetPathHint => 'np. skarbiec lub tajne_dane';

  @override
  String get vaultTargetPathHelper =>
      'Folder w chmurze zdalnej do zapisu zaszyfrowanych plików (opcjonalnie)';

  @override
  String get vaultMasterPasswordLabel => 'Hasło szyfrowania (Hasło główne) *';

  @override
  String get vaultMasterPasswordHelper =>
      'Przechowuj bezpiecznie: bez hasła odzyskanie plików będzie niemożliwe';

  @override
  String get vaultEnterPasswordError => 'Wprowadź hasło szyfrowania';

  @override
  String get vaultConfirmPasswordRequired => 'Potwierdź hasło *';

  @override
  String get vaultConfirmPasswordError => 'Potwierdź hasło';

  @override
  String get vaultSaltOptionalLabel => 'Sól / Hasło dodatkowe (Opcjonalnie)';

  @override
  String get vaultSaltHelper =>
      'Zapewnia dodatkowe bezpieczeństwo przed atakami brute-force';

  @override
  String oauthPortOccupied(int port) {
    return 'Port $port jest już zajęty przez inny proces. Zamknij otwarte sesje Rclone lub przeglądarki i spróbuj ponownie.';
  }

  @override
  String get oauthHtmlSuccessTitle => 'UnifyCloud - Uwierzytelniono';

  @override
  String get oauthHtmlSuccessHeading => 'Uwierzytelnianie powiodło się!';

  @override
  String get oauthHtmlSuccessBody =>
      'Możesz zamknąć tę kartę i wrócić do aplikacji UnifyCloud.';

  @override
  String get oauthHtmlErrorTitle => 'UnifyCloud - Błąd';

  @override
  String get oauthHtmlErrorHeading => 'Błąd uwierzytelniania';

  @override
  String get oauthInvalidState => 'Nieprawidłowy parametr state OAuth.';

  @override
  String get oauthInvalidCode => 'Nieprawidłowy kod autoryzacji.';

  @override
  String get folderDownloadUnsupported =>
      'Bezpośrednie pobieranie folderów nie jest obsługiwane. Wybierz pojedyncze pliki.';

  @override
  String downloadingSingleItem(String name) {
    return 'Rozpoczynanie pobierania „$name”...';
  }

  @override
  String downloadingMultipleItems(int count) {
    return 'Rozpoczynanie pobierania $count plików...';
  }

  @override
  String filesAddedToDownloadQueue(int count) {
    return 'Dodano $count plików do kolejki pobierania.';
  }

  @override
  String filesAddedToDownloadQueueWithSkipped(int count, int dirs) {
    return 'Dodano $count plików do kolejki pobierania (wykluczono $dirs folderów).';
  }

  @override
  String get deleteSingleFolderTitle => 'Usunąć folder?';

  @override
  String get deleteSingleFileTitle => 'Usunąć plik?';

  @override
  String deleteSingleItemPrompt(String name) {
    return 'Czy na pewno chcesz trwale usunąć „$name”?';
  }

  @override
  String get itemDeletedSuccess => 'Element usunięty';

  @override
  String get sortDateAsc => 'Data (Najstarsze najpierw)';

  @override
  String get sortByTooltip => 'Sortuj według';

  @override
  String filesAddedToUploadQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dodano $count plików do kolejki przesyłania',
      many: 'Dodano $count plików do kolejki przesyłania',
      few: 'Dodano $count pliki do kolejki przesyłania',
      one: 'Dodano 1 plik do kolejki przesyłania',
    );
    return '$_temp0';
  }

  @override
  String folderAddedToUploadQueue(int count) {
    return 'Dodano folder do przesyłania ($count plików w kolejce)';
  }

  @override
  String dragDropInProgress(String action, int count, String src, String dst) {
    return '$action $count elementów z [$src] do [$dst] w toku...';
  }

  @override
  String get copySelected => 'Kopiuj zaznaczone';

  @override
  String get cutSelected => 'Wytnij zaznaczone';

  @override
  String get searchFilesHint => 'Szukaj plików lub folderów...';

  @override
  String get e2eActiveTooltip =>
      'Szyfrowanie End-to-End aktywne (AES-256)\nPliki i foldery szyfrowane po stronie klienta';

  @override
  String get disableDualPaneTooltip => 'Wyłącz dwa panele';

  @override
  String get enableDualPaneTooltip => 'Włącz dwa panele (Commander)';

  @override
  String dropToCopyTo(String remote) {
    return 'Upuść, aby skopiować do [$remote]';
  }

  @override
  String get destinationFallback => 'cel';

  @override
  String clipboardBannerSingle(String action, String name, String remote) {
    return '$action: „$name” z [$remote]';
  }

  @override
  String clipboardBannerMultiple(String action, int count, String remote) {
    return '$action: $count elementów z [$remote]';
  }

  @override
  String transferStartedSingle(String name) {
    return 'Rozpoczęto transfer „$name”';
  }

  @override
  String transfersStartedCount(int count) {
    return 'Rozpoczęto $count transferów';
  }

  @override
  String get noCloudSelectedTitle => 'Nie wybrano chmury';

  @override
  String get noCloudSelectedSubtitle => 'Wybierz chmurę z górnego menu.';

  @override
  String loadingFilesFromRemote(String remote) {
    return 'Ładowanie plików z $remote...';
  }

  @override
  String loadingFolder(String folder) {
    return 'Ładowanie $folder...';
  }

  @override
  String get readingDirectory => 'Odczytywanie katalogu...';

  @override
  String downloadStartedSavedTo(String path) {
    return 'Pobieranie rozpoczęte: zapisywanie do $path';
  }

  @override
  String get noCloudSelected => 'Nie wybrano chmury.';

  @override
  String get noLinkReturnedByProvider => 'Dostawca nie zwrócił żadnego linku.';

  @override
  String get publicLinksNotSupported =>
      'Ten dostawca chmury nie obsługuje tworzenia linków publicznych.';

  @override
  String errorCreatingShareLink(String error) {
    return 'Błąd podczas tworzenia linku: $error';
  }

  @override
  String get newNameLabel => 'Nowa nazwa';

  @override
  String itemDetailsSizeWithBytes(String size, int bytes) {
    return 'Rozmiar: $size ($bytes B)';
  }

  @override
  String get shareLinkAccessFile =>
      'Każdy, kto ma ten link, będzie mógł uzyskać dostęp do tego pliku:';

  @override
  String get shareLinkAccessFolder =>
      'Każdy, kto ma ten link, będzie mógł uzyskać dostęp do tego folderu:';

  @override
  String get invalidUrlOrBrowser =>
      'Nieprawidłowy adres URL lub nie można otworzyć przeglądarki.';

  @override
  String noAppToOpenFile(String name) {
    return 'Brak zainstalowanej aplikacji do otwarcia „$name”.';
  }

  @override
  String get permissionDeniedOpenFile =>
      'Odmowa uprawnień do otwarcia pliku w aplikacji systemowej.';

  @override
  String get noDefaultAppFound =>
      'Nie znaleziono domyślnej aplikacji do otwarcia tego pliku.';

  @override
  String unableToOpenFile(String error) {
    return 'Nie można otworzyć pliku: $error';
  }

  @override
  String downloadingForExternalOpen(String name) {
    return 'Pobieranie „$name” do otwarcia w zewnętrznej aplikacji...';
  }

  @override
  String errorOpeningFile(String error) {
    return 'Błąd podczas otwierania pliku: $error';
  }

  @override
  String get selectFilesToUpload => 'Wybierz pliki do przesłania do chmury';

  @override
  String get selectFolderToUpload => 'Wybierz folder do przesłania do chmury';

  @override
  String get copyRightCompact => 'Kopiuj ->';

  @override
  String copyRightCountCompact(int count) {
    return 'Kopiuj ($count) ->';
  }

  @override
  String get moveRightCompact => 'Przenieś ->';

  @override
  String moveRightCountCompact(int count) {
    return 'Przenieś ($count) ->';
  }

  @override
  String get copyLeftCompact => '<- Kopiuj';

  @override
  String copyLeftCountCompact(int count) {
    return '<- Kopiuj ($count)';
  }

  @override
  String get moveLeftCompact => '<- Przenieś';

  @override
  String moveLeftCountCompact(int count) {
    return '<- Przenieś ($count)';
  }

  @override
  String get clear => 'Wyczyść';

  @override
  String get noRecentTransfers => 'Brak ostatnich transferów';

  @override
  String get recentTransfersSubtitle =>
      'Pobrania, przesyłania i kopie w chmurze pojawią się tutaj.';

  @override
  String completedWithProgress(String progress) {
    return 'Ukończono • $progress';
  }

  @override
  String transferFailedError(String error) {
    return 'Błąd: $error';
  }

  @override
  String get transferFailedFallback => 'Transfer nie powiódł się';

  @override
  String get cancelledByUser => 'Anulowane przez użytkownika';

  @override
  String get localLocation => 'Lokalnie';

  @override
  String get moveToBadge => 'Przenieś do';

  @override
  String get copyToBadge => 'Kopiuj do';

  @override
  String get copiedExclamation => 'Skopiowano!';

  @override
  String get running => 'W trakcie';

  @override
  String get uploadChooseTypePrompt => 'Wybierz, co chcesz przesłać:';

  @override
  String get longPressActionTitle => 'Akcja długiego naciśnięcia';

  @override
  String get longPressActionSelect => 'Zaznacz';

  @override
  String get longPressActionSelectDesc =>
      'Długie naciśnięcie elementu przełącza zaznaczenie wielokrotne.';

  @override
  String get longPressActionMove => 'Przenieś (Przeciągnij)';

  @override
  String get longPressActionMoveDesc =>
      'Długie naciśnięcie elementu pozwala przeciągnąć go do folderu lub drugiego panelu, aby go przenieść.';

  @override
  String get longPressActionMenu => 'Menu akcji';

  @override
  String get longPressActionMenuDesc =>
      'Długie naciśnięcie elementu otwiera menu akcji (otwórz, pobierz, zmień nazwę, usuń).';

  @override
  String get longPressActionCut => 'Wytnij';

  @override
  String get longPressActionCutDesc =>
      'Długie naciśnięcie elementu wycina go do schowka, aby wkleić i przenieść go w inne miejsce.';

  @override
  String get pinnedFavorites => 'Przypięte';

  @override
  String get noPinnedFavoritesHint =>
      'Przypnij pliki lub foldery w Eksploratorze, aby mieć je tutaj.';

  @override
  String get pinToHome => 'Przypnij na stronie głównej';

  @override
  String get unpinFromHome => 'Odepnij ze strony głównej';

  @override
  String pinnedToHomeFeedback(String name) {
    return 'Przypięto \"$name\" do strony głównej';
  }

  @override
  String unpinnedFromHomeFeedback(String name) {
    return 'Usunięto \"$name\" ze strony głównej';
  }

  @override
  String get openContainingFolder => 'Otwórz folder w Eksploratorze';

  @override
  String remoteNotConnected(String remote) {
    return 'Chmura \"$remote\" nie jest już połączona';
  }

  @override
  String get androidStoragePermissionTitle =>
      'Wymagany dostęp do wszystkich plików';

  @override
  String get androidStoragePermissionDesc =>
      'Android ukrywa lokalne pliki, dopóki nie przyznasz UnifyCloud uprawnienia \"Dostęp do wszystkich plików\". Foldery są widoczne, ale pliki się nie pojawiają.';

  @override
  String get grantPermission => 'Przyznaj';

  @override
  String get refreshCurrentFolder => 'Odśwież folder';

  @override
  String get globalSearch => 'Wyszukiwanie globalne';

  @override
  String get currentFolderScope => 'Bieżący folder';

  @override
  String get globalSearchHint => 'Szukaj w chmurach (np. raport lub *.pdf)...';

  @override
  String get searchAction => 'Szukaj';

  @override
  String get stopSearch => 'Zatrzymaj';

  @override
  String get allClouds => 'Wszystkie chmury';

  @override
  String get fileTypeFilter => 'Typ';

  @override
  String get fileTypeAll => 'Wszystkie typy';

  @override
  String get fileTypeDocuments => 'Dokumenty';

  @override
  String get fileTypeImages => 'Obrazy';

  @override
  String get fileTypeVideos => 'Wideo';

  @override
  String get fileTypeAudio => 'Audio';

  @override
  String get fileTypeArchives => 'Archiwa';

  @override
  String get fileTypeCustom => 'Własne (.ext)';

  @override
  String get customExtensionsTitle => 'Własne rozszerzenia';

  @override
  String get customExtensionsHint => 'np. .pdf, .docx, .log';

  @override
  String get sizeFilter => 'Rozmiar';

  @override
  String get sizeAny => 'Dowolny rozmiar';

  @override
  String get sizeUnder1Mb => '< 1 MB';

  @override
  String get size1To100Mb => '1–100 MB';

  @override
  String get sizeOver100Mb => '> 100 MB';

  @override
  String get sizeOver1Gb => '> 1 GB';

  @override
  String get depthFilter => 'Głębokość';

  @override
  String get depthUnlimited => 'Bez limitu';

  @override
  String depthLevel(int depth) {
    return 'Maks. głębokość $depth';
  }

  @override
  String get includeFoldersChip => 'Foldery';

  @override
  String scanningProgress(String remote, int files, int dirs) {
    return 'Skanowanie $remote • $files plików, $dirs folderów';
  }

  @override
  String scanningAllProgress(int files, int dirs) {
    return 'Skanowanie chmur • $files plików, $dirs folderów';
  }

  @override
  String searchResultsSummary(int count, int files, int dirs) {
    return '$count wyników (przeskanowano $files plików, $dirs folderów)';
  }

  @override
  String searchTruncatedNotice(int count) {
    return 'Wyświetlono pierwsze $count wyników. Doprecyzuj zapytanie lub filtry.';
  }

  @override
  String searchWarningsTitle(int count) {
    return 'Częściowe ostrzeżenia ($count)';
  }

  @override
  String get globalSearchEmptyPrompt =>
      'Wpisz nazwę, wzorzec glob (np. *.pdf) lub wybierz filtry, aby przeszukać wszystkie chmury.';

  @override
  String get globalSearchNoResults =>
      'Żaden plik nie pasuje do wyszukiwania globalnego.';

  @override
  String get searchCancelledLabel => 'Wyszukiwanie zatrzymane';

  @override
  String get openAction => 'Otwórz';

  @override
  String get notifChannelTransfersName => 'Aktywne transfery';

  @override
  String get notifChannelTransfersDesc =>
      'Stałe powiadomienia o postępie wysyłania i pobierania.';

  @override
  String get notifChannelResultsName => 'Ukończone transfery';

  @override
  String get notifChannelResultsDesc =>
      'Podsumowania po zakończeniu transferu plików.';

  @override
  String get notifChannelErrorsName => 'Błędy i zgłoszenia';

  @override
  String get notifChannelErrorsDesc =>
      'Alerty o nieudanych transferach i nieoczekiwanych błędach.';

  @override
  String notifDownloadingSingle(String fileName) {
    return 'Pobieranie $fileName';
  }

  @override
  String notifDownloadingMultiple(int count) {
    return 'Pobieranie $count plików';
  }

  @override
  String notifUploadingSingle(String fileName) {
    return 'Wysyłanie $fileName';
  }

  @override
  String notifUploadingMultiple(int count) {
    return 'Wysyłanie $count plików';
  }

  @override
  String notifDownloadCompletedSingle(String fileName) {
    return 'Pobrano $fileName';
  }

  @override
  String notifDownloadCompletedMultiple(int count) {
    return 'Pobrano $count plików';
  }

  @override
  String notifUploadCompletedSingle(String fileName) {
    return 'Wysłano $fileName';
  }

  @override
  String notifUploadCompletedMultiple(int count) {
    return 'Wysłano $count plików';
  }

  @override
  String notifTransfersCompletedSummary(int count) {
    return 'Ukończono $count transferów';
  }

  @override
  String transferFailedNotificationTitle(String fileName) {
    return 'Błąd transferu: $fileName';
  }

  @override
  String get criticalErrorNotificationTitle => 'Nieoczekiwany błąd UnifyCloud';

  @override
  String get notifTapToReportIssue => 'Kliknij, aby zgłosić w GitLab';

  @override
  String get reportIssue => 'Zgłoś błąd';

  @override
  String get reportIssueTitle => 'Zgłoś błąd w GitLab';

  @override
  String get reportIssuePrivacyNote =>
      'Sprawdź poniższą diagnostykę przed otwarciem GitLab. Tokeny, hasła i sól są automatycznie ukrywane.';

  @override
  String get openGitLabIssue => 'Otwórz zgłoszenie GitLab';

  @override
  String get notificationsTitle => 'Powiadomienia';

  @override
  String get transferNotificationsTitle => 'Powiadomienia o transferach';

  @override
  String get transferNotificationsSubtitle =>
      'Informuj o zakończeniu wysyłania i pobierania';

  @override
  String get errorNotificationsTitle => 'Alerty błędów krytycznych';

  @override
  String get errorNotificationsSubtitle =>
      'Powiadamiaj o błędach i awariach z możliwością zgłoszenia w GitLab';

  @override
  String get syncNotificationsTitle => 'Powiadomienia synchronizacji';

  @override
  String get syncNotificationsSubtitle =>
      'Pokazuj postęp i podsumowania synchronizacji ręcznych i zaplanowanych';

  @override
  String get notifChannelSyncName => 'Synchronizacja i Kopia';

  @override
  String get notifChannelSyncDesc =>
      'Pokazuje postęp i wyniki zaplanowanych oraz ręcznych reguł synchronizacji';

  @override
  String notifSyncInProgressTitle(String ruleName) {
    return 'Synchronizacja: $ruleName';
  }

  @override
  String notifSyncCompletedTitle(String ruleName) {
    return 'Zakończono synchronizację: $ruleName';
  }

  @override
  String notifSyncFailedTitle(String ruleName) {
    return 'Błąd synchronizacji: $ruleName';
  }

  @override
  String notifAuthExpiredTitle(String remoteName) {
    return 'Sesja wygasła: $remoteName';
  }

  @override
  String get notifAuthExpiredBody =>
      'Sesja chmury wygasła lub została unieważniona. Kliknij, aby sprawdzić konta.';

  @override
  String get explorerBatchDeleteErrorTitle => 'Błąd zbiorczego usuwania';

  @override
  String get explorerRenameErrorTitle => 'Błąd zmiany nazwy';

  @override
  String get startupErrorNotificationTitle => 'Błąd uruchamiania silnika';

  @override
  String get deviceDisksTitle => 'Dyski urządzenia';

  @override
  String deviceDisksCount(int count) {
    return 'Dyski urządzenia ($count)';
  }

  @override
  String get noDeviceDisksDetected => 'Nie wykryto dysków urządzenia';

  @override
  String get refreshDisksTooltip => 'Odśwież dyski urządzenia';

  @override
  String get mountKindInternal => 'Wewnętrzny';

  @override
  String get mountKindUsb => 'USB';

  @override
  String get mountKindSdCard => 'Karta SD';

  @override
  String get mountKindSsd => 'SSD';

  @override
  String get mountKindHdd => 'HDD';

  @override
  String get mountKindExternal => 'Zewnętrzny';

  @override
  String get localMountRootLabel => 'Ścieżka montowania / folderu';

  @override
  String get chooseMountOrFolder => 'Wybierz wykryty dysk lub własny folder';

  @override
  String get cloudAccountsSection => 'Konta chmurowe';

  @override
  String get deviceDisksSection => 'Dyski urządzenia';

  @override
  String get showAllDeviceMountsTitle =>
      'Pokaż dyski systemowe i tylko do odczytu';

  @override
  String get showAllDeviceMountsSubtitle =>
      'Uwzględnij partycje systemowe, nieedytowalne i tylko do odczytu w Dyski urządzenia';

  @override
  String get readOnlyBadge => 'Tylko odczyt';

  @override
  String get selectDrivesToSearchTitle => 'Wybierz dyski do przeszukania';

  @override
  String get allDrives => 'Wszystkie dyski';

  @override
  String selectedDrivesCount(int count) {
    return '$count dyski';
  }

  @override
  String get apply => 'Zastosuj';

  @override
  String get syncInterruptedByRestart =>
      'Synchronizacja została przerwana po zamknięciu aplikacji. Kliknij Synchronizuj teraz, aby wznowić.';

  @override
  String get syncProgressLost =>
      'Utracono połączenie z zadaniem synchronizacji w tle.';

  @override
  String get syncDestinationDiskNotConnected =>
      'Dysk docelowy nie jest podłączony ani zamontowany.';

  @override
  String get syncDestinationDiskReadOnly =>
      'Dysk docelowy jest tylko do odczytu i nie można go użyć do kopii zapasowej.';

  @override
  String get syncDeviceDiskOffline => 'Odłączony dysk';

  @override
  String syncFilesProgress(int done, int total) {
    return '$done/$total plików';
  }

  @override
  String get syncScanningFiles => 'Skanowanie plików...';

  @override
  String get syncDirection => 'Kierunek synchronizacji';

  @override
  String get syncDirLocalToRemote => 'Lokalny → Zdalny';

  @override
  String get syncDirRemoteToLocal => 'Zdalny → Lokalny';

  @override
  String get syncDirBidirectional => 'Lustro dwukierunkowe';

  @override
  String get syncDirLocalToRemoteDesc =>
      'Kopiuj lub synchronizuj zmiany z tego urządzenia do chmury lub dysku zewnętrznego.';

  @override
  String get syncDirRemoteToLocalDesc =>
      'Pobieraj lub synchronizuj zmiany z chmury lub dysku, aby folder lokalny był identyczny.';

  @override
  String get syncDirBidirectionalDesc =>
      'Utrzymuj oba foldery jako lustrzane odbicia: edycje, nowe pliki i usunięcia synchronizują się w obie strony.';

  @override
  String get syncModeBisync => 'Lustro dwukierunkowe';

  @override
  String get syncModeBisyncDesc =>
      'Zmiany i usunięcia są synchronizowane w obie strony. W razie konfliktu zachowywana jest nowsza wersja wraz z kopią starszej.';

  @override
  String get syncModeCopyReverseDesc =>
      'Pobiera nowe i zmodyfikowane pliki ze zdalnego bez usuwania istniejących plików lokalnych.';

  @override
  String get syncModeSyncReverseDesc =>
      'Sprawia, że folder lokalny jest identyczny ze zdalnym (pliki usunięte zdalnie są usuwane lokalnie).';

  @override
  String get localFolderLabel => 'Folder lokalny';

  @override
  String get remoteLocationLabel => 'Chmura / Dysk urządzenia';

  @override
  String get remoteFolderPathLabel => 'Ścieżka folderu zdalnego';

  @override
  String get remoteFolderPathHintReverse =>
      'np. Dokumenty (zostaw puste dla katalogu głównego)';

  @override
  String get bidirectionalConflictHint =>
      'Pierwsze uruchomienie bezpiecznie łączy oba foldery bez usuwania plików. Kolejne synchronizują edycje i usunięcia w obie strony.';

  @override
  String get freqDailyAt => 'Codziennie o ustalonej godzinie';

  @override
  String freqDailyAtTime(String time) {
    return 'Codziennie o $time';
  }

  @override
  String get syncScheduledTimeLabel => 'Zaplanowana godzina';

  @override
  String get syncScheduledTimeHint =>
      'Kliknij, aby wybrać godzinę codziennego uruchomienia';

  @override
  String trayStatusSyncing(int count, String detail) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Synchronizacja $count reguł ($detail)',
      one: 'Synchronizacja ($detail)',
    );
    return '$_temp0';
  }

  @override
  String trayStatusSyncingSimple(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Synchronizacja $count reguł',
      one: 'Trwa synchronizacja',
    );
    return '$_temp0';
  }

  @override
  String get navigationPrefetchTitle => 'Wstępne ładowanie podfolderów';

  @override
  String get prefetchModeOff => 'Wyłączone';

  @override
  String get prefetchModeBalanced => 'Zrównoważone';

  @override
  String get prefetchModeAggressive => 'Agresywne';

  @override
  String get prefetchModeOffDesc =>
      'Ładuje foldery dopiero po otwarciu (odwiedzone foldery pozostają w pamięci RAM).';

  @override
  String get prefetchModeBalancedDesc =>
      'Wstępnie ładuje widoczne i wskazane kursorem podfoldery w RAM dla natychmiastowej nawigacji.';

  @override
  String get prefetchModeAggressiveDesc =>
      'Wstępnie ładuje więcej podfolderów i zagnieżdżonych poziomów dla najszybszego przeglądania.';

  @override
  String get previewCacheTitle => 'Polityka pamięci podręcznej podglądów';

  @override
  String get previewCacheSubtitle =>
      'Wybierz sposób czyszczenia pobranych podglądów plików. Podglądy z zaszyfrowanych sejfów są zawsze izolowane i usuwane przy blokadzie lub zamknięciu.';

  @override
  String get previewCacheTriggerTime => 'Okres czasu';

  @override
  String get previewCacheTriggerSize => 'Rozmiar pamięci';

  @override
  String get previewCacheMaxAgeTitle => 'Przechowuj podglądy przez';

  @override
  String get previewCacheMaxAgeSubtitle =>
      'Usuwa zapisane podglądy starsze niż wybrany okres';

  @override
  String get previewCacheMaxSizeTitle => 'Maksymalny rozmiar pamięci';

  @override
  String get previewCacheMaxSizeSubtitle =>
      'Usuwa najstarsze podglądy po przekroczeniu tego limitu';

  @override
  String get previewCacheCustomOption => 'Własna wartość...';

  @override
  String get previewCacheCustomAgeDialogTitle => 'Własny czas przechowywania';

  @override
  String get previewCacheCustomAgeHint => 'Godziny (1–720)';

  @override
  String get previewCacheCustomAgeError =>
      'Wpisz liczbę całkowitą od 1 do 720 godzin.';

  @override
  String get previewCacheCustomSizeDialogTitle =>
      'Własny limit rozmiaru pamięci';

  @override
  String get previewCacheCustomSizeHint => 'Megabajty (25–10240)';

  @override
  String get previewCacheCustomSizeError =>
      'Wpisz liczbę całkowitą od 25 do 10240 MB.';

  @override
  String get previewCacheClearButton => 'Wyczyść pamięć';

  @override
  String get previewCacheClearedFeedback =>
      'Wyczyszczono pamięć podręczną podglądów';

  @override
  String previewCacheHoursValue(int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours godzin',
      many: '$hours godzin',
      few: '$hours godziny',
      one: '1 godzina',
    );
    return '$_temp0';
  }

  @override
  String previewCacheDaysValue(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days dni',
      one: '1 dzień',
    );
    return '$_temp0';
  }

  @override
  String previewCacheMbValue(int mb) {
    return '$mb MB';
  }

  @override
  String previewCacheGbValue(String gb) {
    return '$gb GB';
  }

  @override
  String get autostartUpdateFailed =>
      'Nie udało się zmienić uruchamiania przy starcie. Sprawdź uprawnienia działania w tle i spróbuj ponownie.';

  @override
  String get settingsStorageAndCache => 'Pamięć, Pobieranie i Pamięć podręczna';

  @override
  String get settingsStorageAndCacheSubtitle =>
      'Folder pobierania, wstępne ładowanie podfolderów i pamięć podglądów';

  @override
  String get settingsFilesCategorySubtitle =>
      'Ukryte pliki, dyski, dwa panele, skróty i gesty';

  @override
  String get settingsNotificationsCategorySubtitle =>
      'Powiadomienia o transferach, synchronizacji i błędach';

  @override
  String get settingsSecurityCategorySubtitle =>
      'Blokada aplikacji, PIN, biometria i dane logowania';

  @override
  String get settingsAboutCategorySubtitle =>
      'Wersja, licencja, wiki, strona WWW i wsparcie';

  @override
  String get settingsSearchHint => 'Szukaj ustawień...';

  @override
  String get settingsSearchEmpty => 'Brak ustawień pasujących do wyszukiwania';

  @override
  String get settingsThemeCardTitle => 'Motyw';

  @override
  String get settingsStorageDownloadsCardTitle => 'Pobieranie i Wydajność';

  @override
  String get settingsSecurityAccountsCardTitle =>
      'Konta w Chmurze i Dane logowania';

  @override
  String get fileThumbnailsTitle => 'Miniatury plików';

  @override
  String get thumbnailModeOff => 'Wyłączone';

  @override
  String get thumbnailModeWifiAndLocal => 'Tylko Wi-Fi i lokalne';

  @override
  String get thumbnailModeAlways => 'Zawsze';

  @override
  String get thumbnailModeOffDesc =>
      'Wyświetla tylko ikony plików. Oszczędza dane komórkowe i baterię.';

  @override
  String get thumbnailModeWifiAndLocalDesc =>
      'Ładuje lekkie podglądy (~15–30 KB) zdjęć, plików PDF i multimediów bez pobierania pełnych plików. Wstrzymane w sieci komórkowej.';

  @override
  String get thumbnailModeAlwaysDesc =>
      'Ładuje lekkie podglądy (~15–30 KB) zdjęć, plików PDF i multimediów na wszystkich połączeniach, również w sieci komórkowej.';

  @override
  String get sharedWithMe => 'Udostępnione dla mnie';

  @override
  String get sharedWithMeSection => 'Udostępnione dla mnie';

  @override
  String sharedRemoteTitle(String remote) {
    return '$remote · Udostępnione';
  }

  @override
  String sharedByUser(String owner) {
    return 'Udostępnione przez $owner';
  }

  @override
  String get sharedViewerBadge => 'Przeglądający';

  @override
  String get sharedEditorBadge => 'Edytor';

  @override
  String get sharedEmptyFolder =>
      'Brak udostępnionych plików ani folderów w tym miejscu';

  @override
  String get copyToMyCloud => 'Kopiuj do Mojej Chmury';

  @override
  String get copyToMyCloudDestinationLabel => 'Docelowa chmura';

  @override
  String get copyToMyCloudFolderHint =>
      'Opcjonalny podfolder (zostaw puste dla katalogu głównego)';

  @override
  String copyToMyCloudStarted(String item, String remote) {
    return 'Kopiowanie „$item” do $remote';
  }

  @override
  String get openInWebApp => 'Otwórz w aplikacji webowej';

  @override
  String get openInBrowser => 'Otwórz w przeglądarce';

  @override
  String get downloadAndOpenLocally => 'Pobierz i otwórz lokalnie';

  @override
  String get openInNativeWebAppsTitle =>
      'Otwieraj w natywnych aplikacjach webowych';

  @override
  String get openInNativeWebAppsDesc =>
      'Otwiera dokumenty Google (Docs, Sheets, Slides) oraz pliki Microsoft Office bezpośrednio w aplikacjach webowych Google Workspace lub Microsoft 365 na Twoich dyskach i w Udostępnionych. Wyłącz, aby pobierać lub eksportować lokalnie.';

  @override
  String get sharedDownloadNotSupported =>
      'Bezpośrednie pobieranie nie jest dostępne dla tego udostępnionego elementu. Otwieranie w przeglądarce.';

  @override
  String get noDestinationCloudAvailable =>
      'Najpierw połącz konto w chmurze, aby kopiować udostępnione pliki.';

  @override
  String get defaultSearchScopeTitle =>
      'Domyślny zakres wyszukiwania globalnego';

  @override
  String get defaultSearchScopeDesc =>
      'Wybierz kategorie i poszczególne dyski przeszukiwane domyślnie';

  @override
  String get defaultSearchScopeCategoryClouds => 'Chmury';

  @override
  String get defaultSearchScopeCategoryShared => 'Udostępnione';

  @override
  String get defaultSearchScopeCategoryLocal => 'Lokalne';

  @override
  String get defaultSearchScopeNone => 'Nic nie wybrano';

  @override
  String defaultSearchScopeCustomOverrides(int count) {
    return '$count niestand.';
  }

  @override
  String get defaultSearchScopeDefaultOption => 'Domyślny zakres';

  @override
  String get configureDefaultSearchScope => 'Konfiguruj domyślny zakres';

  @override
  String scanningMultipleDrivesProgress(int count, int files, int dirs) {
    return 'Skanowanie $count dysków równolegle… ($files plików, $dirs folderów)';
  }

  @override
  String get openCloudLink => 'Otwórz link w chmurze';

  @override
  String get openCloudLinkSubtitle =>
      'Wklej link Google Drive, OneDrive / SharePoint, Dropbox lub Nextcloud, aby otworzyć go bezpośrednio w UnifyCloud.';

  @override
  String get openCloudLinkHint =>
      'https://drive.google.com/... lub https://1drv.ms/...';

  @override
  String get pasteFromClipboard => 'Wklej';

  @override
  String get cloudLinkAccountLabel => 'Konto';

  @override
  String get cloudLinkAutoDetectAccount => 'Wykryj automatycznie';

  @override
  String get resolvingCloudLink => 'Rozpoznawanie linku…';

  @override
  String get cloudLinkInvalidUrl =>
      'Wprowadź prawidłowy link http:// lub https://.';

  @override
  String get cloudLinkUnsupportedUrl =>
      'Ten link nie pochodzi od obsługiwanego dostawcy chmury (Google Drive, OneDrive / SharePoint, Dropbox lub połączony serwer Nextcloud).';

  @override
  String cloudLinkNoAccount(String provider) {
    return 'Połącz konto $provider, aby otworzyć ten link w UnifyCloud, lub otwórz go w przeglądarce.';
  }

  @override
  String get cloudLinkAccessDenied =>
      'Twoje połączone konto nie ma uprawnień dostępu do tego linku. Wypróbuj inne konto lub otwórz go w przeglądarce.';

  @override
  String get cloudLinkNotFound =>
      'Nie znaleziono tego pliku lub folderu albo dostęp jest ograniczony.';

  @override
  String get connectCloudAction => 'Połącz chmurę';

  @override
  String get openLocallyAction => 'Otwórz lokalnie';

  @override
  String get photoQuickPeekTitle => 'Wbudowany podgląd zdjęć QuickPeek';

  @override
  String get photoQuickPeekDesc =>
      'Otwieraj zdjęcia w natychmiastowej pełnoekranowej przeglądarce w UnifyCloud z przesuwaniem, powiększaniem i szybkimi akcjami. Wyłącz, aby otwierać zdjęcia bezpośrednio w aplikacjach zewnętrznych.';

  @override
  String get quickPeekQualityTitle => 'Jakość obrazu QuickPeek';

  @override
  String get quickPeekQualityDesc =>
      'Wybierz, czy QuickPeek ma od razu pobierać pełną rozdzielczość, czy szybkie podglądy HD w obsługiwanych chmurach.';

  @override
  String get quickPeekQualityOriginal => 'Pełny oryginał';

  @override
  String get quickPeekQualityHdPreview =>
      'Szybki podgląd HD (Oszczędzanie danych)';

  @override
  String get quickPeekAction => 'QuickPeek';

  @override
  String get quickPeekPreviewBadge => 'Podgląd';

  @override
  String get quickPeekOriginalBadge => 'Oryginał';

  @override
  String get quickPeekLoadOriginal => 'Wczytaj pełną rozdzielczość';

  @override
  String get quickPeekLoadingOriginal => 'Wczytywanie pełnej rozdzielczości…';

  @override
  String get quickPeekRotateTooltip => 'Obróć o 90°';

  @override
  String get quickPeekInfoTitle => 'Szczegóły zdjęcia';

  @override
  String get quickPeekResolutionLabel => 'Rozdzielczość';

  @override
  String get quickPeekSourceLabel => 'Źródło';

  @override
  String get quickPeekPathLabel => 'Ścieżka';

  @override
  String get quickPeekSizeLabel => 'Rozmiar';

  @override
  String get quickPeekModifiedLabel => 'Zmodyfikowano';

  @override
  String get quickPeekSharedByLabel => 'Udostępnione przez';

  @override
  String get quickPeekMimeTypeLabel => 'Format';

  @override
  String get quickPeekQualityLabel => 'Wczytana jakość';

  @override
  String get quickPeekPathCopied => 'Ścieżka skopiowana do schowka';

  @override
  String get quickPeekCopyPath => 'Kopiuj ścieżkę';

  @override
  String get quickPeekUnsupportedTitle =>
      'Podgląd niedostępny dla tego formatu';

  @override
  String get quickPeekUnsupportedDesc =>
      'Otwórz zdjęcie w aplikacji zewnętrznej lub pobierz je, aby wyświetlić na urządzeniu.';

  @override
  String get quickPeekLoadError => 'Nie udało się wczytać zdjęcia';

  @override
  String get quickPeekOpenContainingFolder => 'Otwórz folder nadrzędny';

  @override
  String get quickPeekCopyToClipboard => 'Kopiuj do schowka';

  @override
  String get quickPeekPreviousTooltip => 'Poprzednie zdjęcie';

  @override
  String get quickPeekNextTooltip => 'Następne zdjęcie';

  @override
  String get quickPeekVaultBadge => 'Sejf E2E';

  @override
  String get nativeWebAppModeCloudOnly => 'Tylko chmura';

  @override
  String get nativeWebAppModeCloudOnlyDesc =>
      'Otwiera Dokumenty, Arkusze, Prezentacje Google i pliki Microsoft Office w natywnych aplikacjach webowych w połączonych chmurach i Udostępnionych; pliki lokalne otwierają się w aplikacjach lokalnych.';

  @override
  String get nativeWebAppModeCloudAndLocal => 'Chmura i lokalnie';

  @override
  String get nativeWebAppModeCloudAndLocalDesc =>
      'Otwiera Dokumenty, Arkusze, Prezentacje Google i pliki Microsoft Office w natywnych aplikacjach webowych w chmurach, Udostępnionych oraz dla pobranych/zsynchronizowanych plików lokalnych (.gdoc, .gsheet, .gslides itp.).';

  @override
  String get nativeWebAppModeOff => 'Wyłączone';

  @override
  String get nativeWebAppModeOffDesc =>
      'Zawsze pobieraj, eksportuj i otwieraj dokumenty w lokalnych aplikacjach systemowych.';

  @override
  String get quickGuideTitle => 'Szybka konfiguracja i Przewodnik';

  @override
  String get quickGuideSettingsSubtitle =>
      'Otwórz ponownie kreator konfiguracji i przegląd funkcji';

  @override
  String get quickGuideSkip => 'Pomiń';

  @override
  String get quickGuideBack => 'Wstecz';

  @override
  String get quickGuideNext => 'Dalej';

  @override
  String get quickGuideDone => 'Gotowe';

  @override
  String get quickGuideConnectCloud => 'Połącz chmurę';

  @override
  String get quickGuideStepWelcome => 'Powitanie';

  @override
  String get quickGuidePage1Title => 'Witaj w UnifyCloud';

  @override
  String get quickGuidePage1Body =>
      'UnifyCloud łączy wszystkie Twoje chmury i dyski lokalne w jednej prostej, prywatnej aplikacji. Wybierz język poniżej, aby zacząć.';

  @override
  String get quickGuideIntroUnifiedTitle => 'Wszystkie pliki w jednym miejscu';

  @override
  String get quickGuideIntroUnifiedDesc =>
      'Połącz Google Drive, OneDrive, Dropbox, SFTP, WebDAV i dyski lokalne, aby przeglądać, przenosić i wyszukiwać pliki jednocześnie.';

  @override
  String get quickGuideIntroSyncTitle => 'Automatyczne kopie i synchronizacja';

  @override
  String get quickGuideIntroSyncDesc =>
      'Automatycznie synchronizuj foldery między urządzeniem a chmurą lub uruchamiaj bezpieczne kopie zapasowe według harmonogramu.';

  @override
  String get quickGuideIntroPrivacyTitle => 'Wbudowany podgląd i prywatność';

  @override
  String get quickGuideIntroPrivacyDesc =>
      'Oglądaj zdjęcia i filmy bezpośrednio w aplikacji, zabezpiecz dostęp kodem PIN i twórz szyfrowane sejfy dla wrażliwych plików.';

  @override
  String get quickGuideFilesBody =>
      'Dostosuj sposób przeglądania chmur i dysków lokalnych, podgląd zdjęć i wideo w aplikacji oraz otwieranie dokumentów w chmurze.';

  @override
  String get quickGuideStorageBody =>
      'Wybierz folder pobierania oraz zbalansuj szybkość przeglądania, miniatury plików i automatyczne czyszczenie pamięci podręcznej podglądu.';

  @override
  String quickGuidePreviewCacheCurrentLimit(String limit) {
    return 'Bieżący limit: $limit (zmienisz go w dowolnym momencie w Ustawieniach)';
  }

  @override
  String get quickGuideNotificationsBody =>
      'Otrzymuj powiadomienia o zakończonych transferach w tle, zaplanowanych synchronizacjach oraz błędach wymagających uwagi.';

  @override
  String get quickGuideAllowNotifications => 'Zezwól na powiadomienia';

  @override
  String get quickGuideNotificationsPermissionPrompt =>
      'Przyznaj uprawnienia do powiadomień, aby otrzymywać alerty o transferach, synchronizacji i błędach.';

  @override
  String get quickGuideNotificationsPermissionGranted =>
      'Uprawnienie do powiadomień włączone';

  @override
  String get quickGuideDesktopBody =>
      'Zintegruj UnifyCloud z pulpitem, aby synchronizacja i transfery w tle działały płynnie w zasobniku systemowym.';

  @override
  String get quickGuideSecurityBody =>
      'UnifyCloud przechowuje dane logowania w postaci zaszyfrowanej na urządzeniu i obsługuje szyfrowane sejfy. Możesz też dodać lokalny kod PIN.';

  @override
  String get quickGuidePrivacyBadge =>
      'Zero-Plaintext • Dane logowania pozostają zaszyfrowane na urządzeniu';

  @override
  String get quickGuideVaultHighlight =>
      'Szyfrowane sejfy E2E: Dodaj szyfrowanie AES-256 na dowolnej połączonej chmurze.';

  @override
  String get quickGuideSyncHighlight =>
      'Inteligentna synchronizacja: Kopia, Lustro lub Dwukierunkowa — ręcznie lub według harmonogramu.';

  @override
  String get quickGuideAboutTitle => 'Aktywny rozwój i Wsparcie';

  @override
  String get quickGuideAboutBody =>
      'Wszystko gotowe! Te opcje możesz zmienić lub ponownie otworzyć przewodnik w dowolnym momencie w Ustawieniach.';

  @override
  String get quickGuideContactCardTitle =>
      'Potrzebujesz pomocy lub masz pomysł?';

  @override
  String get quickGuideContactCardBody =>
      'UnifyCloud jest aktywnie rozwijany. Jeśli potrzebujesz pomocy, zauważysz błąd lub chcesz zaproponować funkcję — śmiało napisz do nas.';

  @override
  String get quickGuideDonateCardTitle =>
      'Darmowy i open-source — wesprzyj rozwój';

  @override
  String get quickGuideDonateCardBody =>
      'UnifyCloud jest całkowicie darmowy, bez reklam i subskrypcji. Jeśli aplikacja Ci się podoba i chcesz wesprzeć jej dalszy rozwój, rozważ darowiznę.';

  @override
  String get quickPeekViewerTitle => 'Wbudowana przeglądarka QuickPeek';

  @override
  String get quickPeekViewerDesc =>
      'Wybierz typy plików otwierane w natychmiastowej przeglądarce UnifyCloud zamiast aplikacji zewnętrznych.';

  @override
  String get quickPeekTypePhotos => 'Zdjęcia';

  @override
  String get quickPeekTypeVideos => 'Wideo';

  @override
  String get quickPeekDisabledSummary =>
      'Wyłączone (zawsze używaj zewnętrznych aplikacji)';

  @override
  String get quickPeekVideoUnavailableTitle =>
      'Odtwarzanie wideo w aplikacji niedostępne';

  @override
  String get quickPeekVideoUnavailableDesc =>
      'Otwórz ten film w systemowym odtwarzaczu lub pobierz go na urządzenie.';

  @override
  String get quickPeekVideoSpeed => 'Prędkość odtwarzania';

  @override
  String get quickPeekVideoLoop => 'Zapętl wideo';

  @override
  String get quickPeekVideoMute => 'Wycisz';

  @override
  String get quickPeekVideoUnmute => 'Włącz dźwięk';

  @override
  String get quickPeekDurationLabel => 'Czas trwania';

  @override
  String get quickPeekPlaybackLabel => 'Odtwarzanie';

  @override
  String get donateButton => 'Wesprzyj';

  @override
  String get donateDialogThanksTitle => 'Dziękujemy za wsparcie UnifyCloud!';

  @override
  String get donateDialogThanksMessage =>
      'UnifyCloud jest darmowy, open-source i tworzony niezależnie. Każda wpłata pomaga rozwijać aplikację bez reklam.';

  @override
  String get donateKofiBadge => 'Najlepszy dla jednorazowych';

  @override
  String get donateKofiDescription =>
      'Idealny na szybkie jednorazowe wsparcie (obsługuje też subskrypcje miesięczne) z 0% prowizji platformy od napiwków.';

  @override
  String get donateKofiPayments =>
      'PayPal, Karty płatnicze, Apple Pay i Google Pay';

  @override
  String get donateLiberapayBadge => 'Najlepszy dla cyklicznych';

  @override
  String get donateLiberapayDescription =>
      'Platforma non-profit dla projektów open-source stworzona do regularnych wpłat tygodniowych, miesięcznych lub rocznych.';

  @override
  String get donateLiberapayPayments =>
      'Karty płatnicze (Stripe), Polecenie zapłaty SEPA (EUR) i PayPal';

  @override
  String get donatePaymentMethodsLabel => 'Metody płatności';

  @override
  String get feedbackButton => 'Opinie i pomoc';

  @override
  String get feedbackDialogTitle => 'Kontakt i opinie';

  @override
  String get feedbackDialogSubtitle =>
      'Zaproponuj funkcję, poproś o pomoc, zgłoś błąd lub napisz w innej sprawie. Twój e-mail utworzy zgłoszenie bezpośrednio w GitLab — bez zakładania konta.';

  @override
  String get feedbackTopicLabel => 'Temat';

  @override
  String get feedbackTopicFeature => 'Pomysł na funkcję';

  @override
  String get feedbackTopicHelp => 'Prośba o pomoc';

  @override
  String get feedbackTopicBug => 'Zgłoszenie błędu';

  @override
  String get feedbackTopicOther => 'Inne';

  @override
  String get feedbackSubjectLabel => 'Temat wiadomości (opcjonalnie)';

  @override
  String get feedbackSubjectHint => 'Krótkie podsumowanie wiadomości';

  @override
  String get feedbackIncludeDeviceInfo => 'Dołącz wersję aplikacji i platformę';

  @override
  String get feedbackIncludeDeviceInfoSubtitle =>
      'Dodaje wersję, kanał kompilacji i system operacyjny, aby ułatwić pomoc (bez danych osobowych).';

  @override
  String get feedbackEmailBodyPrompt => 'Wpisz swoją wiadomość tutaj:';

  @override
  String get feedbackAddressLabel => 'Bezpośredni adres e-mail';

  @override
  String get feedbackCopyEmailTooltip => 'Skopiuj adres e-mail';

  @override
  String get feedbackEmailCopied => 'Skopiowano adres e-mail do schowka';

  @override
  String get feedbackOpenEmailApp => 'Otwórz aplikację poczty';

  @override
  String get feedbackNoEmailAppError =>
      'Nie udało się automatycznie otworzyć aplikacji poczty. Skopiuj powyższy adres i wyślij wiadomość ze swojego klienta poczty lub przeglądarki.';

  @override
  String get driveSectionPrivate => 'Prywatne';

  @override
  String get driveSectionShared => 'Udostępnione';

  @override
  String get driveSectionTrash => 'Kosz';

  @override
  String get dualPaneModeAlways => 'Tak';

  @override
  String get dualPaneModeLandscapeOnly => 'Poziomo';

  @override
  String get dualPaneModeOff => 'Nie';

  @override
  String get dualPaneModeAlwaysDesc =>
      'Pokazuj dwa panele obok siebie, gdy ekran jest wystarczająco szeroki (600px+ w pionie i poziomie).';

  @override
  String get dualPaneModeLandscapeOnlyDesc =>
      'Automatycznie włączaj dwa panele w orientacji poziomej (600px+); pojedynczy panel w pionie.';

  @override
  String get dualPaneModeOffDesc =>
      'Zawsze korzystaj z klasycznego widoku pojedynczego panelu.';

  @override
  String get trashEmptyMessage => 'Kosz jest pusty';

  @override
  String get trashEmptyButton => 'Opróżnij kosz';

  @override
  String get trashEmptyConfirmTitle => 'Opróżnić kosz?';

  @override
  String trashEmptyConfirmPrompt(String remote) {
    return 'Wszystkie elementy w koszu \"$remote\" zostaną trwale usunięte. Tej operacji nie można cofnąć.';
  }

  @override
  String get trashEmptiedSuccess => 'Kosz został opróżniony';

  @override
  String get restoreFromTrash => 'Przywróć';

  @override
  String trashRestoredSuccess(String name) {
    return 'Przywrócono \"$name\"';
  }

  @override
  String trashRestoreFailed(String name, String error) {
    return 'Nie udało się przywrócić \"$name\": $error';
  }

  @override
  String get deletePermanently => 'Usuń trwale';

  @override
  String get trashDeleteConfirmTitle => 'Usunąć trwale?';

  @override
  String trashDeleteConfirmPrompt(String name) {
    return '\"$name\" zostanie trwale usunięty bez możliwości odzyskania.';
  }

  @override
  String trashDeletedPermanentlySuccess(String name) {
    return 'Trwale usunięto \"$name\"';
  }

  @override
  String trashItemsCount(int count) {
    return '$count elementów w koszu';
  }

  @override
  String get trashDropboxRetentionNote =>
      'Dropbox automatycznie usuwa skasowane pliki po okresie przechowywania. Możesz tutaj przywrócić pojedyncze elementy.';

  @override
  String get trashOneDrivePersonalNote =>
      'OneDrive wyświetla pliki usunięte w UnifyCloud lub wykryte od połączenia. Otwórz Kosz w przeglądarce, aby zobaczyć starsze elementy lub opróżnić kosz.';

  @override
  String get openTrashInBrowser => 'Otwórz Kosz w przeglądarce';

  @override
  String get windowMinimizeTooltip => 'Minimalizuj';

  @override
  String get windowMaximizeTooltip => 'Maksymalizuj';

  @override
  String get windowRestoreTooltip => 'Przywróć';

  @override
  String get windowCloseTooltip => 'Zamknij';

  @override
  String get customTitleBar => 'Zintegrowany pasek tytułu';

  @override
  String get customTitleBarSubtitle =>
      'Dopasuj pasek tytułu okna do motywu UnifyCloud. Wyłącz, aby używać natywnego paska systemu.';

  @override
  String get providerSearchHint =>
      'Szukaj wśród 65+ dostawców (np. MEGA, R2, Proton, SMB)...';

  @override
  String get providerCategoryAll => 'Wszystkie';

  @override
  String get providerCategoryPopular => 'Popularne';

  @override
  String get providerCategoryCloudStorage => 'Chmura';

  @override
  String get providerCategoryPrivacy => 'Prywatność i E2E';

  @override
  String get providerCategoryObjectStorage => 'Magazyny obiektów';

  @override
  String get providerCategoryProtocols => 'NAS i protokoły';

  @override
  String get providerCategoryLocalVirtual => 'Lokalne i wirtualne';

  @override
  String get popularProviders => 'Popularni dostawcy';

  @override
  String get allSupportedProviders => 'Wszyscy obsługiwani dostawcy';

  @override
  String get noProvidersMatchSearch =>
      'Brak dostawców pasujących do wyszukiwania';

  @override
  String get changeProvider => 'Zmień';

  @override
  String get stepAccountName => 'Nazwa konta';

  @override
  String stepSignInTitle(String provider) {
    return 'Zaloguj się przez $provider';
  }

  @override
  String get stepConnectionDetails => 'Szczegóły połączenia';

  @override
  String get stepRequiredBadge => 'Wymagane';

  @override
  String get stepConnectedBadge => 'Połączono';

  @override
  String get oauthReauthenticate => 'Uwierzytelnij ponownie';

  @override
  String get oauthCompleteStepHint =>
      'Ukończ krok 2 (Logowanie), aby kontynuować.';

  @override
  String get manualTokenJsonToggle => 'Zaawansowane: wklej token JSON ręcznie';

  @override
  String get advancedOptions => 'Opcje zaawansowane';

  @override
  String get twoFactorCodeOptional => 'Kod 2FA (opcjonalnie)';

  @override
  String get twoFactorCodeHelper => 'Pozostaw puste, jeśli 2FA jest wyłączone.';

  @override
  String get emailAddressLabel => 'Adres e-mail';

  @override
  String get mailboxPasswordOptional => 'Hasło skrzynki (opcjonalnie)';

  @override
  String get vendorLabel => 'Dostawca / Profil';

  @override
  String get portOptionalLabel => 'Port (opcjonalnie)';

  @override
  String get regionOptionalLabel => 'Region (opcjonalnie)';

  @override
  String get domainOptionalLabel => 'Domena (opcjonalnie)';

  @override
  String get managedTrashTitle =>
      'Zarządzany kosz dla nieobsługiwanych połączeń';

  @override
  String get managedTrashSubtitle =>
      'Przenosi usunięte pliki z SFTP, FTP, SMB, S3, B2, zwykłego WebDAV, Koofr i skarbców Crypt do ukrytego folderu .unifycloud_trash/ zamiast usuwać je od razu';
}
