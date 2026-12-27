import 'package:material_ui/material_ui.dart';

/// High-level categories used to organize cloud providers in [AddCloudScreen].
enum CloudProviderCategory {
  popular,
  cloudStorage,
  privacyEncrypted,
  objectStorage,
  protocolsNas,
  localVirtual,
}

/// Selectable example/preset value exposed by an rclone backend option.
class RcloneOptionExample {
  const RcloneOptionExample({
    required this.value,
    this.help = '',
    this.provider = '',
  });

  factory RcloneOptionExample.fromJson(Map<String, dynamic> json) {
    return RcloneOptionExample(
      value: json['value'] as String? ?? '',
      help: json['help'] as String? ?? '',
      provider: json['provider'] as String? ?? '',
    );
  }

  final String value;
  final String help;
  final String provider;
}

/// Configurable option schema for a single rclone backend option.
class RcloneBackendOption {
  const RcloneBackendOption({
    required this.name,
    this.help = '',
    this.defaultValue = '',
    this.required = false,
    this.isPassword = false,
    this.advanced = false,
    this.sensitive = false,
    this.exclusive = false,
    this.provider = '',
    this.valueType = 'string',
    this.examples = const [],
  });

  factory RcloneBackendOption.fromJson(Map<String, dynamic> json) {
    final rawExamples = json['examples'];
    final examples = rawExamples is List
        ? rawExamples
            .whereType<Map<String, dynamic>>()
            .map(RcloneOptionExample.fromJson)
            .toList(growable: false)
        : const <RcloneOptionExample>[];

    return RcloneBackendOption(
      name: json['name'] as String? ?? '',
      help: json['help'] as String? ?? '',
      defaultValue: json['default_value'] as String? ?? '',
      required: json['required'] as bool? ?? false,
      isPassword: json['is_password'] as bool? ?? false,
      advanced: json['advanced'] as bool? ?? false,
      sensitive: json['sensitive'] as bool? ?? false,
      exclusive: json['exclusive'] as bool? ?? false,
      provider: json['provider'] as String? ?? '',
      valueType: json['value_type'] as String? ?? 'string',
      examples: examples,
    );
  }

  final String name;
  final String help;
  final String defaultValue;
  final bool required;
  final bool isPassword;
  final bool advanced;
  final bool sensitive;
  final bool exclusive;
  final String provider;
  final String valueType;
  final List<RcloneOptionExample> examples;

  /// First concise sentence/line of [help] suitable as a form helper text.
  String get shortHelp {
    final trimmed = help.trim();
    if (trimmed.isEmpty) return '';
    final firstLine = trimmed.split('\n').first.trim();
    if (firstLine.length <= 140) return firstLine;
    return '${firstLine.substring(0, 137)}...';
  }

  /// Human-readable label generated from snake_case option [name].
  String get displayLabel {
    if (name.isEmpty) return '';
    return name
        .split('_')
        .where((s) => s.isNotEmpty)
        .map((s) {
          switch (s.toLowerCase()) {
            case 'id':
              return 'ID';
            case 'url':
              return 'URL';
            case 'uri':
              return 'URI';
            case 'api':
              return 'API';
            case 'ssl':
              return 'SSL';
            case 'tls':
              return 'TLS';
            case 'ssh':
              return 'SSH';
            case 'ip':
              return 'IP';
            case '2fa':
              return '2FA';
            case 'sas':
              return 'SAS';
            case 'acl':
              return 'ACL';
            case 'kms':
              return 'KMS';
            case 'jwt':
              return 'JWT';
            case 'pem':
              return 'PEM';
            case 'dns':
              return 'DNS';
            case 'http':
              return 'HTTP';
            case 's3':
              return 'S3';
            case 'aws':
              return 'AWS';
            case 'b2':
              return 'B2';
            default:
              return '${s[0].toUpperCase()}${s.substring(1)}';
          }
        })
        .join(' ');
  }
}

/// Metadata & configurator schema for a compiled-in rclone backend.
class RcloneBackendInfo {
  const RcloneBackendInfo({
    required this.name,
    this.description = '',
    this.hasOAuth = false,
    this.options = const [],
  });

  factory RcloneBackendInfo.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final options = rawOptions is List
        ? rawOptions
            .whereType<Map<String, dynamic>>()
            .map(RcloneBackendOption.fromJson)
            .toList(growable: false)
        : const <RcloneBackendOption>[];

