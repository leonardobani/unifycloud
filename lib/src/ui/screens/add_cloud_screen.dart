import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/provider_catalog.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/device_mounts_provider.dart';
import '../../services/oauth_service.dart';
import '../../services/rclone_service.dart';
import '../../services/storage_permission_service.dart';
import '../../utils/token_utils.dart';
import '../theme/app_theme.dart';

/// Full-screen 2-step flow allowing users to search/choose from all compiled
/// Rclone storage backends (65+) and configure them with guided numbered steps.
class AddCloudScreen extends ConsumerStatefulWidget {
  const AddCloudScreen({
    super.key,
    this.initialProvider,
    this.initialTargetRemote,
  });

  final String? initialProvider;
  final String? initialTargetRemote;

  @override
  ConsumerState<AddCloudScreen> createState() => _AddCloudScreenState();
}

class _AddCloudScreenState extends ConsumerState<AddCloudScreen> {
  static const _curatedSpecialTypes = {
    'mega',
    'protondrive',
    'webdav',
    'sftp',
    'ftp',
    'smb',
    's3',
    'local',
    'crypt',
  };

  static const _webdavVendors = [
    ('nextcloud', 'Nextcloud'),
    ('owncloud', 'ownCloud'),
    ('fastmail', 'Fastmail'),
    ('sharepoint', 'SharePoint'),
    ('other', 'Other WebDAV'),
  ];

  static const _s3Presets = [
    ('AWS', 'Amazon AWS S3'),
    ('Cloudflare', 'Cloudflare R2'),
    ('Minio', 'MinIO'),
    ('Wasabi', 'Wasabi'),
    ('Backblaze', 'Backblaze B2 (S3)'),
    ('DigitalOcean', 'DigitalOcean Spaces'),
    ('Other', 'Other S3-compatible'),
  ];

  late bool _isSelectingProvider;
  String _selectedProvider = 'drive';
  String _searchQuery = '';
  CloudProviderCategory? _selectedCategory; // null == All

  String _authMethod = 'unifycloud'; // 'unifycloud', 'rclone', or 'custom'
  bool _hasManualAuthMethodChoice = false;
  final _formKey = GlobalKey<FormState>();

  final _searchController = TextEditingController();
  final _nameController = TextEditingController();
  final _clientIdController = TextEditingController();
  final _clientSecretController = TextEditingController();
  final _tokenController = TextEditingController();

  // Curated credential controllers (MEGA, Proton, WebDAV, SFTP, FTP, SMB, S3)
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  final _twoFactorController = TextEditingController();
  final _mailboxPasswordController = TextEditingController();
  final _regionController = TextEditingController();
  final _domainController = TextEditingController();
  final _localRootController = TextEditingController();
  String _webdavVendor = 'nextcloud';
  String _s3ProviderPreset = 'AWS';
  bool _obscurePass = true;
  bool _obscureMailboxPass = true;

  // Crypt (E2E Encryption) controllers & state
  String? _cryptTargetRemote;
  final _cryptTargetPathController = TextEditingController();
  final _cryptPasswordController = TextEditingController();
  final _cryptConfirmPasswordController = TextEditingController();
  final _cryptSaltController = TextEditingController();
  String _filenameEncryption = 'standard';
  bool _directoryNameEncryption = true;
  bool _obscureCryptPassword = true;
  bool _obscureCryptConfirmPassword = true;
  bool _obscureCryptSalt = true;

  // Dynamic schema controllers for all other rclone backends
  final Map<String, TextEditingController> _dynamicControllers = {};
  final Map<String, bool> _dynamicBoolValues = {};
  final Map<String, bool> _dynamicObscureStates = {};

  bool _isAuthenticating = false;
  bool _isAuthError = false;
  String? _statusMessage;
  String? _authUrl;
  bool _browserOpened = false;
  bool _isSaving = false;
  String? _discoveredDriveId;
  String? _discoveredDriveType;
  String? _discoveredHostname;
  String? _authenticatedClientId;
  String? _authenticatedClientSecret;

  bool get _isOAuth => OAuthService.supportsBrowserOAuth(_selectedProvider);

  bool get _isCuratedNonOAuth => _curatedSpecialTypes.contains(_selectedProvider);

