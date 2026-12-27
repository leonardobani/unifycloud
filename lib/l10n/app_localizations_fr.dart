// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'UnifyCloud';

  @override
  String get home => 'Accueil';

  @override
  String get explorer => 'Explorateur';

  @override
  String get sync => 'Synchronisation';

  @override
  String get settings => 'Paramètres';

  @override
  String get cancel => 'Annuler';

  @override
  String get confirm => 'Confirmer';

  @override
  String get delete => 'Supprimer';

  @override
  String get save => 'Enregistrer';

  @override
  String get close => 'Fermer';

  @override
  String get edit => 'Modifier';

  @override
  String get create => 'Créer';

  @override
  String get retry => 'Réessayer';

  @override
  String get copy => 'Copier';

  @override
  String get move => 'Déplacer';

  @override
  String get rename => 'Renommer';

  @override
  String get download => 'Télécharger';

  @override
  String get upload => 'Téléverser';

  @override
  String get share => 'Partager';

  @override
  String get details => 'Détails';

  @override
  String get search => 'Rechercher';

  @override
  String get change => 'Changer';

  @override
  String get reset => 'Réinitialiser';

  @override
  String get done => 'Terminé';

  @override
  String get loading => 'Chargement...';

  @override
  String get success => 'Opération terminée';

  @override
  String get error => 'Erreur';

  @override
  String get settingsTitle => 'Paramètres';

  @override
  String get resetDefaultsTooltip => 'Rétablir les paramètres par défaut';

  @override
  String get resetDialogTitle => 'Réinitialiser les paramètres';

  @override
  String get resetDialogContent =>
      'Voulez-vous réinitialiser toutes les préférences (thème, langue, dossiers, affichage) aux valeurs d\'usine ?';

  @override
  String get resetSuccessSnackbar =>
      'Paramètres restaurés aux valeurs par défaut';

  @override
  String get appearanceAndTheme => 'Apparence et thème';

  @override
  String get chooseVisualThemeSubtitle =>
      'Choisissez le thème visuel pour l\'interface d\'UnifyCloud :';

  @override
  String get themeSystem => 'Système';

  @override
  String get themeLight => 'Clair';

  @override
  String get themeDark => 'Sombre';

  @override
  String get themeStyleSubtitle =>
      'Choisissez votre palette de couleurs préférée :';

  @override
  String get themeLogoName => 'UnifyCloud';

  @override
  String get themeLogoDesc => 'Lavande, bleu ciel et or';

  @override
  String get themeCosmicName => 'Cosmic';

  @override
  String get themeCosmicDesc => 'Orange et noir obsidienne';

  @override
  String get themeDynamicName => 'Suivre l\'appareil';

  @override
  String get themeDynamicDesc => 'Fond d\'écran et accent système';

  @override
  String get themeClassicName => 'Bleu classique';

  @override
  String get themeClassicDesc => 'Bleu nuage et sarcelle d\'origine';

  @override
  String get language => 'Langue';

  @override
  String get languageSubtitle => 'Sélectionner la langue de l\'interface';

  @override
  String get langEnglish => 'English';

  @override
  String get langItalian => 'Italiano';

  @override
  String get langSystem => 'Par défaut du système';

  @override
  String get filesAndExploration => 'Fichiers et exploration';

  @override
  String get showHiddenFiles => 'Afficher les fichiers masqués';

  @override
  String get showHiddenFilesSubtitle =>
      'Afficher les fichiers et dossiers commençant par un point';

  @override
  String get confirmBeforeDelete => 'Confirmer avant de supprimer';

  @override
  String get confirmBeforeDeleteSubtitle =>
      'Demander confirmation avant de supprimer définitivement des fichiers';

  @override
  String get defaultDownloadFolder => 'Dossier de téléchargement par défaut';

  @override
  String get defaultDownloadFolderSystem =>
      'Répertoire de téléchargement système par défaut';

  @override
  String get restoreDefaultPath => 'Restaurer le chemin par défaut';

  @override
  String get customDownloadFolderDialogPrompt =>
      'Sélectionnez un dossier à l\'aide du sélecteur système ou saisissez le chemin souhaité :';

  @override
  String get folderPath => 'Chemin du dossier';

  @override
  String get folderPathHint => 'ex. /home/utilisateur/Téléchargements';

  @override
  String get browseWithSystemPicker => 'Parcourir avec le sélecteur système';

  @override
  String errorOpenPicker(String error) {
    return 'Impossible d\'ouvrir le sélecteur système : $error';
  }

  @override
  String get restoreDefault => 'Rétablir par défaut';

  @override
  String get maxConcurrentTransfers => 'Transferts simultanés';

  @override
  String get maxConcurrentTransfersSubtitle =>
      'Nombre maximal de transferts de fichiers simultanés';

  @override
  String get dualPaneMode => 'Mode Commander (Double panneau)';

  @override
  String get dualPaneModeSubtitle =>
      'Afficher deux panneaux côte à côte sur les grands écrans et tablettes';

  @override
  String get communityAndSupport => 'Communauté et assistance';

  @override
  String get openSourceDescription =>
      'UnifyCloud est un logiciel libre et open-source conçu pour unifier vos données cloud sans traceurs ni intermédiaires propriétaires.';

  @override
  String get supportDeveloper => 'Soutenir le développeur';

  @override
  String get supportDeveloperSubtitle =>
      'Offrez un café pour soutenir le développement indépendant';

  @override
  String get viewSourceOnGitLab => 'Voir le code sur GitLab';

  @override
  String get viewSourceOnGitLabSubtitle =>
      'Dépôt officiel, signalement de bugs et contributions';

  @override
  String errorOpenBrowser(String url) {
    return 'Impossible d\'ouvrir le navigateur. Dépôt : $url';
  }

  @override
  String get supportDialogTitle => 'Soutenir UnifyCloud';

  @override
  String get supportDialogDescription1 =>
      'UnifyCloud est un projet gratuit et open source conçu pour vous donner le contrôle total sur vos fichiers cloud.';

  @override
  String get supportDialogDescription2 =>
      'Si vous trouvez cette application utile, offrez un café ou faites un don pour soutenir la maintenance et les nouvelles fonctionnalités !';

  @override
  String get supportKofiTitle => 'Offrir un café sur Ko-fi';

  @override
  String get supportLiberapayTitle => 'Faire un don sur Liberapay';

  @override
  String get supportPaypalTitle => 'Faire un don via PayPal';

  @override
  String get securityAndEncryption => 'Sécurité et chiffrement';

  @override
  String get securityArchitectureDescription =>
      'UnifyCloud utilise une architecture Zéro Texte Clair. Tous les jetons OAuth et identifiants sont protégés dans le Keychain/Keystore système et injectés exclusivement dans la mémoire RAM du moteur Go.';

  @override
  String get appLock => 'Verrouillage de l\'application (PIN / Biométrie)';

  @override
  String get appLockSubtitle =>
      'Exiger un code PIN ou une empreinte pour accéder';

  @override
  String get appLockActiveSubtitle => 'Actif au démarrage et après inactivité';

  @override
  String get appLockEnabledSnackbar =>
      'Verrouillage de l\'application activé avec succès';

  @override
  String get appLockDisabledSnackbar =>
      'Verrouillage de l\'application désactivé';

  @override
  String get changePin => 'Modifier le code PIN';

  @override
  String get changePinSubtitle => 'Définir un nouveau code PIN à 6 chiffres';

  @override
  String get pinChangedSnackbar =>
      'Code PIN de sécurité mis à jour avec succès';

  @override
  String get biometricAuth => 'Authentification biométrique';

  @override
  String get biometricAuthSubtitle =>
      'Utiliser l\'empreinte digitale ou le capteur biométrique si disponible';

  @override
  String get biometricNotAvailable =>
      'Non disponible ou non configuré sur cet appareil';

  @override
  String get autoLock => 'Verrouillage automatique';

  @override
  String get autoLockSubtitle =>
      'Délai d\'inactivité en arrière-plan avant le verrouillage';

  @override
  String get lockImmediately => 'Immédiatement';

  @override
  String get lockAfter1Minute => 'Après 1 minute';

  @override
  String get lockAfter5Minutes => 'Après 5 minutes';

  @override
  String get lockAfter15Minutes => 'Après 15 minutes';

  @override
  String get lockAfter30Minutes => 'Après 30 minutes';

  @override
  String get syncCloudAccounts => 'Synchroniser les comptes cloud';

  @override
  String get syncCloudAccountsSubtitle =>
      'Recharger les configurations depuis le stockage sécurisé';

  @override
  String get syncCloudAccountsSuccess => 'Comptes cloud rechargés avec succès';

  @override
  String get clearAllCredentials => 'Effacer tous les identifiants';

  @override
  String get clearAllCredentialsSubtitle =>
      'Supprime la configuration chiffrée et déconnecte tous les clouds';

  @override
  String get clearCredentialsDialogTitle =>
      'Avertissement : Réinitialisation des identifiants';

  @override
  String get clearCredentialsDialogContent =>
      'Êtes-vous sûr de vouloir supprimer tous les identifiants enregistrés ? Vous devrez reconnecter vos comptes cloud.';

  @override
  String get clearCredentialsSuccess => 'Identifiants supprimés avec succès';

  @override
  String get aboutUnifyCloud => 'À propos d\'UnifyCloud';

  @override
  String get appVersion => 'Version de l\'application : 2.1.1';

  @override
  String get developerInfo => 'Développeur : Leonardo Bani (@leonardobani)';

  @override
  String get engineInfo => 'Moteur : Rclone v1.76.1 CGO (Go 1.26+ / C FFI)';

  @override
  String get frameworkInfo => 'Framework : Flutter (Material 3 Responsive)';

  @override
  String get licenseInfo =>
      'Licence : GNU General Public License v3.0 (GPL-3.0)';

  @override
  String get copyrightInfo => 'Copyright : © 2026 Leonardo Bani';

  @override
  String get websiteLink => 'Site Web';

  @override
  String get wikiLink => 'Wiki';

  @override
  String get collapseSidebar => 'Réduire la barre latérale';

  @override
  String get expandSidebar => 'Développer la barre latérale';

  @override
  String get showSidebarShortcuts => 'Raccourcis rapides de la barre latérale';

  @override
  String get showSidebarShortcutsSubtitle =>
      'Afficher les actions rapides (Recherche, Ajouter un cloud, Mode Commander, Paramètres) dans la barre latérale';

  @override
  String get sidebarShortcutsDialogDescription =>
      'Choisissez les raccourcis rapides à afficher dans la barre latérale.';

  @override
  String get sidebarShortcutsNone => 'Aucun (masqués)';

  @override
  String get storageOverview => 'Aperçu du stockage';

  @override
  String get connectedClouds => 'Clouds connectés';

  @override
  String get noCloudsConfigured => 'Aucun compte cloud configuré';

  @override
  String get noCloudsDescription =>
      'Connectez votre premier compte cloud pour commencer à gérer et synchroniser vos fichiers.';

  @override
  String get addCloud => 'Ajouter un cloud';

  @override
  String get used => 'utilisé';

  @override
  String get free => 'libre';

  @override
  String get total => 'total';

  @override
  String get manageAccounts => 'Gérer les comptes';

  @override
  String get viewFiles => 'Voir les fichiers';

  @override
  String get createVaultHere => 'Créer un coffre chiffré ici...';

  @override
  String get disconnectAccount => 'Déconnecter le compte';

  @override
  String get disconnectConfirmTitle => 'Déconnecter le compte ?';

  @override
  String get disconnectConfirmContent =>
      'Êtes-vous sûr de vouloir déconnecter ce compte ? Les fichiers distants resteront intacts.';

  @override
  String get allFiles => 'Tous les fichiers';

  @override
  String get emptyFolder => 'Ce dossier est vide';

  @override
  String get emptyFolderSubtitle =>
      'Téléversez des fichiers ou créez un sous-dossier pour commencer.';

  @override
  String get uploadFile => 'Téléverser un fichier';

  @override
  String get uploadFolder => 'Téléverser tout un dossier';

  @override
  String get newFolder => 'Nouveau dossier';

  @override
  String get newFolderPrompt => 'Saisissez le nom du nouveau dossier :';

  @override
  String get folderNameHint => 'Nom du dossier';

  @override
  String get selectAll => 'Tout sélectionner';

  @override
  String get clearSelection => 'Désélectionner';

  @override
  String get deleteSelected => 'Supprimer la sélection';

  @override
  String get deleteSelectedPrompt =>
      'Êtes-vous sûr de vouloir supprimer les éléments sélectionnés ?';

  @override
  String get deleteItemPrompt =>
      'Êtes-vous sûr de vouloir supprimer cet élément ?';

  @override
  String get shareLink => 'Partager le lien';

  @override
  String get createShareLink => 'Créer un lien de partage';

  @override
  String get copyShareLink => 'Copier le lien';

  @override
  String get copiedToClipboard => 'Copié dans le presse-papiers';

  @override
  String get transfers => 'Transferts';

  @override
  String get activeTransfers => 'Transferts actifs';

  @override
  String get completed => 'Terminé';

  @override
  String get failed => 'Échoué';

  @override
  String get queued => 'En file d\'attente';

  @override
  String get cancelTransfer => 'Annuler le transfert';

  @override
  String get clearCompleted => 'Effacer les terminés';

  @override
  String get syncRulesTitle => 'Règles de sauvegarde et sync';

  @override
  String get newRule => 'Nouvelle règle';

  @override
  String get noSyncRules => 'Aucune règle de synchronisation configurée';

  @override
  String get noSyncRulesSubtitle =>
      'Créez une règle automatique pour synchroniser des dossiers locaux avec votre cloud.';

  @override
  String get ruleName => 'Nom de la règle';

  @override
  String get sourcePath => 'Dossier source';

  @override
  String get destinationCloud => 'Cloud de destination';

  @override
  String get destinationPath => 'Chemin distant';

  @override
  String get direction => 'Direction';

  @override
  String get frequency => 'Fréquence';

  @override
  String get runNow => 'Exécuter maintenant';

  @override
  String get syncInProgress => 'Synchronisation en cours...';

  @override
  String get syncSuccess => 'Synchronisation terminée';

  @override
  String get syncFailed => 'Échec de la synchronisation';

  @override
  String get addCloudDialogTitle => 'Connecter un nouveau cloud';

  @override
  String get selectProvider => 'Sélectionner le fournisseur cloud';

  @override
  String get accountNameLabel => 'Nom du compte / Alias';

  @override
  String get connectButton => 'Connecter le compte';

  @override
  String get vaultTitle => 'Chiffrement E2E (Crypt)';

  @override
  String get vaultPassword => 'Mot de passe du coffre';

  @override
  String get vaultConfirmPassword => 'Confirmer le mot de passe';

  @override
  String get vaultSalt => 'Salt / Mot de passe secondaire (Facultatif)';

  @override
  String get encryptFileNames => 'Chiffrer les noms de fichiers';

  @override
  String get encryptDirNames => 'Chiffrer les noms de dossiers';

  @override
  String get langSpanish => 'Español';

  @override
  String get langFrench => 'Français';

  @override
  String get langArabic => 'العربية';

  @override
  String get langPolish => 'Polski';

  @override
  String get selectLanguage => 'Choisir la langue';

  @override
  String get searchLanguageHint => 'Rechercher une langue ou un pays...';

  @override
  String get currentLanguage => 'Langue actuelle';

  @override
  String systemDefaultWithLocale(String locale) {
    return 'Par défaut du système ($locale)';
  }

  @override
  String get refreshCloudsTooltip => 'Actualiser les clouds configurés';

  @override
  String get storageOverviewAggregated => 'Aperçu global du stockage';

  @override
  String get ramEncryptionActive => 'Chiffrement RAM actif';

  @override
  String connectedAccountsCount(int count) {
    return 'Comptes cloud connectés : $count';
  }

  @override
  String get noCloudsConfiguredHint =>
      'Aucun compte cloud configuré. Appuyez sur « + Connecter un nouveau cloud » ci-dessous.';

  @override
  String percentUsed(String percent) {
    return '$percent% utilisé';
  }

  @override
  String availableSpace(String space) {
    return '$space disponibles';
  }

  @override
  String get calculatingQuota =>
      'Calcul du quota de stockage en cours ou espace illimité...';

  @override
  String get syncAndBackup => 'Synchronisation et sauvegarde';

  @override
  String get noRulesConfigured => 'Aucune règle configurée';

  @override
  String activeRulesCount(int active, int total) {
    return '$active/$total règles actives';
  }

  @override
  String get manage => 'Gérer';

  @override
  String connectedCloudsCount(int count) {
    return 'Clouds connectés ($count)';
  }

  @override
  String get connectNewCloud => 'Connecter un nouveau cloud';

  @override
  String get noCloudProvidersConnected => 'Aucun fournisseur cloud connecté';

  @override
  String get connectCloudDescription =>
      'Connectez Google Drive, Dropbox, OneDrive, SFTP ou WebDAV pour synchroniser et explorer vos fichiers.';

  @override
  String get addFirstCloud => 'Ajouter un premier cloud';

  @override
  String vaultOnRemote(String remote) {
    return 'COFFRE SUR $remote';
  }

  @override
  String get disconnectCloudTitle => 'Déconnecter le cloud';

  @override
  String disconnectCloudPrompt(String name) {
    return 'Voulez-vous déconnecter « $name » ? Les identifiants seront supprimés du stockage sécurisé.';
  }

  @override
  String get disconnect => 'Déconnecter';

  @override
  String freeSpace(String space) {
    return '$space libres';
  }

  @override
  String get storage => 'Stockage';

  @override
  String get available => 'Disponible';

  @override
  String get exploreFiles => 'Explorer les fichiers';

  @override
  String get paneLeft => 'Gauche';

  @override
  String get paneRight => 'Droite';

  @override
  String get folderName => 'Nom du dossier';

  @override
  String errorCreatingFolder(String error) {
    return 'Erreur lors de la création du dossier : $error';
  }

  @override
  String get moveAction => 'Déplacement';

  @override
  String get copyAction => 'Copie';

  @override
  String transferBatchStarted(String action, int count, String remote) {
    return '$action de $count éléments vers [$remote] démarré...';
  }

  @override
  String errorTransferring(String error) {
    return 'Erreur lors du transfert : $error';
  }

  @override
  String itemCopiedToClipboard(String name) {
    return '« $name » copié dans le presse-papiers';
  }

  @override
  String itemsCopiedToClipboard(int count) {
    return '$count éléments copiés dans le presse-papiers';
  }

  @override
  String itemCutToClipboard(String name) {
    return '« $name » coupé (prêt à être déplacé)';
  }

  @override
  String itemsCutToClipboard(int count) {
    return '$count éléments coupés (prêts à être déplacés)';
  }

  @override
  String get noFilesSelectedForDownload =>
      'Aucun fichier sélectionné pour le téléchargement.';

  @override
  String downloadingItems(int count) {
    return 'Téléchargement de $count éléments en cours...';
  }

  @override
  String itemsDownloadedSuccess(int count, String path) {
    return '$count éléments téléchargés dans « $path »';
  }

  @override
  String errorStartingDownload(String error) {
    return 'Erreur lors du lancement du téléchargement : $error';
  }

  @override
  String deleteItemsConfirmTitle(int count) {
    return 'Supprimer $count éléments sélectionnés ?';
  }

  @override
  String deleteItemsConfirmPrompt(int count) {
    return 'Êtes-vous sûr de vouloir supprimer définitivement $count éléments sélectionnés du cloud ?';
  }

  @override
  String itemsDeletedSuccess(int count) {
    return '$count éléments supprimés';
  }

  @override
  String errorDeleting(String error) {
    return 'Erreur lors de la suppression : $error';
  }

  @override
  String get uploadCompletedSuccess => 'Téléversement réussi';

  @override
  String errorUploading(String error) {
    return 'Erreur lors du téléversement : $error';
  }

  @override
  String get folderUploadCompletedSuccess => 'Dossier téléversé avec succès';

  @override
  String errorFolderUploading(String error) {
    return 'Erreur lors du téléversement du dossier : $error';
  }

  @override
  String get filesAlreadyInDirectory =>
      'Les fichiers se trouvent déjà dans ce dossier.';

  @override
  String dragDropTransferStarted(String action, int count, String remote) {
    return '$action de $count éléments vers [$remote] démarré...';
  }

  @override
  String errorDragDrop(String error) {
    return 'Erreur lors du glisser-déposer : $error';
  }

  @override
  String get closeSelection => 'Fermer la sélection';

  @override
  String itemsSelectedCount(int count) {
    return '$count sélectionnés';
  }

  @override
  String get deselectAll => 'Tout désélectionner';

  @override
  String copyToRemote(String remote) {
    return 'Copier vers $remote';
  }

  @override
  String moveToRemote(String remote) {
    return 'Déplacer vers $remote';
  }

  @override
  String get moreActions => 'Autres actions';

  @override
  String get downloadSelected => 'Télécharger la sélection';

  @override
  String get copyToClipboard => 'Copier dans le presse-papiers';

  @override
  String get cutToClipboard => 'Couper vers le presse-papiers';

  @override
  String get selectCloud => 'Sélectionner un cloud';

  @override
  String get closeSearch => 'Fermer la recherche';

  @override
  String get uploadFromDevice => 'Téléverser depuis l\'appareil';

  @override
  String get moreOptions => 'Plus d\'options';

  @override
  String get viewGrid => 'Affichage grille';

  @override
  String get viewList => 'Affichage liste';

  @override
  String get multiSelection => 'Sélection multiple';

  @override
  String get sortNameAsc => 'Nom (A-Z)';

  @override
  String get sortNameDesc => 'Nom (Z-A)';

  @override
  String get sortSizeDesc => 'Taille (Grand -> Petit)';

  @override
  String get sortSizeAsc => 'Taille (Petit -> Grand)';

  @override
  String get sortDateDesc => 'Date (Plus récent d\'abord)';

  @override
  String get disableDualPane => 'Désactiver Commander (Panneau unique)';

  @override
  String get enableDualPane => 'Activer Commander (Double panneau)';

  @override
  String itemsInClipboard(int count) {
    return '$count éléments dans le presse-papiers';
  }

  @override
  String get pasteHere => 'Coller ici';

  @override
  String get noResults => 'Aucun résultat';

  @override
  String noMatchingResults(String query) {
    return 'Aucun fichier ou dossier ne correspond à « $query »';
  }

  @override
  String get selectACloud => 'Sélectionnez un cloud';

  @override
  String get selectCloudDescription =>
      'Sélectionnez un fournisseur de cloud dans le menu ci-dessus pour explorer vos fichiers distants.';

  @override
  String optionsForItem(String name) {
    return 'Options pour $name';
  }

  @override
  String get select => 'Sélectionner';

  @override
  String get openWithSystemApp => 'Ouvrir avec l\'application système';

  @override
  String get downloadToLocal => 'Télécharger en local';

  @override
  String get cut => 'Couper (Déplacer)';

  @override
  String get copyPath => 'Copier le chemin';

  @override
  String get info => 'Informations';

  @override
  String generatingShareLink(String name) {
    return 'Génération du lien pour « $name »...';
  }

  @override
  String errorPublicLink(String error) {
    return 'Erreur de lien public : $error';
  }

  @override
  String get noLinkGenerated => 'Aucun lien généré par le fournisseur.';

  @override
  String errorDownloading(String error) {
    return 'Erreur lors du téléchargement : $error';
  }

  @override
  String get renameFolderTitle => 'Renommer le dossier';

  @override
  String get renameFileTitle => 'Renommer le fichier';

  @override
  String errorRenaming(String error) {
    return 'Erreur lors du renommage : $error';
  }

  @override
  String get pathCopiedToClipboard => 'Chemin copié dans le presse-papiers';

  @override
  String itemDetailsPath(String path) {
    return 'Chemin : $path';
  }

  @override
  String itemDetailsType(String type) {
    return 'Type : $type';
  }

  @override
  String itemDetailsSize(String size) {
    return 'Taille : $size';
  }

  @override
  String itemDetailsModified(String date) {
    return 'Date de modification : $date';
  }

  @override
  String get folder => 'Dossier';

  @override
  String get file => 'Fichier';

  @override
  String get selectCloudFirstLeft =>
      'Sélectionnez d\'abord un cloud dans le panneau gauche.';

  @override
  String get selectCloudFirstRight =>
      'Sélectionnez d\'abord un cloud dans le panneau droit.';

  @override
  String get selectDestinationCloudLeft =>
      'Sélectionnez d\'abord un cloud de destination dans le panneau gauche.';

  @override
  String get selectDestinationCloudRight =>
      'Sélectionnez d\'abord un cloud de destination dans le panneau droit.';

  @override
  String get noFilesToTransfer =>
      'Aucun fichier présent ou sélectionné à transférer.';

  @override
  String transferStarted(String action, int count, String src, String dst) {
    return '$action de $count éléments de [$src] vers [$dst] démarré...';
  }

  @override
  String get swapPanesTooltip => 'Intervertir les panneaux (<->)';

  @override
  String get refreshBothPanesTooltip => 'Actualiser les deux panneaux';

  @override
  String get copyRight => 'Copier vers la droite ->';

  @override
  String get moveRight => 'Déplacer vers la droite ->';

  @override
  String get copyLeft => '<- Copier vers la gauche';

  @override
  String get moveLeft => '<- Déplacer vers la gauche';

  @override
  String copyRightWithCount(int count) {
    return 'Copier vers la droite ($count) ->';
  }

  @override
  String moveRightWithCount(int count) {
    return 'Déplacer vers la droite ($count) ->';
  }

  @override
  String copyLeftWithCount(int count) {
    return '<- Copier vers la gauche ($count)';
  }

  @override
  String moveLeftWithCount(int count) {
    return '<- Déplacer vers la gauche ($count)';
  }

  @override
  String get deleteRuleTitle => 'Supprimer la règle';

  @override
  String deleteRulePrompt(String name) {
    return 'Voulez-vous vraiment supprimer la règle « $name » ? Les fichiers locaux et distants seront conservés.';
  }

  @override
  String get syncAll => 'Tout synchroniser';

  @override
  String get newRuleTooltip => 'Nouvelle règle';

  @override
  String get backupBannerTitle =>
      'Sauvegarde continue et synchronisation cloud';

  @override
  String get backupBannerSubtitle =>
      'Configurez des synchronisations planifiées entre dossiers locaux et clouds distants.';

  @override
  String get noActiveRules => 'Aucune règle active';

  @override
  String get noActiveRulesSubtitle =>
      'Créez votre première règle pour sauvegarder automatiquement depuis votre appareil vers Google Drive, Dropbox, SFTP ou tout autre cloud.';

  @override
  String get createNewRule => 'Créer une règle';

  @override
  String get ruleOptionsTooltip => 'Options de la règle';

  @override
  String get syncNow => 'Synchroniser maintenant';

  @override
  String get statusWaiting => 'En attente';

  @override
  String get statusInProgress => 'En cours...';

  @override
  String get statusCompleted => 'Terminé';

  @override
  String get statusFailed => 'Erreur';

  @override
  String get editRuleTitle => 'Modifier la règle de sauvegarde';

  @override
  String get newRuleTitle => 'Nouvelle règle de synchronisation';

  @override
  String get ruleDialogSubtitle =>
      'Configurez la sauvegarde automatique entre un dossier local et le cloud.';

  @override
  String get ruleNameOptional => 'Nom de la règle (facultatif)';

  @override
  String get ruleNameHint => 'ex. Sauvegarde Photos DCIM ou Documents Travail';

  @override
  String get sourceLocalFolder => 'Dossier source local';

  @override
  String get sourceLocalFolderHint =>
      '/storage/emulated/0/DCIM ou /home/utilisateur/Images';

  @override
  String get browseFolders => 'Parcourir les dossiers';

  @override
  String get selectLocalFolderError =>
      'Veuillez saisir ou sélectionner un dossier local';

  @override
  String get noCloudsConfiguredSync =>
      'Aucun cloud configuré. Configurez un compte cloud depuis l\'accueil avant de continuer.';

  @override
  String get remoteDestinationPath => 'Chemin distant de destination';

  @override
  String get syncMode => 'Mode de synchronisation';

  @override
  String get syncModeCopy => 'Sauvegarde incrémentielle';

  @override
  String get syncModeCopyDesc =>
      'Téléverse les fichiers nouveaux et modifiés en conservant toujours les fichiers existants sur le cloud.';

  @override
  String get syncModeSync => 'Synchronisation miroir';

  @override
  String get syncModeSyncDesc =>
      'Rend la destination distante identique au dossier local (les fichiers supprimés localement sont supprimés du cloud).';

  @override
  String get syncFrequency => 'Fréquence d\'exécution';

  @override
  String get freqManual => 'Manuelle (sur demande uniquement)';

  @override
  String get freq15Min => 'Toutes les 15 minutes';

  @override
  String get freq30Min => 'Toutes les 30 minutes';

  @override
  String get freqHourly => 'Toutes les heures';

  @override
  String get freq6Hours => 'Toutes les 6 heures';

  @override
  String get freq12Hours => 'Toutes les 12 heures';

  @override
  String get freqDaily => 'Chaque jour (24 heures)';

  @override
  String get activateRuleImmediately => 'Activer la règle immédiatement';

  @override
  String get activateRuleImmediatelyDesc =>
      'La synchronisation s\'exécutera en arrière-plan selon l\'intervalle spécifié';

  @override
  String get updateRule => 'Mettre à jour';

  @override
  String get saveRule => 'Enregistrer la règle';

  @override
  String get selectCloudProvider => 'Sélectionner le fournisseur de cloud :';

  @override
  String get cloudAccountName => 'Nom du compte cloud';

  @override
  String get cloudAccountNameHint =>
      'ex. GoogleDrive, TravailDropbox (sans espaces)';

  @override
  String get enterNameError => 'Veuillez saisir un nom';

  @override
  String get noSpacesOrColons => 'Les espaces et « : » ne sont pas autorisés';

  @override
  String get oauthMode => 'Mode Client ID (OAuth2)';

  @override
  String get oauthOfficial => 'UnifyCloud (Officiel / Recommandé)';

  @override
  String get oauthOfficialComingSoon => 'UnifyCloud (Bientôt disponible)';

  @override
  String get oauthRclone => 'Rclone (Quota partagé)';

  @override
  String get oauthCustom => 'Client ID Personnel (Avancé)';

  @override
  String get officialOauthTitle => 'Identifiants officiels UnifyCloud';

  @override
  String get officialOauthDesc =>
      'Identifiants préconfigurés pour se connecter immédiatement avec quota dédié et vitesse maximale.';

  @override
  String get rcloneOauthDesc =>
      'Clés open source partagées de Rclone. Peuvent faire l\'objet de limites de quota ou d\'erreurs 403 Google.';

  @override
  String get customClientId => 'Client ID';

  @override
  String get customClientSecret => 'Client Secret';

  @override
  String get selectVaultDestination =>
      'Sélectionnez le cloud de destination pour le coffre';

  @override
  String get vaultPasswordRequired =>
      'Le mot de passe de chiffrement est obligatoire';

  @override
  String get vaultPasswordsDoNotMatch =>
      'Les mots de passe ne correspondent pas';

  @override
  String errorAddingRemote(String error) {
    return 'Erreur lors de l\'ajout du cloud : $error';
  }

  @override
  String get fileNameEncryption => 'Chiffrement des noms de fichiers';

  @override
  String get encryptStandard =>
      'Standard (Noms entièrement chiffrés - Recommandé)';

  @override
  String get encryptObscure => 'Obfuscation simple (Conserve les extensions)';

  @override
  String get encryptOff => 'Désactivé (Noms visibles en clair)';

  @override
  String get encryptFolderNames => 'Chiffrer également les noms de dossiers';

  @override
  String get encryptFolderNamesDesc =>
      'Masque complètement la structure des répertoires sur le cloud';

  @override
  String get connectCloud => 'Connecter le cloud';

  @override
  String get reopenAuth => 'Rouvrir';

  @override
  String get linkCopiedToClipboard => 'Lien copié dans le presse-papiers !';

  @override
  String errorOpenBrowserGeneric(String error) {
    return 'Impossible d\'ouvrir le navigateur : $error';
  }

  @override
  String get shareableLinkTitle => 'Lien de partage';

  @override
  String shareLinkAccessDescription(String item) {
    return 'Toute personne disposant de ce lien pourra accéder à $item :';
  }

  @override
  String get open => 'Ouvrir';

  @override
  String activeTransfersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transferts actifs',
      one: '1 transfert actif',
    );
    return '$_temp0';
  }

  @override
  String transfersQueueCount(int count) {
    return 'File de transfert ($count)';
  }

  @override
  String get noTransfersInProgress => 'Aucun transfert en cours';

  @override
  String get transfersEmptySubtitle =>
      'Tous les fichiers téléchargés ou téléversés apparaîtront ici';

  @override
  String get cancelled => 'Annulé';

  @override
  String get appLockedTitle => 'Application verrouillée';

  @override
  String get unlockWithBiometrics => 'Déverrouiller avec la biométrie';

  @override
  String get pinMustBe6Digits =>
      'Le code PIN doit comporter exactement 6 chiffres';

  @override
  String get pinIncorrect => 'Code PIN incorrect. Réessayez.';

  @override
  String get pinsDoNotMatch => 'Les codes PIN ne correspondent pas. Réessayez.';

  @override
  String get pinStepOld => 'Saisissez votre code PIN actuel pour continuer.';

  @override
  String get pinStepNew => 'Saisissez votre nouveau code PIN à 6 chiffres.';

  @override
  String get pinStepConfirm =>
      'Ressaisissez le nouveau code PIN pour confirmer.';

  @override
  String get pinStepVerify =>
      'Saisissez votre code PIN pour confirmer l\'opération.';

  @override
  String get pinTitleSetup => 'Définir le code PIN de sécurité';

  @override
  String get pinTitleChange => 'Modifier le code PIN de sécurité';

  @override
  String get pinTitleVerify => 'Vérification de sécurité';

  @override
  String get pinContinue => 'Continuer';

  @override
  String get errorDetails => 'Détails de l\'erreur';

  @override
  String get errorDetailsCopied =>
      'Détails de l\'erreur copiés dans le presse-papiers';

  @override
  String get collapse => 'Réduire';

  @override
  String get expand => 'Développer';

  @override
  String get copyError => 'Copier l\'erreur';

  @override
  String get errorNetwork =>
      'Connexion absente ou instable. Vérifiez votre connexion Internet et réessayez.';

  @override
  String get errorDiskSpace =>
      'Espace de stockage insuffisant ou disque plein. Libérez de la mémoire pour continuer.';

  @override
  String get errorAuthExpired =>
      'Session ou jeton expiré/révoqué. Reconnectez votre compte.';

  @override
  String get errorNotFound =>
      'Élément ou dossier introuvable sur le fournisseur de cloud.';

  @override
  String get errorPermissionDenied =>
      'Permission refusée pour cette opération sur le cloud.';

  @override
  String get errorGeneric => 'Une erreur est survenue lors de l\'opération.';

  @override
  String get desktopAndSystem => 'Bureau et système';

  @override
  String get desktopAndSystemSubtitle =>
      'Démarrage automatique, exécution en arrière-plan et zone de notification';

  @override
  String get autostartOnBoot => 'Lancer au démarrage du système';

  @override
  String get autostartOnBootSubtitle =>
      'Lancer automatiquement UnifyCloud en arrière-plan à la connexion';

  @override
  String get minimizeToTray => 'Réduire dans la zone de notification';

  @override
  String get minimizeToTraySubtitle =>
      'Garder UnifyCloud actif en arrière-plan à la fermeture de la fenêtre';

  @override
  String get trayStatusIdle => 'Inactif (aucun transfert actif)';

  @override
  String trayStatusActive(int count, String speed) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transferts actifs ($speed)',
      one: '1 transfert actif ($speed)',
    );
    return '$_temp0';
  }

  @override
  String get trayShowWindow => 'Afficher UnifyCloud';

  @override
  String get trayHideWindow => 'Réduire dans la zone de notification';

  @override
  String get trayQuit => 'Quitter UnifyCloud';

  @override
  String get trayTooltip => 'UnifyCloud - Gestionnaire de stockage cloud';

  @override
  String trayStatusLine(String status) {
    return 'Statut : $status';
  }

  @override
  String get bgNotificationInitialTitle => 'Transferts UnifyCloud';

  @override
  String get bgNotificationInitialContent =>
      'Gestion des transferts en arrière-plan...';

  @override
  String bgNotificationProgressContent(String speed, int percentage) {
    return '$speed • $percentage% terminé';
  }

  @override
  String get bgNotificationIdleContent =>
      'Tous les transferts ont été terminés.';

  @override
  String get pinTitleConfirm => 'Confirmer le code PIN';

  @override
  String get pinTitleEnterCurrent => 'Saisir le PIN actuel';

  @override
  String get pinTitleNew => 'Nouveau code PIN';

  @override
  String get pinTitleConfirmNew => 'Confirmer le nouveau PIN';

  @override
  String get pinStepSetupNew =>
      'Créez un code numérique à 6 chiffres pour protéger l\'application.';

  @override
  String get pinStepSetupConfirm =>
      'Saisissez à nouveau le code PIN pour le confirmer.';

  @override
  String pinTooManyAttempts(int seconds) {
    return 'Trop de tentatives échouées. Réessayez dans $seconds s.';
  }

  @override
  String pinVerificationError(String error) {
    return 'Erreur lors de la vérification : $error';
  }

  @override
  String get biometricAuthReason =>
      'Authentifiez-vous pour accéder à UnifyCloud';

  @override
  String syncRulesCount(int count) {
    return 'Règles de synchronisation ($count)';
  }

  @override
  String get noSyncRulesEmptyDesc =>
      'Créez une règle pour sauvegarder des dossiers locaux, mettre en miroir un dossier distant sur votre appareil ou synchroniser dans les deux sens — à intervalle régulier, chaque jour à heure fixe ou à la demande.';

  @override
  String get neverSynced => 'Jamais synchronisé';

  @override
  String get lastSyncNow => 'Dernière synchro : à l\'instant';

  @override
  String lastSyncMinutesAgo(int minutes) {
    return 'Dernière synchro : il y a $minutes min';
  }

  @override
  String lastSyncHoursAgo(int hours) {
    return 'Dernière synchro : il y a $hours h';
  }

  @override
  String lastSyncDate(String date) {
    return 'Dernière synchro : $date';
  }

  @override
  String localFolderNotFound(String path) {
    return 'Dossier local introuvable : $path';
  }

  @override
  String get selectDestinationCloudError =>
      'Sélectionnez un cloud de destination';

  @override
  String get remoteDestinationPathHint => 'Sauvegarde/Photos ou /';

  @override
  String get enterDestinationPathError => 'Saisissez un chemin de destination';

  @override
  String get activateRuleManualOnlyDesc =>
      'Si désactivée, la règle ne pourra être lancée que manuellement.';

  @override
  String get presetPhotosDcim => 'Photos (DCIM)';

  @override
  String get presetPictures => 'Images';

  @override
  String get presetDocuments => 'Documents';

  @override
  String get presetDownloads => 'Téléchargements';

  @override
  String defaultBackupRuleName(String name) {
    return 'Sauvegarde $name';
  }

  @override
  String defaultSyncRuleName(String name) {
    return 'Synchronisation $name';
  }

  @override
  String get folderFallbackName => 'Dossier';

  @override
  String get providerLocalName => 'Disque local';

  @override
  String get providerCryptName => 'Chiffrement E2E (Crypt)';

  @override
  String get providerSubtitleDrive => 'Stockage cloud OAuth2';

  @override
  String get providerSubtitleDropbox =>
      'Synchronisation et partage de fichiers';

  @override
  String get providerSubtitleOneDrive => 'Stockage personnel et professionnel';

  @override
  String get providerSubtitleWebdav => 'Cloud auto-hébergé ou professionnel';

  @override
  String get providerSubtitleSftp => 'Serveur distant sécurisé';

  @override
  String get providerSubtitleS3 => 'Compartiment de stockage objet';

  @override
  String get providerSubtitleLocal => 'Dossier local du système';

  @override
  String get providerSubtitleCrypt =>
      'Chiffrez fichiers et noms en AES-256 sur tout cloud';

  @override
  String get noUnifyCloudClientId =>
      'Aucun Client ID UnifyCloud disponible pour ce fournisseur. Utilisez Rclone ou un Client ID personnel.';

  @override
  String get noRcloneClientId =>
      'Aucun Client ID Rclone disponible pour ce fournisseur. Utilisez un Client ID personnel.';

  @override
  String get enterClientIdForOauth =>
      'Saisissez le Client ID pour lancer la connexion OAuth2';

  @override
  String get oauthStartingLocalServer =>
      'Démarrage du serveur local de connexion...';

  @override
  String get oauthBrowserOpened =>
      'Navigateur ouvert. En attente d\'autorisation...';

  @override
  String get oauthBrowserNotSupported =>
      'Ouverture automatique non prise en charge. Ouvrez ou copiez le lien ci-dessous dans votre navigateur :';

  @override
  String get oauthCompletedSuccess => 'Authentification réussie !';

  @override
  String oauthErrorPrefix(String error) {
    return 'Erreur OAuth : $error';
  }

  @override
  String get officialOauthActionDesc =>
      'Connexion rapide et vérifiée avec les identifiants dédiés UnifyCloud. Cliquez sur « Lancer la connexion dans le navigateur » sans configuration manuelle.';

  @override
  String get rcloneOauthTitle => 'Client ID public Rclone';

  @override
  String get rcloneOauthWarningDesc =>
      'Peut subir des ralentissements ou limitations de quota.';

  @override
  String get customOauthGuideInfo =>
      'Créez vos propres identifiants : consultez docs/oauth_setup_guide.md pour le guide étape par étape.';

  @override
  String get customGoogleClientIdLabel => 'Client ID Google personnel';

  @override
  String get customOauthClientIdLabel => 'Client ID personnel (OAuth2)';

  @override
  String get customGoogleClientIdHint => 'ex. xxxxx.apps.googleusercontent.com';

  @override
  String get enterYourClientIdError => 'Saisissez votre Client ID';

  @override
  String get customClientSecretOptional => 'Client Secret (Facultatif)';

  @override
  String get authenticating => 'Authentification en cours...';

  @override
  String get startBrowserLogin =>
      'Lancer la connexion dans le navigateur (OAuth2)';

  @override
  String get browserLaunchedOrCopy =>
      'Navigateur lancé (ou copiez le lien ci-dessous)';

  @override
  String get copyLinkToCompleteLogin =>
      'Copiez le lien pour terminer la connexion dans votre navigateur';

  @override
  String get copyLinkAndPasteHint =>
      'Lien copié dans le presse-papiers ! Collez-le dans votre navigateur.';

  @override
  String get tokenJsonLabel => 'Jeton JSON (généré ou collé)';

  @override
  String get webdavUrlLabel => 'URL WebDAV / Nextcloud';

  @override
  String get s3EndpointLabel => 'Point de terminaison S3';

  @override
  String get sftpHostLabel => 'Hôte / Serveur SFTP';

  @override
  String get requiredFieldError => 'Champ obligatoire';

  @override
  String get s3AccessKeyId => 'Access Key ID';

  @override
  String get usernameLabel => 'Nom d\'utilisateur';

  @override
  String get s3SecretAccessKey => 'Secret Access Key';

  @override
  String get passwordLabel => 'Mot de passe';

  @override
  String get localProviderInfo =>
      'Le fournisseur local vous permet de parcourir et de copier des fichiers vers ou depuis votre appareil.';

  @override
  String get e2eEncryptionTitle =>
      'Chiffrement de bout en bout côté client (AES-256)';

  @override
  String get e2eEncryptionDesc =>
      'Les fichiers et leurs noms sont chiffrés sur votre appareil avant leur envoi vers le cloud. Même le fournisseur cloud ne peut pas les lire.';

  @override
  String get noTargetCloudForVault =>
      'Aucun cloud de destination disponible. Connectez d\'abord un autre cloud (ex. Google Drive, OneDrive ou Disque local) pour y créer un coffre chiffré.';

  @override
  String get vaultTargetCloudLabel => 'Cloud de destination *';

  @override
  String get vaultTargetCloudHelper =>
      'Le cloud où seront stockés les fichiers chiffrés';

  @override
  String get vaultTargetPathLabel => 'Chemin ou dossier de destination';

  @override
  String get vaultTargetPathHint => 'ex. coffre ou donnees_secretes';

  @override
  String get vaultTargetPathHelper =>
      'Dossier sur le cloud distant où enregistrer les fichiers chiffrés (facultatif)';

  @override
  String get vaultMasterPasswordLabel =>
      'Mot de passe de chiffrement (Mot de passe principal) *';

  @override
  String get vaultMasterPasswordHelper =>
      'Conservez-le précieusement : sans lui, les fichiers ne pourront pas être récupérés';

  @override
  String get vaultEnterPasswordError =>
      'Saisissez le mot de passe de chiffrement';

  @override
  String get vaultConfirmPasswordRequired => 'Confirmer le mot de passe *';

  @override
  String get vaultConfirmPasswordError => 'Confirmez le mot de passe';

  @override
  String get vaultSaltOptionalLabel =>
      'Salt / Mot de passe secondaire (Facultatif)';

  @override
  String get vaultSaltHelper =>
      'Ajoute une sécurité supplémentaire contre les attaques par force brute';

  @override
  String oauthPortOccupied(int port) {
    return 'Le port $port est déjà utilisé par un autre processus. Fermez toute session Rclone ou navigateur ouverte et réessayez.';
  }

  @override
  String get oauthHtmlSuccessTitle => 'UnifyCloud - Authentifié';

  @override
  String get oauthHtmlSuccessHeading => 'Authentification réussie !';

  @override
  String get oauthHtmlSuccessBody =>
      'Vous pouvez fermer cet onglet et revenir à l\'application UnifyCloud.';

  @override
  String get oauthHtmlErrorTitle => 'UnifyCloud - Erreur';

  @override
  String get oauthHtmlErrorHeading => 'Erreur d\'authentification';

  @override
  String get oauthInvalidState => 'Paramètre d\'état OAuth invalide.';

  @override
  String get oauthInvalidCode => 'Code d\'autorisation invalide.';

  @override
  String get folderDownloadUnsupported =>
      'Le téléchargement direct de dossiers n’est pas pris en charge. Sélectionnez des fichiers individuels.';

  @override
  String downloadingSingleItem(String name) {
    return 'Téléchargement démarré pour « $name »...';
  }

  @override
  String downloadingMultipleItems(int count) {
    return 'Lancement du téléchargement pour $count fichiers...';
  }

  @override
  String filesAddedToDownloadQueue(int count) {
    return '$count fichiers ajoutés à la file de téléchargement.';
  }

  @override
  String filesAddedToDownloadQueueWithSkipped(int count, int dirs) {
    return '$count fichiers ajoutés à la file de téléchargement ($dirs dossiers exclus).';
  }

  @override
  String get deleteSingleFolderTitle => 'Supprimer le dossier ?';

  @override
  String get deleteSingleFileTitle => 'Supprimer le fichier ?';

  @override
  String deleteSingleItemPrompt(String name) {
    return 'Êtes-vous sûr de vouloir supprimer définitivement « $name » ?';
  }

  @override
  String get itemDeletedSuccess => 'Élément supprimé';

  @override
  String get sortDateAsc => 'Date (Plus ancien d\'abord)';

  @override
  String get sortByTooltip => 'Trier par';

  @override
  String filesAddedToUploadQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fichiers ajoutés à la file de téléversement',
      one: '1 fichier ajouté à la file de téléversement',
    );
    return '$_temp0';
  }

  @override
  String folderAddedToUploadQueue(int count) {
    return 'Dossier ajouté au téléversement ($count fichiers en file)';
  }

  @override
  String dragDropInProgress(String action, int count, String src, String dst) {
    return '$action de $count éléments de [$src] vers [$dst] en cours...';
  }

  @override
  String get copySelected => 'Copier la sélection';

  @override
  String get cutSelected => 'Couper la sélection';

  @override
  String get searchFilesHint => 'Rechercher des fichiers ou dossiers...';

  @override
  String get e2eActiveTooltip =>
      'Chiffrement de bout en bout actif (AES-256)\nFichiers et dossiers chiffrés côté client';

  @override
  String get disableDualPaneTooltip => 'Désactiver le double panneau';

  @override
  String get enableDualPaneTooltip => 'Activer le double panneau (Commander)';

  @override
  String dropToCopyTo(String remote) {
    return 'Déposez pour copier vers [$remote]';
  }

  @override
  String get destinationFallback => 'destination';

  @override
  String clipboardBannerSingle(String action, String name, String remote) {
    return '$action : « $name » depuis [$remote]';
  }

  @override
  String clipboardBannerMultiple(String action, int count, String remote) {
    return '$action : $count éléments depuis [$remote]';
  }

  @override
  String transferStartedSingle(String name) {
    return 'Transfert démarré pour « $name »';
  }

  @override
  String transfersStartedCount(int count) {
    return '$count transferts démarrés';
  }

  @override
  String get noCloudSelectedTitle => 'Aucun cloud sélectionné';

  @override
  String get noCloudSelectedSubtitle =>
      'Sélectionnez un cloud dans le menu ci-dessus.';

  @override
  String loadingFilesFromRemote(String remote) {
    return 'Chargement des fichiers depuis $remote...';
  }

  @override
  String loadingFolder(String folder) {
    return 'Chargement de $folder...';
  }

  @override
  String get readingDirectory => 'Lecture du répertoire en cours...';

  @override
  String downloadStartedSavedTo(String path) {
    return 'Téléchargement démarré : enregistrement dans $path';
  }

  @override
  String get noCloudSelected => 'Aucun cloud sélectionné.';

  @override
  String get noLinkReturnedByProvider =>
      'Aucun lien renvoyé par le fournisseur.';

  @override
  String get publicLinksNotSupported =>
      'Ce fournisseur cloud ne prend pas en charge la création de liens publics.';

  @override
  String errorCreatingShareLink(String error) {
    return 'Erreur lors de la création du lien : $error';
  }

  @override
  String get newNameLabel => 'Nouveau nom';

  @override
  String itemDetailsSizeWithBytes(String size, int bytes) {
    return 'Taille : $size ($bytes octets)';
  }

  @override
  String get shareLinkAccessFile =>
      'Toute personne disposant de ce lien pourra accéder à ce fichier :';

  @override
  String get shareLinkAccessFolder =>
      'Toute personne disposant de ce lien pourra accéder à ce dossier :';

  @override
  String get invalidUrlOrBrowser =>
      'URL invalide ou impossible d\'ouvrir le navigateur.';

  @override
  String noAppToOpenFile(String name) {
    return 'Aucune application installée pour ouvrir « $name ».';
  }

  @override
  String get permissionDeniedOpenFile =>
      'Permission refusée pour ouvrir le fichier avec l\'application système.';

  @override
  String get noDefaultAppFound =>
      'Aucune application par défaut trouvée pour ouvrir ce fichier.';

  @override
  String unableToOpenFile(String error) {
    return 'Impossible d\'ouvrir le fichier : $error';
  }

  @override
  String downloadingForExternalOpen(String name) {
    return 'Téléchargement de « $name » pour ouverture externe...';
  }

  @override
  String errorOpeningFile(String error) {
    return 'Erreur lors de l\'ouverture du fichier : $error';
  }

  @override
  String get selectFilesToUpload =>
      'Sélectionnez les fichiers à téléverser dans le Cloud';

  @override
  String get selectFolderToUpload =>
      'Sélectionnez le dossier à téléverser dans le Cloud';

  @override
  String get copyRightCompact => 'Copier ->';

  @override
  String copyRightCountCompact(int count) {
    return 'Copier ($count) ->';
  }

  @override
  String get moveRightCompact => 'Déplacer ->';

  @override
  String moveRightCountCompact(int count) {
    return 'Déplacer ($count) ->';
  }

  @override
  String get copyLeftCompact => '<- Copier';

  @override
  String copyLeftCountCompact(int count) {
    return '<- Copier ($count)';
  }

  @override
  String get moveLeftCompact => '<- Déplacer';

  @override
  String moveLeftCountCompact(int count) {
    return '<- Déplacer ($count)';
  }

  @override
  String get clear => 'Effacer';

  @override
  String get noRecentTransfers => 'Aucun transfert récent';

  @override
  String get recentTransfersSubtitle =>
      'Les téléchargements, téléversements et copies cloud apparaîtront ici.';

  @override
  String completedWithProgress(String progress) {
    return 'Terminé • $progress';
  }

  @override
  String transferFailedError(String error) {
    return 'Erreur : $error';
  }

  @override
  String get transferFailedFallback => 'Échec du transfert';

  @override
  String get cancelledByUser => 'Annulé par l\'utilisateur';

  @override
  String get localLocation => 'Local';

  @override
  String get moveToBadge => 'Déplacer vers';

  @override
  String get copyToBadge => 'Copier vers';

  @override
  String get copiedExclamation => 'Copié !';

  @override
  String get running => 'En cours';

  @override
  String get uploadChooseTypePrompt =>
      'Choisissez ce que vous souhaitez téléverser :';

  @override
  String get longPressActionTitle => 'Action d\'appui long';

  @override
  String get longPressActionSelect => 'Sélectionner';

  @override
  String get longPressActionSelectDesc =>
      'Un appui long sur un élément active la sélection multiple.';

  @override
  String get longPressActionMove => 'Déplacer (Glisser)';

  @override
  String get longPressActionMoveDesc =>
      'Un appui long sur un élément permet de le glisser vers un dossier ou l\'autre panneau pour le déplacer.';

  @override
  String get longPressActionMenu => 'Menu d\'actions';

  @override
  String get longPressActionMenuDesc =>
      'Un appui long sur un élément ouvre son menu d\'actions (ouvrir, télécharger, renommer, supprimer).';

  @override
  String get longPressActionCut => 'Couper';

  @override
  String get longPressActionCutDesc =>
      'Un appui long sur un élément le coupe dans le presse-papiers pour le déplacer ailleurs.';

  @override
  String get pinnedFavorites => 'Favoris';

  @override
  String get noPinnedFavoritesHint =>
      'Épinglez des fichiers ou dossiers depuis l\'Explorateur pour les garder ici.';

  @override
  String get pinToHome => 'Épingler à l\'accueil';

  @override
  String get unpinFromHome => 'Retirer de l\'accueil';

  @override
  String pinnedToHomeFeedback(String name) {
    return '\"$name\" épinglé à l\'accueil';
  }

  @override
  String unpinnedFromHomeFeedback(String name) {
    return '\"$name\" retiré de l\'accueil';
  }

  @override
  String get openContainingFolder => 'Ouvrir le dossier dans l\'Explorateur';

  @override
  String remoteNotConnected(String remote) {
    return 'Le cloud \"$remote\" n\'est plus connecté';
  }

  @override
  String get androidStoragePermissionTitle =>
      'Accès à tous les fichiers requis';

  @override
  String get androidStoragePermissionDesc =>
      'Android masque les fichiers locaux tant que l\'\"Accès à tous les fichiers\" n\'est pas accordé à UnifyCloud. Les dossiers restent visibles, mais les fichiers n\'apparaissent pas.';

  @override
  String get grantPermission => 'Autoriser';

  @override
  String get refreshCurrentFolder => 'Actualiser le dossier';

  @override
  String get globalSearch => 'Recherche globale';

  @override
  String get currentFolderScope => 'Dossier actuel';

  @override
  String get globalSearchHint =>
      'Rechercher dans les clouds (ex. rapport ou *.pdf)...';

  @override
  String get searchAction => 'Rechercher';

  @override
  String get stopSearch => 'Arrêter';

  @override
  String get allClouds => 'Tous les clouds';

  @override
  String get fileTypeFilter => 'Type';

  @override
  String get fileTypeAll => 'Tous les types';

  @override
  String get fileTypeDocuments => 'Documents';

  @override
  String get fileTypeImages => 'Images';

  @override
  String get fileTypeVideos => 'Vidéos';

  @override
  String get fileTypeAudio => 'Audio';

  @override
  String get fileTypeArchives => 'Archives';

  @override
  String get fileTypeCustom => 'Personnalisé (.ext)';

  @override
  String get customExtensionsTitle => 'Extensions personnalisées';

  @override
  String get customExtensionsHint => 'ex. .pdf, .docx, .log';

  @override
  String get sizeFilter => 'Taille';

  @override
  String get sizeAny => 'Toute taille';

  @override
  String get sizeUnder1Mb => '< 1 Mo';

  @override
  String get size1To100Mb => '1–100 Mo';

  @override
  String get sizeOver100Mb => '> 100 Mo';

  @override
  String get sizeOver1Gb => '> 1 Go';

  @override
  String get depthFilter => 'Profondeur';

  @override
  String get depthUnlimited => 'Illimitée';

  @override
  String depthLevel(int depth) {
    return 'Profondeur max $depth';
  }

  @override
  String get includeFoldersChip => 'Dossiers';

  @override
  String scanningProgress(String remote, int files, int dirs) {
    return 'Analyse de $remote • $files fichiers, $dirs dossiers';
  }

  @override
  String scanningAllProgress(int files, int dirs) {
    return 'Analyse des clouds • $files fichiers, $dirs dossiers';
  }

  @override
  String searchResultsSummary(int count, int files, int dirs) {
    return '$count résultats ($files fichiers, $dirs dossiers analysés)';
  }

  @override
  String searchTruncatedNotice(int count) {
    return 'Affichage des $count premiers résultats. Affinez votre recherche ou vos filtres.';
  }

  @override
  String searchWarningsTitle(int count) {
    return 'Avertissements partiels ($count)';
  }

  @override
  String get globalSearchEmptyPrompt =>
      'Saisissez un nom, un motif glob (ex. *.pdf) ou sélectionnez des filtres pour rechercher dans tous vos clouds.';

  @override
  String get globalSearchNoResults =>
      'Aucun fichier ne correspond à votre recherche globale.';

  @override
  String get searchCancelledLabel => 'Recherche arrêtée';

  @override
  String get openAction => 'Ouvrir';

  @override
  String get notifChannelTransfersName => 'Transferts actifs';

  @override
  String get notifChannelTransfersDesc =>
      'Notifications persistantes pendant les envois et téléchargements.';

  @override
  String get notifChannelResultsName => 'Transferts terminés';

  @override
  String get notifChannelResultsDesc =>
      'Résumés à la fin des transferts de fichiers.';

  @override
  String get notifChannelErrorsName => 'Erreurs et rapports';

  @override
  String get notifChannelErrorsDesc =>
      'Alertes en cas d\'échec ou d\'erreur critique.';

  @override
  String notifDownloadingSingle(String fileName) {
    return 'Téléchargement de $fileName';
  }

  @override
  String notifDownloadingMultiple(int count) {
    return 'Téléchargement de $count fichiers';
  }

  @override
  String notifUploadingSingle(String fileName) {
    return 'Envoi de $fileName';
  }

  @override
  String notifUploadingMultiple(int count) {
    return 'Envoi de $count fichiers';
  }

  @override
  String notifDownloadCompletedSingle(String fileName) {
    return '$fileName téléchargé';
  }

  @override
  String notifDownloadCompletedMultiple(int count) {
    return '$count fichiers téléchargés';
  }

  @override
  String notifUploadCompletedSingle(String fileName) {
    return '$fileName envoyé';
  }

  @override
  String notifUploadCompletedMultiple(int count) {
    return '$count fichiers envoyés';
  }

  @override
  String notifTransfersCompletedSummary(int count) {
    return '$count transferts terminés';
  }

  @override
  String transferFailedNotificationTitle(String fileName) {
    return 'Échec du transfert : $fileName';
  }

  @override
  String get criticalErrorNotificationTitle =>
      'Erreur inattendue d\'UnifyCloud';

  @override
  String get notifTapToReportIssue => 'Appuyez pour signaler sur GitLab';

  @override
  String get reportIssue => 'Signaler';

  @override
  String get reportIssueTitle => 'Signaler un problème sur GitLab';

  @override
  String get reportIssuePrivacyNote =>
      'Vérifiez les diagnostics ci-dessous avant d\'ouvrir GitLab. Les jetons, mots de passe et sels sont masqués automatiquement.';

  @override
  String get openGitLabIssue => 'Ouvrir un ticket GitLab';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get transferNotificationsTitle => 'Notifications de transfert';

  @override
  String get transferNotificationsSubtitle =>
      'Afficher les résumés de fin d\'envoi et de téléchargement';

  @override
  String get errorNotificationsTitle => 'Alertes d\'erreurs critiques';

  @override
  String get errorNotificationsSubtitle =>
      'Alerter en cas d\'échec ou de plantage avec lien vers GitLab';

  @override
  String get syncNotificationsTitle => 'Notifications de synchronisation';

  @override
  String get syncNotificationsSubtitle =>
      'Afficher la progression et les résumés des synchronisations manuelles et planifiées';

  @override
  String get notifChannelSyncName => 'Synchronisation et Sauvegarde';

  @override
  String get notifChannelSyncDesc =>
      'Affiche la progression et les résultats des règles de synchronisation';

  @override
  String notifSyncInProgressTitle(String ruleName) {
    return 'Synchronisation : $ruleName';
  }

  @override
  String notifSyncCompletedTitle(String ruleName) {
    return 'Synchronisation terminée : $ruleName';
  }

  @override
  String notifSyncFailedTitle(String ruleName) {
    return 'Échec de synchronisation : $ruleName';
  }

  @override
  String notifAuthExpiredTitle(String remoteName) {
    return 'Session expirée : $remoteName';
  }

  @override
  String get notifAuthExpiredBody =>
      'Session cloud expirée ou révoquée. Appuyez pour vérifier vos comptes.';

  @override
  String get explorerBatchDeleteErrorTitle => 'Échec de la suppression par lot';

  @override
  String get explorerRenameErrorTitle => 'Échec du renommage';

  @override
  String get startupErrorNotificationTitle => 'Erreur au démarrage du moteur';

  @override
  String get deviceDisksTitle => 'Disques de l\'appareil';

  @override
  String deviceDisksCount(int count) {
    return 'Disques de l\'appareil ($count)';
  }

  @override
  String get noDeviceDisksDetected => 'Aucun disque détecté sur l\'appareil';

  @override
  String get refreshDisksTooltip => 'Actualiser les disques';

  @override
  String get mountKindInternal => 'Interne';

  @override
  String get mountKindUsb => 'USB';

  @override
  String get mountKindSdCard => 'Carte SD';

  @override
  String get mountKindSsd => 'SSD';

  @override
  String get mountKindHdd => 'HDD';

  @override
  String get mountKindExternal => 'Externe';

  @override
  String get localMountRootLabel => 'Chemin du montage / dossier';

  @override
  String get chooseMountOrFolder =>
      'Choisir un volume détecté ou un dossier personnalisé';

  @override
  String get cloudAccountsSection => 'Comptes Cloud';

  @override
  String get deviceDisksSection => 'Disques de l\'appareil';

  @override
  String get showAllDeviceMountsTitle =>
      'Afficher les disques système et en lecture seule';

  @override
  String get showAllDeviceMountsSubtitle =>
      'Inclure les partitions système, non modifiables et en lecture seule dans Disques de l\'appareil';

  @override
  String get readOnlyBadge => 'Lecture seule';

  @override
  String get selectDrivesToSearchTitle =>
      'Sélectionner les lecteurs à rechercher';

  @override
  String get allDrives => 'Tous les lecteurs';

  @override
  String selectedDrivesCount(int count) {
    return '$count lecteurs';
  }

  @override
  String get apply => 'Appliquer';

  @override
  String get syncInterruptedByRestart =>
      'La synchronisation a été interrompue à la fermeture de l\'application. Appuyez sur Synchroniser maintenant pour reprendre.';

  @override
  String get syncProgressLost =>
      'Connexion perdue avec la tâche de synchronisation en arrière-plan.';

  @override
  String get syncDestinationDiskNotConnected =>
      'Le disque de destination n\'est pas connecté ou monté.';

  @override
  String get syncDestinationDiskReadOnly =>
      'Le disque de destination est en lecture seule et ne peut pas être utilisé pour la sauvegarde.';

  @override
  String get syncDeviceDiskOffline => 'Disque déconnecté';

  @override
  String syncFilesProgress(int done, int total) {
    return '$done/$total fichiers';
  }

  @override
  String get syncScanningFiles => 'Analyse des fichiers...';

  @override
  String get syncDirection => 'Sens de synchronisation';

  @override
  String get syncDirLocalToRemote => 'Local → Distant';

  @override
  String get syncDirRemoteToLocal => 'Distant → Local';

  @override
  String get syncDirBidirectional => 'Miroir bidirectionnel';

  @override
  String get syncDirLocalToRemoteDesc =>
      'Copie ou met en miroir les modifications de cet appareil vers le cloud ou un disque externe.';

  @override
  String get syncDirRemoteToLocalDesc =>
      'Télécharge ou met en miroir depuis le cloud ou le disque pour rendre le dossier local identique.';

  @override
  String get syncDirBidirectionalDesc =>
      'Garde les deux dossiers en miroir : modifications, nouveaux fichiers et suppressions sont synchronisés dans les deux sens.';

  @override
  String get syncModeBisync => 'Miroir bidirectionnel';

  @override
  String get syncModeBisyncDesc =>
      'Les modifications et suppressions sont synchronisées dans les deux sens. En cas de conflit, la version la plus récente est conservée avec une copie de l\'autre.';

  @override
  String get syncModeCopyReverseDesc =>
      'Télécharge les fichiers nouveaux et modifiés depuis le distant sans supprimer les fichiers locaux.';

  @override
  String get syncModeSyncReverseDesc =>
      'Rend le dossier local identique au dossier distant (les fichiers supprimés à distance sont supprimés localement).';

  @override
  String get localFolderLabel => 'Dossier local';

  @override
  String get remoteLocationLabel => 'Cloud / Disque de l\'appareil';

  @override
  String get remoteFolderPathLabel => 'Chemin du dossier distant';

  @override
  String get remoteFolderPathHintReverse =>
      'ex. Documents (laisser vide pour la racine)';

  @override
  String get bidirectionalConflictHint =>
      'La première exécution fusionne les deux dossiers sans supprimer de fichiers. Les suivantes synchronisent modifications et suppressions dans les deux sens.';

  @override
  String get freqDailyAt => 'Chaque jour à heure fixe';

  @override
  String freqDailyAtTime(String time) {
    return 'Chaque jour à $time';
  }

  @override
  String get syncScheduledTimeLabel => 'Heure planifiée';

  @override
  String get syncScheduledTimeHint =>
      'Appuyez pour choisir l\'heure d\'exécution quotidienne';

  @override
  String trayStatusSyncing(int count, String detail) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Synchronisation de $count règles ($detail)',
      one: 'Synchronisation ($detail)',
    );
    return '$_temp0';
  }

  @override
  String trayStatusSyncingSimple(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Synchronisation de $count règles',
      one: 'Synchronisation en cours',
    );
    return '$_temp0';
  }

  @override
  String get navigationPrefetchTitle => 'Précharger les sous-dossiers';

  @override
  String get prefetchModeOff => 'Désactivé';

  @override
  String get prefetchModeBalanced => 'Équilibré';

  @override
  String get prefetchModeAggressive => 'Agressif';

  @override
  String get prefetchModeOffDesc =>
      'Charge les dossiers uniquement à l\'ouverture (les dossiers visités restent en cache RAM).';

  @override
  String get prefetchModeBalancedDesc =>
      'Précharge en RAM les sous-dossiers visibles et survolés pour une navigation instantanée.';

  @override
  String get prefetchModeAggressiveDesc =>
      'Précharge davantage de sous-dossiers et de niveaux imbriqués à l\'avance pour une navigation ultra-rapide.';

  @override
  String get previewCacheTitle => 'Politique du cache d\'aperçus';

  @override
  String get previewCacheSubtitle =>
      'Choisissez comment nettoyer les aperçus téléchargés. Les aperçus de coffres chiffrés sont toujours isolés et effacés au verrouillage ou à la fermeture.';

  @override
  String get previewCacheTriggerTime => 'Durée';

  @override
  String get previewCacheTriggerSize => 'Taille du cache';

  @override
  String get previewCacheMaxAgeTitle => 'Conserver les aperçus pendant';

  @override
  String get previewCacheMaxAgeSubtitle =>
      'Supprime les aperçus en cache plus anciens que la durée choisie';

  @override
  String get previewCacheMaxSizeTitle => 'Taille maximale du cache';

  @override
  String get previewCacheMaxSizeSubtitle =>
      'Supprime les aperçus les plus anciens lorsque le cache dépasse cette limite';

  @override
  String get previewCacheCustomOption => 'Personnalisé...';

  @override
  String get previewCacheCustomAgeDialogTitle =>
      'Durée de conservation personnalisée';

  @override
  String get previewCacheCustomAgeHint => 'Heures (1–720)';

  @override
  String get previewCacheCustomAgeError =>
      'Saisissez un nombre entier entre 1 et 720 heures.';

  @override
  String get previewCacheCustomSizeDialogTitle =>
      'Limite de taille du cache personnalisée';

  @override
  String get previewCacheCustomSizeHint => 'Mégaoctets (25–10240)';

  @override
  String get previewCacheCustomSizeError =>
      'Saisissez un nombre entier entre 25 et 10240 Mo.';

  @override
  String get previewCacheClearButton => 'Vider le cache';

  @override
  String get previewCacheClearedFeedback => 'Cache d\'aperçus vidé';

  @override
  String previewCacheHoursValue(int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours heures',
      one: '1 heure',
    );
    return '$_temp0';
  }

  @override
  String previewCacheDaysValue(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days jours',
      one: '1 jour',
    );
    return '$_temp0';
  }

  @override
  String previewCacheMbValue(int mb) {
    return '$mb Mo';
  }

  @override
  String previewCacheGbValue(String gb) {
    return '$gb Go';
  }

  @override
  String get autostartUpdateFailed =>
      'Impossible de modifier le démarrage automatique. Vérifiez les autorisations d\'arrière-plan et réessayez.';

  @override
  String get settingsStorageAndCache => 'Stockage, Téléchargements et Cache';

  @override
  String get settingsStorageAndCacheSubtitle =>
      'Dossier de téléchargement, préchargement et cache d\'aperçus';

  @override
  String get settingsFilesCategorySubtitle =>
      'Fichiers cachés, lecteurs, double volet, raccourcis et gestes';

  @override
  String get settingsNotificationsCategorySubtitle =>
      'Alertes de transferts, synchronisation et erreurs';

  @override
  String get settingsSecurityCategorySubtitle =>
      'Verrouillage, PIN, biométrie et identifiants cloud';

  @override
  String get settingsAboutCategorySubtitle =>
      'Version, licence, wiki, site web et soutien';

  @override
  String get settingsSearchHint => 'Rechercher un paramètre...';

  @override
  String get settingsSearchEmpty =>
      'Aucun paramètre ne correspond à votre recherche';

  @override
  String get settingsThemeCardTitle => 'Thème';

  @override
  String get settingsStorageDownloadsCardTitle =>
      'Téléchargements et Performances';

  @override
  String get settingsSecurityAccountsCardTitle =>
      'Comptes Cloud et Identifiants';

  @override
  String get fileThumbnailsTitle => 'Miniatures de fichiers';

  @override
  String get thumbnailModeOff => 'Désactivées';

  @override
  String get thumbnailModeWifiAndLocal => 'Wi-Fi et local uniquement';

  @override
  String get thumbnailModeAlways => 'Toujours';

  @override
  String get thumbnailModeOffDesc =>
      'Affiche uniquement les icônes. Économise les données mobiles et la batterie.';

  @override
  String get thumbnailModeWifiAndLocalDesc =>
      'Charge des aperçus légers (~15–30 Ko) pour photos, PDF et médias sans téléchargement complet. En pause sur données mobiles.';

  @override
  String get thumbnailModeAlwaysDesc =>
      'Charge des aperçus légers (~15–30 Ko) pour photos, PDF et médias sur toutes les connexions, y compris les données mobiles.';

  @override
  String get sharedWithMe => 'Partagés avec moi';

  @override
  String get sharedWithMeSection => 'Partagés avec moi';

  @override
  String sharedRemoteTitle(String remote) {
    return '$remote · Partagés';
  }

  @override
  String sharedByUser(String owner) {
    return 'Partagé par $owner';
  }

  @override
  String get sharedViewerBadge => 'Lecteur';

  @override
  String get sharedEditorBadge => 'Éditeur';

  @override
  String get sharedEmptyFolder =>
      'Aucun fichier ou dossier partagé avec vous ici';

  @override
  String get copyToMyCloud => 'Copier vers Mon Cloud';

  @override
  String get copyToMyCloudDestinationLabel => 'Cloud de destination';

  @override
  String get copyToMyCloudFolderHint =>
      'Sous-dossier facultatif (laisser vide pour la racine)';

  @override
  String copyToMyCloudStarted(String item, String remote) {
    return 'Copie de « $item » vers $remote';
  }

  @override
  String get openInWebApp => 'Ouvrir dans l\'app web';

  @override
  String get openInBrowser => 'Ouvrir dans le navigateur';

  @override
  String get downloadAndOpenLocally => 'Télécharger et ouvrir localement';

  @override
  String get openInNativeWebAppsTitle => 'Ouvrir dans les apps web natives';

  @override
  String get openInNativeWebAppsDesc =>
      'Ouvre Google Docs, Sheets, Slides et les fichiers Microsoft Office directement dans Google Workspace ou Microsoft 365 sur vos clouds et dans Partagés avec moi. Désactivez pour télécharger ou exporter localement.';

  @override
  String get sharedDownloadNotSupported =>
      'Le téléchargement direct n\'est pas disponible pour cet élément partagé. Ouverture dans le navigateur.';

  @override
  String get noDestinationCloudAvailable =>
      'Connectez d\'abord un compte cloud pour copier des fichiers partagés.';

  @override
  String get defaultSearchScopeTitle =>
      'Portée par défaut de la recherche globale';

  @override
  String get defaultSearchScopeDesc =>
      'Choisissez les catégories et lecteurs inclus par défaut dans la recherche';

  @override
  String get defaultSearchScopeCategoryClouds => 'Clouds';

  @override
  String get defaultSearchScopeCategoryShared => 'Partagés';

  @override
  String get defaultSearchScopeCategoryLocal => 'Locaux';

  @override
  String get defaultSearchScopeNone => 'Aucun sélectionné';

  @override
  String defaultSearchScopeCustomOverrides(int count) {
    return '$count personnalisé(s)';
  }

  @override
  String get defaultSearchScopeDefaultOption => 'Portée par défaut';

  @override
  String get configureDefaultSearchScope => 'Configurer la portée par défaut';

  @override
  String scanningMultipleDrivesProgress(int count, int files, int dirs) {
    return 'Analyse de $count lecteurs en parallèle… ($files fichiers, $dirs dossiers)';
  }

  @override
  String get openCloudLink => 'Ouvrir un lien cloud';

  @override
  String get openCloudLinkSubtitle =>
      'Collez un lien Google Drive, OneDrive / SharePoint, Dropbox ou Nextcloud pour l\'ouvrir directement dans UnifyCloud.';

  @override
  String get openCloudLinkHint =>
      'https://drive.google.com/... ou https://1drv.ms/...';

  @override
  String get pasteFromClipboard => 'Coller';

  @override
  String get cloudLinkAccountLabel => 'Compte';

  @override
  String get cloudLinkAutoDetectAccount => 'Détection automatique';

  @override
  String get resolvingCloudLink => 'Résolution du lien…';

  @override
  String get cloudLinkInvalidUrl =>
      'Veuillez saisir un lien http:// ou https:// valide.';

  @override
  String get cloudLinkUnsupportedUrl =>
      'Ce lien ne provient pas d\'un fournisseur cloud pris en charge (Google Drive, OneDrive / SharePoint, Dropbox ou un serveur Nextcloud connecté).';

  @override
  String cloudLinkNoAccount(String provider) {
    return 'Connectez un compte $provider pour ouvrir ce lien dans UnifyCloud, ou ouvrez-le dans votre navigateur.';
  }

  @override
  String get cloudLinkAccessDenied =>
      'Votre compte connecté n\'a pas l\'autorisation d\'accéder à ce lien. Essayez un autre compte ou ouvrez-le dans votre navigateur.';

  @override
  String get cloudLinkNotFound =>
      'Ce fichier ou dossier est introuvable, ou l\'accès est restreint.';

  @override
  String get connectCloudAction => 'Connecter un cloud';

  @override
  String get openLocallyAction => 'Ouvrir localement';

  @override
  String get photoQuickPeekTitle => 'QuickPeek photo intégré';

  @override
  String get photoQuickPeekDesc =>
      'Ouvrez les photos dans une visionneuse plein écran instantanée dans UnifyCloud avec balayage, pincement pour zoomer et actions rapides. Désactivez pour ouvrir directement avec des applications externes.';

  @override
  String get quickPeekQualityTitle => 'Qualité d\'image QuickPeek';

  @override
  String get quickPeekQualityDesc =>
      'Choisissez si QuickPeek charge immédiatement les originaux en pleine résolution ou des aperçus HD rapides sur les clouds pris en charge.';

  @override
  String get quickPeekQualityOriginal => 'Original complet';

  @override
  String get quickPeekQualityHdPreview =>
      'Aperçu HD rapide (Économie de données)';

  @override
  String get quickPeekAction => 'QuickPeek';

  @override
  String get quickPeekPreviewBadge => 'Aperçu';

  @override
  String get quickPeekOriginalBadge => 'Original';

  @override
  String get quickPeekLoadOriginal => 'Charger la pleine résolution';

  @override
  String get quickPeekLoadingOriginal => 'Chargement de la pleine résolution…';

  @override
  String get quickPeekRotateTooltip => 'Pivoter de 90°';

  @override
  String get quickPeekInfoTitle => 'Détails de la photo';

  @override
  String get quickPeekResolutionLabel => 'Résolution';

  @override
  String get quickPeekSourceLabel => 'Source';

  @override
  String get quickPeekPathLabel => 'Chemin';

  @override
  String get quickPeekSizeLabel => 'Taille';

  @override
  String get quickPeekModifiedLabel => 'Modifié';

  @override
  String get quickPeekSharedByLabel => 'Partagé par';

  @override
  String get quickPeekMimeTypeLabel => 'Format';

  @override
  String get quickPeekQualityLabel => 'Qualité chargée';

  @override
  String get quickPeekPathCopied => 'Chemin copié dans le presse-papiers';

  @override
  String get quickPeekCopyPath => 'Copier le chemin';

  @override
  String get quickPeekUnsupportedTitle => 'Aperçu indisponible pour ce format';

  @override
  String get quickPeekUnsupportedDesc =>
      'Ouvrez la photo dans une application externe ou téléchargez-la pour l\'afficher sur votre appareil.';

  @override
  String get quickPeekLoadError => 'Impossible de charger la photo';

  @override
  String get quickPeekOpenContainingFolder => 'Ouvrir le dossier parent';

  @override
  String get quickPeekCopyToClipboard => 'Copier dans le presse-papiers';

  @override
  String get quickPeekPreviousTooltip => 'Photo précédente';

  @override
  String get quickPeekNextTooltip => 'Photo suivante';

  @override
  String get quickPeekVaultBadge => 'Coffre E2E';

  @override
  String get nativeWebAppModeCloudOnly => 'Cloud uniquement';

  @override
  String get nativeWebAppModeCloudOnlyDesc =>
      'Ouvre Google Docs, Sheets, Slides et les fichiers Microsoft Office dans leurs apps web natives sur vos clouds et Partagés avec moi ; les fichiers locaux s\'ouvrent dans les apps locales.';

  @override
  String get nativeWebAppModeCloudAndLocal => 'Cloud et local';

  @override
  String get nativeWebAppModeCloudAndLocalDesc =>
      'Ouvre Google Docs, Sheets, Slides et les fichiers Microsoft Office dans leurs apps web natives sur vos clouds, Partagés avec moi et pour les fichiers locaux téléchargés ou synchronisés (.gdoc, .gsheet, .gslides, etc.).';

  @override
  String get nativeWebAppModeOff => 'Désactivé';

  @override
  String get nativeWebAppModeOffDesc =>
      'Toujours télécharger, exporter et ouvrir les documents avec les applications locales du système.';

  @override
  String get quickGuideTitle => 'Configuration rapide et Guide';

  @override
  String get quickGuideSettingsSubtitle =>
      'Relancer l\'assistant de configuration et l\'aperçu des fonctions';

  @override
  String get quickGuideSkip => 'Ignorer';

  @override
  String get quickGuideBack => 'Retour';

  @override
  String get quickGuideNext => 'Suivant';

  @override
  String get quickGuideDone => 'Terminé';

  @override
  String get quickGuideConnectCloud => 'Connecter un Cloud';

  @override
  String get quickGuideStepWelcome => 'Bienvenue';

  @override
  String get quickGuidePage1Title => 'Bienvenue dans UnifyCloud';

  @override
  String get quickGuidePage1Body =>
      'UnifyCloud rassemble tous vos clouds et disques locaux dans une seule application simple et respectueuse de votre vie privée. Choisissez votre langue pour commencer.';

  @override
  String get quickGuideIntroUnifiedTitle => 'Tous vos fichiers au même endroit';

  @override
  String get quickGuideIntroUnifiedDesc =>
      'Connectez Google Drive, OneDrive, Dropbox, SFTP, WebDAV et vos disques locaux pour parcourir, déplacer ou rechercher vos fichiers partout à la fois.';

  @override
  String get quickGuideIntroSyncTitle =>
      'Sauvegarde et synchronisation automatiques';

  @override
  String get quickGuideIntroSyncDesc =>
      'Gardez vos dossiers synchronisés automatiquement entre votre appareil et le cloud, ou lancez des sauvegardes sûres selon votre planning.';

  @override
  String get quickGuideIntroPrivacyTitle =>
      'Aperçus intégrés et confidentialité';

  @override
  String get quickGuideIntroPrivacyDesc =>
      'Consultez photos et vidéos directement dans l\'application, verrouillez l\'accès par code PIN et créez des coffres chiffrés pour vos fichiers privés.';

  @override
  String get quickGuideFilesBody =>
      'Personnalisez votre navigation entre clouds et disques locaux, l\'aperçu photo/vidéo intégré et l\'ouverture des documents cloud.';

  @override
  String get quickGuideStorageBody =>
      'Choisissez le dossier de téléchargement et équilibrez rapidité de navigation, miniatures visuelles et nettoyage automatique du cache d\'aperçu.';

  @override
  String quickGuidePreviewCacheCurrentLimit(String limit) {
    return 'Limite actuelle : $limit (modifiable à tout moment dans Paramètres)';
  }

  @override
  String get quickGuideNotificationsBody =>
      'Restez averti lorsque les transferts en arrière-plan se terminent, que les synchronisations planifiées finissent ou qu\'une erreur requiert votre attention.';

  @override
  String get quickGuideAllowNotifications => 'Autoriser les notifications';

  @override
  String get quickGuideNotificationsPermissionPrompt =>
      'Accordez l\'autorisation de notification pour recevoir les alertes de transferts, synchronisations et erreurs.';

  @override
  String get quickGuideNotificationsPermissionGranted =>
      'Autorisation de notifications activée';

  @override
  String get quickGuideDesktopBody =>
      'Intégrez UnifyCloud en douceur à votre bureau afin que la synchronisation et les transferts continuent dans la zone de notification.';

  @override
  String get quickGuideSecurityBody =>
      'UnifyCloud garde vos identifiants chiffrés sur votre appareil et prend en charge les coffres chiffrés côté client. Protégez l\'application par code PIN si vous le souhaitez.';

  @override
  String get quickGuidePrivacyBadge =>
      'Zéro texte clair • Identifiants chiffrés sur votre appareil';

  @override
  String get quickGuideVaultHighlight =>
      'Coffres chiffrés E2E : Ajoutez un chiffrement AES-256 par-dessus n\'importe quel cloud connecté.';

  @override
  String get quickGuideSyncHighlight =>
      'Sync intelligente : Copie, Miroir ou Sync bidirectionnelle manuelle ou planifiée.';

  @override
  String get quickGuideAboutTitle => 'Développement actif et Support';

  @override
  String get quickGuideAboutBody =>
      'Tout est prêt ! Vous pouvez modifier ces préférences ou relancer ce guide à tout moment dans les Paramètres.';

  @override
  String get quickGuideContactCardTitle => 'Besoin d\'aide ou une idée ?';

  @override
  String get quickGuideContactCardBody =>
      'UnifyCloud est en développement actif. Si vous avez besoin d\'aide, trouvez un bug ou souhaitez proposer une fonctionnalité, n\'hésitez pas à nous contacter.';

  @override
  String get quickGuideDonateCardTitle =>
      'Gratuit et open-source — soutenez le projet';

  @override
  String get quickGuideDonateCardBody =>
      'UnifyCloud est entièrement gratuit, sans publicité ni abonnement. Si vous appréciez l\'application et souhaitez soutenir son développement, vous pouvez faire un don.';

  @override
  String get quickPeekViewerTitle => 'Visionneuse QuickPeek intégrée';

  @override
  String get quickPeekViewerDesc =>
      'Choisissez les types de fichiers à ouvrir dans la visionneuse instantanée d\'UnifyCloud au lieu d\'applications externes.';

  @override
  String get quickPeekTypePhotos => 'Photos';

  @override
  String get quickPeekTypeVideos => 'Vidéos';

  @override
  String get quickPeekDisabledSummary =>
      'Désactivé (toujours utiliser des apps externes)';

  @override
  String get quickPeekVideoUnavailableTitle =>
      'Lecture vidéo intégrée indisponible';

  @override
  String get quickPeekVideoUnavailableDesc =>
      'Ouvrez cette vidéo dans votre lecteur système ou téléchargez-la sur votre appareil.';

  @override
  String get quickPeekVideoSpeed => 'Vitesse de lecture';

  @override
  String get quickPeekVideoLoop => 'Lire en boucle';

  @override
  String get quickPeekVideoMute => 'Couper le son';

  @override
  String get quickPeekVideoUnmute => 'Rétablir le son';

  @override
  String get quickPeekDurationLabel => 'Durée';

  @override
  String get quickPeekPlaybackLabel => 'Lecture';

  @override
  String get donateButton => 'Faire un don';

  @override
  String get donateDialogThanksTitle => 'Merci de soutenir UnifyCloud !';

  @override
  String get donateDialogThanksMessage =>
      'UnifyCloud est gratuit, open-source et développé de manière indépendante. Chaque contribution aide à maintenir le projet actif et sans publicité.';

  @override
  String get donateKofiBadge => 'Idéal pour un don ponctuel';

  @override
  String get donateKofiDescription =>
      'Parfait pour un soutien unique rapide (prend aussi en charge les abonnements mensuels) avec 0 % de frais de plateforme sur les dons.';

  @override
  String get donateKofiPayments =>
      'PayPal, Cartes bancaires, Apple Pay et Google Pay';

  @override
  String get donateLiberapayBadge => 'Idéal pour un don récurrent';

  @override
  String get donateLiberapayDescription =>
      'Plateforme à but non lucratif dédiée à l\'open-source, conçue pour des dons récurrents hebdomadaires, mensuels ou annuels.';

  @override
  String get donateLiberapayPayments =>
      'Cartes bancaires (Stripe), Prélèvement SEPA (EUR) et PayPal';

  @override
  String get donatePaymentMethodsLabel => 'Moyens de paiement';

  @override
  String get feedbackButton => 'Retours & Aide';

  @override
  String get feedbackDialogTitle => 'Contact & Retours';

  @override
  String get feedbackDialogSubtitle =>
      'Suggérez une fonctionnalité, demandez de l\'aide, signalez un bug ou partagez autre chose. Votre e-mail ouvre directement un ticket sur GitLab — aucun compte requis.';

  @override
  String get feedbackTopicLabel => 'Sujet';

  @override
  String get feedbackTopicFeature => 'Idée de fonction';

  @override
  String get feedbackTopicHelp => 'Demander de l\'aide';

  @override
  String get feedbackTopicBug => 'Signaler un bug';

  @override
  String get feedbackTopicOther => 'Autre';

  @override
  String get feedbackSubjectLabel => 'Objet (facultatif)';

  @override
  String get feedbackSubjectHint => 'Bref résumé de votre message';

  @override
  String get feedbackIncludeDeviceInfo => 'Inclure la version et la plateforme';

  @override
  String get feedbackIncludeDeviceInfoSubtitle =>
      'Ajoute la version, le canal de build et le système d\'exploitation pour faciliter l\'assistance (aucune donnée personnelle).';

  @override
  String get feedbackEmailBodyPrompt => 'Écrivez votre message ici :';

  @override
  String get feedbackAddressLabel => 'Adresse e-mail directe';

  @override
  String get feedbackCopyEmailTooltip => 'Copier l\'adresse e-mail';

  @override
  String get feedbackEmailCopied =>
      'Adresse e-mail copiée dans le presse-papiers';

  @override
  String get feedbackOpenEmailApp => 'Ouvrir l\'app e-mail';

  @override
  String get feedbackNoEmailAppError =>
      'Impossible d\'ouvrir une application e-mail automatiquement. Copiez l\'adresse ci-dessus pour envoyer depuis votre client ou webmail habituel.';

  @override
  String get driveSectionPrivate => 'Privé';

  @override
  String get driveSectionShared => 'Partagés';

  @override
  String get driveSectionTrash => 'Corbeille';

  @override
  String get dualPaneModeAlways => 'Oui';

  @override
  String get dualPaneModeLandscapeOnly => 'Paysage';

  @override
  String get dualPaneModeOff => 'Non';

  @override
  String get dualPaneModeAlwaysDesc =>
      'Afficher deux panneaux côte à côte dès que l\'écran est assez large (600px+ en portrait ou paysage).';

  @override
  String get dualPaneModeLandscapeOnlyDesc =>
      'Activer automatiquement les deux panneaux en mode paysage (600px+) ; panneau unique en portrait.';

  @override
  String get dualPaneModeOffDesc =>
      'Rester toujours dans l\'explorateur classique à panneau unique.';

  @override
  String get trashEmptyMessage => 'La corbeille est vide';

  @override
  String get trashEmptyButton => 'Vider la corbeille';

  @override
  String get trashEmptyConfirmTitle => 'Vider la corbeille ?';

  @override
  String trashEmptyConfirmPrompt(String remote) {
    return 'Tous les éléments de la corbeille de \"$remote\" seront supprimés définitivement. Cette action est irréversible.';
  }

  @override
  String get trashEmptiedSuccess => 'Corbeille vidée';

  @override
  String get restoreFromTrash => 'Restaurer';

  @override
  String trashRestoredSuccess(String name) {
    return '\"$name\" restauré';
  }

  @override
  String trashRestoreFailed(String name, String error) {
    return 'Impossible de restaurer \"$name\" : $error';
  }

  @override
  String get deletePermanently => 'Supprimer définitivement';

  @override
  String get trashDeleteConfirmTitle => 'Supprimer définitivement ?';

  @override
  String trashDeleteConfirmPrompt(String name) {
    return '\"$name\" sera supprimé définitivement et ne pourra pas être récupéré.';
  }

  @override
  String trashDeletedPermanentlySuccess(String name) {
    return '\"$name\" supprimé définitivement';
  }

  @override
  String trashItemsCount(int count) {
    return '$count éléments dans la corbeille';
  }

  @override
  String get trashDropboxRetentionNote =>
      'Dropbox supprime automatiquement les fichiers effacés après la période de rétention. Vous pouvez restaurer des éléments individuellement ici.';

  @override
  String get trashOneDrivePersonalNote =>
      'OneDrive affiche les éléments supprimés depuis UnifyCloud ou détectés depuis la connexion. Ouvrez la Corbeille dans le navigateur pour les anciens éléments ou la vider.';

  @override
  String get openTrashInBrowser => 'Ouvrir la Corbeille dans le navigateur';

  @override
  String get windowMinimizeTooltip => 'Réduire';

  @override
  String get windowMaximizeTooltip => 'Agrandir';

  @override
  String get windowRestoreTooltip => 'Restaurer';

  @override
  String get windowCloseTooltip => 'Fermer';

  @override
  String get customTitleBar => 'Barre de titre intégrée';

  @override
  String get customTitleBarSubtitle =>
      'Harmonise la barre de titre avec le thème d\'UnifyCloud. Désactivez pour utiliser la barre système native.';

  @override
  String get providerSearchHint =>
      'Rechercher parmi 65+ fournisseurs (ex. MEGA, R2, Proton, SMB)...';

  @override
  String get providerCategoryAll => 'Tous';

  @override
  String get providerCategoryPopular => 'Populaires';

  @override
  String get providerCategoryCloudStorage => 'Stockage cloud';

  @override
  String get providerCategoryPrivacy => 'Confidentialité & E2E';

  @override
  String get providerCategoryObjectStorage => 'Stockage objet';

  @override
  String get providerCategoryProtocols => 'NAS et protocoles';

  @override
  String get providerCategoryLocalVirtual => 'Local et virtuel';

  @override
  String get popularProviders => 'Fournisseurs populaires';

  @override
  String get allSupportedProviders => 'Tous les fournisseurs pris en charge';

  @override
  String get noProvidersMatchSearch =>
      'Aucun fournisseur ne correspond à votre recherche';

  @override
  String get changeProvider => 'Changer';

  @override
  String get stepAccountName => 'Nom du compte';

  @override
  String stepSignInTitle(String provider) {
    return 'Se connecter avec $provider';
  }

  @override
  String get stepConnectionDetails => 'Détails de connexion';

  @override
  String get stepRequiredBadge => 'Requis';

  @override
  String get stepConnectedBadge => 'Connecté';

  @override
  String get oauthReauthenticate => 'Réauthentifier';

  @override
  String get oauthCompleteStepHint =>
      'Terminez l\'étape 2 (Connexion) pour continuer.';

  @override
  String get manualTokenJsonToggle =>
      'Avancé : coller le jeton JSON manuellement';

  @override
  String get advancedOptions => 'Options avancées';

  @override
  String get twoFactorCodeOptional => 'Code 2FA (facultatif)';

  @override
  String get twoFactorCodeHelper =>
      'Laissez vide si la 2FA n\'est pas activée.';

  @override
  String get emailAddressLabel => 'Adresse e-mail';

  @override
  String get mailboxPasswordOptional => 'Mot de passe boîte mail (facultatif)';

  @override
  String get vendorLabel => 'Fournisseur / Préréglage';

  @override
  String get portOptionalLabel => 'Port (facultatif)';

  @override
  String get regionOptionalLabel => 'Région (facultatif)';

  @override
  String get domainOptionalLabel => 'Domaine (facultatif)';

  @override
  String get managedTrashTitle =>
      'Corbeille gérée pour les serveurs sans corbeille native';

  @override
  String get managedTrashSubtitle =>
      'Déplace les éléments supprimés sur SFTP, FTP, SMB, S3, B2, WebDAV générique, Koofr et coffres Crypt dans un dossier caché .unifycloud_trash/ au lieu de les supprimer immédiatement';
}