    return RcloneBackendInfo(
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      hasOAuth: json['has_oauth'] as bool? ?? false,
      options: options,
    );
  }

  final String name;
  final String description;
  final bool hasOAuth;
  final List<RcloneBackendOption> options;
}

/// Presentation and search metadata for a cloud storage provider.
class CloudProviderDescriptor {
  const CloudProviderDescriptor({
    required this.type,
    required this.displayName,
    required this.defaultAccountName,
    required this.subtitle,
    required this.category,
    required this.icon,
    required this.color,
    this.isPopular = false,
    this.isVirtual = false,
    this.supportsBrowserOAuth = false,
    this.keywords = const [],
    this.backendInfo,
  });

  final String type;
  final String displayName;
  final String defaultAccountName;
  final String subtitle;
  final CloudProviderCategory category;
  final IconData icon;
  final Color color;
  final bool isPopular;
  final bool isVirtual;
  final bool supportsBrowserOAuth;
  final List<String> keywords;
  final RcloneBackendInfo? backendInfo;

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (type.toLowerCase().contains(q)) return true;
    if (displayName.toLowerCase().contains(q)) return true;
    if (subtitle.toLowerCase().contains(q)) return true;
    final desc = backendInfo?.description.toLowerCase() ?? '';
    if (desc.contains(q)) return true;
    for (final kw in keywords) {
      if (kw.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  CloudProviderDescriptor copyWith({
    String? displayName,
    String? subtitle,
    bool? supportsBrowserOAuth,
    RcloneBackendInfo? backendInfo,
  }) {
    return CloudProviderDescriptor(
      type: type,
      displayName: displayName ?? this.displayName,
      defaultAccountName: defaultAccountName,
      subtitle: subtitle ?? this.subtitle,
      category: category,
      icon: icon,
      color: color,
      isPopular: isPopular,
      isVirtual: isVirtual,
      supportsBrowserOAuth: supportsBrowserOAuth ?? this.supportsBrowserOAuth,
      keywords: keywords,
      backendInfo: backendInfo ?? this.backendInfo,
    );
  }
}

/// Curated catalog of supported Rclone backends with icons, colors, categories,
/// search aliases, and automatic fallbacks for every backend in `backend/all`.
class CloudProviderCatalog {
  CloudProviderCatalog._();

  static const Set<String> browserOAuthTypes = {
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
  };

  /// Curated order for the Popular quick-pick grid.
  static const List<CloudProviderDescriptor> curated = [
    // Popular
    CloudProviderDescriptor(
      type: 'drive',
      displayName: 'Google Drive',
      defaultAccountName: 'GoogleDrive',
      subtitle: 'OAuth2 login & shared files',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.add_to_drive,
      color: Color(0xFF4285F4),
      isPopular: true,
      supportsBrowserOAuth: true,
      keywords: ['google', 'gdrive', 'workspace', 'docs', 'sheets'],
    ),
    CloudProviderDescriptor(
      type: 'onedrive',
      displayName: 'Microsoft OneDrive',
      defaultAccountName: 'OneDrive',
      subtitle: 'Personal & SharePoint via OAuth2',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_circle_outlined,
      color: Color(0xFF0078D4),
      isPopular: true,
      supportsBrowserOAuth: true,
      keywords: ['microsoft', 'sharepoint', 'office365', '365', 'ms'],
    ),
    CloudProviderDescriptor(
      type: 'dropbox',
      displayName: 'Dropbox',
      defaultAccountName: 'Dropbox',
      subtitle: 'OAuth2 cloud storage & sharing',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.inventory_2_outlined,
      color: Color(0xFF0061FF),
      isPopular: true,
      supportsBrowserOAuth: true,
      keywords: ['dbx'],
    ),
    CloudProviderDescriptor(
      type: 'mega',
      displayName: 'MEGA',
      defaultAccountName: 'Mega',
      subtitle: 'End-to-end encrypted cloud storage',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.cloud_done_outlined,
      color: Color(0xFFD9272E),
      isPopular: true,
      keywords: ['mega.nz', 'mega.io', 'encrypted', 'privacy'],
    ),
    CloudProviderDescriptor(
      type: 'protondrive',
      displayName: 'Proton Drive',
      defaultAccountName: 'ProtonDrive',
      subtitle: 'Swiss E2E encrypted cloud drive',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.shield_outlined,
      color: Color(0xFF6D4AFF),
      isPopular: true,
      keywords: ['proton', 'swiss', 'e2e', 'encrypted', 'privacy'],
    ),
    CloudProviderDescriptor(
      type: 'pcloud',
      displayName: 'pCloud',
      defaultAccountName: 'PCloud',
      subtitle: 'OAuth2 cloud storage (US & EU)',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF17BED0),
      isPopular: true,
      supportsBrowserOAuth: true,
      keywords: ['pcloud', 'swiss', 'eu', 'us'],
    ),
    CloudProviderDescriptor(
      type: 'webdav',
      displayName: 'Nextcloud / WebDAV',
      defaultAccountName: 'Nextcloud',
      subtitle: 'Nextcloud, ownCloud, Fastmail & more',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.dns_outlined,
      color: Color(0xFF9C27B0),
      isPopular: true,
      keywords: ['nextcloud', 'owncloud', 'fastmail', 'sharepoint', 'dav', 'nas'],
    ),
    CloudProviderDescriptor(
      type: 's3',
      displayName: 'Amazon S3 / R2 / MinIO',
      defaultAccountName: 'BucketS3',
      subtitle: 'AWS, Cloudflare R2, MinIO, Wasabi',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.storage_outlined,
      color: Color(0xFFFF9900),
      isPopular: true,
      keywords: [
        'aws',
        'amazon',
        'r2',
        'cloudflare',
        'minio',
        'wasabi',
        'digitalocean',
        'spaces',
        'linode',
        'bucket',
        'object',
      ],
    ),
    CloudProviderDescriptor(
      type: 'sftp',
      displayName: 'SSH / SFTP',
      defaultAccountName: 'ServerSFTP',
      subtitle: 'Secure remote server & Linux NAS',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.terminal_outlined,
      color: Color(0xFF4CAF50),
      isPopular: true,
      keywords: ['ssh', 'linux', 'server', 'nas', 'scp'],
    ),
    CloudProviderDescriptor(
      type: 'local',
      displayName: 'Local Disk',
      defaultAccountName: 'LocalDisk',
      subtitle: 'Device folders, USB & external drives',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.laptop_outlined,
      color: Color(0xFF607D8B),
      isPopular: true,
      keywords: ['disk', 'usb', 'sdcard', 'folder', 'device', 'hdd', 'ssd'],
    ),
    CloudProviderDescriptor(
      type: 'crypt',
      displayName: 'E2E Encryption (Crypt)',
      defaultAccountName: 'EncryptedVault',
      subtitle: 'Zero-knowledge encrypted vault overlay',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.lock_outline_rounded,
      color: Color(0xFF00BFA5),
      isPopular: true,
      keywords: ['vault', 'encrypt', 'aes', 'zero-knowledge', 'e2e', 'privacy'],
    ),

    // Additional Cloud Storage & Privacy Providers
    CloudProviderDescriptor(
      type: 'box',
      displayName: 'Box',
      defaultAccountName: 'Box',
      subtitle: 'OAuth2 business & personal storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.all_inbox_outlined,
      color: Color(0xFF0061D5),
      supportsBrowserOAuth: true,
      keywords: ['box.com', 'enterprise'],
    ),
    CloudProviderDescriptor(
      type: 'filen',
      displayName: 'Filen',
      defaultAccountName: 'Filen',
      subtitle: 'Zero-knowledge encrypted cloud storage',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.verified_user_outlined,
      color: Color(0xFF10B981),
      keywords: ['filen.io', 'e2e', 'encrypted', 'privacy'],
    ),
    CloudProviderDescriptor(
      type: 'koofr',
      displayName: 'Koofr / Digi Storage',
      defaultAccountName: 'Koofr',
      subtitle: 'Privacy-friendly EU cloud storage',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.cloud_queue_rounded,
      color: Color(0xFF2D6CDF),
      keywords: ['koofr', 'digi', 'digistorage', 'eu', 'privacy'],
    ),
    CloudProviderDescriptor(
      type: 'yandex',
      displayName: 'Yandex Disk',
      defaultAccountName: 'YandexDisk',
      subtitle: 'OAuth2 cloud storage by Yandex',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_upload_outlined,
      color: Color(0xFFFC3F1D),
      supportsBrowserOAuth: true,
      keywords: ['yandex', 'yadisk'],
    ),
    CloudProviderDescriptor(
      type: 'kdrive',
      displayName: 'Infomaniak kDrive',
      defaultAccountName: 'KDrive',
      subtitle: 'Swiss ethical cloud via OAuth2',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.cloud_outlined,
      color: Color(0xFF0098FF),
      supportsBrowserOAuth: true,
      keywords: ['infomaniak', 'kdrive', 'swiss'],
    ),
    CloudProviderDescriptor(
      type: 'hidrive',
      displayName: 'STRATO HiDrive',
      defaultAccountName: 'HiDrive',
      subtitle: 'German cloud storage by STRATO',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.backup_outlined,
      color: Color(0xFF0066CC),
      keywords: ['strato', 'hidrive', 'germany'],
    ),
    CloudProviderDescriptor(
      type: 'iclouddrive',
      displayName: 'iCloud Drive',
      defaultAccountName: 'iCloud',
      subtitle: 'Apple iCloud Drive storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_done_outlined,
      color: Color(0xFF3693F3),
      keywords: ['apple', 'icloud', 'macos', 'ios'],
    ),
    CloudProviderDescriptor(
      type: 'google photos',
      displayName: 'Google Photos',
      defaultAccountName: 'GooglePhotos',
      subtitle: 'OAuth2 photo & video library',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.photo_library_outlined,
      color: Color(0xFF34A853),
      supportsBrowserOAuth: true,
      keywords: ['google', 'googlephotos', 'photos', 'images', 'videos'],
    ),
    CloudProviderDescriptor(
      type: 'internxt',
      displayName: 'Internxt Drive',
      defaultAccountName: 'Internxt',
      subtitle: 'Post-quantum E2E encrypted drive',
      category: CloudProviderCategory.privacyEncrypted,
      icon: Icons.enhanced_encryption_outlined,
      color: Color(0xFF1B6EF3),
      keywords: ['internxt', 'e2e', 'privacy'],
    ),
    CloudProviderDescriptor(
      type: 'jottacloud',
      displayName: 'Jottacloud',
      defaultAccountName: 'Jottacloud',
      subtitle: 'Norwegian cloud backup & storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_sync_outlined,
      color: Color(0xFF5E35B1),
      keywords: ['jotta', 'norway', 'backup'],
    ),
    CloudProviderDescriptor(
      type: 'mailru',
      displayName: 'Mail.ru Cloud',
      defaultAccountName: 'MailRu',
      subtitle: 'Cloud Mail.ru with app password',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.mail_outline_rounded,
      color: Color(0xFF005FF9),
      keywords: ['mail.ru', 'mailru'],
    ),
    CloudProviderDescriptor(
      type: 'zoho',
      displayName: 'Zoho WorkDrive',
      defaultAccountName: 'ZohoWorkDrive',
      subtitle: 'OAuth2 team & personal workspace',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.work_outline_rounded,
      color: Color(0xFFE42527),
      supportsBrowserOAuth: true,
      keywords: ['zoho', 'workdrive'],
    ),
    CloudProviderDescriptor(
      type: 'putio',
      displayName: 'Put.io',
      defaultAccountName: 'PutIO',
      subtitle: 'OAuth2 cloud media & downloads',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.download_for_offline_outlined,
      color: Color(0xFFF5B800),
      supportsBrowserOAuth: true,
      keywords: ['put.io', 'putio'],
    ),
    CloudProviderDescriptor(
      type: 'premiumizeme',
      displayName: 'Premiumize.me',
      defaultAccountName: 'Premiumize',
      subtitle: 'OAuth2 cloud downloader & storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_download_outlined,
      color: Color(0xFF26A69A),
      supportsBrowserOAuth: true,
      keywords: ['premiumize', 'debrid'],
    ),
    CloudProviderDescriptor(
      type: 'opendrive',
      displayName: 'OpenDrive',
      defaultAccountName: 'OpenDrive',
      subtitle: 'Cloud storage & sync platform',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.folder_shared_outlined,
      color: Color(0xFF1976D2),
      keywords: ['opendrive'],
    ),
    CloudProviderDescriptor(
      type: 'pixeldrain',
      displayName: 'Pixeldrain',
      defaultAccountName: 'Pixeldrain',
      subtitle: 'File sharing filesystem via API key',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.file_present_outlined,
      color: Color(0xFF2979FF),
      keywords: ['pixeldrain', 'sharing'],
    ),
    CloudProviderDescriptor(
      type: 'gofile',
      displayName: 'Gofile',
      defaultAccountName: 'Gofile',
      subtitle: 'Fast cloud file storage via token',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.upload_file_outlined,
      color: Color(0xFF4F46E5),
      keywords: ['gofile'],
    ),
    CloudProviderDescriptor(
      type: 'fichier',
      displayName: '1Fichier',
      defaultAccountName: 'OneFichier',
      subtitle: 'File hosting via API key',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFFF57C00),
      keywords: ['1fichier', 'fichier'],
    ),
    CloudProviderDescriptor(
      type: 'drime',
      displayName: 'Drime',
      defaultAccountName: 'Drime',
      subtitle: 'Modern EU cloud workspace',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF0EA5E9),
      keywords: ['drime'],
    ),
    CloudProviderDescriptor(
      type: 'pikpak',
      displayName: 'PikPak',
      defaultAccountName: 'PikPak',
      subtitle: 'Private cloud drive & offline save',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_download_outlined,
      color: Color(0xFF3B82F6),
      keywords: ['pikpak'],
    ),
    CloudProviderDescriptor(
      type: 'huaweidrive',
      displayName: 'Huawei Drive',
      defaultAccountName: 'HuaweiDrive',
      subtitle: 'Huawei Cloud Drive storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFFCF0A2C),
      keywords: ['huawei'],
    ),
    CloudProviderDescriptor(
      type: 'sugarsync',
      displayName: 'SugarSync',
      defaultAccountName: 'SugarSync',
      subtitle: 'Cloud file sync & backup',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.sync_rounded,
      color: Color(0xFF009688),
      keywords: ['sugarsync'],
    ),
    CloudProviderDescriptor(
      type: 'sharefile',
      displayName: 'Citrix ShareFile',
      defaultAccountName: 'ShareFile',
      subtitle: 'Enterprise file sharing',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.business_center_outlined,
      color: Color(0xFF00A88F),
      keywords: ['citrix', 'sharefile'],
    ),
    CloudProviderDescriptor(
      type: 'ulozto',
      displayName: 'Uloz.to',
      defaultAccountName: 'UlozTo',
      subtitle: 'Uloz.to cloud storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF8E24AA),
      keywords: ['uloz', 'ulozto'],
    ),
    CloudProviderDescriptor(
      type: 'linkbox',
      displayName: 'Linkbox',
      defaultAccountName: 'Linkbox',
      subtitle: 'Linkbox cloud storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.link_rounded,
      color: Color(0xFF0288D1),
      keywords: ['linkbox'],
    ),
    CloudProviderDescriptor(
      type: 'filelu',
      displayName: 'FileLu',
      defaultAccountName: 'FileLu',
      subtitle: 'FileLu cloud storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF00897B),
      keywords: ['filelu'],
    ),
    CloudProviderDescriptor(
      type: 'filefabric',
      displayName: 'Enterprise File Fabric',
      defaultAccountName: 'FileFabric',
      subtitle: 'Multi-cloud enterprise fabric',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.corporate_fare_outlined,
      color: Color(0xFF455A64),
      keywords: ['sme', 'filefabric'],
    ),
    CloudProviderDescriptor(
      type: 'dosya',
      displayName: 'dosya.dev',
      defaultAccountName: 'Dosya',
      subtitle: 'dosya.dev cloud storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF6366F1),
      keywords: ['dosya'],
    ),
    CloudProviderDescriptor(
      type: 'quatrix',
      displayName: 'Quatrix by Maytech',
      defaultAccountName: 'Quatrix',
      subtitle: 'Managed file transfer storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: Color(0xFF5C6BC0),
      keywords: ['quatrix', 'maytech'],
    ),
    CloudProviderDescriptor(
      type: 'shade',
      displayName: 'Shade FS',
      defaultAccountName: 'ShadeFS',
      subtitle: 'Cloud creative asset filesystem',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.palette_outlined,
      color: Color(0xFF7C3AED),
      keywords: ['shade'],
    ),
    CloudProviderDescriptor(
      type: 'cloudinary',
      displayName: 'Cloudinary',
      defaultAccountName: 'Cloudinary',
      subtitle: 'Media asset cloud storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.perm_media_outlined,
      color: Color(0xFF3448C5),
      keywords: ['cloudinary', 'media', 'cdn'],
    ),
    CloudProviderDescriptor(
      type: 'imagekit',
      displayName: 'ImageKit.io',
      defaultAccountName: 'ImageKit',
      subtitle: 'Image & video CDN storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.image_outlined,
      color: Color(0xFF0070F3),
      keywords: ['imagekit', 'cdn'],
    ),
    CloudProviderDescriptor(
      type: 'internetarchive',
      displayName: 'Internet Archive',
      defaultAccountName: 'InternetArchive',
      subtitle: 'archive.org digital library storage',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.account_balance_outlined,
      color: Color(0xFF6D4C41),
      keywords: ['archive.org', 'ia', 'library'],
    ),
    CloudProviderDescriptor(
      type: 'doi',
      displayName: 'DOI Datasets',
      defaultAccountName: 'DOIDatasets',
      subtitle: 'Academic DOI dataset repositories',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.science_outlined,
      color: Color(0xFF546E7A),
      keywords: ['doi', 'zenodo', 'research', 'datasets'],
    ),