  String _resolveAuthMethodForProvider(String provider) {
    final hasUnifyCloud = OAuthService.hasUnifyCloudCredentials(provider);
    if (!hasUnifyCloud) {
      return _authMethod == 'unifycloud' ? 'rclone' : _authMethod;
    }
    if (!_hasManualAuthMethodChoice) {
      return 'unifycloud';
    }
    return _authMethod;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialProvider != null &&
        widget.initialProvider!.trim().isNotEmpty) {
      _selectedProvider = widget.initialProvider!.trim().toLowerCase();
      _isSelectingProvider = false;
    } else {
      _isSelectingProvider = true;
    }
    if (widget.initialTargetRemote != null) {
      _cryptTargetRemote = widget.initialTargetRemote;
    }
    _authMethod = _resolveAuthMethodForProvider(_selectedProvider);
    _updateDefaultName(_selectedProvider);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _clientIdController.dispose();
    _clientSecretController.dispose();
    _tokenController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _userController.dispose();
    _passController.dispose();
    _twoFactorController.dispose();
    _mailboxPasswordController.dispose();
    _regionController.dispose();
    _domainController.dispose();
    _localRootController.dispose();
    _cryptTargetPathController.dispose();
    _cryptPasswordController.dispose();
    _cryptConfirmPasswordController.dispose();
    _cryptSaltController.dispose();
    _clearDynamicFields();
    super.dispose();
  }

  void _clearDynamicFields() {
    for (final c in _dynamicControllers.values) {
      c.dispose();
    }
    _dynamicControllers.clear();
    _dynamicBoolValues.clear();
    _dynamicObscureStates.clear();
  }

  void _initDynamicFields(RcloneBackendInfo? info) {
    _clearDynamicFields();
    if (info == null) return;
    for (final opt in info.options) {
      if (opt.name == 'token' ||
          opt.name == 'client_id' ||
          opt.name == 'client_secret') {
        continue;
      }
      if (opt.valueType == 'bool') {
        _dynamicBoolValues[opt.name] =
            opt.defaultValue.toLowerCase() == 'true';
      } else {
        _dynamicControllers[opt.name] = TextEditingController();
        if (opt.isPassword) {
          _dynamicObscureStates[opt.name] = true;
        }
      }
    }
  }

  void _selectProvider(String type, {RcloneBackendInfo? backendInfo}) {
    setState(() {
      _selectedProvider = type;
      _isSelectingProvider = false;
      _authMethod = _resolveAuthMethodForProvider(type);
      _isAuthenticating = false;
      _isAuthError = false;
      _statusMessage = null;
      _authUrl = null;
      _browserOpened = false;
      _tokenController.clear();
      _discoveredDriveId = null;
      _discoveredDriveType = null;
      _discoveredHostname = null;
      _authenticatedClientId = null;
      _authenticatedClientSecret = null;
      _hostController.clear();
      _portController.clear();
      _userController.clear();
      _passController.clear();
      _twoFactorController.clear();
      _mailboxPasswordController.clear();
      _regionController.clear();
      _domainController.clear();
      _localRootController.clear();
      _obscurePass = true;
      _obscureMailboxPass = true;
      _initDynamicFields(backendInfo);
      _updateDefaultName(type, backendInfo: backendInfo);
    });
  }

  void _updateDefaultName(String type, {RcloneBackendInfo? backendInfo}) {
    _nameController.text =
        CloudProviderCatalog.resolve(type, backendInfo: backendInfo)
            .defaultAccountName;
  }

  Future<void> _startOAuthFlow() async {
    final l10n = context.l10n;
    final String effectiveClientId;
    final String? effectiveClientSecret;

    if (_authMethod == 'unifycloud') {
      final ucId = OAuthService.getUnifyCloudClientId(_selectedProvider);
      final ucSecret = OAuthService.getUnifyCloudClientSecret(_selectedProvider);

      if (ucId != null && ucId.isNotEmpty) {
        effectiveClientId = ucId;
        effectiveClientSecret = ucSecret;
      } else {
        final rcloneId = OAuthService.getRcloneClientId(_selectedProvider);
        final rcloneSecret =
            OAuthService.getRcloneClientSecret(_selectedProvider);
        if (rcloneId == null || rcloneId.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.noUnifyCloudClientId)),
          );
          return;
        }
        setState(() => _authMethod = 'rclone');
        effectiveClientId = rcloneId;
        effectiveClientSecret = rcloneSecret;
      }
    } else if (_authMethod == 'rclone') {
      final rcloneId = OAuthService.getRcloneClientId(_selectedProvider);
      final rcloneSecret =
          OAuthService.getRcloneClientSecret(_selectedProvider);

      if (rcloneId == null || rcloneId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.noRcloneClientId)),
        );
        return;
      }
      effectiveClientId = rcloneId;
      effectiveClientSecret = rcloneSecret;
    } else {
      effectiveClientId = _clientIdController.text.trim();
      effectiveClientSecret = _clientSecretController.text.trim().isNotEmpty
          ? _clientSecretController.text.trim()
          : null;

      if (effectiveClientId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.enterClientIdForOauth)),
        );
        return;
      }
    }

    setState(() {
      _isAuthenticating = true;
      _isAuthError = false;
      _authUrl = null;
      _browserOpened = false;
      _authenticatedClientId = null;
      _authenticatedClientSecret = null;
      _discoveredHostname = null;
      _statusMessage = l10n.oauthStartingLocalServer;
    });

    try {
      final oauth = ref.read(oauthServiceProvider);
      final tokens = await oauth.authenticate(
        providerType: _selectedProvider,
        clientId: effectiveClientId,
        clientSecret: effectiveClientSecret,
        l10n: l10n,
        onAuthUrlReady: (authUrl, opened) {
          if (mounted) {
            setState(() {
              _authUrl = authUrl.toString();
              _browserOpened = opened;
              _isAuthError = false;
              _statusMessage = opened
                  ? l10n.oauthBrowserOpened
                  : l10n.oauthBrowserNotSupported;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _authenticatedClientId = effectiveClientId;
          _authenticatedClientSecret = effectiveClientSecret;
          if (tokens.containsKey('drive_id')) {
            _discoveredDriveId = tokens['drive_id']?.toString();
          }
          if (tokens.containsKey('drive_type')) {
            _discoveredDriveType = tokens['drive_type']?.toString();
          }
          if (tokens.containsKey('hostname')) {
            _discoveredHostname = tokens['hostname']?.toString();
          }
          _tokenController.text =
              TokenUtils.normalizeTokenJson(jsonEncode(tokens));
          _isAuthError = false;
          _statusMessage = l10n.oauthCompletedSuccess;
          _authUrl = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isAuthError = true;
          _statusMessage = l10n.oauthErrorPrefix(e.toString());
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isAuthenticating = false);
      }
    }
  }

  Future<void> _saveRemote(RcloneBackendInfo? backendInfo) async {
    if (_isOAuth && _tokenController.text.trim().isEmpty) return;
    if (!_formKey.currentState!.validate()) return;

    final l10n = context.l10n;
    final remoteName = _nameController.text.trim();
    final options = <String, String>{};

    if (_isOAuth) {
      if (_authMethod == 'custom') {
        if (_clientIdController.text.trim().isNotEmpty) {
          options['client_id'] = _clientIdController.text.trim();
        }
        if (_clientSecretController.text.trim().isNotEmpty) {
          options['client_secret'] = _clientSecretController.text.trim();
        }
      } else if (_authMethod == 'unifycloud') {
        final ucId = _authenticatedClientId ??
            OAuthService.getUnifyCloudClientId(_selectedProvider);
        final ucSecret = _authenticatedClientId != null
            ? _authenticatedClientSecret
            : OAuthService.getUnifyCloudClientSecret(_selectedProvider);
        final rcloneId = OAuthService.getRcloneClientId(_selectedProvider);
        if (ucId != null && ucId.isNotEmpty && ucId != rcloneId) {
          options['client_id'] = ucId;
          if (ucSecret != null && ucSecret.isNotEmpty) {
            options['client_secret'] = ucSecret;
          }
        }
      }

      final normToken =
          TokenUtils.normalizeTokenJson(_tokenController.text.trim());
      options['token'] = normToken;

      if (_selectedProvider == 'onedrive') {
        try {
          final decoded = jsonDecode(normToken);
          if (decoded is Map) {
            if (decoded.containsKey('drive_id')) {
              options['drive_id'] = decoded['drive_id'].toString();
            }
            if (decoded.containsKey('drive_type')) {
              options['drive_type'] = decoded['drive_type'].toString();
            }
          }
        } catch (_) {}
        if (_discoveredDriveId != null && _discoveredDriveId!.isNotEmpty) {
          options['drive_id'] = _discoveredDriveId!;
        }
        if (_discoveredDriveType != null &&
            _discoveredDriveType!.isNotEmpty) {
          options['drive_type'] = _discoveredDriveType!;
        }
      } else if (_selectedProvider == 'pcloud') {
        try {
          final decoded = jsonDecode(normToken);
          if (decoded is Map && decoded.containsKey('hostname')) {
            options['hostname'] = decoded['hostname'].toString();
          }
        } catch (_) {}
        if (_discoveredHostname != null && _discoveredHostname!.isNotEmpty) {
          options['hostname'] = _discoveredHostname!;
        }
      }
    } else {
      switch (_selectedProvider) {
        case 'mega':
          options['user'] = _userController.text.trim();
          options['pass'] = _passController.text;
          final twoFa = _twoFactorController.text.trim();
          if (twoFa.isNotEmpty) {
            options['2fa'] = twoFa;
          }
        case 'protondrive':
          options['username'] = _userController.text.trim();
          options['password'] = _passController.text;
          final twoFa = _twoFactorController.text.trim();
          if (twoFa.isNotEmpty) {
            options['2fa'] = twoFa;
          }
          final mailboxPass = _mailboxPasswordController.text;
          if (mailboxPass.isNotEmpty) {
            options['mailbox_password'] = mailboxPass;
          }
        case 'webdav':
          options['url'] = _hostController.text.trim();
          options['user'] = _userController.text.trim();
          options['pass'] = _passController.text;
          options['vendor'] = _webdavVendor;
        case 'sftp':
          options['host'] = _hostController.text.trim();
          final port = _portController.text.trim();
          if (port.isNotEmpty) options['port'] = port;
          options['user'] = _userController.text.trim();
          options['pass'] = _passController.text;
        case 'ftp':
          options['host'] = _hostController.text.trim();
          final port = _portController.text.trim();
          if (port.isNotEmpty) options['port'] = port;
          options['user'] = _userController.text.trim();
          options['pass'] = _passController.text;
        case 'smb':
          options['host'] = _hostController.text.trim();
          options['user'] = _userController.text.trim();
          options['pass'] = _passController.text;
          final domain = _domainController.text.trim();
          if (domain.isNotEmpty) options['domain'] = domain;
        case 's3':
          options['provider'] = _s3ProviderPreset;
          final endpoint = _hostController.text.trim();
          if (endpoint.isNotEmpty) options['endpoint'] = endpoint;
          final region = _regionController.text.trim();
          if (region.isNotEmpty) options['region'] = region;
          options['access_key_id'] = _userController.text.trim();
          options['secret_access_key'] = _passController.text.trim();
        case 'local':
          if (_localRootController.text.trim().isNotEmpty) {
            options['root'] = _localRootController.text.trim();
          }
        case 'crypt':
          if (_cryptTargetRemote == null || _cryptTargetRemote!.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.selectVaultDestination)),
            );
            return;
          }
          if (_cryptPasswordController.text.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.vaultPasswordRequired)),
            );
            return;
          }
          if (_cryptPasswordController.text !=
              _cryptConfirmPasswordController.text) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.vaultPasswordsDoNotMatch)),
            );
            return;
          }

          final targetPath = _cryptTargetPathController.text.trim();
          final cleanPath = targetPath.startsWith('/')
              ? targetPath.substring(1)
              : targetPath;
          final targetRemoteWithColon = _cryptTargetRemote!.contains(':')
              ? _cryptTargetRemote!
              : '${_cryptTargetRemote!}:';
          options['remote'] = '$targetRemoteWithColon$cleanPath';
          options['password'] = _cryptPasswordController.text;
          if (_cryptSaltController.text.trim().isNotEmpty) {
            options['password2'] = _cryptSaltController.text.trim();
          }
          options['filename_encryption'] = _filenameEncryption;
          options['directory_name_encryption'] =
              _directoryNameEncryption ? 'true' : 'false';
        default:
          if (backendInfo != null) {
            for (final opt in backendInfo.options) {
              if (opt.valueType == 'bool') {
                final val = _dynamicBoolValues[opt.name];
                if (val != null) {
                  final defBool = opt.defaultValue.toLowerCase() == 'true';
                  if (val != defBool) {
                    options[opt.name] = val ? 'true' : 'false';
                  }
                }
              } else {
                final text = _dynamicControllers[opt.name]?.text ?? '';
                final trimmed = opt.isPassword ? text : text.trim();
                if (trimmed.isNotEmpty) {
                  options[opt.name] = trimmed;
                }
              }
            }
          }
      }
    }

    setState(() => _isSaving = true);
    try {
      await ref.read(cloudAccountsProvider.notifier).addRemote(
            name: remoteName,
            type: _selectedProvider,
            options: options,
          );
      if (!mounted) return;
      if (_selectedProvider == 'local' && !ref.read(storageAccessProvider)) {
        await ref.read(storageAccessProvider.notifier).requestAccess();
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorAddingRemote(e.toString()))),
        );
      }
    }
  }

  String _categoryLabel(AppLocalizations l10n, CloudProviderCategory? category) {
    return switch (category) {
      null => l10n.providerCategoryAll,
      CloudProviderCategory.popular => l10n.providerCategoryPopular,
      CloudProviderCategory.cloudStorage => l10n.providerCategoryCloudStorage,
      CloudProviderCategory.privacyEncrypted => l10n.providerCategoryPrivacy,
      CloudProviderCategory.objectStorage => l10n.providerCategoryObjectStorage,
      CloudProviderCategory.protocolsNas => l10n.providerCategoryProtocols,
      CloudProviderCategory.localVirtual =>
        l10n.providerCategoryLocalVirtual,
    };
  }

  Widget _buildStepBadge(
    BuildContext context, {
    required String label,
    bool completed = false,
    bool emphasized = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = completed
        ? Colors.green
        : (emphasized ? colorScheme.primary : colorScheme.surfaceContainerHighest);
    final fgColor = completed
        ? Colors.white
        : (emphasized ? colorScheme.onPrimary : colorScheme.onSurfaceVariant);

    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
      ),
      child: completed
          ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
          : Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
            ),
    );
  }

  Widget _buildStatusPill({
    required String label,
    required Color color,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProviderPicker(
    BuildContext context,
    AppLocalizations l10n,
    List<CloudProviderDescriptor> catalog,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSearching = _searchQuery.trim().isNotEmpty;
    final showPopularGrid = !isSearching &&
        (_selectedCategory == null ||
            _selectedCategory == CloudProviderCategory.popular);

    final popularItems = catalog.where((p) => p.isPopular).toList(growable: false);
    final filteredItems = CloudProviderCatalog.filterCatalog(
      catalog,
      category: _selectedCategory,
      query: _searchQuery,
    );
    final listItems = showPopularGrid && _selectedCategory == null
        ? filteredItems.where((p) => !p.isPopular).toList(growable: false)
        : (_selectedCategory == CloudProviderCategory.popular && !isSearching
            ? const <CloudProviderDescriptor>[]
            : filteredItems);

    const categories = <CloudProviderCategory?>[
      null,
      CloudProviderCategory.popular,
      CloudProviderCategory.cloudStorage,
      CloudProviderCategory.privacyEncrypted,
      CloudProviderCategory.objectStorage,
      CloudProviderCategory.protocolsNas,
      CloudProviderCategory.localVirtual,
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const ValueKey('provider_search_field'),
                    controller: _searchController,
                    onChanged: (value) => setState(() => _searchQuery = value),
                    decoration: InputDecoration(
                      hintText: l10n.providerSearchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              tooltip: l10n.close,
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: categories.map((category) {
                        final selected = _selectedCategory == category;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: ValueKey(
                              'provider_category_${category?.name ?? 'all'}',
                            ),
                            showCheckmark: false,
                            selected: selected,
                            label: Text(_categoryLabel(l10n, category)),
                            onSelected: (_) =>
                                setState(() => _selectedCategory = category),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (filteredItems.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 48,
                                color: colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                l10n.noProvidersMatchSearch,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      if (showPopularGrid && popularItems.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10, top: 4),
                          child: Text(
                            l10n.popularProviders,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final cols = constraints.maxWidth >= 600 ? 3 : 2;
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                                mainAxisExtent: 82,
                              ),
                              itemCount: popularItems.length,
                              itemBuilder: (context, index) {
                                final item = popularItems[index];
                                return _buildPopularProviderCard(
                                  context,
                                  item,
                                );
                              },
                            );
                          },
                        ),
                        if (listItems.isNotEmpty) const SizedBox(height: 20),
                      ],
                      if (listItems.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8, top: 4),
                          child: Text(
                            isSearching
                                ? '${l10n.allSupportedProviders} (${listItems.length})'
                                : (_selectedCategory == null
                                    ? l10n.allSupportedProviders
                                    : _categoryLabel(l10n, _selectedCategory)),
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        ...listItems.map(
                          (item) => _buildProviderListTile(context, item),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPopularProviderCard(
    BuildContext context,
    CloudProviderDescriptor item,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = item.type == 'local'
        ? AppTheme.getDeviceIcon(context: context)
        : item.icon;

    return Card(
      key: ValueKey('provider_card_${item.type}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: () =>
            _selectProvider(item.type, backendInfo: item.backendInfo),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: item.color, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProviderListTile(
    BuildContext context,
    CloudProviderDescriptor item,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = item.type == 'local'
        ? AppTheme.getDeviceIcon(context: context)
        : item.icon;

    return Card(
      key: ValueKey('provider_tile_${item.type}'),
      margin: const EdgeInsets.only(bottom: 6),
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: ListTile(
        dense: true,
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: item.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: item.color, size: 20),
        ),
        title: Text(
          item.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
        subtitle: Text(
          item.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.supportsBrowserOAuth)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _buildStatusPill(
                  label: 'OAuth2',
                  color: colorScheme.primary,
                ),
              )
            else if (item.category == CloudProviderCategory.privacyEncrypted)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _buildStatusPill(
                  label: 'E2E',
                  color: const Color(0xFF00BFA5),
                ),
              ),
            Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
        onTap: () =>
            _selectProvider(item.type, backendInfo: item.backendInfo),
      ),
    );
  }

  Widget _buildOAuthStepCard(
    BuildContext context,
    AppLocalizations l10n,
    CloudProviderDescriptor descriptor,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasUnifyCloud =
        OAuthService.hasUnifyCloudCredentials(_selectedProvider);
    final disabledColor = colorScheme.onSurface.withValues(alpha: 0.45);

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _tokenController,
      builder: (context, tokenValue, _) {
        final isConnected = tokenValue.text.trim().isNotEmpty;
        final accentBorder = isConnected
            ? Colors.green.withValues(alpha: 0.45)
            : colorScheme.primary.withValues(alpha: 0.45);

        return Material(
          color: isConnected
              ? Colors.green.withValues(alpha: 0.05)
              : colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: accentBorder, width: 1.2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _buildStepBadge(
                    context,
                    label: '2',
                    completed: isConnected,
                    emphasized: !isConnected,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.stepSignInTitle(descriptor.displayName),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                  _buildStatusPill(
                    label: isConnected
                        ? l10n.stepConnectedBadge
                        : l10n.stepRequiredBadge,
                    color: isConnected ? Colors.green : Colors.amber.shade700,
                    icon: isConnected ? Icons.check_circle_rounded : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('oauth_mode_${_selectedProvider}_$_authMethod'),
                initialValue: _authMethod,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.oauthMode,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.vpn_key_outlined),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'unifycloud',
                    enabled: hasUnifyCloud,
                    child: Text(
                      hasUnifyCloud
                          ? l10n.oauthOfficial
                          : l10n.oauthOfficialComingSoon,
                      style: hasUnifyCloud
                          ? null
                          : TextStyle(color: disabledColor),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'rclone',
                    child: Text(l10n.oauthRclone),
                  ),
                  DropdownMenuItem(
                    value: 'custom',
                    child: Text(l10n.oauthCustom),
                  ),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  if (val == 'unifycloud' && !hasUnifyCloud) return;
                  setState(() {
                    _authMethod = val;
                    _hasManualAuthMethodChoice = true;
                    _authenticatedClientId = null;
                    _authenticatedClientSecret = null;
                  });
                },
              ),
              const SizedBox(height: 10),
              if (_authMethod == 'unifycloud')
                _buildInfoBox(
                  context,
                  color: Colors.blue,
                  icon: Icons.verified_rounded,
                  title: l10n.officialOauthTitle,
                  body: l10n.officialOauthActionDesc,
                )
              else if (_authMethod == 'rclone')
                _buildInfoBox(
                  context,
                  color: Colors.amber,
                  icon: Icons.warning_amber_rounded,
                  title: l10n.rcloneOauthTitle,
                  body: l10n.rcloneOauthWarningDesc,
                )
              else ...[
                _buildInfoBox(
                  context,
                  color: Colors.teal,
                  icon: Icons.info_outline,
                  body: l10n.customOauthGuideInfo,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _clientIdController,
                  decoration: InputDecoration(
                    labelText: _selectedProvider == 'drive'
                        ? l10n.customGoogleClientIdLabel
                        : l10n.customOauthClientIdLabel,
                    hintText: _selectedProvider == 'drive'
                        ? l10n.customGoogleClientIdHint
                        : null,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.key_outlined),
                  ),
                  validator: (v) {
                    if (_authMethod == 'custom' &&
                        (v == null || v.trim().isEmpty)) {
                      return l10n.enterYourClientIdError;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _clientSecretController,
                  decoration: InputDecoration(
                    labelText: l10n.customClientSecretOptional,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock_outline),
                  ),
                  obscureText: true,
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: isConnected
                    ? FilledButton.tonalIcon(
                        key: const ValueKey('start_oauth_button'),
                        onPressed: _isAuthenticating ? null : _startOAuthFlow,
                        icon: _isAuthenticating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded),
                        label: Text(
                          _isAuthenticating
                              ? l10n.authenticating
                              : l10n.oauthReauthenticate,
                        ),
                      )
                    : FilledButton.icon(
                        key: const ValueKey('start_oauth_button'),
                        onPressed: _isAuthenticating ? null : _startOAuthFlow,
                        icon: _isAuthenticating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.open_in_browser),
                        label: Text(
                          _isAuthenticating
                              ? l10n.authenticating
                              : l10n.stepSignInTitle(descriptor.displayName),
                        ),
                      ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _isAuthError
                        ? Colors.red
                        : (_browserOpened || isConnected
                            ? Colors.green
                            : Colors.orange.shade300),
                  ),
                ),
              ],
              if (_authUrl != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _browserOpened
                        ? Colors.green.withValues(alpha: 0.08)
                        : Colors.orange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _browserOpened
                          ? Colors.green.withValues(alpha: 0.3)
                          : Colors.orange.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _browserOpened
                                ? Icons.check_circle_outline
                                : Icons.link_rounded,
                            size: 18,
                            color: _browserOpened
                                ? Colors.green
                                : Colors.orange,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _browserOpened
                                  ? l10n.browserLaunchedOrCopy
                                  : l10n.copyLinkToCompleteLogin,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: _browserOpened
                                    ? Colors.green
                                    : Colors.orange,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _authUrl!,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: _authUrl!),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(l10n.copyLinkAndPasteHint),
                                    duration: const Duration(seconds: 3),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.copy, size: 16),
                              label: Text(
                                l10n.copyShareLink,
                                style: const TextStyle(fontSize: 12),
                              ),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              ref
                                  .read(oauthServiceProvider)
                                  .openBrowser(Uri.parse(_authUrl!));
                            },
                            icon: const Icon(Icons.open_in_browser, size: 16),
                            label: Text(
                              l10n.reopenAuth,
                              style: const TextStyle(fontSize: 12),
                            ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Theme(
                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                ),
                child: ExpansionTile(
                  key: const ValueKey('manual_token_expansion'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6, bottom: 4),
                  dense: true,
                  title: Text(
                    l10n.manualTokenJsonToggle,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  children: [
                    TextFormField(
                      controller: _tokenController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: l10n.tokenJsonLabel,
                        hintText: '{"access_token": "..."}',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoBox(
    BuildContext context, {
    required Color color,
    required IconData icon,
    String? title,
    required String body,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title.isNotEmpty) ...[
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCuratedFields(BuildContext context, AppLocalizations l10n) {
    switch (_selectedProvider) {
      case 'mega':
        return Column(
          children: [
            TextFormField(
              key: const ValueKey('mega_user_field'),
              controller: _userController,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: l10n.emailAddressLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.email_outlined),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.requiredFieldError
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('mega_pass_field'),
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? l10n.requiredFieldError : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('mega_2fa_field'),
              controller: _twoFactorController,
              decoration: InputDecoration(
                labelText: l10n.twoFactorCodeOptional,
                helperText: l10n.twoFactorCodeHelper,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.phonelink_lock_outlined),
              ),
            ),
          ],
        );

      case 'protondrive':
        return Column(
          children: [
            TextFormField(
              controller: _userController,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: l10n.usernameLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.person_outline),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.requiredFieldError
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? l10n.requiredFieldError : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _twoFactorController,
              decoration: InputDecoration(
                labelText: l10n.twoFactorCodeOptional,
                helperText: l10n.twoFactorCodeHelper,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.phonelink_lock_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mailboxPasswordController,
              obscureText: _obscureMailboxPass,
              decoration: InputDecoration(
                labelText: l10n.mailboxPasswordOptional,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.mark_email_read_outlined),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureMailboxPass
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: () => setState(
                    () => _obscureMailboxPass = !_obscureMailboxPass,
                  ),
                ),
              ),
            ),
          ],
        );

      case 'webdav':
        return Column(
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('webdav_vendor_$_webdavVendor'),
              initialValue: _webdavVendor,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.vendorLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.category_outlined),
              ),
              items: _webdavVendors
                  .map(
                    (e) => DropdownMenuItem<String>(
                      value: e.$1,
                      child: Text(e.$2),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _webdavVendor = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _hostController,
              decoration: InputDecoration(
                labelText: l10n.webdavUrlLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.dns_outlined),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.requiredFieldError
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _userController,
              decoration: InputDecoration(
                labelText: l10n.usernameLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),
          ],
        );

      case 's3':
        final requiresEndpoint = _s3ProviderPreset != 'AWS';
        return Column(
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('s3_preset_$_s3ProviderPreset'),
              initialValue: _s3ProviderPreset,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.vendorLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.storage_outlined),
              ),
              items: _s3Presets
                  .map(
                    (e) => DropdownMenuItem<String>(
                      value: e.$1,
                      child: Text(e.$2),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _s3ProviderPreset = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _hostController,
              decoration: InputDecoration(
                labelText: l10n.s3EndpointLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.dns_outlined),
              ),
              validator: (v) =>
                  requiresEndpoint && (v == null || v.trim().isEmpty)
                      ? l10n.requiredFieldError
                      : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _regionController,
              decoration: InputDecoration(
                labelText: l10n.regionOptionalLabel,
                hintText: 'auto / us-east-1 / eu-central-1',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.public_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _userController,
              decoration: InputDecoration(
                labelText: l10n.s3AccessKeyId,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.s3SecretAccessKey,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),
          ],
        );

      case 'sftp':
      case 'ftp':
        return Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _hostController,
                    decoration: InputDecoration(
                      labelText: l10n.sftpHostLabel,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.dns_outlined),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? l10n.requiredFieldError
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: l10n.portOptionalLabel,
                      hintText: _selectedProvider == 'ftp' ? '21' : '22',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _userController,
              decoration: InputDecoration(
                labelText: l10n.usernameLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),
          ],
        );

      case 'smb':
        return Column(
          children: [
            TextFormField(
              controller: _hostController,
              decoration: InputDecoration(
                labelText: l10n.sftpHostLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lan_outlined),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.requiredFieldError
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _userController,
              decoration: InputDecoration(
                labelText: l10n.usernameLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passController,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _domainController,
              decoration: InputDecoration(
                labelText: l10n.domainOptionalLabel,
                hintText: 'WORKGROUP',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.domain_outlined),
              ),
            ),
          ],
        );

      case 'local':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: Colors.blue),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.localProviderInfo,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Consumer(
              builder: (context, ref, _) {
                final mounts = ref.watch(deviceMountsProvider).mounts;
                if (mounts.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.chooseMountOrFolder,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: mounts.map((m) {
                        final selected =
                            _localRootController.text.trim() == m.mountPath;
                        return ChoiceChip(
                          selected: selected,
                          avatar: Icon(
                            AppTheme.getMountIcon(m.kind, context: context),
                            size: 16,
                            color: AppTheme.getMountColor(m.kind),
                          ),
                          label: Text(m.label),
                          onSelected: (_) {
                            setState(() {
                              _localRootController.text = m.mountPath;
                              final slug = m.label.replaceAll(
                                RegExp('[^a-zA-Z0-9_-]'),
                                '',
                              );
                              if (slug.isNotEmpty) {
                                _nameController.text = slug;
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                );
              },
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _localRootController,
                    decoration: InputDecoration(
                      labelText: l10n.localMountRootLabel,
                      hintText: '/mnt/usb',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.folder_open),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const Icon(Icons.folder_outlined),
                  tooltip: l10n.browseWithSystemPicker,
                  onPressed: () async {
                    try {
                      // ignore: deprecated_member_use
                      final dir = await FilePicker.getDirectoryPath();
                      if (mounted && dir != null && dir.isNotEmpty) {
                        setState(() => _localRootController.text = dir);
                      }
                    } catch (_) {}
                  },
                ),
              ],
            ),
          ],
        );

      case 'crypt':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoBox(
              context,
              color: const Color(0xFF00BFA5),
              icon: Icons.shield_outlined,
              title: l10n.e2eEncryptionTitle,
              body: l10n.e2eEncryptionDesc,
            ),
            const SizedBox(height: 16),
            Consumer(
              builder: (context, ref, _) {
                final remotes = ref.watch(cloudAccountsProvider).remotes;
                final availableRemotes =
                    remotes.where((r) => r.type != 'crypt').toList();

                if (availableRemotes.isEmpty) {
                  return _buildInfoBox(
                    context,
                    color: Colors.amber,
                    icon: Icons.warning_amber_rounded,
                    body: l10n.noTargetCloudForVault,
                  );
                }

                if (_cryptTargetRemote == null ||
                    !availableRemotes.any((r) => r.name == _cryptTargetRemote)) {
                  _cryptTargetRemote = availableRemotes.first.name;
                }

                return DropdownButtonFormField<String>(
                  initialValue: _cryptTargetRemote,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.vaultTargetCloudLabel,
                    helperText: l10n.vaultTargetCloudHelper,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.cloud_outlined),
                  ),
                  items: availableRemotes.map((r) {
                    return DropdownMenuItem<String>(
                      value: r.name,
                      child: Row(
                        children: [
                          Icon(
                            AppTheme.getProviderIcon(r.type, context: context),
                            size: 18,
                            color: AppTheme.getProviderColor(r.type),
                          ),
                          const SizedBox(width: 8),
                          Text('${r.name} (${r.type})'),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) =>
                      setState(() => _cryptTargetRemote = val),
                );
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cryptTargetPathController,
              decoration: InputDecoration(
                labelText: l10n.vaultTargetPathLabel,
                hintText: l10n.vaultTargetPathHint,
                helperText: l10n.vaultTargetPathHelper,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.folder_outlined),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _cryptPasswordController,
              obscureText: _obscureCryptPassword,
              decoration: InputDecoration(
                labelText: l10n.vaultMasterPasswordLabel,
                helperText: l10n.vaultMasterPasswordHelper,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_rounded),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureCryptPassword
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: () => setState(
                    () => _obscureCryptPassword = !_obscureCryptPassword,
                  ),
                ),
              ),
              validator: (v) {
                if (_selectedProvider == 'crypt' &&
                    (v == null || v.isEmpty)) {
                  return l10n.vaultEnterPasswordError;
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cryptConfirmPasswordController,
              obscureText: _obscureCryptConfirmPassword,
              decoration: InputDecoration(
                labelText: l10n.vaultConfirmPasswordRequired,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureCryptConfirmPassword
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: () => setState(
                    () => _obscureCryptConfirmPassword =
                        !_obscureCryptConfirmPassword,
                  ),
                ),
              ),
              validator: (v) {
                if (_selectedProvider == 'crypt') {
                  if (v == null || v.isEmpty) {
                    return l10n.vaultConfirmPasswordError;
                  }
                  if (v != _cryptPasswordController.text) {
                    return l10n.vaultPasswordsDoNotMatch;
                  }
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cryptSaltController,
              obscureText: _obscureCryptSalt,
              decoration: InputDecoration(
                labelText: l10n.vaultSaltOptionalLabel,
                helperText: l10n.vaultSaltHelper,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureCryptSalt
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscureCryptSalt = !_obscureCryptSalt),
                ),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _filenameEncryption,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.fileNameEncryption,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.drive_file_rename_outline),
              ),
              items: [
                DropdownMenuItem(
                  value: 'standard',
                  child: Text(l10n.encryptStandard),
                ),
                DropdownMenuItem(
                  value: 'obfuscate',
                  child: Text(l10n.encryptObscure),
                ),
                DropdownMenuItem(
                  value: 'off',
                  child: Text(l10n.encryptOff),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _filenameEncryption = v);
              },
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.encryptFolderNames),
              subtitle: Text(l10n.encryptFolderNamesDesc),
              value: _directoryNameEncryption,
              onChanged: _filenameEncryption == 'off'
                  ? null
                  : (v) => setState(() => _directoryNameEncryption = v),
            ),
          ],
        );

      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildDynamicOptionWidget(
    BuildContext context,
    AppLocalizations l10n,
    RcloneBackendOption opt,
  ) {
    if (opt.valueType == 'bool') {
      final current = _dynamicBoolValues.putIfAbsent(
        opt.name,
        () => opt.defaultValue.toLowerCase() == 'true',
      );
      return SwitchListTile(
        key: ValueKey('dyn_opt_${opt.name}'),
        contentPadding: EdgeInsets.zero,
        title: Text(opt.displayLabel),
        subtitle: opt.shortHelp.isNotEmpty ? Text(opt.shortHelp) : null,
        value: current,
        onChanged: (v) => setState(() => _dynamicBoolValues[opt.name] = v),
      );
    }

    final controller =
        _dynamicControllers.putIfAbsent(opt.name, TextEditingController.new);

    if (opt.examples.isNotEmpty && opt.exclusive) {
      final currentVal = controller.text.isNotEmpty
          ? controller.text
          : (opt.examples.any((e) => e.value == opt.defaultValue)
              ? opt.defaultValue
              : null);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey('dyn_opt_${opt.name}_$currentVal'),
          initialValue: currentVal,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: opt.required ? '${opt.displayLabel} *' : opt.displayLabel,
            helperText: opt.shortHelp.isNotEmpty ? opt.shortHelp : null,
            border: const OutlineInputBorder(),
          ),
          items: opt.examples
              .map(
                (ex) => DropdownMenuItem<String>(
                  value: ex.value,
                  child: Text(
                    ex.help.isNotEmpty ? '${ex.value} — ${ex.help}' : ex.value,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) {
              setState(() => controller.text = v);
            }
          },
          validator: (v) =>
              opt.required && opt.defaultValue.isEmpty && (v == null || v.isEmpty)
                  ? l10n.requiredFieldError
                  : null,
        ),
      );
    }

    final obscure = opt.isPassword
        ? (_dynamicObscureStates[opt.name] ?? true)
        : false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: ValueKey('dyn_opt_${opt.name}'),
        controller: controller,
        obscureText: obscure,
        keyboardType: opt.valueType == 'int' ? TextInputType.number : null,
        decoration: InputDecoration(
          labelText: opt.required ? '${opt.displayLabel} *' : opt.displayLabel,
          hintText: opt.defaultValue.isNotEmpty ? opt.defaultValue : null,
          helperText: opt.shortHelp.isNotEmpty ? opt.shortHelp : null,
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
          prefixIcon: Icon(
            opt.isPassword ? Icons.lock_outline : Icons.tune_outlined,
          ),
          suffixIcon: opt.isPassword
              ? IconButton(
                  icon: Icon(
                    obscure ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () => setState(
                    () => _dynamicObscureStates[opt.name] = !obscure,
                  ),
                )
              : null,
        ),
        validator: (v) {
          final val = v ?? '';
          final isEmpty = opt.isPassword ? val.isEmpty : val.trim().isEmpty;
          if (opt.required && opt.defaultValue.isEmpty && isEmpty) {
            return l10n.requiredFieldError;
          }
          return null;
        },
      ),
    );
  }

  Widget _buildDynamicSchemaFields(
    BuildContext context,
    AppLocalizations l10n,
    RcloneBackendInfo? info,
  ) {
    if (info == null) {
      return _buildInfoBox(
        context,
        color: Colors.amber,
        icon: Icons.info_outline,
        body: 'No configuration schema available for "$_selectedProvider".',
      );
    }

    final selectedProviderFilter = _dynamicControllers['provider']?.text.trim() ?? '';
    bool matchesProviderFilter(RcloneBackendOption opt) {
      if (opt.provider.isEmpty || selectedProviderFilter.isEmpty) return true;
      return opt.provider
          .split(',')
          .map((s) => s.trim())
          .contains(selectedProviderFilter);
    }

    final visibleOpts = info.options
        .where(
          (o) =>
              o.name != 'token' &&
              o.name != 'client_id' &&
              o.name != 'client_secret' &&
              matchesProviderFilter(o),
        )
        .toList(growable: false);

    final basicOpts =
        visibleOpts.where((o) => !o.advanced).toList(growable: false);
    final advancedOpts =
        visibleOpts.where((o) => o.advanced).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...basicOpts.map((o) => _buildDynamicOptionWidget(context, l10n, o)),
        if (advancedOpts.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('dynamic_advanced_options'),
              tilePadding: EdgeInsets.zero,
              title: Text(
                l10n.advancedOptions,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              children: advancedOpts
                  .map((o) => _buildDynamicOptionWidget(context, l10n, o))
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildSetupForm(
    BuildContext context,
    AppLocalizations l10n,
    CloudProviderDescriptor descriptor,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final providerIcon = _selectedProvider == 'local'
        ? AppTheme.getDeviceIcon(context: context)
        : descriptor.icon;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Selected Provider Banner
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: descriptor.color.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: descriptor.color.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: descriptor.color.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          providerIcon,
                          color: descriptor.color,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              descriptor.displayName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              descriptor.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        key: const ValueKey('change_provider_button'),
                        onPressed: () =>
                            setState(() => _isSelectingProvider = true),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(l10n.changeProvider),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Step 1: Account Name
                Row(
                  children: [
                    _buildStepBadge(context, label: '1'),
                    const SizedBox(width: 10),
                    Text(
                      l10n.stepAccountName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: l10n.cloudAccountName,
                    helperText: l10n.cloudAccountNameHint,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.label_outline),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.enterNameError;
                    }
                    if (value.contains(' ') || value.contains(':')) {
                      return l10n.noSpacesOrColons;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),

                // Step 2: OAuth Sign-In OR Credentials / Dynamic Schema
                if (_isOAuth)
                  _buildOAuthStepCard(context, l10n, descriptor)
                else ...[
                  Row(
                    children: [
                      _buildStepBadge(context, label: '2'),
                      const SizedBox(width: 10),
                      Text(
                        l10n.stepConnectionDetails,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_isCuratedNonOAuth)
                    _buildCuratedFields(context, l10n)
                  else
                    _buildDynamicSchemaFields(
                      context,
                      l10n,
                      descriptor.backendInfo,
                    ),
                ],
                const SizedBox(height: 24),

                // Step 3: Explicit Connect Cloud Confirmation
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _tokenController,
                  builder: (context, tokenValue, _) {
                    final missingOAuthToken =
                        _isOAuth && tokenValue.text.trim().isEmpty;
                    final canSubmit = !_isSaving && !missingOAuthToken;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (missingOAuthToken)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              l10n.oauthCompleteStepHint,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton(
                            key: const ValueKey('connect_cloud_button'),
                            onPressed: canSubmit
                                ? () => _saveRemote(descriptor.backendInfo)
                                : null,
                            child: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(l10n.connectCloud),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dynamicBackends = ref.watch(supportedBackendsProvider).value ?? const [];
    final catalog = CloudProviderCatalog.buildCatalog(dynamicBackends);
    final selectedInfo = dynamicBackends
        .cast<RcloneBackendInfo?>()
        .firstWhere(
          (b) => b != null && b.name.toLowerCase() == _selectedProvider,
          orElse: () => null,
        );
    final descriptor = CloudProviderCatalog.resolve(
      _selectedProvider,
      backendInfo: selectedInfo,
    );

    final showBackToPicker =
        !_isSelectingProvider && widget.initialProvider == null;

    return Scaffold(
      appBar: AppBar(
        leading: showBackToPicker
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: l10n.changeProvider,
                onPressed: () => setState(() => _isSelectingProvider = true),
              )
            : IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
        title: Row(
          children: [
            if (!_isSelectingProvider) ...[
              Icon(
                AppTheme.getProviderIcon(_selectedProvider, context: context),
                color: AppTheme.getProviderColor(_selectedProvider),
                size: 24,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                l10n.connectNewCloud,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: showBackToPicker
            ? [
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: l10n.close,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ]
            : null,
      ),
      body: SafeArea(
        top: false,
        child: _isSelectingProvider
            ? _buildProviderPicker(context, l10n, catalog)
            : _buildSetupForm(context, l10n, descriptor),
      ),
    );
  }
}
