// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class HermesGatewayProfile {
  final String id;
  final String name;
  final String localUrl;
  final String remoteUrl;
  final String activeUrl;
  final String endpointMode;
  final List<String> botIds;
  final bool isDefault;

  const HermesGatewayProfile({
    required this.id,
    required this.name,
    this.localUrl = '',
    this.remoteUrl = '',
    this.activeUrl = '',
    this.endpointMode = HermesGatewayEndpointPool.modeAuto,
    this.botIds = const [],
    this.isDefault = false,
  });

  String get displayName => name.trim().isNotEmpty
      ? name.trim()
      : (effectiveBaseUrl.isNotEmpty ? effectiveBaseUrl : id);

  String get effectiveBaseUrl {
    final l = localUrl.trim();
    final r = remoteUrl.trim();
    final a = activeUrl.trim();
    switch (endpointMode) {
      case HermesGatewayEndpointPool.modeLocal:
        return l.isNotEmpty ? l : a;
      case HermesGatewayEndpointPool.modeRemote:
        return r.isNotEmpty ? r : a;
      case HermesGatewayEndpointPool.modeAuto:
      default:
        if (a.isNotEmpty && (a == l || a == r)) return a;
        if (l.isNotEmpty) return l;
        if (r.isNotEmpty) return r;
        return a;
    }
  }

  bool get isConfigured => HermesApiClient.parseBaseUrl(effectiveBaseUrl) != null;

  String? alternateUrlFor(String currentUrl) {
    if (endpointMode != HermesGatewayEndpointPool.modeAuto) return null;
    final l = localUrl.trim();
    final r = remoteUrl.trim();
    if (l.isEmpty || r.isEmpty || l == r) return null;
    return currentUrl.trim() == l ? r : l;
  }

  List<String> get fallbackKeyUrls => [
    if (activeUrl.trim().isNotEmpty) activeUrl.trim(),
    if (localUrl.trim().isNotEmpty) localUrl.trim(),
    if (remoteUrl.trim().isNotEmpty) remoteUrl.trim(),
  ];

  bool matchesBot(String? botUserId) {
    if (botUserId == null || botUserId.trim().isEmpty) return false;
    final lower = botUserId.trim().toLowerCase();
    return botIds.any((id) => id.toLowerCase() == lower);
  }

  HermesGatewayProfile copyWith({
    String? name,
    String? localUrl,
    String? remoteUrl,
    String? activeUrl,
    String? endpointMode,
    List<String>? botIds,
    bool? isDefault,
  }) {
    return HermesGatewayProfile(
      id: id,
      name: name ?? this.name,
      localUrl: localUrl ?? this.localUrl,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      activeUrl: activeUrl ?? this.activeUrl,
      endpointMode: endpointMode ?? this.endpointMode,
      botIds: botIds ?? this.botIds,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'local_url': localUrl,
    'remote_url': remoteUrl,
    'active_url': activeUrl,
    'endpoint_mode': endpointMode,
    'bot_ids': botIds,
    'is_default': isDefault,
  };

  static HermesGatewayProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final rawBots = raw['bot_ids'];
    final bots = <String>[];
    if (rawBots is List) {
      for (final item in rawBots) {
        final s = item?.toString().trim().toLowerCase() ?? '';
        if (s.startsWith('@') && s.contains(':') && !bots.contains(s)) {
          bots.add(s);
        }
      }
    }
    final modeRaw = raw['endpoint_mode']?.toString().trim().toLowerCase() ?? '';
    final mode = (modeRaw == HermesGatewayEndpointPool.modeLocal ||
            modeRaw == HermesGatewayEndpointPool.modeRemote)
        ? modeRaw
        : HermesGatewayEndpointPool.modeAuto;
    return HermesGatewayProfile(
      id: id,
      name: raw['name']?.toString().trim() ?? '',
      localUrl: raw['local_url']?.toString().trim() ?? '',
      remoteUrl: raw['remote_url']?.toString().trim() ?? '',
      activeUrl: raw['active_url']?.toString().trim() ?? '',
      endpointMode: mode,
      botIds: List.unmodifiable(bots),
      isDefault: raw['is_default'] == true,
    );
  }
}