    // Object Storage
    CloudProviderDescriptor(
      type: 'b2',
      displayName: 'Backblaze B2',
      defaultAccountName: 'BackblazeB2',
      subtitle: 'Affordable cloud object storage',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.cloud_upload_outlined,
      color: Color(0xFFE21E29),
      keywords: ['backblaze', 'b2', 'bucket', 'backup'],
    ),
    CloudProviderDescriptor(
      type: 'google cloud storage',
      displayName: 'Google Cloud Storage',
      defaultAccountName: 'GoogleCloud',
      subtitle: 'GCS buckets via OAuth2 or service key',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.storage_rounded,
      color: Color(0xFF4285F4),
      supportsBrowserOAuth: true,
      keywords: ['gcs', 'gcp', 'google', 'googlecloudstorage', 'bucket'],
    ),
    CloudProviderDescriptor(
      type: 'azureblob',
      displayName: 'Microsoft Azure Blob',
      defaultAccountName: 'AzureBlob',
      subtitle: 'Azure Blob object containers',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.storage_outlined,
      color: Color(0xFF0089D6),
      keywords: ['azure', 'microsoft', 'blob', 'bucket'],
    ),
    CloudProviderDescriptor(
      type: 'azurefiles',
      displayName: 'Microsoft Azure Files',
      defaultAccountName: 'AzureFiles',
      subtitle: 'Azure managed cloud file shares',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.folder_shared_outlined,
      color: Color(0xFF0089D6),
      keywords: ['azure', 'microsoft', 'files', 'share'],
    ),
    CloudProviderDescriptor(
      type: 'storj',
      displayName: 'Storj Decentralized',
      defaultAccountName: 'Storj',
      subtitle: 'Decentralized E2E object storage',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.hub_outlined,
      color: Color(0xFF2683FF),
      keywords: ['storj', 'decentralized', 'tardigrade', 'bucket'],
    ),
    CloudProviderDescriptor(
      type: 'oracleobjectstorage',
      displayName: 'Oracle Cloud Object Storage',
      defaultAccountName: 'OracleStorage',
      subtitle: 'OCI object storage buckets',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.storage_outlined,
      color: Color(0xFFF80000),
      keywords: ['oracle', 'oci', 'bucket'],
    ),
    CloudProviderDescriptor(
      type: 'swift',
      displayName: 'OpenStack Swift',
      defaultAccountName: 'SwiftStorage',
      subtitle: 'OVH, Rackspace & OpenStack clusters',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.dns_outlined,
      color: Color(0xFFDA1A32),
      keywords: ['openstack', 'swift', 'ovh', 'rackspace', 'bucket'],
    ),
    CloudProviderDescriptor(
      type: 'qingstor',
      displayName: 'QingStor',
      defaultAccountName: 'QingStor',
      subtitle: 'QingCloud object storage',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.storage_outlined,
      color: Color(0xFF00A971),
      keywords: ['qingcloud', 'qingstor'],
    ),
    CloudProviderDescriptor(
      type: 'sia',
      displayName: 'Sia Decentralized',
      defaultAccountName: 'Sia',
      subtitle: 'Decentralized storage network',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.hub_outlined,
      color: Color(0xFF1ED660),
      keywords: ['sia', 'renterd', 'decentralized'],
    ),
    CloudProviderDescriptor(
      type: 'netstorage',
      displayName: 'Akamai NetStorage',
      defaultAccountName: 'NetStorage',
      subtitle: 'Akamai edge object storage',
      category: CloudProviderCategory.objectStorage,
      icon: Icons.public_outlined,
      color: Color(0xFF009BDE),
      keywords: ['akamai', 'netstorage'],
    ),

