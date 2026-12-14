import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/settings_models.dart';
import '../../providers/settings_provider.dart';
import '../widgets/unify_cloud_logo.dart';
import 'settings/settings_section.dart';
import 'settings/settings_shared_widgets.dart' as shared;
import 'settings/settings_sub_screen.dart';

export 'settings/settings_section.dart' show SettingsSection;

/// Comprehensive adaptive settings screen for UnifyCloud.
///
/// - Wide / desktop (`>= 800px`): two-pane master-detail layout with live search
///   and category sidebar on the left and the active section on the right.
/// - Narrow / mobile (`< 800px`): category hub with live search pushing
///   dedicated [SettingsSubScreen] pages.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.initialSection,
  });

  /// Optional initial category to highlight in wide master-detail mode.
  final SettingsSection? initialSection;

  static const double wideBreakpoint = 800.0;

  static const String gitlabRepoUrl = shared.settingsGitlabRepoUrl;
  static const String wikiUrl = shared.settingsWikiUrl;
  static const String websiteUrl = shared.settingsWebsiteUrl;
  static const String liberapayUrl = shared.settingsLiberapayUrl;
  static const String kofiUrl = shared.settingsKofiUrl;
  static const String supportEmail = shared.settingsSupportEmail;

  /// Returns a human-friendly display label for any supported language code or 'system'.
  static String getLanguageDisplayName(String code, AppLocalizations l10n) =>
      shared.getLanguageDisplayName(code, l10n);

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  late SettingsSection _selectedSection;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _selectedSection = widget.initialSection ?? SettingsSection.appearance;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openSection(
    BuildContext context,
    SettingsSection section, {
    required bool isWide,
    bool clearSearch = false,
  }) {
    setState(() {
      _selectedSection = section;
      if (clearSearch) {
        _searchController.clear();
        _searchQuery = '';
      }
    });

    if (!isWide) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SettingsSubScreen(section: section),
        ),
      );
    }
  }

  Future<void> _confirmResetDefaults(
    BuildContext context,
    SettingsNotifier settingsNotifier,
    AppLocalizations l10n,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.resetDialogTitle),
        content: Text(l10n.resetDialogContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.reset),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await settingsNotifier.resetToDefaults();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.resetSuccessSnackbar)),
        );
      }
    }
  }

  Widget _buildSearchField(BuildContext context, AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      key: const ValueKey('settings_search_field'),
      controller: _searchController,
      onChanged: (value) => setState(() => _searchQuery = value),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: l10n.settingsSearchHint,
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                key: const ValueKey('settings_search_clear_button'),
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              )
            : null,
        isDense: true,
        filled: true,
        fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
    );
  }

  Widget _buildCategoryLeadingIcon(
    SettingsCategoryMeta meta,
    ColorScheme cs, {
    required bool isSelected,
  }) {
    if (meta.useLogo) {
      return const SizedBox(
        width: 36,
        height: 36,
        child: Center(child: UnifyCloudLogo(size: 28)),
      );
    }

    final baseColor = meta.iconColor ?? cs.primary;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: isSelected
            ? baseColor.withValues(alpha: 0.18)
            : baseColor.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(meta.icon, size: 20, color: baseColor),
    );
  }

  Widget _buildSearchResultsList({
    required BuildContext context,
    required AppLocalizations l10n,
    required List<SettingsSearchEntry> results,
    required bool isWide,
  }) {
    final cs = Theme.of(context).colorScheme;

    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 36,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                l10n.settingsSearchEmpty,
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    if (isWide) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (context, index) {
          final entry = results[index];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey('settings_search_result_${entry.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openSection(
                context,
                entry.section,
                isWide: true,
                clearSearch: true,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(entry.icon, size: 20, color: cs.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.categoryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Column(
            children: [
              for (var i = 0; i < results.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: ValueKey('settings_search_result_${results[i].id}'),
                  leading: Icon(results[i].icon, color: cs.primary),
                  title: Text(results[i].title),
                  subtitle: Text(
                    '${results[i].categoryTitle} • ${results[i].subtitle}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openSection(
                    context,
                    results[i].section,
                    isWide: false,
                    clearSearch: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWideLayout({
    required BuildContext context,
    required double maxWidth,
    required AppSettings settings,
    required AppLocalizations l10n,
    required List<SettingsSection> sections,
    required List<SettingsSearchEntry> searchResults,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final railTheme = theme.navigationRailTheme;
    final activeBg = railTheme.indicatorColor ?? cs.secondaryContainer;
    final activeFg =
        railTheme.selectedIconTheme?.color ?? cs.onSecondaryContainer;
    final sidebarWidth = maxWidth >= 1024 ? 296.0 : 264.0;
    final isSearching = _searchQuery.trim().isNotEmpty;

    return Row(
      children: [
        SizedBox(
          width: sidebarWidth,
          child: Material(
            color: railTheme.backgroundColor ?? cs.surface,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: _buildSearchField(context, l10n),
                ),
                Expanded(
                  child: isSearching
                      ? _buildSearchResultsList(
                          context: context,
                          l10n: l10n,
                          results: searchResults,
                          isWide: true,
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                          itemCount: sections.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 4),
                          itemBuilder: (context, index) {
                            final section = sections[index];
                            final meta = settingsCategoryMeta(
                              section,
                              settings,
                              l10n,
                              cs,
                            );
                            final isSelected = section == _selectedSection;

                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                key: ValueKey(
                                  'settings_category_${section.name}',
                                ),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _openSection(
                                  context,
                                  section,
                                  isWide: true,
                                ),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  curve: Curves.easeOut,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? activeBg
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      _buildCategoryLeadingIcon(
                                        meta,
                                        cs,
                                        isSelected: isSelected,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              meta.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: isSelected
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: isSelected
                                                    ? activeFg
                                                    : cs.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              meta.subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: isSelected
                                                    ? activeFg.withValues(
                                                        alpha: 0.85,
                                                      )
                                                    : cs.onSurfaceVariant,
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
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                key: ValueKey('settings_detail_${_selectedSection.name}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                children: [
                  buildSettingsSectionContent(_selectedSection),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowLayout({
    required BuildContext context,
    required AppSettings settings,
    required AppLocalizations l10n,
    required List<SettingsSection> sections,
    required List<SettingsSearchEntry> searchResults,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isSearching = _searchQuery.trim().isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: _buildSearchField(context, l10n),
        ),
        Expanded(
          child: isSearching
              ? _buildSearchResultsList(
                  context: context,
                  l10n: l10n,
                  results: searchResults,
                  isWide: false,
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < sections.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            Builder(
                              builder: (context) {
                                final section = sections[i];
                                final meta = settingsCategoryMeta(
                                  section,
                                  settings,
                                  l10n,
                                  cs,
                                );
                                return ListTile(
                                  key: ValueKey(
                                    'settings_category_${section.name}',
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 4,
                                  ),
                                  leading: _buildCategoryLeadingIcon(
                                    meta,
                                    cs,
                                    isSelected: false,
                                  ),
                                  title: Text(
                                    meta.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    meta.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _openSection(
                                    context,
                                    section,
                                    isWide: false,
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final sections = availableSettingsSections();
    if (!sections.contains(_selectedSection)) {
      _selectedSection = sections.first;
    }

    final searchResults = _searchQuery.trim().isEmpty
        ? const <SettingsSearchEntry>[]
        : filterSettingsSearchEntries(
            buildSettingsSearchEntries(l10n),
            _searchQuery,
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.restore_outlined),
            tooltip: l10n.resetDefaultsTooltip,
            onPressed: () =>
                _confirmResetDefaults(context, settingsNotifier, l10n),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= SettingsScreen.wideBreakpoint;
          if (isWide) {
            return _buildWideLayout(
              context: context,
              maxWidth: constraints.maxWidth,
              settings: settings,
              l10n: l10n,
              sections: sections,
              searchResults: searchResults,
            );
          }

          return _buildNarrowLayout(
            context: context,
            settings: settings,
            l10n: l10n,
            sections: sections,
            searchResults: searchResults,
          );
        },
      ),
    );
  }
}