class HermesGatewayProfileStore {
  static const legacyDefaultId = 'default';
  static final Map<String, DateTime> _lastFailoverByProfile = {};

  static List<HermesGatewayProfile> loadProfiles() {
    final raw = AppSettings.hermesGatewayProfiles.value.trim();
    if (raw.isNotEmpty && raw != '[]') {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final items = decoded
              .map(HermesGatewayProfile.fromJson)
              .whereType<HermesGatewayProfile>()
              .toList();
          if (items.isNotEmpty) {
            if (!items.any((p) => p.isDefault)) {
              items[0] = items[0].copyWith(isDefault: true);
            }
            return items;
          }
        }
      } catch (_) {}
    }

    // Transparently synthesize a default profile from legacy single-gateway
    // settings so existing users keep working seamlessly.
    final local = HermesGatewayEndpointPool.localUrl;
    final remote = HermesGatewayEndpointPool.remoteUrl;
    final active = HermesGatewayEndpointPool.effectiveBaseUrl;
    if (local.isEmpty && remote.isEmpty && active.isEmpty) {
      return const [];
    }
    return [
      HermesGatewayProfile(
        id: legacyDefaultId,
        name: _inferProfileName(active),
        localUrl: local,
        remoteUrl: remote,
        activeUrl: active,
        endpointMode: HermesGatewayEndpointPool.mode,
        isDefault: true,
      ),
    ];
  }

  static String _inferProfileName(String url) {
    final m = RegExp(r'/p/([^/?#]+)').firstMatch(url);
    if (m != null && m[1]!.isNotEmpty) return m[1]!;
    return 'Default';
  }

  static bool get hasAnyConfigured =>
      loadProfiles().any((p) => p.isConfigured);

  static Map<String, String> loadRoomBindings() {
    try {
      final decoded = jsonDecode(AppSettings.hermesRoomProfileBindings.value);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key is String &&
                entry.value is String &&
                (entry.value as String).trim().isNotEmpty)
              entry.key as String: (entry.value as String).trim(),
        };
      }
    } catch (_) {}
    return {};
  }

  static String? roomBindingFor(String roomId) => loadRoomBindings()[roomId];

  static Future<void> setRoomBinding(String roomId, String? profileId) async {
    final bindings = loadRoomBindings();
    if (profileId == null || profileId.trim().isEmpty) {
      bindings.remove(roomId);
    } else {
      bindings[roomId] = profileId.trim();
    }
    await AppSettings.hermesRoomProfileBindings.setItem(jsonEncode(bindings));
    hermesGatewayRevision.value++;
    hermesConfigRevision.value++;
  }

  /// Resolves which Hermes Gateway profile should be used for a Matrix room:
  /// 1. Explicit per-room override (`hermesRoomProfileBindings[roomId]`)
  /// 2. Profile whose `botIds` contains the room's Hermes bot MXID
  /// 3. The default profile (or first configured profile)
  static HermesGatewayProfile? resolveForRoom({
    required String roomId,
    String? botUserId,
  }) {
    final profiles = loadProfiles().where((p) => p.isConfigured).toList();
    if (profiles.isEmpty) return null;

    final boundId = roomBindingFor(roomId);
    if (boundId != null) {
      for (final p in profiles) {
        if (p.id == boundId) return p;
      }
    }
    if (botUserId != null && botUserId.trim().isNotEmpty) {
      for (final p in profiles) {
        if (p.matchesBot(botUserId)) return p;
      }
    }
    for (final p in profiles) {
      if (p.isDefault) return p;
    }
    return profiles.first;
  }

  static HermesGatewayProfile? findById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in loadProfiles()) {
      if (p.id == id) return p;
    }
    return null;
  }

  static Future<void> saveProfiles(List<HermesGatewayProfile> profiles) async {
    final normalized = List<HermesGatewayProfile>.from(profiles);
    if (normalized.isNotEmpty && !normalized.any((p) => p.isDefault)) {
      normalized[0] = normalized[0].copyWith(isDefault: true);
    }
    await AppSettings.hermesGatewayProfiles.setItem(
      jsonEncode(normalized.map((p) => p.toJson()).toList()),
    );
    // Keep legacy single-gateway keys synced with the default profile.
    final def = normalized.where((p) => p.isDefault).firstOrNull;
    await AppSettings.hermesApiLocalUrl.setItem(def?.localUrl ?? '');
    await AppSettings.hermesApiRemoteUrl.setItem(def?.remoteUrl ?? '');
    await AppSettings.hermesApiEndpointMode.setItem(
      def?.endpointMode ?? HermesGatewayEndpointPool.modeAuto,
    );
    await AppSettings.hermesApiBaseUrl.setItem(def?.effectiveBaseUrl ?? '');
    hermesGatewayModelCatalogs.clear();
    hermesGatewayModelCatalog.value = null;
    hermesGatewayRevision.value++;
    hermesConfigRevision.value++;
  }

  static Future<void> upsertProfile(
    HermesGatewayProfile profile, {
    required String apiKey,
  }) async {
    final profiles = loadProfiles();
    final idx = profiles.indexWhere((p) => p.id == profile.id);
    final shouldBeDefault = profile.isDefault || profiles.isEmpty;
    final nextProfile = profile.copyWith(isDefault: shouldBeDefault);

    final updated = [
      for (final p in profiles)
        shouldBeDefault ? p.copyWith(isDefault: false) : p,
    ];
    if (idx >= 0) {
      updated[idx] = nextProfile;
    } else {
      updated.add(nextProfile);
    }

    await HermesApiCredentials.instance.writeForProfile(profile.id, apiKey);
    for (final url in {profile.localUrl.trim(), profile.remoteUrl.trim()}) {
      if (url.isNotEmpty) {
        await HermesApiCredentials.instance.write(url, apiKey);
      }
    }
    await saveProfiles(updated);
  }

  static Future<void> deleteProfile(String profileId) async {
    final profiles = loadProfiles()..removeWhere((p) => p.id == profileId);
    await HermesApiCredentials.instance.deleteForProfile(profileId);
    final bindings = loadRoomBindings()
      ..removeWhere((_, value) => value == profileId);
    await AppSettings.hermesRoomProfileBindings.setItem(jsonEncode(bindings));
    await saveProfiles(profiles);
  }

  static Future<void> setDefaultProfile(String profileId) async {
    final profiles = loadProfiles();
    final updated = [
      for (final p in profiles) p.copyWith(isDefault: p.id == profileId),
    ];
    await saveProfiles(updated);
  }

  static Future<HermesApiClient?> createClient(
    HermesGatewayProfile? profile,
  ) async {
    if (profile == null) return HermesApiClient.fromSettings();
    final baseUrl = profile.effectiveBaseUrl;
    final uri = HermesApiClient.parseBaseUrl(baseUrl);
    if (uri == null) return null;
    final key = await HermesApiCredentials.instance.readForProfile(
      profile.id,
      profile.fallbackKeyUrls,
    );
    return HermesApiClient(baseUri: uri, apiKey: key);
  }

  static Future<String?> tryFailoverProfile(
    String profileId,
    String failedUrl,
  ) async {
    final profile = findById(profileId);
    if (profile == null) {
      return HermesGatewayEndpointPool.tryFailover(failedUrl);
    }
    final alt = profile.alternateUrlFor(failedUrl);
    if (alt == null) return null;
    final now = DateTime.now();
    final last = _lastFailoverByProfile[profileId];
    if (last != null && now.difference(last) < const Duration(seconds: 10)) {
      return null;
    }
    _lastFailoverByProfile[profileId] = now;
    final key = await HermesApiCredentials.instance.readForProfile(
      profile.id,
      profile.fallbackKeyUrls,
    );
    final probe = await HermesGatewayEndpointPool.probeEndpoint(
      alt,
      apiKey: key,
    );
    if (!probe.ok) return null;

    final profiles = loadProfiles();
    final updated = [
      for (final p in profiles)
        p.id == profileId ? p.copyWith(activeUrl: alt) : p,
    ];
    await saveProfiles(updated);
    return alt;
  }
}