    // NAS & Protocols
    CloudProviderDescriptor(
      type: 'ftp',
      displayName: 'FTP / FTPS',
      defaultAccountName: 'ServerFTP',
      subtitle: 'Standard & TLS file transfer server',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.swap_horiz_rounded,
      color: Color(0xFF00897B),
      keywords: ['ftp', 'ftps', 'server', 'nas'],
    ),
    CloudProviderDescriptor(
      type: 'smb',
      displayName: 'SMB / CIFS (Windows Share)',
      defaultAccountName: 'ShareSMB',
      subtitle: 'Samba, NAS & Windows LAN shares',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.lan_outlined,
      color: Color(0xFF1E88E5),
      keywords: ['samba', 'windows', 'nas', 'lan', 'cifs', 'share'],
    ),
    CloudProviderDescriptor(
      type: 'seafile',
      displayName: 'Seafile',
      defaultAccountName: 'Seafile',
      subtitle: 'Self-hosted Seafile file libraries',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.sailing_outlined,
      color: Color(0xFFF57C00),
      keywords: ['seafile', 'self-hosted', 'nas'],
    ),
    CloudProviderDescriptor(
      type: 'http',
      displayName: 'HTTP Directory',
      defaultAccountName: 'WebHTTP',
      subtitle: 'Read-only HTTP/HTTPS file index',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.http_rounded,
      color: Color(0xFF546E7A),
      keywords: ['http', 'https', 'web', 'index'],
    ),
    CloudProviderDescriptor(
      type: 'filescom',
      displayName: 'Files.com',
      defaultAccountName: 'FilesCom',
      subtitle: 'Managed cloud file automation',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.folder_copy_outlined,
      color: Color(0xFF1565C0),
      keywords: ['files.com', 'filescom'],
    ),
    CloudProviderDescriptor(
      type: 'hdfs',
      displayName: 'Hadoop HDFS',
      defaultAccountName: 'HadoopHDFS',
      subtitle: 'Distributed filesystem cluster',
      category: CloudProviderCategory.protocolsNas,
      icon: Icons.account_tree_outlined,
      color: Color(0xFFF9A825),
      keywords: ['hadoop', 'hdfs', 'cluster'],
    ),

