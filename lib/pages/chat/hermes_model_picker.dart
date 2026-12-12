// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/cpa_dashboard/cpa_dashboard_page.dart';
import 'package:fluffychat/utils/cpa_management.dart';
import 'package:fluffychat/utils/custom_scroll_behaviour.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/hermes_model_history.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> toggleFavoriteHermesModel(
  String modelId, {
  String label = '',
}) async {
  final trimmed = modelId.trim();
  if (trimmed.isEmpty) return;
  final current = HermesModelPreset.decodeList(
    AppSettings.hermesFavoriteModels.value,
  );
  final idx = current.indexWhere(
    (m) => m.id.toLowerCase() == trimmed.toLowerCase(),
  );
  if (idx >= 0) {
    current.removeAt(idx);
  } else {
    current.insert(0, HermesModelPreset(id: trimmed, label: label.trim()));
  }
  await AppSettings.hermesFavoriteModels.setItem(
    HermesModelPreset.encodeList(current),
  );
  hermesConfigRevision.value++;
}

/// Opens the full-screen Grok-styled Hermes model picker page so search,
/// provider filtering, favorites, recent history management, Hermes gateway
/// provider catalogs, session models, and CPA models have ample room even when
/// the soft keyboard is open.
Future<void> showHermesModelPickerPage(
  BuildContext context, {
  required ChatController controller,
  required ValueChanged<String> onSelected,
}) async {
  HapticFeedback.selectionClick();
  final chosen = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => HermesModelPickerPage(controller: controller),
    ),
  );
  if (chosen != null && chosen.trim().isNotEmpty) {
    onSelected(chosen.trim());
  }
}

class HermesModelPickerPage extends StatefulWidget {
  final ChatController controller;

  const HermesModelPickerPage({super.key, required this.controller});

  @override
  State<HermesModelPickerPage> createState() => _HermesModelPickerPageState();
}

const _cpaFilterKey = '__cpa__';

class _HermesModelPickerPageState extends State<HermesModelPickerPage> {
  final _searchController = TextEditingController();
  bool _refreshing = false;
  bool _refreshingSession = false;
  CpaManagementError? _cpaError;
  bool _cpaConfigured = false;
  String? _gatewayCatalogError;
  String? _selectedFilter;

  @override
  void initState() {
    super.initState();
    _loadTimelineModels();
    _refreshSources(forceCatalogRefresh: false);
  }