class HermesGatewayProfilesPage extends StatefulWidget {
  const HermesGatewayProfilesPage({super.key});

  @override
  State<HermesGatewayProfilesPage> createState() =>
      _HermesGatewayProfilesPageState();
}

class _HermesGatewayProfilesPageState extends State<HermesGatewayProfilesPage> {
  Future<void> _editProfile([HermesGatewayProfile? existing]) async {
    final saved = await showHermesGatewayProfileEditorDialog(
      context,
      existing: existing,
    );
    if (saved && mounted) setState(() {});
  }

  Future<void> _deleteProfile(HermesGatewayProfile profile) async {
    await HermesGatewayProfileStore.deleteProfile(profile.id);
    if (mounted) setState(() {});
  }

  Future<void> _setDefault(HermesGatewayProfile profile) async {
    await HermesGatewayProfileStore.setDefaultProfile(profile.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final profiles = HermesGatewayProfileStore.loadProfiles();

    return GrokPage(
      title: l10n.hermesProfilesTitle,
      actions: [
        GrokHeaderAction(
          tooltip: l10n.hermesProfileAdd,
          onTap: _editProfile,
          icon: Icons.add_rounded,
        ),
      ],
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: profiles.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.hermesProfileEmpty,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                        onPressed: _editProfile,
                        icon: const Icon(Icons.add_rounded),
                        label: Text(l10n.hermesProfileAdd),
                      ),
                    ],
                  ),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                itemCount: profiles.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final p = profiles[index];
                  final modeLabel = switch (p.endpointMode) {
                    HermesGatewayEndpointPool.modeLocal =>
                      l10n.hermesApiModeLocal,
                    HermesGatewayEndpointPool.modeRemote =>
                      l10n.hermesApiModeRemote,
                    _ => l10n.hermesApiModeAuto,
                  };
                  return Material(
                    color: GrokStyle.isActive
                        ? theme.grokCardColor
                        : theme.colorScheme.surfaceContainerHighest.withAlpha(
                            85,
                          ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: theme.dividerColor.withAlpha(65),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              p.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (p.isDefault) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                l10n.hermesProfileDefaultBadge,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$modeLabel · ${p.effectiveBaseUrl}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'RobotoMono',
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (p.botIds.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                p.botIds.join(', '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) {
                          if (action == 'edit') _editProfile(p);
                          if (action == 'default') _setDefault(p);
                          if (action == 'delete') _deleteProfile(p);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text(l10n.hermesProfileEdit),
                          ),
                          if (!p.isDefault)
                            PopupMenuItem(
                              value: 'default',
                              child: Text(l10n.hermesProfileSetDefault),
                            ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(l10n.delete),
                          ),
                        ],
                      ),
                      onTap: () => _editProfile(p),
                    ),
                  );
                },
              ),
          ),
        ),
      ),
    );
  }
}

