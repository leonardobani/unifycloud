// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'UnifyCloud';

  @override
  String get home => 'Inicio';

  @override
  String get explorer => 'Explorador';

  @override
  String get sync => 'Sincronización';

  @override
  String get settings => 'Ajustes';

  @override
  String get cancel => 'Cancelar';

  @override
  String get confirm => 'Confirmar';

  @override
  String get delete => 'Eliminar';

  @override
  String get save => 'Guardar';

  @override
  String get close => 'Cerrar';

  @override
  String get edit => 'Editar';

  @override
  String get create => 'Crear';

  @override
  String get retry => 'Reintentar';

  @override
  String get copy => 'Copiar';

  @override
  String get move => 'Mover';

  @override
  String get rename => 'Renombrar';

  @override
  String get download => 'Descargar';

  @override
  String get upload => 'Subir';

  @override
  String get share => 'Compartir';

  @override
  String get details => 'Detalles';

  @override
  String get search => 'Buscar';

  @override
  String get change => 'Cambiar';

  @override
  String get reset => 'Restablecer';

  @override
  String get done => 'Listo';

  @override
  String get loading => 'Cargando...';

  @override
  String get success => 'Operación completada';

  @override
  String get error => 'Error';

  @override
  String get settingsTitle => 'Ajustes';

  @override
  String get resetDefaultsTooltip => 'Restaurar valores predeterminados';

  @override
  String get resetDialogTitle => 'Restablecer ajustes';

  @override
  String get resetDialogContent =>
      '¿Deseas restablecer todas las preferencias (tema, idioma, carpetas, visualización) a los valores de fábrica?';

  @override
  String get resetSuccessSnackbar =>
      'Ajustes restaurados a los valores predeterminados';

  @override
  String get appearanceAndTheme => 'Aspecto y tema';

  @override
  String get chooseVisualThemeSubtitle =>
      'Elige el tema visual de la interfaz de UnifyCloud:';

  @override
  String get themeSystem => 'Sistema';

  @override
  String get themeLight => 'Claro';

  @override
  String get themeDark => 'Oscuro';

  @override
  String get themeStyleSubtitle => 'Elige tu paleta de colores preferida:';

  @override
  String get themeLogoName => 'UnifyCloud';

  @override
  String get themeLogoDesc => 'Lavanda, azul cielo y oro';

  @override
  String get themeCosmicName => 'Cosmic';

  @override
  String get themeCosmicDesc => 'Naranja y negro obsidiana';

  @override
  String get themeDynamicName => 'Seguir al dispositivo';

  @override
  String get themeDynamicDesc => 'Fondo y acento del sistema';

  @override
  String get themeClassicName => 'Azul clásico';

  @override
  String get themeClassicDesc => 'Azul nube y verde azulado originales';

  @override
  String get language => 'Idioma';

  @override
  String get languageSubtitle => 'Seleccionar idioma de la interfaz';

  @override
  String get langEnglish => 'English';

  @override
  String get langItalian => 'Italiano';

  @override
  String get langSystem => 'Predeterminado del sistema';

  @override
  String get filesAndExploration => 'Archivos y exploración';

  @override
  String get showHiddenFiles => 'Mostrar archivos ocultos';

  @override
  String get showHiddenFilesSubtitle =>
      'Mostrar archivos y carpetas que comienzan con un punto';

  @override
  String get confirmBeforeDelete => 'Confirmar antes de eliminar';

  @override
  String get confirmBeforeDeleteSubtitle =>
      'Pedir confirmación antes de eliminar archivos permanentemente';

  @override
  String get defaultDownloadFolder => 'Carpeta de descargas predeterminada';

  @override
  String get defaultDownloadFolderSystem =>
      'Directorio de descargas predeterminado del sistema';

  @override
  String get restoreDefaultPath => 'Restaurar ruta predeterminada';

  @override
  String get customDownloadFolderDialogPrompt =>
      'Selecciona una carpeta usando el explorador del sistema o escribe la ruta deseada:';

  @override
  String get folderPath => 'Ruta de la carpeta';

  @override
  String get folderPathHint => 'ej. /home/usuario/Descargas';

  @override
  String get browseWithSystemPicker => 'Examinar con el selector del sistema';

  @override
  String errorOpenPicker(String error) {
    return 'No se pudo abrir el selector del sistema: $error';
  }

  @override
  String get restoreDefault => 'Restaurar predeterminado';

  @override
  String get maxConcurrentTransfers => 'Transferencias simultáneas';

  @override
  String get maxConcurrentTransfersSubtitle =>
      'Número máximo de transferencias simultáneas activas';

  @override
  String get dualPaneMode => 'Modo Commander (Doble panel)';

  @override
  String get dualPaneModeSubtitle =>
      'Mostrar dos paneles lado a lado en pantallas anchas y tabletas';

  @override
  String get communityAndSupport => 'Comunidad y soporte';

  @override
  String get openSourceDescription =>
      'UnifyCloud es un software libre y de código abierto diseñado para unificar tus nubes sin rastreadores ni intermediarios propietarios.';

  @override
  String get supportDeveloper => 'Apoyar al desarrollador';

  @override
  String get supportDeveloperSubtitle =>
      'Invita a un café para apoyar el desarrollo independiente';

  @override
  String get viewSourceOnGitLab => 'Ver código en GitLab';

  @override
  String get viewSourceOnGitLabSubtitle =>
      'Repositorio oficial, reporte de errores y contribuciones';

  @override
  String errorOpenBrowser(String url) {
    return 'No se pudo abrir el navegador. Repositorio: $url';
  }

  @override
  String get supportDialogTitle => 'Apoyar a UnifyCloud';

  @override
  String get supportDialogDescription1 =>
      'UnifyCloud es un proyecto gratuito y de código abierto creado para darte el control total sobre tus archivos en la nube.';

  @override
  String get supportDialogDescription2 =>
      'Si encuentras útil esta aplicación, considera invitar a un café o hacer una donación para apoyar el desarrollo continuo y nuevas funciones.';

  @override
  String get supportKofiTitle => 'Invita a un café en Ko-fi';

  @override
  String get supportLiberapayTitle => 'Donar en Liberapay';

  @override
  String get supportPaypalTitle => 'Donar mediante PayPal';

  @override
  String get securityAndEncryption => 'Seguridad y cifrado';

  @override
  String get securityArchitectureDescription =>
      'UnifyCloud emplea una arquitectura de Texto Cero Plano. Todos los tokens OAuth y credenciales están protegidos en el Keychain/Keystore del sistema e inyectados exclusivamente en la memoria RAM del motor Go.';

  @override
  String get appLock => 'Bloqueo de app (PIN / Biometría)';

  @override
  String get appLockSubtitle => 'Requerir PIN o huella digital para acceder';

  @override
  String get appLockActiveSubtitle => 'Activo al iniciar y tras inactividad';

  @override
  String get appLockEnabledSnackbar => 'Bloqueo de app activado con éxito';

  @override
  String get appLockDisabledSnackbar => 'Bloqueo de app desactivado';

  @override
  String get changePin => 'Cambiar PIN';

  @override
  String get changePinSubtitle => 'Establecer un nuevo PIN de 6 dígitos';

  @override
  String get pinChangedSnackbar => 'PIN de seguridad actualizado con éxito';

  @override
  String get biometricAuth => 'Autenticación biométrica';

  @override
  String get biometricAuthSubtitle =>
      'Usar huella digital o sensor biométrico si está disponible';

  @override
  String get biometricNotAvailable =>
      'No disponible o no configurado en este dispositivo';

  @override
  String get autoLock => 'Bloqueo automático';

  @override
  String get autoLockSubtitle =>
      'Tiempo de inactividad en segundo plano antes de bloquear';

  @override
  String get lockImmediately => 'Inmediatamente';

  @override
  String get lockAfter1Minute => 'Tras 1 minuto';

  @override
  String get lockAfter5Minutes => 'Tras 5 minutos';

  @override
  String get lockAfter15Minutes => 'Tras 15 minutos';

  @override
  String get lockAfter30Minutes => 'Tras 30 minutos';

  @override
  String get syncCloudAccounts => 'Sincronizar cuentas en la nube';

  @override
  String get syncCloudAccountsSubtitle =>
      'Recargar configuraciones desde el almacenamiento seguro';

  @override
  String get syncCloudAccountsSuccess =>
      'Cuentas en la nube recargadas con éxito';

  @override
  String get clearAllCredentials => 'Borrar todas las credenciales';

  @override
  String get clearAllCredentialsSubtitle =>
      'Elimina la configuración cifrada y desconecta todas las nubes';

  @override
  String get clearCredentialsDialogTitle => 'Aviso: Restablecer credenciales';

  @override
  String get clearCredentialsDialogContent =>
      '¿Estás seguro de que deseas eliminar todas las credenciales guardadas? Tendrás que volver a conectar tus cuentas.';

  @override
  String get clearCredentialsSuccess => 'Credenciales eliminadas con éxito';

  @override
  String get aboutUnifyCloud => 'Acerca de UnifyCloud';

  @override
  String get appVersion => 'Versión de la app: 2.1.1';

  @override
  String get developerInfo => 'Desarrollador: Leonardo Bani (@leonardobani)';

  @override
  String get engineInfo => 'Motor: Rclone v1.76.1 CGO (Go 1.26+ / C FFI)';

  @override
  String get frameworkInfo => 'Framework: Flutter (Material 3 Responsive)';

  @override
  String get licenseInfo =>
      'Licencia: GNU General Public License v3.0 (GPL-3.0)';

  @override
  String get copyrightInfo => 'Copyright: © 2026 Leonardo Bani';

  @override
  String get websiteLink => 'Sitio Web';

  @override
  String get wikiLink => 'Wiki';

  @override
  String get collapseSidebar => 'Contraer barra lateral';

  @override
  String get expandSidebar => 'Expandir barra lateral';

  @override
  String get showSidebarShortcuts => 'Accesos rápidos en la barra lateral';

  @override
  String get showSidebarShortcutsSubtitle =>
      'Mostrar acciones rápidas (Búsqueda, Añadir nube, Modo Commander, Ajustes) en la barra lateral';

  @override
  String get sidebarShortcutsDialogDescription =>
      'Elige qué accesos rápidos aparecen en la barra lateral.';

  @override
  String get sidebarShortcutsNone => 'Ninguno (ocultos)';

  @override
  String get storageOverview => 'Resumen de almacenamiento';

  @override
  String get connectedClouds => 'Nubes conectadas';

  @override
  String get noCloudsConfigured => 'No hay cuentas configuradas';

  @override
  String get noCloudsDescription =>
      'Conecta tu primera cuenta de almacenamiento en la nube para comenzar a gestionar y sincronizar archivos.';

  @override
  String get addCloud => 'Añadir nube';

  @override
  String get used => 'usado';

  @override
  String get free => 'libre';

  @override
  String get total => 'total';

  @override
  String get manageAccounts => 'Gestionar cuentas';

  @override
  String get viewFiles => 'Ver archivos';

  @override
  String get createVaultHere => 'Crear baúl cifrado aquí...';

  @override
  String get disconnectAccount => 'Desconectar cuenta';

  @override
  String get disconnectConfirmTitle => '¿Desconectar cuenta?';

  @override
  String get disconnectConfirmContent =>
      '¿Estás seguro de que deseas desconectar esta cuenta? Los archivos remotos permanecerán intactos.';

  @override
  String get allFiles => 'Todos los archivos';

  @override
  String get emptyFolder => 'Esta carpeta está vacía';

  @override
  String get emptyFolderSubtitle =>
      'Sube archivos o crea una subcarpeta para comenzar.';

  @override
  String get uploadFile => 'Subir archivo';

  @override
  String get uploadFolder => 'Subir carpeta completa';

  @override
  String get newFolder => 'Nueva carpeta';

  @override
  String get newFolderPrompt => 'Introduce el nombre para la nueva carpeta:';

  @override
  String get folderNameHint => 'Nombre de la carpeta';

  @override
  String get selectAll => 'Seleccionar todo';

  @override
  String get clearSelection => 'Deseleccionar';

  @override
  String get deleteSelected => 'Eliminar seleccionados';

  @override
  String get deleteSelectedPrompt =>
      '¿Estás seguro de que deseas eliminar los elementos seleccionados?';

  @override
  String get deleteItemPrompt =>
      '¿Estás seguro de que deseas eliminar este elemento?';

  @override
  String get shareLink => 'Compartir enlace';

  @override
  String get createShareLink => 'Crear enlace para compartir';

  @override
  String get copyShareLink => 'Copiar enlace';

  @override
  String get copiedToClipboard => 'Copiado al portapapeles';

  @override
  String get transfers => 'Transferencias';

  @override
  String get activeTransfers => 'Transferencias activas';

  @override
  String get completed => 'Completado';

  @override
  String get failed => 'Fallido';

  @override
  String get queued => 'En cola';

  @override
  String get cancelTransfer => 'Cancelar transferencia';

  @override
  String get clearCompleted => 'Limpiar completadas';

  @override
  String get syncRulesTitle => 'Reglas de respaldo y sync';

  @override
  String get newRule => 'Nueva regla';

  @override
  String get noSyncRules => 'No hay reglas de sincronización configuradas';

  @override
  String get noSyncRulesSubtitle =>
      'Crea una regla automática para sincronizar carpetas locales con tu nube.';

  @override
  String get ruleName => 'Nombre de la regla';

  @override
  String get sourcePath => 'Carpeta de origen';

  @override
  String get destinationCloud => 'Nube de destino';

  @override
  String get destinationPath => 'Ruta remota';

  @override
  String get direction => 'Dirección';

  @override
  String get frequency => 'Frecuencia';

  @override
  String get runNow => 'Ejecutar ahora';

  @override
  String get syncInProgress => 'Sincronización en curso...';

  @override
  String get syncSuccess => 'Sincronización completada';

  @override
  String get syncFailed => 'Sincronización fallida';

  @override
  String get addCloudDialogTitle => 'Conectar nueva nube';

  @override
  String get selectProvider => 'Seleccionar proveedor de nube';

  @override
  String get accountNameLabel => 'Nombre de cuenta / Alias';

  @override
  String get connectButton => 'Conectar cuenta';

  @override
  String get vaultTitle => 'Cifrado E2E (Crypt)';

  @override
  String get vaultPassword => 'Contraseña del baúl';

  @override
  String get vaultConfirmPassword => 'Confirmar contraseña';

  @override
  String get vaultSalt => 'Salt / Contraseña secundaria (Opcional)';

  @override
  String get encryptFileNames => 'Cifrar nombres de archivo';

  @override
  String get encryptDirNames => 'Cifrar nombres de carpeta';

  @override
  String get langSpanish => 'Español';

  @override
  String get langFrench => 'Français';

  @override
  String get langArabic => 'العربية';

  @override
  String get langPolish => 'Polski';

  @override
  String get selectLanguage => 'Seleccionar idioma';

  @override
  String get searchLanguageHint => 'Buscar idioma o país...';

  @override
  String get currentLanguage => 'Idioma actual';

  @override
  String systemDefaultWithLocale(String locale) {
    return 'Predeterminado del sistema ($locale)';
  }

  @override
  String get refreshCloudsTooltip => 'Actualizar nubes configuradas';

  @override
  String get storageOverviewAggregated => 'Resumen de almacenamiento agregado';

  @override
  String get ramEncryptionActive => 'Cifrado RAM activo';

  @override
  String connectedAccountsCount(int count) {
    return 'Cuentas en la nube conectadas: $count';
  }

  @override
  String get noCloudsConfiguredHint =>
      'No hay cuentas en la nube configuradas. Toca \"+ Conectar nueva nube\" abajo.';

  @override
  String percentUsed(String percent) {
    return '$percent% ocupado';
  }

  @override
  String availableSpace(String space) {
    return '$space disponibles';
  }

  @override
  String get calculatingQuota =>
      'Calculando cuota de almacenamiento o espacio ilimitado...';

  @override
  String get syncAndBackup => 'Sincronización y respaldo';

  @override
  String get noRulesConfigured => 'No hay reglas configuradas';

  @override
  String activeRulesCount(int active, int total) {
    return '$active/$total reglas activas';
  }

  @override
  String get manage => 'Gestionar';

  @override
  String connectedCloudsCount(int count) {
    return 'Nubes conectadas ($count)';
  }

  @override
  String get connectNewCloud => 'Conectar nueva nube';

  @override
  String get noCloudProvidersConnected => 'Ningún proveedor de nube conectado';

  @override
  String get connectCloudDescription =>
      'Conecta Google Drive, Dropbox, OneDrive, SFTP o WebDAV para comenzar a sincronizar y explorar tus archivos.';

  @override
  String get addFirstCloud => 'Añadir primera nube';

  @override
  String vaultOnRemote(String remote) {
    return 'BAÚL EN $remote';
  }

  @override
  String get disconnectCloudTitle => 'Desconectar nube';

  @override
  String disconnectCloudPrompt(String name) {
    return '¿Deseas desconectar \"$name\"? Las credenciales se eliminarán del almacenamiento cifrado.';
  }

  @override
  String get disconnect => 'Desconectar';

  @override
  String freeSpace(String space) {
    return '$space libres';
  }

  @override
  String get storage => 'Almacenamiento';

  @override
  String get available => 'Disponible';

  @override
  String get exploreFiles => 'Explorar archivos';

  @override
  String get paneLeft => 'Izquierda';

  @override
  String get paneRight => 'Derecha';

  @override
  String get folderName => 'Nombre de la carpeta';

  @override
  String errorCreatingFolder(String error) {
    return 'Error al crear carpeta: $error';
  }

  @override
  String get moveAction => 'Mover';

  @override
  String get copyAction => 'Copiar';

  @override
  String transferBatchStarted(String action, int count, String remote) {
    return '$action de $count elementos hacia [$remote] iniciado...';
  }

  @override
  String errorTransferring(String error) {
    return 'Error durante la transferencia: $error';
  }

  @override
  String itemCopiedToClipboard(String name) {
    return '\"$name\" copiado al portapapeles';
  }

  @override
  String itemsCopiedToClipboard(int count) {
    return '$count elementos copiados al portapapeles';
  }

  @override
  String itemCutToClipboard(String name) {
    return '\"$name\" cortado (listo para mover)';
  }

  @override
  String itemsCutToClipboard(int count) {
    return '$count elementos cortados (listos para mover)';
  }

  @override
  String get noFilesSelectedForDownload =>
      'No se han seleccionado archivos para descargar.';

  @override
  String downloadingItems(int count) {
    return 'Descargando $count elementos...';
  }

  @override
  String itemsDownloadedSuccess(int count, String path) {
    return '$count elementos descargados en \"$path\"';
  }

  @override
  String errorStartingDownload(String error) {
    return 'Error al iniciar la descarga: $error';
  }

  @override
  String deleteItemsConfirmTitle(int count) {
    return '¿Eliminar $count elementos seleccionados?';
  }

  @override
  String deleteItemsConfirmPrompt(int count) {
    return '¿Estás seguro de que deseas eliminar definitivamente $count elementos seleccionados de la nube?';
  }

  @override
  String itemsDeletedSuccess(int count) {
    return '$count elementos eliminados';
  }

  @override
  String errorDeleting(String error) {
    return 'Error durante la eliminación: $error';
  }

  @override
  String get uploadCompletedSuccess => 'Subida completada con éxito';

  @override
  String errorUploading(String error) {
    return 'Error durante la subida: $error';
  }

  @override
  String get folderUploadCompletedSuccess =>
      'Subida de carpeta completada con éxito';

  @override
  String errorFolderUploading(String error) {
    return 'Error al subir carpeta: $error';
  }

  @override
  String get filesAlreadyInDirectory =>
      'Los archivos ya se encuentran en esta carpeta.';

  @override
  String dragDropTransferStarted(String action, int count, String remote) {
    return '$action de $count elementos hacia [$remote] iniciado...';
  }

  @override
  String errorDragDrop(String error) {
    return 'Error en transferencia arrastrar y soltar: $error';
  }

  @override
  String get closeSelection => 'Cerrar selección';

  @override
  String itemsSelectedCount(int count) {
    return '$count seleccionados';
  }

  @override
  String get deselectAll => 'Deseleccionar todo';

  @override
  String copyToRemote(String remote) {
    return 'Copiar a $remote';
  }

  @override
  String moveToRemote(String remote) {
    return 'Mover a $remote';
  }

  @override
  String get moreActions => 'Más acciones';

  @override
  String get downloadSelected => 'Descargar seleccionados';

  @override
  String get copyToClipboard => 'Copiar al portapapeles';

  @override
  String get cutToClipboard => 'Cortar al portapapeles';

  @override
  String get selectCloud => 'Seleccionar nube';

  @override
  String get closeSearch => 'Cerrar búsqueda';

  @override
  String get uploadFromDevice => 'Subir desde el dispositivo';

  @override
  String get moreOptions => 'Más opciones';

  @override
  String get viewGrid => 'Vista cuadrícula';

  @override
  String get viewList => 'Vista lista';

  @override
  String get multiSelection => 'Selección múltiple';

  @override
  String get sortNameAsc => 'Nombre (A-Z)';

  @override
  String get sortNameDesc => 'Nombre (Z-A)';

  @override
  String get sortSizeDesc => 'Tamaño (Mayor -> Menor)';

  @override
  String get sortSizeAsc => 'Tamaño (Menor -> Mayor)';

  @override
  String get sortDateDesc => 'Fecha (Más reciente primero)';

  @override
  String get disableDualPane => 'Desactivar Commander (Panel único)';

  @override
  String get enableDualPane => 'Activar Commander (Doble panel)';

  @override
  String itemsInClipboard(int count) {
    return '$count elementos en el portapapeles';
  }

  @override
  String get pasteHere => 'Pegar aquí';

  @override
  String get noResults => 'Sin resultados';

  @override
  String noMatchingResults(String query) {
    return 'Ningún archivo o carpeta coincide con \"$query\"';
  }

  @override
  String get selectACloud => 'Selecciona una nube';

  @override
  String get selectCloudDescription =>
      'Selecciona un proveedor de nube en el menú superior para ver y explorar tus archivos remotos.';

  @override
  String optionsForItem(String name) {
    return 'Opciones para $name';
  }

  @override
  String get select => 'Seleccionar';

  @override
  String get openWithSystemApp => 'Abrir con app del sistema';

  @override
  String get downloadToLocal => 'Descargar a local';

  @override
  String get cut => 'Cortar (Mover)';

  @override
  String get copyPath => 'Copiar ruta';

  @override
  String get info => 'Información';

  @override
  String generatingShareLink(String name) {
    return 'Generando enlace para \"$name\"...';
  }

  @override
  String errorPublicLink(String error) {
    return 'Error en enlace público: $error';
  }

  @override
  String get noLinkGenerated => 'El proveedor no generó ningún enlace.';

  @override
  String errorDownloading(String error) {
    return 'Error durante la descarga: $error';
  }

  @override
  String get renameFolderTitle => 'Renombrar carpeta';

  @override
  String get renameFileTitle => 'Renombrar archivo';

  @override
  String errorRenaming(String error) {
    return 'Error al renombrar: $error';
  }

  @override
  String get pathCopiedToClipboard => 'Ruta copiada al portapapeles';

  @override
  String itemDetailsPath(String path) {
    return 'Ruta: $path';
  }

  @override
  String itemDetailsType(String type) {
    return 'Tipo: $type';
  }

  @override
  String itemDetailsSize(String size) {
    return 'Tamaño: $size';
  }

  @override
  String itemDetailsModified(String date) {
    return 'Fecha de modificación: $date';
  }

  @override
  String get folder => 'Carpeta';

  @override
  String get file => 'Archivo';

  @override
  String get selectCloudFirstLeft =>
      'Selecciona primero una nube en el panel izquierdo.';

  @override
  String get selectCloudFirstRight =>
      'Selecciona primero una nube en el panel derecho.';

  @override
  String get selectDestinationCloudLeft =>
      'Selecciona primero una nube de destino en el panel izquierdo.';

  @override
  String get selectDestinationCloudRight =>
      'Selecciona primero una nube de destino en el panel derecho.';

  @override
  String get noFilesToTransfer =>
      'No hay archivos presentes ni seleccionados para transferir.';

  @override
  String transferStarted(String action, int count, String src, String dst) {
    return '$action de $count elementos de [$src] a [$dst] iniciado...';
  }

  @override
  String get swapPanesTooltip => 'Intercambiar paneles (<->)';

  @override
  String get refreshBothPanesTooltip => 'Actualizar ambos paneles';

  @override
  String get copyRight => 'Copiar a la derecha ->';

  @override
  String get moveRight => 'Mover a la derecha ->';

  @override
  String get copyLeft => '<- Copiar a la izquierda';

  @override
  String get moveLeft => '<- Mover a la izquierda';

  @override
  String copyRightWithCount(int count) {
    return 'Copiar a la derecha ($count) ->';
  }

  @override
  String moveRightWithCount(int count) {
    return 'Mover a la derecha ($count) ->';
  }

  @override
  String copyLeftWithCount(int count) {
    return '<- Copiar a la izquierda ($count)';
  }

  @override
  String moveLeftWithCount(int count) {
    return '<- Mover a la izquierda ($count)';
  }

  @override
  String get deleteRuleTitle => 'Eliminar regla';

  @override
  String deleteRulePrompt(String name) {
    return '¿Seguro que deseas eliminar la regla \"$name\"? Los archivos locales y en la nube se conservarán.';
  }

  @override
  String get syncAll => 'Sincronizar todo';

  @override
  String get newRuleTooltip => 'Nueva regla';

  @override
  String get backupBannerTitle =>
      'Respaldo continuo y sincronización en la nube';

  @override
  String get backupBannerSubtitle =>
      'Configura sincronizaciones programadas entre carpetas locales y nubes remotas.';

  @override
  String get noActiveRules => 'No hay reglas activas';

  @override
  String get noActiveRulesSubtitle =>
      'Crea tu primera regla para realizar respaldos automáticos desde tu dispositivo a Google Drive, Dropbox, SFTP o cualquier otra nube.';

  @override
  String get createNewRule => 'Crear nueva regla';

  @override
  String get ruleOptionsTooltip => 'Opciones de regla';

  @override
  String get syncNow => 'Sincronizar ahora';

  @override
  String get statusWaiting => 'En espera';

  @override
  String get statusInProgress => 'En curso...';

  @override
  String get statusCompleted => 'Completado';

  @override
  String get statusFailed => 'Error';

  @override
  String get editRuleTitle => 'Editar regla de respaldo';

  @override
  String get newRuleTitle => 'Nueva regla de sincronización';

  @override
  String get ruleDialogSubtitle =>
      'Configura el respaldo automático entre una carpeta local y la nube.';

  @override
  String get ruleNameOptional => 'Nombre de regla (opcional)';

  @override
  String get ruleNameHint => 'Ej. Respaldo Fotos DCIM o Documentos Trabajo';

  @override
  String get sourceLocalFolder => 'Carpeta local de origen';

  @override
  String get sourceLocalFolderHint =>
      '/storage/emulated/0/DCIM o /home/usuario/Imágenes';

  @override
  String get browseFolders => 'Examinar carpetas';

  @override
  String get selectLocalFolderError =>
      'Introduce o selecciona una carpeta local';

  @override
  String get noCloudsConfiguredSync =>
      'No hay nubes configuradas. Añade una cuenta en la nube desde Inicio antes de continuar.';

  @override
  String get remoteDestinationPath => 'Ruta remota de destino';

  @override
  String get syncMode => 'Modo de sincronización';

  @override
  String get syncModeCopy => 'Respaldo incremental';

  @override
  String get syncModeCopyDesc =>
      'Sube archivos nuevos y modificados conservando siempre los archivos en la nube.';

  @override
  String get syncModeSync => 'Sincronización espejo';

  @override
  String get syncModeSyncDesc =>
      'Hace que el destino remoto sea idéntico a la carpeta local (los eliminados localmente se borran de la nube).';

  @override
  String get syncFrequency => 'Frecuencia de ejecución';

  @override
  String get freqManual => 'Manual (solo bajo demanda)';

  @override
  String get freq15Min => 'Cada 15 minutos';

  @override
  String get freq30Min => 'Cada 30 minutos';

  @override
  String get freqHourly => 'Cada hora';

  @override
  String get freq6Hours => 'Cada 6 horas';

  @override
  String get freq12Hours => 'Cada 12 horas';

  @override
  String get freqDaily => 'Cada día (24 horas)';

  @override
  String get activateRuleImmediately => 'Activar regla de inmediato';

  @override
  String get activateRuleImmediatelyDesc =>
      'La sincronización se ejecutará en segundo plano según el intervalo especificado';

  @override
  String get updateRule => 'Actualizar';

  @override
  String get saveRule => 'Guardar regla';

  @override
  String get selectCloudProvider => 'Seleccionar proveedor de nube:';

  @override
  String get cloudAccountName => 'Nombre de la cuenta de nube';

  @override
  String get cloudAccountNameHint =>
      'Ej. GoogleDrive, TrabajoDropbox (sin espacios)';

  @override
  String get enterNameError => 'Por favor introduce un nombre';

  @override
  String get noSpacesOrColons => 'No se permiten espacios ni \":\"';

  @override
  String get oauthMode => 'Modo Client ID (OAuth2)';

  @override
  String get oauthOfficial => 'UnifyCloud (Oficial / Recomendado)';

  @override
  String get oauthOfficialComingSoon => 'UnifyCloud (Próximamente)';

  @override
  String get oauthRclone => 'Rclone (Cuota compartida)';

  @override
  String get oauthCustom => 'Client ID Personal (Avanzado)';

  @override
  String get officialOauthTitle => 'Credenciales oficiales de UnifyCloud';

  @override
  String get officialOauthDesc =>
      'Credenciales preconfiguradas para conectar de inmediato con cuota dedicada y máxima velocidad.';

  @override
  String get rcloneOauthDesc =>
      'Claves de código abierto compartidas de Rclone. Pueden sufrir límites de cuota o errores 403 de Google.';

  @override
  String get customClientId => 'Client ID';

  @override
  String get customClientSecret => 'Client Secret';

  @override
  String get selectVaultDestination =>
      'Selecciona la nube de destino para el Baúl';

  @override
  String get vaultPasswordRequired => 'La contraseña de cifrado es obligatoria';

  @override
  String get vaultPasswordsDoNotMatch => 'Las contraseñas no coinciden';

  @override
  String errorAddingRemote(String error) {
    return 'Error al añadir la nube: $error';
  }

  @override
  String get fileNameEncryption => 'Cifrado de nombres de archivo';

  @override
  String get encryptStandard =>
      'Estándar (Nombres de archivo totalmente cifrados - Recomendado)';

  @override
  String get encryptObscure => 'Ofuscación simple (Conserva extensiones)';

  @override
  String get encryptOff => 'Desactivado (Nombres visibles en claro)';

  @override
  String get encryptFolderNames => 'Cifrar también los nombres de carpeta';

  @override
  String get encryptFolderNamesDesc =>
      'Oculta por completo la estructura de directorios en la nube';

  @override
  String get connectCloud => 'Conectar nube';

  @override
  String get reopenAuth => 'Reabrir';

  @override
  String get linkCopiedToClipboard => '¡Enlace copiado al portapapeles!';

  @override
  String errorOpenBrowserGeneric(String error) {
    return 'No se pudo abrir el navegador: $error';
  }

  @override
  String get shareableLinkTitle => 'Enlace para compartir';

  @override
  String shareLinkAccessDescription(String item) {
    return 'Cualquier persona con este enlace podrá acceder a $item:';
  }

  @override
  String get open => 'Abrir';

  @override
  String activeTransfersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transferencias activas',
      one: '1 transferencia activa',
    );
    return '$_temp0';
  }

  @override
  String transfersQueueCount(int count) {
    return 'Cola de transferencias ($count)';
  }

  @override
  String get noTransfersInProgress => 'No hay transferencias en curso';

  @override
  String get transfersEmptySubtitle =>
      'Todos los archivos descargados o subidos aparecerán aquí';

  @override
  String get cancelled => 'Cancelado';

  @override
  String get appLockedTitle => 'Aplicación bloqueada';

  @override
  String get unlockWithBiometrics => 'Desbloquear con biometría';

  @override
  String get pinMustBe6Digits => 'El PIN debe tener exactamente 6 dígitos';

  @override
  String get pinIncorrect => 'PIN incorrecto. Inténtalo de nuevo.';

  @override
  String get pinsDoNotMatch => 'Los PIN no coinciden. Inténtalo de nuevo.';

  @override
  String get pinStepOld => 'Introduce tu PIN actual para continuar.';

  @override
  String get pinStepNew => 'Introduce tu nuevo PIN de 6 dígitos.';

  @override
  String get pinStepConfirm =>
      'Vuelve a introducir el nuevo PIN para confirmarlo.';

  @override
  String get pinStepVerify => 'Introduce tu PIN para confirmar la operación.';

  @override
  String get pinTitleSetup => 'Configurar PIN de seguridad';

  @override
  String get pinTitleChange => 'Modificar PIN de seguridad';

  @override
  String get pinTitleVerify => 'Verificación de seguridad';

  @override
  String get pinContinue => 'Continuar';

  @override
  String get errorDetails => 'Detalles del error';

  @override
  String get errorDetailsCopied =>
      'Detalles del error copiados al portapapeles';

  @override
  String get collapse => 'Contraer';

  @override
  String get expand => 'Expandir';

  @override
  String get copyError => 'Copiar error';

  @override
  String get errorNetwork =>
      'Conexión ausente o inestable. Comprueba tu conexión a internet e inténtalo de nuevo.';

  @override
  String get errorDiskSpace =>
      'Espacio de almacenamiento insuficiente o disco lleno. Libera memoria para continuar.';

  @override
  String get errorAuthExpired =>
      'Sesión o token caducado/revocado. Vuelve a conectar tu cuenta.';

  @override
  String get errorNotFound =>
      'Elemento o carpeta no encontrado en el proveedor de nube.';

  @override
  String get errorPermissionDenied =>
      'Permiso denegado para realizar esta operación en la nube.';

  @override
  String get errorGeneric => 'Se produjo un error durante la operación.';

  @override
  String get desktopAndSystem => 'Escritorio y sistema';

  @override
  String get desktopAndSystemSubtitle =>
      'Inicio automático, ejecución en segundo plano y bandeja del sistema';

  @override
  String get autostartOnBoot => 'Iniciar al arrancar el sistema';

  @override
  String get autostartOnBootSubtitle =>
      'Iniciar automáticamente UnifyCloud en segundo plano al iniciar sesión';

  @override
  String get minimizeToTray => 'Minimizar a la bandeja del sistema';

  @override
  String get minimizeToTraySubtitle =>
      'Mantener UnifyCloud ejecutándose en segundo plano al cerrar la ventana';

  @override
  String get trayStatusIdle => 'Inactivo (sin transferencias activas)';

  @override
  String trayStatusActive(int count, String speed) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transferencias activas ($speed)',
      one: '1 transferencia activa ($speed)',
    );
    return '$_temp0';
  }

  @override
  String get trayShowWindow => 'Mostrar UnifyCloud';

  @override
  String get trayHideWindow => 'Ocultar en la bandeja';

  @override
  String get trayQuit => 'Salir de UnifyCloud';

  @override
  String get trayTooltip => 'UnifyCloud - Gestor de almacenamiento en la nube';

  @override
  String trayStatusLine(String status) {
    return 'Estado: $status';
  }

  @override
  String get bgNotificationInitialTitle => 'Transferencias de UnifyCloud';

  @override
  String get bgNotificationInitialContent =>
      'Gestionando transferencias en segundo plano...';

  @override
  String bgNotificationProgressContent(String speed, int percentage) {
    return '$speed • $percentage% completado';
  }

  @override
  String get bgNotificationIdleContent =>
      'Se han completado todas las transferencias.';

  @override
  String get pinTitleConfirm => 'Confirmar código PIN';

  @override
  String get pinTitleEnterCurrent => 'Introducir PIN actual';

  @override
  String get pinTitleNew => 'Nuevo código PIN';

  @override
  String get pinTitleConfirmNew => 'Confirmar nuevo PIN';

  @override
  String get pinStepSetupNew =>
      'Crea un código numérico de 6 dígitos para proteger la aplicación.';

  @override
  String get pinStepSetupConfirm =>
      'Vuelve a introducir el código PIN para confirmarlo.';

  @override
  String pinTooManyAttempts(int seconds) {
    return 'Demasiados intentos fallidos. Inténtalo de nuevo en $seconds s.';
  }

  @override
  String pinVerificationError(String error) {
    return 'Error durante la verificación: $error';
  }

  @override
  String get biometricAuthReason => 'Autentícate para acceder a UnifyCloud';

  @override
  String syncRulesCount(int count) {
    return 'Reglas de sincronización ($count)';
  }

  @override
  String get noSyncRulesEmptyDesc =>
      'Crea una regla para respaldar carpetas locales, reflejar una carpeta remota en tu dispositivo o mantener ambas sincronizadas en dos direcciones — periódicamente, cada día a una hora fija o bajo demanda.';

  @override
  String get neverSynced => 'Nunca sincronizado';

  @override
  String get lastSyncNow => 'Última sincr.: ahora mismo';

  @override
  String lastSyncMinutesAgo(int minutes) {
    return 'Última sincr.: hace $minutes min';
  }

  @override
  String lastSyncHoursAgo(int hours) {
    return 'Última sincr.: hace $hours h';
  }

  @override
  String lastSyncDate(String date) {
    return 'Última sincr.: $date';
  }

  @override
  String localFolderNotFound(String path) {
    return 'Carpeta local no encontrada: $path';
  }

  @override
  String get selectDestinationCloudError => 'Selecciona una nube de destino';

  @override
  String get remoteDestinationPathHint => 'Backup/Fotos o /';

  @override
  String get enterDestinationPathError => 'Introduce una ruta de destino';

  @override
  String get activateRuleManualOnlyDesc =>
      'Si está desactivada, la regla solo podrá iniciarse manualmente.';

  @override
  String get presetPhotosDcim => 'Fotos (DCIM)';

  @override
  String get presetPictures => 'Imágenes';

  @override
  String get presetDocuments => 'Documentos';

  @override
  String get presetDownloads => 'Descargas';

  @override
  String defaultBackupRuleName(String name) {
    return 'Respaldo $name';
  }

  @override
  String defaultSyncRuleName(String name) {
    return 'Sincronización $name';
  }

  @override
  String get folderFallbackName => 'Carpeta';

  @override
  String get providerLocalName => 'Disco local';

  @override
  String get providerCryptName => 'Cifrado E2E (Crypt)';

  @override
  String get providerSubtitleDrive => 'Almacenamiento en la nube OAuth2';

  @override
  String get providerSubtitleDropbox =>
      'Sincronización y compartición de archivos';

  @override
  String get providerSubtitleOneDrive =>
      'Almacenamiento personal y empresarial';

  @override
  String get providerSubtitleWebdav => 'Nube autoalojada o corporativa';

  @override
  String get providerSubtitleSftp => 'Servidor remoto seguro';

  @override
  String get providerSubtitleS3 => 'Bucket de almacenamiento de objetos';

  @override
  String get providerSubtitleLocal => 'Carpeta local del sistema';

  @override
  String get providerSubtitleCrypt =>
      'Cifra archivos y nombres con AES-256 en cualquier nube';

  @override
  String get noUnifyCloudClientId =>
      'No hay Client ID de UnifyCloud disponible para este proveedor. Usa Rclone o un Client ID personal.';

  @override
  String get noRcloneClientId =>
      'No hay Client ID de Rclone disponible para este proveedor. Usa un Client ID personal.';

  @override
  String get enterClientIdForOauth =>
      'Introduce el Client ID para iniciar sesión con OAuth2';

  @override
  String get oauthStartingLocalServer =>
      'Iniciando servidor local de inicio de sesión...';

  @override
  String get oauthBrowserOpened =>
      'Navegador abierto. Esperando autorización...';

  @override
  String get oauthBrowserNotSupported =>
      'Apertura automática no compatible. Abre o copia el enlace siguiente en tu navegador:';

  @override
  String get oauthCompletedSuccess => '¡Autenticación completada con éxito!';

  @override
  String oauthErrorPrefix(String error) {
    return 'Error OAuth: $error';
  }

  @override
  String get officialOauthActionDesc =>
      'Inicio de sesión rápido y verificado con credenciales dedicadas de UnifyCloud. Haz clic en «Iniciar sesión en el navegador» sin configuración manual.';

  @override
  String get rcloneOauthTitle => 'Client ID público de Rclone';

  @override
  String get rcloneOauthWarningDesc =>
      'Pueden producirse ralentizaciones o bloqueos por cuotas compartidas.';

  @override
  String get customOauthGuideInfo =>
      'Crea tus propios ID de forma independiente: consulta docs/oauth_setup_guide.md para ver la guía paso a paso.';

  @override
  String get customGoogleClientIdLabel => 'Client ID personal de Google';

  @override
  String get customOauthClientIdLabel => 'Client ID personal (OAuth2)';

  @override
  String get customGoogleClientIdHint => 'Ej. xxxxx.apps.googleusercontent.com';

  @override
  String get enterYourClientIdError => 'Introduce tu Client ID';

  @override
  String get customClientSecretOptional => 'Client Secret (Opcional)';

  @override
  String get authenticating => 'Autenticando...';

  @override
  String get startBrowserLogin => 'Iniciar sesión en el navegador (OAuth2)';

  @override
  String get browserLaunchedOrCopy =>
      'Navegador iniciado (o copia el enlace abajo)';

  @override
  String get copyLinkToCompleteLogin =>
      'Copia el enlace para completar el acceso en tu navegador';

  @override
  String get copyLinkAndPasteHint =>
      '¡Enlace copiado al portapapeles! Pégalo en tu navegador.';

  @override
  String get tokenJsonLabel => 'Token JSON (generado o pegado)';

  @override
  String get webdavUrlLabel => 'URL WebDAV / Nextcloud';

  @override
  String get s3EndpointLabel => 'Endpoint S3';

  @override
  String get sftpHostLabel => 'Host / Servidor SFTP';

  @override
  String get requiredFieldError => 'Campo obligatorio';

  @override
  String get s3AccessKeyId => 'Access Key ID';

  @override
  String get usernameLabel => 'Usuario';

  @override
  String get s3SecretAccessKey => 'Secret Access Key';

  @override
  String get passwordLabel => 'Contraseña';

  @override
  String get localProviderInfo =>
      'El proveedor local te permite explorar y copiar archivos hacia o desde el sistema de archivos del dispositivo.';

  @override
  String get e2eEncryptionTitle =>
      'Cifrado de extremo a extremo en el cliente (AES-256)';

  @override
  String get e2eEncryptionDesc =>
      'Los archivos y sus nombres se cifran en tu dispositivo antes de enviarse a la nube de destino. Ni siquiera el proveedor podrá leerlos.';

  @override
  String get noTargetCloudForVault =>
      'No hay nube de destino disponible. Conecta primero otra nube (ej. Google Drive, OneDrive o Disco local) para crear el baúl cifrado.';

  @override
  String get vaultTargetCloudLabel => 'Nube de destino *';

  @override
  String get vaultTargetCloudHelper =>
      'La nube donde se almacenarán los archivos cifrados';

  @override
  String get vaultTargetPathLabel => 'Ruta o carpeta de destino';

  @override
  String get vaultTargetPathHint => 'ej. baul o datos_secretos';

  @override
  String get vaultTargetPathHelper =>
      'Carpeta en la nube remota donde guardar los archivos cifrados (opcional)';

  @override
  String get vaultMasterPasswordLabel =>
      'Contraseña de cifrado (Contraseña principal) *';

  @override
  String get vaultMasterPasswordHelper =>
      'Guárdala bien: sin esta contraseña no será posible recuperar los archivos';

  @override
  String get vaultEnterPasswordError => 'Introduce la contraseña de cifrado';

  @override
  String get vaultConfirmPasswordRequired => 'Confirmar contraseña *';

  @override
  String get vaultConfirmPasswordError => 'Confirma la contraseña';

  @override
  String get vaultSaltOptionalLabel =>
      'Salt / Contraseña secundaria (Opcional)';

  @override
  String get vaultSaltHelper =>
      'Añade seguridad adicional frente a ataques de fuerza bruta';

  @override
  String oauthPortOccupied(int port) {
    return 'El puerto $port ya está ocupado por otro proceso. Cierra las sesiones abiertas de Rclone o del navegador e inténtalo de nuevo.';
  }

  @override
  String get oauthHtmlSuccessTitle => 'UnifyCloud - Autenticado';

  @override
  String get oauthHtmlSuccessHeading => '¡Autenticación correcta!';

  @override
  String get oauthHtmlSuccessBody =>
      'Puedes cerrar esta pestaña y volver a la aplicación UnifyCloud.';

  @override
  String get oauthHtmlErrorTitle => 'UnifyCloud - Error';

  @override
  String get oauthHtmlErrorHeading => 'Error de autenticación';

  @override
  String get oauthInvalidState => 'Parámetro state OAuth no válido.';

  @override
  String get oauthInvalidCode => 'Código de autorización no válido.';

  @override
  String get folderDownloadUnsupported =>
      'La descarga directa de carpetas no está soportada. Selecciona archivos individuales.';

  @override
  String downloadingSingleItem(String name) {
    return 'Iniciando descarga de \"$name\"...';
  }

  @override
  String downloadingMultipleItems(int count) {
    return 'Iniciando descarga de $count archivos...';
  }

  @override
  String filesAddedToDownloadQueue(int count) {
    return '$count archivos añadidos a la cola de descarga.';
  }

  @override
  String filesAddedToDownloadQueueWithSkipped(int count, int dirs) {
    return '$count archivos añadidos a la cola de descarga ($dirs carpetas excluidas).';
  }

  @override
  String get deleteSingleFolderTitle => '¿Eliminar carpeta?';

  @override
  String get deleteSingleFileTitle => '¿Eliminar archivo?';

  @override
  String deleteSingleItemPrompt(String name) {
    return '¿Estás seguro de que deseas eliminar definitivamente \"$name\"?';
  }

  @override
  String get itemDeletedSuccess => 'Elemento eliminado';

  @override
  String get sortDateAsc => 'Fecha (Más antiguo primero)';

  @override
  String get sortByTooltip => 'Ordenar por';

  @override
  String filesAddedToUploadQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count archivos añadidos a la cola de subida',
      one: '1 archivo añadido a la cola de subida',
    );
    return '$_temp0';
  }

  @override
  String folderAddedToUploadQueue(int count) {
    return 'Carpeta añadida a la subida ($count archivos en cola)';
  }

  @override
  String dragDropInProgress(String action, int count, String src, String dst) {
    return '$action de $count elementos de [$src] a [$dst] en curso...';
  }

  @override
  String get copySelected => 'Copiar seleccionados';

  @override
  String get cutSelected => 'Cortar seleccionados';

  @override
  String get searchFilesHint => 'Buscar archivos o carpetas...';

  @override
  String get e2eActiveTooltip =>
      'Cifrado de extremo a extremo activo (AES-256)\nArchivos y carpetas cifrados en el cliente';

  @override
  String get disableDualPaneTooltip => 'Desactivar doble panel';

  @override
  String get enableDualPaneTooltip => 'Activar doble panel (Commander)';

  @override
  String dropToCopyTo(String remote) {
    return 'Suelta para copiar en [$remote]';
  }

  @override
  String get destinationFallback => 'destino';

  @override
  String clipboardBannerSingle(String action, String name, String remote) {
    return '$action: \"$name\" de [$remote]';
  }

  @override
  String clipboardBannerMultiple(String action, int count, String remote) {
    return '$action: $count elementos de [$remote]';
  }

  @override
  String transferStartedSingle(String name) {
    return 'Transferencia iniciada para \"$name\"';
  }

  @override
  String transfersStartedCount(int count) {
    return '$count transferencias iniciadas';
  }

  @override
  String get noCloudSelectedTitle => 'Ninguna nube seleccionada';

  @override
  String get noCloudSelectedSubtitle =>
      'Selecciona una nube del menú superior.';

  @override
  String loadingFilesFromRemote(String remote) {
    return 'Cargando archivos de $remote...';
  }

  @override
  String loadingFolder(String folder) {
    return 'Cargando $folder...';
  }

  @override
  String get readingDirectory => 'Leyendo directorio...';

  @override
  String downloadStartedSavedTo(String path) {
    return 'Descarga iniciada: guardando en $path';
  }

  @override
  String get noCloudSelected => 'Ninguna nube seleccionada.';

  @override
  String get noLinkReturnedByProvider =>
      'El proveedor no devolvió ningún enlace.';

  @override
  String get publicLinksNotSupported =>
      'Este proveedor de nube no admite la creación de enlaces públicos.';

  @override
  String errorCreatingShareLink(String error) {
    return 'Error al crear el enlace: $error';
  }

  @override
  String get newNameLabel => 'Nuevo nombre';

  @override
  String itemDetailsSizeWithBytes(String size, int bytes) {
    return 'Tamaño: $size ($bytes bytes)';
  }

  @override
  String get shareLinkAccessFile =>
      'Cualquier persona con este enlace podrá acceder a este archivo:';

  @override
  String get shareLinkAccessFolder =>
      'Cualquier persona con este enlace podrá acceder a esta carpeta:';

  @override
  String get invalidUrlOrBrowser =>
      'URL no válida o no se puede abrir el navegador.';

  @override
  String noAppToOpenFile(String name) {
    return 'No hay ninguna aplicación instalada para abrir \"$name\".';
  }

  @override
  String get permissionDeniedOpenFile =>
      'Permiso denegado para abrir el archivo con la aplicación del sistema.';

  @override
  String get noDefaultAppFound =>
      'No se encontró ninguna aplicación predeterminada para abrir este archivo.';

  @override
  String unableToOpenFile(String error) {
    return 'No se pudo abrir el archivo: $error';
  }

  @override
  String downloadingForExternalOpen(String name) {
    return 'Descargando \"$name\" para abrir externamente...';
  }

  @override
  String errorOpeningFile(String error) {
    return 'Error al abrir el archivo: $error';
  }

  @override
  String get selectFilesToUpload =>
      'Selecciona los archivos para subir a la nube';

  @override
  String get selectFolderToUpload =>
      'Selecciona la carpeta para subir a la nube';

  @override
  String get copyRightCompact => 'Copiar ->';

  @override
  String copyRightCountCompact(int count) {
    return 'Copiar ($count) ->';
  }

  @override
  String get moveRightCompact => 'Mover ->';

  @override
  String moveRightCountCompact(int count) {
    return 'Mover ($count) ->';
  }

  @override
  String get copyLeftCompact => '<- Copiar';

  @override
  String copyLeftCountCompact(int count) {
    return '<- Copiar ($count)';
  }

  @override
  String get moveLeftCompact => '<- Mover';

  @override
  String moveLeftCountCompact(int count) {
    return '<- Mover ($count)';
  }

  @override
  String get clear => 'Limpiar';

  @override
  String get noRecentTransfers => 'No hay transferencias recientes';

  @override
  String get recentTransfersSubtitle =>
      'Las descargas, subidas y copias en la nube aparecerán aquí.';

  @override
  String completedWithProgress(String progress) {
    return 'Completado • $progress';
  }

  @override
  String transferFailedError(String error) {
    return 'Error: $error';
  }

  @override
  String get transferFailedFallback => 'Error en la transferencia';

  @override
  String get cancelledByUser => 'Cancelado por el usuario';

  @override
  String get localLocation => 'Local';

  @override
  String get moveToBadge => 'Mover a';

  @override
  String get copyToBadge => 'Copiar a';

  @override
  String get copiedExclamation => '¡Copiado!';

  @override
  String get running => 'En curso';

  @override
  String get uploadChooseTypePrompt => 'Elige qué quieres subir:';

  @override
  String get longPressActionTitle => 'Acción de pulsación larga';

  @override
  String get longPressActionSelect => 'Seleccionar';

  @override
  String get longPressActionSelectDesc =>
      'Mantener pulsado un elemento activa la selección múltiple.';

  @override
  String get longPressActionMove => 'Mover (Arrastrar)';

  @override
  String get longPressActionMoveDesc =>
      'Mantener pulsado un elemento permite arrastrarlo a una carpeta u otro panel para moverlo.';

  @override
  String get longPressActionMenu => 'Menú de acciones';

  @override
  String get longPressActionMenuDesc =>
      'Mantener pulsado un elemento abre su menú de acciones (abrir, descargar, renombrar, eliminar).';

  @override
  String get longPressActionCut => 'Cortar';

  @override
  String get longPressActionCutDesc =>
      'Mantener pulsado un elemento lo corta al portapapeles para moverlo pegándolo en otro lugar.';

  @override
  String get pinnedFavorites => 'Fijados';

  @override
  String get noPinnedFavoritesHint =>
      'Fija archivos o carpetas desde el Explorador para tenerlos aquí.';

  @override
  String get pinToHome => 'Fijar en Inicio';

  @override
  String get unpinFromHome => 'Quitar de Inicio';

  @override
  String pinnedToHomeFeedback(String name) {
    return '\"$name\" fijado en Inicio';
  }

  @override
  String unpinnedFromHomeFeedback(String name) {
    return '\"$name\" quitado de Inicio';
  }

  @override
  String get openContainingFolder => 'Abrir carpeta en el Explorador';

  @override
  String remoteNotConnected(String remote) {
    return 'La nube \"$remote\" ya no está conectada';
  }

  @override
  String get androidStoragePermissionTitle =>
      'Acceso a todos los archivos requerido';

  @override
  String get androidStoragePermissionDesc =>
      'Android oculta los archivos locales hasta que concedas el permiso de \"Acceso a todos los archivos\" a UnifyCloud. Las carpetas se ven, pero los archivos no aparecen.';

  @override
  String get grantPermission => 'Conceder';

  @override
  String get refreshCurrentFolder => 'Actualizar carpeta';

  @override
  String get globalSearch => 'Búsqueda global';

  @override
  String get currentFolderScope => 'Carpeta actual';

  @override
  String get globalSearchHint => 'Buscar en las nubes (ej. informe o *.pdf)...';

  @override
  String get searchAction => 'Buscar';

  @override
  String get stopSearch => 'Detener';

  @override
  String get allClouds => 'Todas las nubes';

  @override
  String get fileTypeFilter => 'Tipo';

  @override
  String get fileTypeAll => 'Todos los tipos';

  @override
  String get fileTypeDocuments => 'Documentos';

  @override
  String get fileTypeImages => 'Imágenes';

  @override
  String get fileTypeVideos => 'Vídeos';

  @override
  String get fileTypeAudio => 'Audio';

  @override
  String get fileTypeArchives => 'Archivos comprimidos';

  @override
  String get fileTypeCustom => 'Personalizado (.ext)';

  @override
  String get customExtensionsTitle => 'Extensiones personalizadas';

  @override
  String get customExtensionsHint => 'ej. .pdf, .docx, .log';

  @override
  String get sizeFilter => 'Tamaño';

  @override
  String get sizeAny => 'Cualquier tamaño';

  @override
  String get sizeUnder1Mb => '< 1 MB';

  @override
  String get size1To100Mb => '1–100 MB';

  @override
  String get sizeOver100Mb => '> 100 MB';

  @override
  String get sizeOver1Gb => '> 1 GB';

  @override
  String get depthFilter => 'Profundidad';

  @override
  String get depthUnlimited => 'Ilimitada';

  @override
  String depthLevel(int depth) {
    return 'Profundidad máx. $depth';
  }

  @override
  String get includeFoldersChip => 'Carpetas';

  @override
  String scanningProgress(String remote, int files, int dirs) {
    return 'Escaneando $remote • $files archivos, $dirs carpetas';
  }

  @override
  String scanningAllProgress(int files, int dirs) {
    return 'Escaneando nubes • $files archivos, $dirs carpetas';
  }

  @override
  String searchResultsSummary(int count, int files, int dirs) {
    return '$count resultados ($files archivos, $dirs carpetas escaneadas)';
  }

  @override
  String searchTruncatedNotice(int count) {
    return 'Mostrando los primeros $count resultados. Refina tu búsqueda o filtros.';
  }

  @override
  String searchWarningsTitle(int count) {
    return 'Advertencias parciales ($count)';
  }

  @override
  String get globalSearchEmptyPrompt =>
      'Introduce un nombre, patrón glob (ej. *.pdf) o selecciona filtros para buscar en todas las nubes.';

  @override
  String get globalSearchNoResults =>
      'Ningún archivo coincide con tu búsqueda global.';

  @override
  String get searchCancelledLabel => 'Búsqueda detenida';

  @override
  String get openAction => 'Abrir';

  @override
  String get notifChannelTransfersName => 'Transferencias activas';

  @override
  String get notifChannelTransfersDesc =>
      'Notificaciones persistentes durante subidas y descargas.';

  @override
  String get notifChannelResultsName => 'Transferencias completadas';

  @override
  String get notifChannelResultsDesc =>
      'Resúmenes al finalizar las transferencias.';

  @override
  String get notifChannelErrorsName => 'Errores y reportes';

  @override
  String get notifChannelErrorsDesc =>
      'Alertas ante fallos de transferencia y errores inesperados.';

  @override
  String notifDownloadingSingle(String fileName) {
    return 'Descargando $fileName';
  }

  @override
  String notifDownloadingMultiple(int count) {
    return 'Descargando $count archivos';
  }

  @override
  String notifUploadingSingle(String fileName) {
    return 'Subiendo $fileName';
  }

  @override
  String notifUploadingMultiple(int count) {
    return 'Subiendo $count archivos';
  }

  @override
  String notifDownloadCompletedSingle(String fileName) {
    return '$fileName descargado';
  }

  @override
  String notifDownloadCompletedMultiple(int count) {
    return '$count archivos descargados';
  }

  @override
  String notifUploadCompletedSingle(String fileName) {
    return '$fileName subido';
  }

  @override
  String notifUploadCompletedMultiple(int count) {
    return '$count archivos subidos';
  }

  @override
  String notifTransfersCompletedSummary(int count) {
    return '$count transferencias completadas';
  }

  @override
  String transferFailedNotificationTitle(String fileName) {
    return 'Error en transferencia: $fileName';
  }

  @override
  String get criticalErrorNotificationTitle => 'Error inesperado de UnifyCloud';

  @override
  String get notifTapToReportIssue => 'Toca para reportar en GitLab';

  @override
  String get reportIssue => 'Reportar error';

  @override
  String get reportIssueTitle => 'Reportar problema en GitLab';

  @override
  String get reportIssuePrivacyNote =>
      'Revisa los detalles redactados antes de abrir GitLab. Tokens, contraseñas y sales se ocultan automáticamente.';

  @override
  String get openGitLabIssue => 'Abrir incidencia en GitLab';

  @override
  String get notificationsTitle => 'Notificaciones';

  @override
  String get transferNotificationsTitle => 'Notificaciones de transferencia';

  @override
  String get transferNotificationsSubtitle =>
      'Mostrar avisos al completar subidas y descargas';

  @override
  String get errorNotificationsTitle => 'Alertas de errores críticos';

  @override
  String get errorNotificationsSubtitle =>
      'Notificar fallos y errores graves con reporte en GitLab';

  @override
  String get syncNotificationsTitle => 'Notificaciones de sincronización';

  @override
  String get syncNotificationsSubtitle =>
      'Mostrar progreso y resúmenes de sincronizaciones manuales y programadas';

  @override
  String get notifChannelSyncName => 'Sincronización y Respaldo';

  @override
  String get notifChannelSyncDesc =>
      'Muestra el progreso y los resultados de las reglas de sincronización';

  @override
  String notifSyncInProgressTitle(String ruleName) {
    return 'Sincronizando: $ruleName';
  }

  @override
  String notifSyncCompletedTitle(String ruleName) {
    return 'Sincronización completada: $ruleName';
  }

  @override
  String notifSyncFailedTitle(String ruleName) {
    return 'Error de sincronización: $ruleName';
  }

  @override
  String notifAuthExpiredTitle(String remoteName) {
    return 'Sesión caducada: $remoteName';
  }

  @override
  String get notifAuthExpiredBody =>
      'La sesión en la nube caducó o fue revocada. Toca para revisar las cuentas.';

  @override
  String get explorerBatchDeleteErrorTitle => 'Error al eliminar en lote';

  @override
  String get explorerRenameErrorTitle => 'Error al renombrar';

  @override
  String get startupErrorNotificationTitle => 'Error de inicio del motor';

  @override
  String get deviceDisksTitle => 'Discos del dispositivo';

  @override
  String deviceDisksCount(int count) {
    return 'Discos del dispositivo ($count)';
  }

  @override
  String get noDeviceDisksDetected =>
      'No se detectaron discos en el dispositivo';

  @override
  String get refreshDisksTooltip => 'Actualizar discos del dispositivo';

  @override
  String get mountKindInternal => 'Interno';

  @override
  String get mountKindUsb => 'USB';

  @override
  String get mountKindSdCard => 'Tarjeta SD';

  @override
  String get mountKindSsd => 'SSD';

  @override
  String get mountKindHdd => 'HDD';

  @override
  String get mountKindExternal => 'Externo';

  @override
  String get localMountRootLabel => 'Ruta de montaje / carpeta';

  @override
  String get chooseMountOrFolder =>
      'Elige un montaje detectado o una carpeta personalizada';

  @override
  String get cloudAccountsSection => 'Cuentas en la nube';

  @override
  String get deviceDisksSection => 'Discos del dispositivo';

  @override
  String get showAllDeviceMountsTitle =>
      'Mostrar discos del sistema y de solo lectura';

  @override
  String get showAllDeviceMountsSubtitle =>
      'Incluir particiones del sistema, no editables y de solo lectura en Discos del dispositivo';

  @override
  String get readOnlyBadge => 'Solo lectura';

  @override
  String get selectDrivesToSearchTitle => 'Seleccionar unidades para buscar';

  @override
  String get allDrives => 'Todas las unidades';

  @override
  String selectedDrivesCount(int count) {
    return '$count unidades';
  }

  @override
  String get apply => 'Aplicar';

  @override
  String get syncInterruptedByRestart =>
      'La sincronización se interrumpió al cerrar la app. Toca Sincronizar ahora para reanudar.';

  @override
  String get syncProgressLost =>
      'Se perdió la conexión con el trabajo de sincronización en segundo plano.';

  @override
  String get syncDestinationDiskNotConnected =>
      'El disco de destino no está conectado o montado.';

  @override
  String get syncDestinationDiskReadOnly =>
      'El disco de destino es de solo lectura y no se puede usar para copias de seguridad.';

  @override
  String get syncDeviceDiskOffline => 'Disco desconectado';

  @override
  String syncFilesProgress(int done, int total) {
    return '$done/$total archivos';
  }

  @override
  String get syncScanningFiles => 'Analizando archivos...';

  @override
  String get syncDirection => 'Dirección de sincronización';

  @override
  String get syncDirLocalToRemote => 'Local → Remoto';

  @override
  String get syncDirRemoteToLocal => 'Remoto → Local';

  @override
  String get syncDirBidirectional => 'Espejo bidireccional';

  @override
  String get syncDirLocalToRemoteDesc =>
      'Copia o refleja los cambios de este dispositivo a la nube o disco externo.';

  @override
  String get syncDirRemoteToLocalDesc =>
      'Descarga o refleja los cambios desde la nube o disco para que la carpeta local sea idéntica.';

  @override
  String get syncDirBidirectionalDesc =>
      'Mantén ambas carpetas reflejadas: ediciones, archivos nuevos y eliminaciones se sincronizan en ambas direcciones.';

  @override
  String get syncModeBisync => 'Espejo bidireccional';

  @override
  String get syncModeBisyncDesc =>
      'Ediciones y eliminaciones se sincronizan en ambos sentidos. En caso de conflicto se conserva la versión más reciente y se guarda una copia.';

  @override
  String get syncModeCopyReverseDesc =>
      'Descarga archivos nuevos y modificados desde el remoto sin eliminar archivos locales.';

  @override
  String get syncModeSyncReverseDesc =>
      'Hace la carpeta local idéntica a la remota (los archivos eliminados en el remoto se eliminan localmente).';

  @override
  String get localFolderLabel => 'Carpeta local';

  @override
  String get remoteLocationLabel => 'Nube / Disco del dispositivo';

  @override
  String get remoteFolderPathLabel => 'Ruta de carpeta remota';

  @override
  String get remoteFolderPathHintReverse =>
      'ej. Documentos (dejar vacío para la raíz)';

  @override
  String get bidirectionalConflictHint =>
      'La primera ejecución combina ambas carpetas de forma segura sin eliminar archivos. Las siguientes reflejan ediciones y eliminaciones en ambos sentidos.';

  @override
  String get freqDailyAt => 'Cada día a una hora fija';

  @override
  String freqDailyAtTime(String time) {
    return 'Cada día a las $time';
  }

  @override
  String get syncScheduledTimeLabel => 'Hora programada del día';

  @override
  String get syncScheduledTimeHint =>
      'Toca para elegir cuándo ejecutar la regla cada día';

  @override
  String trayStatusSyncing(int count, String detail) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sincronizando $count reglas ($detail)',
      one: 'Sincronizando ($detail)',
    );
    return '$_temp0';
  }

  @override
  String trayStatusSyncingSimple(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sincronizando $count reglas',
      one: 'Sincronización en curso',
    );
    return '$_temp0';
  }

  @override
  String get navigationPrefetchTitle => 'Precargar subcarpetas';

  @override
  String get prefetchModeOff => 'Desactivado';

  @override
  String get prefetchModeBalanced => 'Equilibrado';

  @override
  String get prefetchModeAggressive => 'Agresivo';

  @override
  String get prefetchModeOffDesc =>
      'Carga las carpetas solo al abrirlas (las carpetas visitadas siguen en caché RAM).';

  @override
  String get prefetchModeBalancedDesc =>
      'Precarga en RAM las subcarpetas visibles y al pasar el cursor para navegar al instante.';

  @override
  String get prefetchModeAggressiveDesc =>
      'Precarga más subcarpetas y niveles anidados con antelación para la navegación más rápida.';

  @override
  String get previewCacheTitle => 'Política de caché de vistas previas';

  @override
  String get previewCacheSubtitle =>
      'Elige cómo limpiar las vistas previas descargadas. Las vistas previas de bóvedas cifradas siempre están aisladas y se borran al bloquear o salir.';

  @override
  String get previewCacheTriggerTime => 'Período de tiempo';

  @override
  String get previewCacheTriggerSize => 'Tamaño de caché';

  @override
  String get previewCacheMaxAgeTitle => 'Conservar vistas previas durante';

  @override
  String get previewCacheMaxAgeSubtitle =>
      'Elimina las vistas previas en caché más antiguas que la duración elegida';

  @override
  String get previewCacheMaxSizeTitle => 'Tamaño máximo de caché';

  @override
  String get previewCacheMaxSizeSubtitle =>
      'Elimina las vistas previas más antiguas cuando la caché supera este límite';

  @override
  String get previewCacheCustomOption => 'Personalizado...';

  @override
  String get previewCacheCustomAgeDialogTitle =>
      'Retención personalizada de vistas previas';

  @override
  String get previewCacheCustomAgeHint => 'Horas (1–720)';

  @override
  String get previewCacheCustomAgeError =>
      'Introduce un número entero entre 1 y 720 horas.';

  @override
  String get previewCacheCustomSizeDialogTitle =>
      'Límite de tamaño de caché personalizado';

  @override
  String get previewCacheCustomSizeHint => 'Megabytes (25–10240)';

  @override
  String get previewCacheCustomSizeError =>
      'Introduce un número entero entre 25 y 10240 MB.';

  @override
  String get previewCacheClearButton => 'Vaciar caché';

  @override
  String get previewCacheClearedFeedback => 'Caché de vistas previas vaciada';

  @override
  String previewCacheHoursValue(int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours horas',
      one: '1 hora',
    );
    return '$_temp0';
  }

  @override
  String previewCacheDaysValue(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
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
      'No se pudo actualizar el inicio automático. Comprueba los permisos en segundo plano e inténtalo de nuevo.';

  @override
  String get settingsStorageAndCache => 'Almacenamiento, Descargas y Caché';

  @override
  String get settingsStorageAndCacheSubtitle =>
      'Carpeta de descargas, precarga de subcarpetas y caché de vistas previas';

  @override
  String get settingsFilesCategorySubtitle =>
      'Archivos ocultos, discos, doble panel, accesos rápidos y gestos';

  @override
  String get settingsNotificationsCategorySubtitle =>
      'Alertas de transferencias, sincronización y errores';

  @override
  String get settingsSecurityCategorySubtitle =>
      'Bloqueo, PIN, biometría y credenciales de la nube';

  @override
  String get settingsAboutCategorySubtitle =>
      'Versión, licencia, wiki, sitio web y apoyo';

  @override
  String get settingsSearchHint => 'Buscar ajustes...';

  @override
  String get settingsSearchEmpty => 'Ningún ajuste coincide con tu búsqueda';

  @override
  String get settingsThemeCardTitle => 'Tema';

  @override
  String get settingsStorageDownloadsCardTitle => 'Descargas y Rendimiento';

  @override
  String get settingsSecurityAccountsCardTitle =>
      'Cuentas en la Nube y Credenciales';

  @override
  String get fileThumbnailsTitle => 'Miniaturas de archivos';

  @override
  String get thumbnailModeOff => 'Desactivadas';

  @override
  String get thumbnailModeWifiAndLocal => 'Solo Wi-Fi y locales';

  @override
  String get thumbnailModeAlways => 'Siempre';

  @override
  String get thumbnailModeOffDesc =>
      'Muestra solo iconos de archivos. Ahorra datos móviles y batería.';

  @override
  String get thumbnailModeWifiAndLocalDesc =>
      'Carga vistas previas ligeras (~15–30 KB) de fotos, PDF y medios sin descargar el archivo completo. En pausa con datos móviles.';

  @override
  String get thumbnailModeAlwaysDesc =>
      'Carga vistas previas ligeras (~15–30 KB) de fotos, PDF y medios en todas las conexiones, incluidos los datos móviles.';

  @override
  String get sharedWithMe => 'Compartido conmigo';

  @override
  String get sharedWithMeSection => 'Compartido conmigo';

  @override
  String sharedRemoteTitle(String remote) {
    return '$remote · Compartido';
  }

  @override
  String sharedByUser(String owner) {
    return 'Compartido por $owner';
  }

  @override
  String get sharedViewerBadge => 'Lector';

  @override
  String get sharedEditorBadge => 'Editor';

  @override
  String get sharedEmptyFolder =>
      'No hay archivos ni carpetas compartidos contigo aquí';

  @override
  String get copyToMyCloud => 'Copiar a Mi Nube';

  @override
  String get copyToMyCloudDestinationLabel => 'Nube de destino';

  @override
  String get copyToMyCloudFolderHint =>
      'Subcarpeta opcional (dejar vacío para la raíz)';

  @override
  String copyToMyCloudStarted(String item, String remote) {
    return 'Copiando \"$item\" a $remote';
  }

  @override
  String get openInWebApp => 'Abrir en la app web';

  @override
  String get openInBrowser => 'Abrir en el navegador';

  @override
  String get downloadAndOpenLocally => 'Descargar y abrir localmente';

  @override
  String get openInNativeWebAppsTitle => 'Abrir en apps web nativas';

  @override
  String get openInNativeWebAppsDesc =>
      'Abre Documentos, Hojas, Presentaciones de Google y archivos de Microsoft Office directamente en Google Workspace o Microsoft 365 en tus nubes y en Compartido conmigo. Desactívalo para descargar o exportar localmente.';

  @override
  String get sharedDownloadNotSupported =>
      'La descarga directa no está disponible para este elemento compartido. Abriendo en el navegador.';

  @override
  String get noDestinationCloudAvailable =>
      'Conecta primero una cuenta en la nube para copiar archivos compartidos.';

  @override
  String get defaultSearchScopeTitle =>
      'Ámbito predeterminado de búsqueda global';

  @override
  String get defaultSearchScopeDesc =>
      'Elige qué categorías y unidades se buscan de forma predeterminada';

  @override
  String get defaultSearchScopeCategoryClouds => 'Nubes';

  @override
  String get defaultSearchScopeCategoryShared => 'Compartidos';

  @override
  String get defaultSearchScopeCategoryLocal => 'Locales';

  @override
  String get defaultSearchScopeNone => 'Ninguno seleccionado';

  @override
  String defaultSearchScopeCustomOverrides(int count) {
    return '$count personalizados';
  }

  @override
  String get defaultSearchScopeDefaultOption => 'Ámbito predeterminado';

  @override
  String get configureDefaultSearchScope => 'Configurar ámbito predeterminado';

  @override
  String scanningMultipleDrivesProgress(int count, int files, int dirs) {
    return 'Escaneando $count unidades en paralelo… ($files archivos, $dirs carpetas)';
  }

  @override
  String get openCloudLink => 'Abrir enlace en la nube';

  @override
  String get openCloudLinkSubtitle =>
      'Pega un enlace de Google Drive, OneDrive / SharePoint, Dropbox o Nextcloud para abrirlo directamente en UnifyCloud.';

  @override
  String get openCloudLinkHint =>
      'https://drive.google.com/... o https://1drv.ms/...';

  @override
  String get pasteFromClipboard => 'Pegar';

  @override
  String get cloudLinkAccountLabel => 'Cuenta';

  @override
  String get cloudLinkAutoDetectAccount => 'Detectar automáticamente';

  @override
  String get resolvingCloudLink => 'Resolviendo enlace…';

  @override
  String get cloudLinkInvalidUrl =>
      'Introduce un enlace http:// o https:// válido.';

  @override
  String get cloudLinkUnsupportedUrl =>
      'Este enlace no pertenece a un proveedor en la nube compatible (Google Drive, OneDrive / SharePoint, Dropbox o un servidor Nextcloud conectado).';

  @override
  String cloudLinkNoAccount(String provider) {
    return 'Conecta una cuenta de $provider para abrir este enlace en UnifyCloud, o ábrelo en tu navegador.';
  }

  @override
  String get cloudLinkAccessDenied =>
      'Tu cuenta conectada no tiene permisos para acceder a este enlace. Prueba otra cuenta o ábrelo en tu navegador.';

  @override
  String get cloudLinkNotFound =>
      'No se pudo encontrar este archivo o carpeta, o el acceso está restringido.';

  @override
  String get connectCloudAction => 'Conectar nube';

  @override
  String get openLocallyAction => 'Abrir localmente';

  @override
  String get photoQuickPeekTitle => 'QuickPeek de fotos integrado';

  @override
  String get photoQuickPeekDesc =>
      'Abre fotos en un visor a pantalla completa instantáneo dentro de UnifyCloud con deslizamiento, pellizco para ampliar y acciones rápidas. Desactívalo para abrir directamente con aplicaciones externas.';

  @override
  String get quickPeekQualityTitle => 'Calidad de imagen de QuickPeek';

  @override
  String get quickPeekQualityDesc =>
      'Elige si QuickPeek carga los originales a resolución completa de inmediato o vistas previas HD rápidas en las nubes compatibles.';

  @override
  String get quickPeekQualityOriginal => 'Original completo';

  @override
  String get quickPeekQualityHdPreview =>
      'Vista previa HD rápida (Ahorro de datos)';

  @override
  String get quickPeekAction => 'QuickPeek';

  @override
  String get quickPeekPreviewBadge => 'Vista previa';

  @override
  String get quickPeekOriginalBadge => 'Original';

  @override
  String get quickPeekLoadOriginal => 'Cargar resolución completa';

  @override
  String get quickPeekLoadingOriginal => 'Cargando resolución completa…';

  @override
  String get quickPeekRotateTooltip => 'Rotar 90°';

  @override
  String get quickPeekInfoTitle => 'Detalles de la foto';

  @override
  String get quickPeekResolutionLabel => 'Resolución';

  @override
  String get quickPeekSourceLabel => 'Origen';

  @override
  String get quickPeekPathLabel => 'Ruta';

  @override
  String get quickPeekSizeLabel => 'Tamaño';

  @override
  String get quickPeekModifiedLabel => 'Modificado';

  @override
  String get quickPeekSharedByLabel => 'Compartido por';

  @override
  String get quickPeekMimeTypeLabel => 'Formato';

  @override
  String get quickPeekQualityLabel => 'Calidad cargada';

  @override
  String get quickPeekPathCopied => 'Ruta copiada al portapapeles';

  @override
  String get quickPeekCopyPath => 'Copiar ruta';

  @override
  String get quickPeekUnsupportedTitle =>
      'Vista previa no disponible para este formato';

  @override
  String get quickPeekUnsupportedDesc =>
      'Abre la foto con una aplicación externa o descárgala para verla en tu dispositivo.';

  @override
  String get quickPeekLoadError => 'No se pudo cargar la foto';

  @override
  String get quickPeekOpenContainingFolder => 'Abrir carpeta contenedora';

  @override
  String get quickPeekCopyToClipboard => 'Copiar al portapapeles';

  @override
  String get quickPeekPreviousTooltip => 'Foto anterior';

  @override
  String get quickPeekNextTooltip => 'Foto siguiente';

  @override
  String get quickPeekVaultBadge => 'Bóveda E2E';

  @override
  String get nativeWebAppModeCloudOnly => 'Solo nube';

  @override
  String get nativeWebAppModeCloudOnlyDesc =>
      'Abre Documentos, Hojas, Presentaciones de Google y archivos de Microsoft Office en apps web nativas en nubes conectadas y Compartido conmigo; los archivos locales se abren con apps locales.';

  @override
  String get nativeWebAppModeCloudAndLocal => 'Nube y local';

  @override
  String get nativeWebAppModeCloudAndLocalDesc =>
      'Abre Documentos, Hojas, Presentaciones de Google y archivos de Microsoft Office en apps web nativas en nubes conectadas, Compartido conmigo y archivos locales descargados o sincronizados (.gdoc, .gsheet, .gslides, etc.).';

  @override
  String get nativeWebAppModeOff => 'Desactivado';

  @override
  String get nativeWebAppModeOffDesc =>
      'Descarga, exporta y abre siempre los documentos con las aplicaciones locales del sistema.';

  @override
  String get quickGuideTitle => 'Configuración rápida y Guía';

  @override
  String get quickGuideSettingsSubtitle =>
      'Volver a abrir el asistente de configuración y resumen de funciones';

  @override
  String get quickGuideSkip => 'Omitir';

  @override
  String get quickGuideBack => 'Atrás';

  @override
  String get quickGuideNext => 'Siguiente';

  @override
  String get quickGuideDone => 'Listo';

  @override
  String get quickGuideConnectCloud => 'Conectar una Nube';

  @override
  String get quickGuideStepWelcome => 'Bienvenida';

  @override
  String get quickGuidePage1Title => 'Bienvenido a UnifyCloud';

  @override
  String get quickGuidePage1Body =>
      'UnifyCloud reúne todas tus nubes y discos locales en una sola aplicación sencilla y privada. Elige tu idioma preferido para empezar.';

  @override
  String get quickGuideIntroUnifiedTitle =>
      'Todos tus archivos en un solo lugar';

  @override
  String get quickGuideIntroUnifiedDesc =>
      'Conecta Google Drive, OneDrive, Dropbox, SFTP, WebDAV y tus discos locales para explorar, mover o buscar archivos en todas partes a la vez.';

  @override
  String get quickGuideIntroSyncTitle => 'Copias de seguridad y sincronización';

  @override
  String get quickGuideIntroSyncDesc =>
      'Mantén tus carpetas del dispositivo y la nube actualizadas automáticamente, o realiza copias seguras unidireccionales según tu horario.';

  @override
  String get quickGuideIntroPrivacyTitle =>
      'Vistas previas y privacidad integradas';

  @override
  String get quickGuideIntroPrivacyDesc =>
      'Ve fotos y vídeos dentro de la app, protege el acceso con un PIN y crea bóvedas cifradas para tus archivos más privados.';

  @override
  String get quickGuideFilesBody =>
      'Personaliza cómo exploras nubes y discos locales, ves fotos y vídeos en la app y abres documentos en la nube.';

  @override
  String get quickGuideStorageBody =>
      'Elige dónde se guardan las descargas y equilibra velocidad de navegación, miniaturas y limpieza automática de la caché de vistas previas.';

  @override
  String quickGuidePreviewCacheCurrentLimit(String limit) {
    return 'Límite actual: $limit (ajustable en cualquier momento en Ajustes)';
  }

  @override
  String get quickGuideNotificationsBody =>
      'Mantente informado cuando terminen transferencias en segundo plano, finalicen sincronizaciones programadas o surja un error.';

  @override
  String get quickGuideAllowNotifications => 'Permitir notificaciones';

  @override
  String get quickGuideNotificationsPermissionPrompt =>
      'Concede permiso de notificaciones para recibir alertas de transferencias, sincronizaciones y errores.';

  @override
  String get quickGuideNotificationsPermissionGranted =>
      'Permiso de notificaciones activado';

  @override
  String get quickGuideDesktopBody =>
      'Integra UnifyCloud cómodamente en tu escritorio para que las sincronizaciones y transferencias sigan en segundo plano en la bandeja del sistema.';

  @override
  String get quickGuideSecurityBody =>
      'UnifyCloud guarda tus credenciales cifradas en tu dispositivo y admite bóvedas cifradas en el cliente. Si lo deseas, protege la app con un PIN local.';

  @override
  String get quickGuidePrivacyBadge =>
      'Cero texto plano • Credenciales cifradas en tu dispositivo';

  @override
  String get quickGuideVaultHighlight =>
      'Bóvedas cifradas E2E: Añade cifrado AES-256 sobre cualquier nube conectada.';

  @override
  String get quickGuideSyncHighlight =>
      'Sync inteligente: Copia segura, Espejo o Sync bidireccional manual o programada.';

  @override
  String get quickGuideAboutTitle => 'Desarrollo activo y Soporte';

  @override
  String get quickGuideAboutBody =>
      '¡Todo listo! Puedes ajustar cualquiera de estas opciones o volver a abrir esta guía cuando quieras en Ajustes.';

  @override
  String get quickGuideContactCardTitle =>
      '¿Necesitas ayuda o tienes una idea?';

  @override
  String get quickGuideContactCardBody =>
      'UnifyCloud está en desarrollo activo. Si necesitas ayuda, encuentras un error o quieres sugerir una función, no dudes en contactarnos.';

  @override
  String get quickGuideDonateCardTitle =>
      'Gratuita y open-source — apoya el desarrollo';

  @override
  String get quickGuideDonateCardBody =>
      'UnifyCloud es completamente gratuita, sin anuncios ni suscripciones. Si te gusta usarla y quieres apoyar su desarrollo continuo, puedes hacer una donación.';

  @override
  String get quickPeekViewerTitle => 'Visor QuickPeek integrado';

  @override
  String get quickPeekViewerDesc =>
      'Elige qué tipos de archivos se abren en el visor instantáneo de UnifyCloud en lugar de aplicaciones externas.';

  @override
  String get quickPeekTypePhotos => 'Fotos';

  @override
  String get quickPeekTypeVideos => 'Vídeos';

  @override
  String get quickPeekDisabledSummary =>
      'Desactivado (usar siempre apps externas)';

  @override
  String get quickPeekVideoUnavailableTitle =>
      'Reproducción de vídeo integrada no disponible';

  @override
  String get quickPeekVideoUnavailableDesc =>
      'Abre este vídeo en el reproductor del sistema o descárgalo en tu dispositivo.';

  @override
  String get quickPeekVideoSpeed => 'Velocidad de reproducción';

  @override
  String get quickPeekVideoLoop => 'Repetir vídeo';

  @override
  String get quickPeekVideoMute => 'Silenciar';

  @override
  String get quickPeekVideoUnmute => 'Activar sonido';

  @override
  String get quickPeekDurationLabel => 'Duración';

  @override
  String get quickPeekPlaybackLabel => 'Reproducción';

  @override
  String get donateButton => 'Donar';

  @override
  String get donateDialogThanksTitle => '¡Gracias por apoyar a UnifyCloud!';

  @override
  String get donateDialogThanksMessage =>
      'UnifyCloud es gratuito, de código abierto y desarrollado de forma independiente. Cada contribución ayuda a mantener el proyecto activo y sin anuncios.';

  @override
  String get donateKofiBadge => 'Ideal para donación única';

  @override
  String get donateKofiDescription =>
      'Perfecto para un aporte puntual rápido (también admite suscripciones mensuales) con 0 % de comisión de plataforma en propinas.';

  @override
  String get donateKofiPayments =>
      'PayPal, Tarjetas de crédito/débito, Apple Pay y Google Pay';

  @override
  String get donateLiberapayBadge => 'Ideal para donación recurrente';

  @override
  String get donateLiberapayDescription =>
      'Plataforma sin ánimo de lucro para código abierto diseñada para donaciones recurrentes semanales, mensuales o anuales.';

  @override
  String get donateLiberapayPayments =>
      'Tarjetas de crédito/débito (Stripe), Domiciliación SEPA (EUR) y PayPal';

  @override
  String get donatePaymentMethodsLabel => 'Métodos de pago';

  @override
  String get feedbackButton => 'Sugerencias y ayuda';

  @override
  String get feedbackDialogTitle => 'Contacto y comentarios';

  @override
  String get feedbackDialogSubtitle =>
      'Sugiere una función, pide ayuda, reporta un error o comparte cualquier otra cosa. Tu correo abre un ticket directamente en GitLab — sin necesidad de cuenta.';

  @override
  String get feedbackTopicLabel => 'Tema';

  @override
  String get feedbackTopicFeature => 'Idea de función';

  @override
  String get feedbackTopicHelp => 'Pedir ayuda';

  @override
  String get feedbackTopicBug => 'Reportar error';

  @override
  String get feedbackTopicOther => 'Otro';

  @override
  String get feedbackSubjectLabel => 'Asunto (opcional)';

  @override
  String get feedbackSubjectHint => 'Breve resumen de tu mensaje';

  @override
  String get feedbackIncludeDeviceInfo => 'Incluir versión y plataforma';

  @override
  String get feedbackIncludeDeviceInfoSubtitle =>
      'Añade la versión, el canal de compilación y el sistema operativo para ayudarte mejor (sin datos personales).';

  @override
  String get feedbackEmailBodyPrompt => 'Escribe tu mensaje aquí:';

  @override
  String get feedbackAddressLabel => 'Dirección de correo directa';

  @override
  String get feedbackCopyEmailTooltip => 'Copiar dirección de correo';

  @override
  String get feedbackEmailCopied =>
      'Dirección de correo copiada al portapapeles';

  @override
  String get feedbackOpenEmailApp => 'Abrir app de correo';

  @override
  String get feedbackNoEmailAppError =>
      'No se pudo abrir una aplicación de correo automáticamente. Copia la dirección de arriba para enviar desde tu cliente o correo web preferido.';

  @override
  String get driveSectionPrivate => 'Privado';

  @override
  String get driveSectionShared => 'Compartidos';

  @override
  String get driveSectionTrash => 'Papelera';

  @override
  String get dualPaneModeAlways => 'Sí';

  @override
  String get dualPaneModeLandscapeOnly => 'Horizontal';

  @override
  String get dualPaneModeOff => 'No';

  @override
  String get dualPaneModeAlwaysDesc =>
      'Mostrar dos paneles lado a lado cuando la pantalla sea lo suficientemente ancha (600px+ en vertical u horizontal).';

  @override
  String get dualPaneModeLandscapeOnlyDesc =>
      'Activar dos paneles automáticamente en modo horizontal (600px+); usar panel único en vertical.';

  @override
  String get dualPaneModeOffDesc =>
      'Mantener siempre el explorador clásico de un solo panel.';

  @override
  String get trashEmptyMessage => 'La papelera está vacía';

  @override
  String get trashEmptyButton => 'Vaciar papelera';

  @override
  String get trashEmptyConfirmTitle => '¿Vaciar la papelera?';

  @override
  String trashEmptyConfirmPrompt(String remote) {
    return 'Todos los elementos de la papelera de \"$remote\" se eliminarán de forma permanente. Esta acción no se puede deshacer.';
  }

  @override
  String get trashEmptiedSuccess => 'Papelera vaciada';

  @override
  String get restoreFromTrash => 'Restaurar';

  @override
  String trashRestoredSuccess(String name) {
    return '\"$name\" restaurado';
  }

  @override
  String trashRestoreFailed(String name, String error) {
    return 'Error al restaurar \"$name\": $error';
  }

  @override
  String get deletePermanently => 'Eliminar permanentemente';

  @override
  String get trashDeleteConfirmTitle => '¿Eliminar permanentemente?';

  @override
  String trashDeleteConfirmPrompt(String name) {
    return '\"$name\" se eliminará permanentemente y no se podrá recuperar.';
  }

  @override
  String trashDeletedPermanentlySuccess(String name) {
    return '\"$name\" eliminado permanentemente';
  }

  @override
  String trashItemsCount(int count) {
    return '$count elementos en la papelera';
  }

  @override
  String get trashDropboxRetentionNote =>
      'Dropbox elimina automáticamente los archivos borrados tras el período de retención. Aquí puedes restaurar elementos individuales.';

  @override
  String get trashOneDrivePersonalNote =>
      'OneDrive muestra elementos eliminados en UnifyCloud o detectados desde la conexión. Abre la Papelera en el navegador para ver anteriores o vaciarla.';

  @override
  String get openTrashInBrowser => 'Abrir Papelera en el navegador';

  @override
  String get windowMinimizeTooltip => 'Minimizar';

  @override
  String get windowMaximizeTooltip => 'Maximizar';

  @override
  String get windowRestoreTooltip => 'Restaurar';

  @override
  String get windowCloseTooltip => 'Cerrar';

  @override
  String get customTitleBar => 'Barra de título integrada';

  @override
  String get customTitleBarSubtitle =>
      'Integra la barra de título con el tema de UnifyCloud. Desactívalo para usar la barra nativa del sistema.';

  @override
  String get providerSearchHint =>
      'Buscar entre 65+ proveedores (ej. MEGA, R2, Proton, SMB)...';

  @override
  String get providerCategoryAll => 'Todos';

  @override
  String get providerCategoryPopular => 'Populares';

  @override
  String get providerCategoryCloudStorage => 'Nube';

  @override
  String get providerCategoryPrivacy => 'Privacidad y E2E';

  @override
  String get providerCategoryObjectStorage => 'Almacenamiento de objetos';

  @override
  String get providerCategoryProtocols => 'NAS y protocolos';

  @override
  String get providerCategoryLocalVirtual => 'Local y virtual';

  @override
  String get popularProviders => 'Proveedores populares';

  @override
  String get allSupportedProviders => 'Todos los proveedores compatibles';

  @override
  String get noProvidersMatchSearch =>
      'Ningún proveedor coincide con tu búsqueda';

  @override
  String get changeProvider => 'Cambiar';

  @override
  String get stepAccountName => 'Nombre de la cuenta';

  @override
  String stepSignInTitle(String provider) {
    return 'Iniciar sesión con $provider';
  }

  @override
  String get stepConnectionDetails => 'Detalles de conexión';

  @override
  String get stepRequiredBadge => 'Requerido';

  @override
  String get stepConnectedBadge => 'Conectado';

  @override
  String get oauthReauthenticate => 'Reautenticar';

  @override
  String get oauthCompleteStepHint =>
      'Completa el paso 2 (Iniciar sesión) para continuar.';

  @override
  String get manualTokenJsonToggle => 'Avanzado: pegar token JSON manualmente';

  @override
  String get advancedOptions => 'Opciones avanzadas';

  @override
  String get twoFactorCodeOptional => 'Código 2FA (opcional)';

  @override
  String get twoFactorCodeHelper =>
      'Déjalo en blanco si no tienes 2FA activada.';

  @override
  String get emailAddressLabel => 'Correo electrónico';

  @override
  String get mailboxPasswordOptional => 'Contraseña de buzón (opcional)';

  @override
  String get vendorLabel => 'Proveedor / Preajuste';

  @override
  String get portOptionalLabel => 'Puerto (opcional)';

  @override
  String get regionOptionalLabel => 'Región (opcional)';

  @override
  String get domainOptionalLabel => 'Dominio (opcional)';

  @override
  String get managedTrashTitle =>
      'Papelera gestionada para servidores sin papelera nativa';

  @override
  String get managedTrashSubtitle =>
      'Mueve los elementos eliminados en SFTP, FTP, SMB, S3, B2, WebDAV genérico, Koofr y bóvedas Crypt a una carpeta oculta .unifycloud_trash/ en lugar de borrarlos al instante';
}