  Future<void> _loadTimelineModels() async {
    try {
      await widget.controller.loadTimelineFuture;
    } catch (_) {
      // The chat already reports timeline failures.
    }
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshSources({bool forceCatalogRefresh = false}) async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _cpaError = null;
      _gatewayCatalogError = null;
    });
    try {
      await Future.wait([
        if (HermesApiClient.isConfigured) _refreshSession(),
        if (HermesApiClient.isConfigured &&
            AppSettings.hermesGatewayModelCatalogEnabled.value)
          _refreshGatewayCatalog(force: forceCatalogRefresh),
        if (AppSettings.hermesCpaModelCatalogEnabled.value) _refreshCpa(),
      ]);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _refreshSession() async {
    setState(() => _refreshingSession = true);
    try {
      await widget.controller.refreshHermesStatus(force: true);
    } finally {
      if (mounted) setState(() => _refreshingSession = false);
    }
  }

  Future<void> _refreshGatewayCatalog({required bool force}) async {
    final profile = widget.controller.hermesGatewayProfile;
    try {
      await refreshHermesGatewayModels(
        forceRefresh: force,
        baseUrl: profile?.effectiveBaseUrl,
        profileId: profile?.id,
        fallbackKeyUrls: profile?.fallbackKeyUrls ?? const [],
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _gatewayCatalogError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _refreshCpa() async {
    try {
      final models = await refreshHermesCpaModels();
      if (mounted) setState(() => _cpaConfigured = models != null);
    } on CpaManagementException catch (error) {
      if (mounted) setState(() => _cpaError = error.error);
    }
  }

  Future<void> _openCpaSettings() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const CpaDashboardPage()));
    if (mounted) await _refreshSources(forceCatalogRefresh: false);
  }

  String _describeCpaError(L10n l10n, CpaManagementError error) =>
      switch (error) {
        CpaManagementError.invalidBaseUrl => l10n.cpaInvalidManagementUrl,
        CpaManagementError.unauthorized => l10n.cpaInvalidManagementKey,
        CpaManagementError.notFound => l10n.cpaManagementApiUnavailable,
        CpaManagementError.invalidResponse => l10n.cpaInvalidResponse,
        CpaManagementError.connection => l10n.cpaConnectionError,
        CpaManagementError.secureStorage => l10n.cpaSecureStorageError,
      };

  Future<void> _addCustomFavorite() async {
    final l10n = L10n.of(context);
    final idController = TextEditingController(
      text: _searchController.text.trim(),
    );
    final labelController = TextEditingController();
    final added = await showAdaptiveDialog<HermesModelPreset>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.hermesModelAddCustom),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n.hermesModelIdLabel,
                hintText: 'gpt-5.4 / claude-sonnet-4-6',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: labelController,
              decoration: InputDecoration(
                labelText: l10n.hermesCommandDescription,
                hintText: l10n.hermesCommandDescriptionHint,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () {
              final id = idController.text.trim();
              if (id.isEmpty) return;
              Navigator.of(dialogContext).pop(
                HermesModelPreset(id: id, label: labelController.text.trim()),
              );
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    idController.dispose();
    labelController.dispose();
    if (added == null || !mounted) return;
    final favorites = HermesModelPreset.decodeList(
      AppSettings.hermesFavoriteModels.value,
    );
    favorites.removeWhere((m) => m.id.toLowerCase() == added.id.toLowerCase());
    favorites.insert(0, added);
    await AppSettings.hermesFavoriteModels.setItem(
      HermesModelPreset.encodeList(favorites),
    );
    hermesConfigRevision.value++;
  }

  Future<void> _pick(String modelId, {String? provider}) async {
    final trimmed = modelId.trim();
    if (trimmed.isEmpty) return;
    final commandArgs = formatHermesModelSwitchArgs(
      trimmed,
      provider: provider,
    );
    if (AppSettings.hermesModelSwitchConfirmEnabled.value) {
      final l10n = L10n.of(context);
      final confirmed = await showAdaptiveDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.hermesModelSwitchConfirmTitle),
          content: Text(l10n.hermesModelSwitchConfirmBody(commandArgs)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.hermesStatusSwitchModel),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(commandArgs);
  }

  static bool _matchesTokens(List<String> tokens, Iterable<String?> fields) {
    if (tokens.isEmpty) return true;
    final normalized = [
      for (final f in fields)
        if (f != null && f.isNotEmpty) f.toLowerCase(),
    ];
    for (final token in tokens) {
      if (!normalized.any((field) => field.contains(token))) {
        return false;
      }
    }
    return true;
  }

  static int _matchScore(
    String modelId,
    String queryLower,
    List<String> tokens,
  ) {
    if (queryLower.isEmpty) return 0;
    final lower = modelId.toLowerCase();
    if (lower == queryLower) return 0;
    if (lower.startsWith(queryLower)) return 1;
    if (lower.contains(queryLower)) return 2;
    if (tokens.isNotEmpty && lower.startsWith(tokens.first)) return 3;
    return 4;
  }

  static List<T> _sortByQuery<T>(
    List<T> items,
    String Function(T) idOf,
    String queryLower,
    List<String> tokens,
  ) {
    if (queryLower.isEmpty || items.length < 2) return items;
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final aId = idOf(a.$2);
      final bId = idOf(b.$2);
      final cmp = _matchScore(
        aId,
        queryLower,
        tokens,
      ).compareTo(_matchScore(bId, queryLower, tokens));
      if (cmp != 0) return cmp;
      final lenCmp = aId.length.compareTo(bId.length);
      if (lenCmp != 0) return lenCmp;
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  Widget _buildCardSliver({
    required int itemCount,
    required Widget Function(BuildContext context, int index) itemBuilder,
  }) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
        itemCount: itemCount,
        itemBuilder: (context, index) => _GroupedCardRow(
          isFirst: index == 0,
          isLast: index == itemCount - 1,
          child: itemBuilder(context, index),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final query = _searchController.text.trim();
    final queryLower = query.toLowerCase();
    final tokens = queryLower.isEmpty
        ? const <String>[]
        : queryLower.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    return GrokPage(
      title: l10n.hermesModelPickerTitle,
      actions: [
        GrokHeaderAction(
          tooltip: l10n.hermesStatusRefresh,
          onTap: _refreshing
              ? null
              : () => _refreshSources(forceCatalogRefresh: true),
          icon: Icons.refresh_rounded,
        ),
        GrokHeaderAction(
          tooltip: l10n.hermesModelCheckCurrent,
          onTap: () {
            Navigator.of(context).pop();
            widget.controller.sendHermesQuickCommand('/model', immediate: true);
          },
          icon: Icons.info_outline_rounded,
        ),
        GrokHeaderAction(
          tooltip: l10n.hermesModelAddCustom,
          onTap: _addCustomFavorite,
          icon: Icons.add,
        ),
      ],
      body: MaxWidthBody(
        withScrolling: false, // The model list owns vertical scrolling.
        child: ListenableBuilder(
          listenable: Listenable.merge([
            hermesConfigRevision,
            hermesModelHistoryRevision,
            widget.controller.hermesStatusRevision,
            hermesGatewayModelCatalog,
            hermesCpaModels,
          ]),
          builder: (context, _) {
            final apiConfigured = HermesApiClient.isConfigured;
            final sessionError = widget.controller.hermesApiError;
            final conversation = widget.controller.hermesConversation;
            final history = HermesModelHistory.read(conversation);
            final timelineModels = widget.controller
                .hermesModelCommandsFromTimeline();
            final latestRequest = history.latestRequest(timelineModels);
            final lastRequested = latestRequest?.modelId;
            final snapshot = widget.controller.hermesModelSnapshot(
              latestRequest,
            );
            final activeModel = snapshot?.modelId;
            final sessionModels = widget.controller.hermesSessionModels;
            final cpaEnabled = AppSettings.hermesCpaModelCatalogEnabled.value;
            final gatewayCatalogEnabled =
                AppSettings.hermesGatewayModelCatalogEnabled.value;
            final cpaModels = cpaEnabled
                ? hermesCpaModels.value
                : const <HermesModelOption>[];
            final profile = widget.controller.hermesGatewayProfile;
            final rawBaseUrl =
                profile?.effectiveBaseUrl ??
                HermesGatewayEndpointPool.effectiveBaseUrl;
            final cachedCatalog =
                hermesGatewayModelCatalogs[rawBaseUrl] ??
                (hermesGatewayModelCatalog.value?.baseUrl == rawBaseUrl
                    ? hermesGatewayModelCatalog.value
                    : null);
            final catalog =
                apiConfigured && gatewayCatalogEnabled ? cachedCatalog : null;
            final gatewayProviders =
                catalog?.providers ?? const <HermesProviderModels>[];

            final validFilterKeys = <String>{
              for (final p in gatewayProviders) p.slug,
              if (cpaModels.isNotEmpty) _cpaFilterKey,
            };
            final activeFilter =
                _selectedFilter != null &&
                    validFilterKeys.contains(_selectedFilter)
                ? _selectedFilter
                : null;
            final showFilterBar =
                gatewayProviders.isNotEmpty &&
                (gatewayProviders.length > 1 || cpaModels.isNotEmpty);

            final favorites = HermesModelPreset.decodeList(
              AppSettings.hermesFavoriteModels.value,
            );
            final favoriteIds = favorites
                .map((f) => f.id.toLowerCase())
                .toSet();
            final recents = history.recentModels(timelineModels);
            final recentIds = recents.map((r) => r.toLowerCase()).toSet();

            final shownPersonalIds = <String>{...favoriteIds, ...recentIds};
            final filteredFavorites = activeFilter != null
                ? const <HermesModelPreset>[]
                : _sortByQuery(
                    favorites
                        .where(
                          (m) => _matchesTokens(tokens, [m.id, m.label]),
                        )
                        .toList(),
                    (m) => m.id,
                    queryLower,
                    tokens,
                  );
            final filteredRecents = activeFilter != null
                ? const <String>[]
                : _sortByQuery(
                    recents
                        .where((id) => _matchesTokens(tokens, [id]))
                        .toList(),
                    (id) => id,
                    queryLower,
                    tokens,
                  );

            final filteredSessionModels = <HermesModelOption>[];
            if (activeFilter == null) {
              for (final m in sessionModels) {
                final key = m.id.toLowerCase();
                if (shownPersonalIds.contains(key)) continue;
                if (!_matchesTokens(tokens, [
                  m.id,
                  m.ownedBy,
                  m.displayName,
                ])) {
                  continue;
                }
                shownPersonalIds.add(key);
                filteredSessionModels.add(m);
              }
            }
            final sortedSessionModels = _sortByQuery(
              filteredSessionModels,
              (m) => m.id,
              queryLower,
              tokens,
            );

            // Preserve every (provider.slug, modelId) pair in the Hermes
            // gateway catalog so identically named models across providers
            // are never swallowed by global deduplication.
            final filteredProviderGroups =
                <({HermesProviderModels provider, List<String> models})>[];
            if (activeFilter != _cpaFilterKey) {
              for (final provider in gatewayProviders) {
                if (activeFilter != null && activeFilter != provider.slug) {
                  continue;
                }
                final matched = _sortByQuery(
                  provider.models
                      .where(
                        (id) => _matchesTokens(tokens, [
                          id,
                          provider.slug,
                          provider.name,
                        ]),
                      )
                      .toList(),
                  (id) => id,
                  queryLower,
                  tokens,
                );
                if (matched.isNotEmpty) {
                  filteredProviderGroups.add((
                    provider: provider,
                    models: matched,
                  ));
                }
              }
            }

            final filteredCpaModels = <HermesModelOption>[];
            if (activeFilter == null || activeFilter == _cpaFilterKey) {
              final seenCpa = <String>{
                if (activeFilter == null) ...shownPersonalIds,
              };
              for (final m in cpaModels) {
                final key = m.id.toLowerCase();
                if (!seenCpa.add(key)) continue;
                if (!_matchesTokens(tokens, [
                  m.id,
                  m.ownedBy,
                  m.displayName,
                  'cpa',
                ])) {
                  continue;
                }
                filteredCpaModels.add(m);
              }
            }
            final sortedCpaModels = _sortByQuery(
              filteredCpaModels,
              (m) => m.id,
              queryLower,
              tokens,
            );

            return Column(
              children: [
                // Current active model card
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: GrokStyle.isActive
                          ? theme.grokCardColor
                          : theme.colorScheme.surfaceContainerHighest.withAlpha(
                              90,
                            ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.dividerColor.withAlpha(65),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: !apiConfigured
                                ? theme.colorScheme.outline
                                : (widget.controller.hermesHealth?.ok == true
                                      ? Colors.green
                                      : (sessionError != null
                                            ? theme.colorScheme.error
                                            : (widget.controller.hermesHealth !=
                                                      null
                                                  ? Colors.amber
                                                  : theme
                                                        .colorScheme
                                                        .outline))),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                switch (snapshot) {
                                  (reportedByBot: true, modelId: _) =>
                                    l10n.hermesModelReportedByBot,
                                  null when lastRequested != null =>
                                    l10n.hermesModelLastRequested,
                                  _ => l10n.hermesModelConversationRecorded,
                                },
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                activeModel ??
                                    lastRequested ??
                                    (_refreshingSession
                                        ? l10n.loadingPleaseWait
                                        : '—'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontFamily:
                                      activeModel != null ||
                                          lastRequested != null
                                      ? 'RobotoMono'
                                      : null,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (widget
                                      .controller
                                      .hermesMatrixStatus
                                      ?.selectedModel
                                      ?.provider !=
                                  null)
                                Text(
                                  widget
                                      .controller
                                      .hermesMatrixStatus!
                                      .selectedModel!
                                      .provider!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontFamily: 'RobotoMono',
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.hermesStatusConfigureApi,
                          onPressed: () async {
                            await Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const HermesGatewayProfilesPage(),
                              ),
                            );
                            if (mounted) {
                              await _refreshSources(forceCatalogRefresh: false);
                            }
                          },
                          icon: const Icon(Icons.link),
                        ),
                      ],
                    ),
                  ),
                ),
                // Search bar pinned above the scrollable list
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    showFilterBar ? 8 : 10,
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (value) {
                      final trimmed = value.trim();
                      if (trimmed.isNotEmpty) _pick(trimmed);
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: l10n.clear,
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                            ),
                      hintText: l10n.hermesModelSearchHint,
                      filled: true,
                      fillColor: GrokStyle.isActive
                          ? theme.grokCardColor
                          : theme.colorScheme.surfaceContainerHighest.withAlpha(
                              110,
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide(
                          color: theme.dividerColor.withAlpha(65),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide(
                          color: theme.dividerColor.withAlpha(65),
                        ),
                      ),
                    ),
                  ),
                ),
                if (showFilterBar)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: 32,
                      child: ScrollConfiguration(
                        behavior: const HorizontalMouseScrollBehavior(),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                          children: [
                            _ProviderFilterChip(
                              label: l10n.hermesModelFilterAll,
                              selected: activeFilter == null,
                              onTap: () =>
                                  setState(() => _selectedFilter = null),
                            ),
                            for (final provider in gatewayProviders) ...[
                              const SizedBox(width: 6),
                              _ProviderFilterChip(
                                label:
                                    '${provider.displayName} · ${provider.models.length}',
                                selected: activeFilter == provider.slug,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      activeFilter == provider.slug
                                      ? null
                                      : provider.slug,
                                ),
                              ),
                            ],
                            if (cpaModels.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _ProviderFilterChip(
                                label: 'CPA · ${cpaModels.length}',
                                selected: activeFilter == _cpaFilterKey,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      activeFilter == _cpaFilterKey
                                      ? null
                                      : _cpaFilterKey,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      ),
                    ),
                  ),
                if (_refreshing)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  ),
                Expanded(
                  child: CustomScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (query.isNotEmpty)
                        _buildCardSliver(
                          itemCount: 1,
                          itemBuilder: (_, _) => ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 20,
                            ),
                            title: Text(
                              l10n.hermesModelUseInput(query),
                              style: const TextStyle(
                                fontFamily: 'RobotoMono',
                                fontSize: 13,
                              ),
                            ),
                            trailing: IconButton(
                              tooltip: l10n.hermesModelAddCustom,
                              icon: Icon(
                                favoriteIds.contains(queryLower)
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: favoriteIds.contains(queryLower)
                                    ? Colors.amber
                                    : null,
                              ),
                              onPressed: () =>
                                  toggleFavoriteHermesModel(query),
                            ),
                            onTap: () => _pick(query),
                          ),
                        ),
                      if (filteredFavorites.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: _SectionHeader(l10n.hermesModelFavorites),
                        ),
                        _buildCardSliver(
                          itemCount: filteredFavorites.length,
                          itemBuilder: (_, index) {
                            final preset = filteredFavorites[index];
                            return _ModelTile(
                              id: preset.id,
                              subtitle: preset.label.isNotEmpty
                                  ? preset.label
                                  : null,
                              isActive:
                                  activeModel?.toLowerCase() ==
                                  preset.id.toLowerCase(),
                              isFavorite: true,
                              onTap: () => _pick(preset.id),
                              onToggleFavorite: () =>
                                  toggleFavoriteHermesModel(preset.id),
                            );
                          },
                        ),
                      ],
                      if (activeFilter == null &&
                          (query.isEmpty || filteredRecents.isNotEmpty)) ...[
                        SliverToBoxAdapter(
                          child: _SectionHeader(
                            l10n.hermesModelRecent,
                            trailing: TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: recents.isEmpty
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      HermesModelHistory.clear(
                                        conversation,
                                        timelineModels,
                                      );
                                    },
                              child: Text(
                                l10n.hermesModelClearRecent,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                        if (filteredRecents.isEmpty)
                          _buildCardSliver(
                            itemCount: 1,
                            itemBuilder: (_, _) =>
                                ListTile(title: Text(l10n.hermesModelNoRecent)),
                          )
                        else
                          _buildCardSliver(
                            itemCount: filteredRecents.length,
                            itemBuilder: (_, index) {
                              final id = filteredRecents[index];
                              return _ModelTile(
                                id: id,
                                isActive:
                                    activeModel?.toLowerCase() ==
                                    id.toLowerCase(),
                                isFavorite: favoriteIds.contains(
                                  id.toLowerCase(),
                                ),
                                onTap: () => _pick(id),
                                onToggleFavorite: () =>
                                    toggleFavoriteHermesModel(id),
                                onRemove: () {
                                  HapticFeedback.lightImpact();
                                  HermesModelHistory.remove(conversation, id);
                                },
                              );
                            },
                          ),
                      ],
                      if (sortedSessionModels.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: _SectionHeader(l10n.hermesModelFromSessions),
                        ),
                        _buildCardSliver(
                          itemCount: sortedSessionModels.length,
                          itemBuilder: (_, index) {
                            final m = sortedSessionModels[index];
                            return _ModelTile(
                              id: m.id,
                              subtitle: m.displayName ?? m.ownedBy,
                              isActive:
                                  activeModel?.toLowerCase() ==
                                  m.id.toLowerCase(),
                              isFavorite: false,
                              onTap: () => _pick(m.id),
                              onToggleFavorite: () =>
                                  toggleFavoriteHermesModel(m.id),
                            );
                          },
                        ),
                      ],
                      for (final group in filteredProviderGroups) ...[
                        SliverToBoxAdapter(
                          child: _SectionHeader(
                            group.provider.displayName == group.provider.slug
                                ? '${group.provider.slug} (${group.models.length})'
                                : '${group.provider.displayName} · ${group.provider.slug} (${group.models.length})',
                          ),
                        ),
                        _buildCardSliver(
                          itemCount: group.models.length,
                          itemBuilder: (_, index) {
                            final modelId = group.models[index];
                            final cap = group.provider.capabilities[modelId];
                            final isReasoning = cap?.reasoning == true;
                            final isFast = cap?.fast == true;
                            return _ModelTile(
                              id: modelId,
                              subtitle: group.provider.slug,
                              badge: isReasoning
                                  ? l10n.hermesModelReasoning
                                  : (isFast ? 'Fast' : null),
                              isActive:
                                  activeModel?.toLowerCase() ==
                                  modelId.toLowerCase(),
                              isFavorite: favoriteIds.contains(
                                modelId.toLowerCase(),
                              ),
                              onTap: () =>
                                  _pick(modelId, provider: group.provider.slug),
                              onToggleFavorite: () =>
                                  toggleFavoriteHermesModel(
                                    modelId,
                                    label: group.provider.slug,
                                  ),
                            );
                          },
                        ),
                      ],
                      if (!_refreshing &&
                          apiConfigured &&
                          gatewayProviders.isEmpty &&
                          _gatewayCatalogError != null)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: Text(
                              _gatewayCatalogError!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      if (sortedCpaModels.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: _SectionHeader(l10n.hermesModelFromCpa),
                        ),
                        _buildCardSliver(
                          itemCount: sortedCpaModels.length,
                          itemBuilder: (_, index) {
                            final m = sortedCpaModels[index];
                            return _ModelTile(
                              id: m.id,
                              subtitle: m.displayName ?? m.ownedBy,
                              isActive:
                                  activeModel?.toLowerCase() ==
                                  m.id.toLowerCase(),
                              isFavorite: favoriteIds.contains(
                                m.id.toLowerCase(),
                              ),
                              onTap: () => _pick(m.id),
                              onToggleFavorite: () =>
                                  toggleFavoriteHermesModel(m.id),
                            );
                          },
                        ),
                      ],
                      if (!_refreshing &&
                          cpaEnabled &&
                          cpaModels.isEmpty &&
                          activeFilter == null)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: ListTile(
                              title: Text(l10n.hermesModelFromCpa),
                              subtitle: Text(switch (_cpaError) {
                                final error? => _describeCpaError(l10n, error),
                                null when !_cpaConfigured =>
                                  l10n.hermesModelCpaNotConfigured,
                                null => l10n.hermesModelNoRemoteModels,
                              }),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _openCpaSettings,
                            ),
                          ),
                        ),
                      const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProviderFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ProviderFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;
    final bgColor = selected
        ? (isGrok
              ? theme.colorScheme.onSurface
              : theme.colorScheme.primaryContainer)
        : (isGrok
              ? theme.grokCardColor
              : theme.colorScheme.surfaceContainerLow);
    final fgColor = selected
        ? (isGrok
              ? theme.colorScheme.surface
              : theme.colorScheme.onPrimaryContainer)
        : theme.colorScheme.onSurface.withAlpha(215);
    final borderColor = selected ? bgColor : theme.dividerColor.withAlpha(65);

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        height: 30,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Center(
          widthFactor: 1.0,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                height: 1.1,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: fgColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const _SectionHeader(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 18, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _GroupedCardRow extends StatelessWidget {
  final bool isFirst;
  final bool isLast;
  final Widget child;

  const _GroupedCardRow({
    required this.isFirst,
    required this.isLast,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(14) : Radius.zero,
      bottom: isLast ? const Radius.circular(14) : Radius.zero,
    );
    final borderColor = theme.dividerColor.withAlpha(55);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: GrokStyle.isActive
            ? theme.grokCardColor
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: radius,
        border: Border(
          left: BorderSide(color: borderColor),
          right: BorderSide(color: borderColor),
          top: isFirst ? BorderSide(color: borderColor) : BorderSide.none,
          bottom: isLast ? BorderSide(color: borderColor) : BorderSide.none,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFirst)
              Divider(
                height: 1,
                indent: 44,
                color: theme.dividerColor.withAlpha(70),
              ),
            Material(type: MaterialType.transparency, child: child),
          ],
        ),
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  final String id;
  final String? subtitle;
  final String? badge;
  final bool isActive;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onRemove;

  const _ModelTile({
    required this.id,
    this.subtitle,
    this.badge,
    required this.isActive,
    required this.isFavorite,
    required this.onTap,
    required this.onToggleFavorite,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final hasBadge = badge != null && badge!.trim().isNotEmpty;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
      leading: Icon(
        isActive ? Icons.check_circle_rounded : Icons.memory_outlined,
        size: 18,
        color: isActive
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(
        id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'RobotoMono',
          fontSize: 13,
          fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      subtitle: hasSubtitle || hasBadge
          ? Row(
              children: [
                if (hasSubtitle)
                  Flexible(
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (hasSubtitle && hasBadge) const SizedBox(width: 6),
                if (hasBadge)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(24),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            )
          : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
              size: 19,
              color: isFavorite
                  ? Colors.amber
                  : theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: onToggleFavorite,
          ),
          if (onRemove != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: L10n.of(context).delete,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: onRemove,
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}