Future<bool> showHermesGatewayProfileEditorDialog(
  BuildContext context, {
  HermesGatewayProfile? existing,
}) async {
  final l10n = L10n.of(context);
  final initialKey = existing == null
      ? ''
      : (await HermesApiCredentials.instance.readForProfile(
              existing.id,
              existing.fallbackKeyUrls,
            ) ??
            '');
  if (!context.mounted) return false;

  final nameController = TextEditingController(text: existing?.name ?? '');
  final localController = TextEditingController(text: existing?.localUrl ?? '');
  final remoteController = TextEditingController(
    text: existing?.remoteUrl ?? '',
  );
  final botIdsController = TextEditingController(
    text: existing?.botIds.join(', ') ?? '',
  );
  final keyController = TextEditingController(text: initialKey);
  var selectedMode = existing?.endpointMode ?? HermesGatewayEndpointPool.modeAuto;
  var isDefault = existing?.isDefault ?? false;
  var testing = false;
  var obscureKey = true;
  String? localStatus;
  bool? localOk;
  String? remoteStatus;
  bool? remoteOk;

  final saved = await showAdaptiveDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) {
        final theme = Theme.of(context);

        Future<void> testConnections() async {
          final lUrl = localController.text.trim();
          final rUrl = remoteController.text.trim();
          final key = keyController.text.trim();
          setState(() {
            testing = true;
            localStatus = null;
            localOk = null;
            remoteStatus = null;
            remoteOk = null;
          });
          await Future.wait([
            if (lUrl.isNotEmpty)
              HermesGatewayEndpointPool.probeEndpoint(lUrl, apiKey: key).then((
                res,
              ) {
                if (!context.mounted) return;
                setState(() {
                  localOk = res.ok;
                  localStatus = res.ok
                      ? l10n.hermesApiProbeReachable(res.latencyMs)
                      : '${l10n.hermesApiProbeFailed}: ${res.detail ?? ''}';
                });
              }),
            if (rUrl.isNotEmpty)
              HermesGatewayEndpointPool.probeEndpoint(rUrl, apiKey: key).then((
                res,
              ) {
                if (!context.mounted) return;
                setState(() {
                  remoteOk = res.ok;
                  remoteStatus = res.ok
                      ? l10n.hermesApiProbeReachable(res.latencyMs)
                      : '${l10n.hermesApiProbeFailed}: ${res.detail ?? ''}';
                });
              }),
          ]);
          if (context.mounted) setState(() => testing = false);
        }

        return AlertDialog(
          title: Text(
            existing == null ? l10n.hermesProfileAdd : l10n.hermesProfileEdit,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: l10n.hermesProfileNameLabel,
                    hintText: l10n.hermesProfileNameHint,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.hermesApiEndpointModeLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in [
                      (
                        HermesGatewayEndpointPool.modeAuto,
                        l10n.hermesApiModeAuto,
                      ),
                      (
                        HermesGatewayEndpointPool.modeLocal,
                        l10n.hermesApiModeLocal,
                      ),
                      (
                        HermesGatewayEndpointPool.modeRemote,
                        l10n.hermesApiModeRemote,
                      ),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2),
                        selected: selectedMode == entry.$1,
                        onSelected: (_) =>
                            setState(() => selectedMode = entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: localController,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: l10n.hermesApiLocalUrlLabel,
                    hintText: l10n.hermesApiLocalUrlHint,
                  ),
                ),
                if (localStatus != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    localStatus!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: localOk == true
                          ? Colors.green
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: remoteController,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: l10n.hermesApiRemoteUrlLabel,
                    hintText: l10n.hermesApiRemoteUrlHint,
                  ),
                ),
                if (remoteStatus != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    remoteStatus!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: remoteOk == true
                          ? Colors.green
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: keyController,
                  obscureText: obscureKey,
                  decoration: InputDecoration(
                    labelText: l10n.hermesApiKeyLabel,
                    hintText: l10n.hermesApiKeyHint,
                    helperText: kIsWeb ? l10n.cpaManagementKeyWebWarning : null,
                    helperMaxLines: 2,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => obscureKey = !obscureKey),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: botIdsController,
                  decoration: InputDecoration(
                    labelText: l10n.hermesProfileBotIdsLabel,
                    hintText: l10n.hermesProfileBotIdsHint,
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: isDefault,
                  title: Text(l10n.hermesProfileSetDefault),
                  onChanged: (v) => setState(() => isDefault = v ?? false),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: testing ? null : testConnections,
                  icon: testing
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_outlined, size: 16),
                  label: Text(l10n.hermesApiTestConnection),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () async {
                final lUrl = localController.text.trim();
                final rUrl = remoteController.text.trim();
                final nextActive = switch (selectedMode) {
                  HermesGatewayEndpointPool.modeLocal => lUrl,
                  HermesGatewayEndpointPool.modeRemote => rUrl,
                  _ => lUrl.isNotEmpty ? lUrl : rUrl,
                };
                final bots = HermesBotHelper.parseConfiguredBotIds(
                  botIdsController.text,
                ).toList();
                final id =
                    existing?.id ??
                    'p_${DateTime.now().millisecondsSinceEpoch}';
                final profile = HermesGatewayProfile(
                  id: id,
                  name: nameController.text.trim(),
                  localUrl: lUrl,
                  remoteUrl: rUrl,
                  activeUrl: nextActive,
                  endpointMode: selectedMode,
                  botIds: bots,
                  isDefault: isDefault,
                );
                await HermesGatewayProfileStore.upsertProfile(
                  profile,
                  apiKey: keyController.text,
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(true);
                }
              },
              child: Text(l10n.save),
            ),
          ],
        );
      },
    ),
  );

  nameController.dispose();
  localController.dispose();
  remoteController.dispose();
  botIdsController.dispose();
  keyController.dispose();
  return saved == true;
}