    // Virtual / Power-user backends
    CloudProviderDescriptor(
      type: 'union',
      displayName: 'Union (Merged Remotes)',
      defaultAccountName: 'UnionDrive',
      subtitle: 'Merge multiple remotes into one view',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.layers_outlined,
      color: Color(0xFF7E57C2),
      isVirtual: true,
      keywords: ['union', 'merge', 'pool', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'alias',
      displayName: 'Alias (Folder Shortcut)',
      defaultAccountName: 'AliasDrive',
      subtitle: 'Shortcut to a subfolder of a remote',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.shortcut_rounded,
      color: Color(0xFF78909C),
      isVirtual: true,
      keywords: ['alias', 'shortcut', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'chunker',
      displayName: 'Chunker (Split Large Files)',
      defaultAccountName: 'ChunkedDrive',
      subtitle: 'Transparently split large files into chunks',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.grid_view_outlined,
      color: Color(0xFF8D6E63),
      isVirtual: true,
      keywords: ['chunker', 'split', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'combine',
      displayName: 'Combine Remotes',
      defaultAccountName: 'CombinedDrive',
      subtitle: 'Mount several remotes as subfolders',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.dashboard_customize_outlined,
      color: Color(0xFF5E35B1),
      isVirtual: true,
      keywords: ['combine', 'merge', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'compress',
      displayName: 'Compress Remote',
      defaultAccountName: 'CompressedDrive',
      subtitle: 'Transparent gzip/zstd compression layer',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.compress_rounded,
      color: Color(0xFF00ACC1),
      isVirtual: true,
      keywords: ['compress', 'gzip', 'zstd', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'hasher',
      displayName: 'Hasher Checksums',
      defaultAccountName: 'HasherDrive',
      subtitle: 'Add cached checksums to another remote',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.tag_rounded,
      color: Color(0xFF546E7A),
      isVirtual: true,
      keywords: ['hasher', 'md5', 'sha256', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'archive',
      displayName: 'Read Archives',
      defaultAccountName: 'ArchiveDrive',
      subtitle: 'Browse zip/tar archives as folders',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.folder_zip_outlined,
      color: Color(0xFF6D4C41),
      isVirtual: true,
      keywords: ['archive', 'zip', 'tar', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'memory',
      displayName: 'In-Memory Storage',
      defaultAccountName: 'MemoryDisk',
      subtitle: 'Temporary RAM-only filesystem',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.memory_rounded,
      color: Color(0xFF90A4AE),
      isVirtual: true,
      keywords: ['memory', 'ram', 'temp', 'virtual'],
    ),
    CloudProviderDescriptor(
      type: 'cache',
      displayName: 'Cache (Legacy)',
      defaultAccountName: 'CacheDrive',
      subtitle: 'Legacy rclone cache wrapper',
      category: CloudProviderCategory.localVirtual,
      icon: Icons.cached_rounded,
      color: Color(0xFF90A4AE),
      isVirtual: true,
      keywords: ['cache', 'virtual'],
    ),
  ];

  static final Map<String, CloudProviderDescriptor> _curatedByType = {
    for (final d in curated) d.type: d,
  };

  /// Resolves rich UI metadata for [type], using [backendInfo] when available.
  static CloudProviderDescriptor resolve(
    String type, {
    RcloneBackendInfo? backendInfo,
  }) {
    final normalized = type.trim().toLowerCase();
    final existing = _curatedByType[normalized];
    if (existing != null) {
      if (backendInfo != null) {
        return existing.copyWith(backendInfo: backendInfo);
      }
      return existing;
    }

    final rawDesc = backendInfo?.description.trim() ?? '';
    final displayName = rawDesc.isNotEmpty
        ? rawDesc
        : (normalized.isEmpty
            ? 'Cloud Storage'
            : '${normalized[0].toUpperCase()}${normalized.substring(1)}');
    final defaultName = normalized.isEmpty
        ? 'CloudRemote'
        : '${normalized[0].toUpperCase()}${normalized.substring(1)}';

    return CloudProviderDescriptor(
      type: normalized,
      displayName: displayName,
      defaultAccountName: defaultName.replaceAll(RegExp('[^a-zA-Z0-9_-]'), ''),
      subtitle: rawDesc.isNotEmpty ? 'Rclone $normalized backend' : 'Rclone storage backend',
      category: CloudProviderCategory.cloudStorage,
      icon: Icons.cloud_outlined,
      color: const Color(0xFF5C6BC0),
      supportsBrowserOAuth: browserOAuthTypes.contains(normalized),
      backendInfo: backendInfo,
    );
  }

  /// Merges dynamic Go backend schemas with the curated catalog.
  ///
  /// When [dynamicBackends] is empty (e.g. in widget tests without FFI), returns
  /// the curated catalog directly so the picker stays fully populated.
  static List<CloudProviderDescriptor> buildCatalog(
    List<RcloneBackendInfo> dynamicBackends,
  ) {
    if (dynamicBackends.isEmpty) {
      return curated;
    }

    final infoByName = <String, RcloneBackendInfo>{
      for (final info in dynamicBackends) info.name.toLowerCase(): info,
    };

    final result = <CloudProviderDescriptor>[];
    final seen = <String>{};

    // Preserve curated order first (Popular items appear at the top).
    for (final item in curated) {
      final info = infoByName[item.type];
      // Include curated providers when compiled in (or always include popular core).
      if (info != null) {
        result.add(item.copyWith(backendInfo: info));
        seen.add(item.type);
      }
    }

    // Append any extra compiled-in rclone backends not explicitly curated.
    final extras = <CloudProviderDescriptor>[];
    for (final info in dynamicBackends) {
      final key = info.name.toLowerCase();
      if (seen.contains(key)) continue;
      extras.add(resolve(key, backendInfo: info));
      seen.add(key);
    }
    extras.sort(
      (a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    );
    result.addAll(extras);
    return result;
  }

  /// Filters [catalog] by optional [category] and search [query].
  static List<CloudProviderDescriptor> filterCatalog(
    List<CloudProviderDescriptor> catalog, {
    CloudProviderCategory? category,
    String query = '',
  }) {
    final trimmed = query.trim();
    return catalog.where((item) {
      if (category != null) {
        if (category == CloudProviderCategory.popular) {
          if (!item.isPopular) return false;
        } else if (item.category != category) {
          return false;
        }
      }
      if (trimmed.isNotEmpty && !item.matchesQuery(trimmed)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }
}
