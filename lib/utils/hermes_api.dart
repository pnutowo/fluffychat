// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/cpa_management.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/utils/web_credential_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Track gateway settings separately from history and favorite edits.
final hermesGatewayRevision = ValueNotifier<int>(0);

/// Real upstream LLM models fetched from the configured CPA management server
/// (`/v0/management/auth-files/models`).
final ValueNotifier<List<HermesModelOption>> hermesCpaModels =
    ValueNotifier<List<HermesModelOption>>(const []);

/// Cached provider/model catalog fetched from Hermes Gateway
/// (`/api/model/options?include_unconfigured=false`).
final ValueNotifier<HermesModelCatalog?> hermesGatewayModelCatalog =
    ValueNotifier<HermesModelCatalog?>(null);

/// Per-baseUrl cache of provider/model catalogs so multiple Hermes profiles
/// keep their own catalogs independently.
final Map<String, HermesModelCatalog> hermesGatewayModelCatalogs = {};

/// Fetches the Hermes Gateway model catalog. Reuses the in-memory cache for
/// the same [baseUrl] unless [forceRefresh] is true (which also passes
/// `refresh=true` to ask the gateway to rediscover upstream catalogs).
Future<HermesModelCatalog?> refreshHermesGatewayModels({
  bool forceRefresh = false,
  String? baseUrl,
  String? profileId,
  Iterable<String> fallbackKeyUrls = const [],
}) async {
  final rawBaseUrl = (baseUrl ?? HermesGatewayEndpointPool.effectiveBaseUrl)
      .trim();
  final uri = HermesApiClient.parseBaseUrl(rawBaseUrl);
  if (uri == null) {
    hermesGatewayModelCatalog.value = null;
    return null;
  }
  final cached = hermesGatewayModelCatalogs[rawBaseUrl] ??
      (hermesGatewayModelCatalog.value?.baseUrl == rawBaseUrl
          ? hermesGatewayModelCatalog.value
          : null);
  if (!forceRefresh && cached != null) {
    hermesGatewayModelCatalog.value = cached;
    return cached;
  }
  final apiKey = profileId != null && profileId.isNotEmpty
      ? await HermesApiCredentials.instance.readForProfile(
          profileId,
          [rawBaseUrl, ...fallbackKeyUrls],
        )
      : await HermesApiCredentials.instance.read(rawBaseUrl);
  final client = HermesApiClient(baseUri: uri, apiKey: apiKey);
  try {
    final catalog = await client.fetchModelOptions(
      includeUnconfigured: false,
      refresh: forceRefresh,
      cacheBaseUrl: rawBaseUrl,
    );
    hermesGatewayModelCatalogs[rawBaseUrl] = catalog;
    hermesGatewayModelCatalog.value = catalog;
    return catalog;
  } finally {
    client.close();
  }
}

/// Null means that CPA has no management key configured on this device.
Future<List<HermesModelOption>?> refreshHermesCpaModels() async {
  final baseUrl = AppSettings.cpaManagementBaseUrl.value.trim();
  if (!CpaManagementApi.isAllowedBaseUrl(baseUrl)) {
    hermesCpaModels.value = const [];
    throw const CpaManagementException(CpaManagementError.invalidBaseUrl);
  }
  final String? key;
  try {
    key = await CpaManagementCredentials.instance.read(baseUrl);
  } catch (_) {
    hermesCpaModels.value = const [];
    throw const CpaManagementException(CpaManagementError.secureStorage);
  }
  if (key == null || key.trim().isEmpty) {
    hermesCpaModels.value = const [];
    return null;
  }

  final httpClient = http.Client();
  final api = CpaManagementApi(
    baseUrl: baseUrl,
    managementKey: key,
    client: httpClient,
  );
  try {
    final models = await api.fetchAvailableModels();
    final mapped = models
        .map(
          (m) => HermesModelOption(
            id: m.id,
            ownedBy: m.ownedBy,
            displayName: m.displayName,
          ),
        )
        .toList(growable: false);
    hermesCpaModels.value = mapped;
    return mapped;
  } on CpaManagementException {
    hermesCpaModels.value = const [];
    rethrow;
  } finally {
    httpClient.close();
  }
}

class HermesApiCredentials {
  static final instance = HermesApiCredentials._();
  static const _storageKeyPrefix = 'chat.fluffy.hermes_api_key.';

  HermesApiCredentials._();

  static const _storage = secureStorage;

  String? _storageKeyFor(String baseUrl) {
    final uri = HermesApiClient.parseBaseUrl(baseUrl);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    final defaultPort = switch (scheme) {
      'https' => 443,
      'http' => 80,
      _ => null,
    };
    final port = uri.hasPort && uri.port != defaultPort ? ':${uri.port}' : '';
    final origin = '$scheme://${uri.host.toLowerCase()}$port';
    return '$_storageKeyPrefix${base64Url.encode(utf8.encode(origin)).replaceAll('=', '')}';
  }

  Future<String?> read(String baseUrl) async {
    final primary = await _readExact(baseUrl);
    if (primary != null && primary.trim().isNotEmpty) return primary;
    for (final fallbackUrl in HermesGatewayEndpointPool.configuredUrls()) {
      if (fallbackUrl == baseUrl.trim()) continue;
      final alt = await _readExact(fallbackUrl);
      if (alt != null && alt.trim().isNotEmpty) return alt;
    }
    return null;
  }

  Future<String?> _readRawKey(String storageKey) async {
    if (kIsWeb) return readWebCredential(storageKey);
    try {
      return await _storage.read(key: storageKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeRawKey(String storageKey, String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await _deleteRawKey(storageKey);
      return;
    }
    if (kIsWeb) {
      await writeWebCredential(storageKey, trimmed);
      return;
    }
    await _storage.write(key: storageKey, value: trimmed);
  }

  Future<void> _deleteRawKey(String storageKey) async {
    if (kIsWeb) {
      await deleteWebCredential(storageKey);
      return;
    }
    await _storage.delete(key: storageKey);
  }

  String _profileStorageKey(String profileId) =>
      '${_storageKeyPrefix}profile.$profileId';

  /// Reads a profile-scoped API key first so multiple profiles on the same
  /// host/port keep isolated keys, falling back to legacy origin-based keys.
  Future<String?> readForProfile(
    String profileId,
    Iterable<String> fallbackUrls,
  ) async {
    final byProfile = await _readRawKey(_profileStorageKey(profileId));
    if (byProfile != null && byProfile.trim().isNotEmpty) return byProfile;
    for (final url in fallbackUrls) {
      if (url.trim().isEmpty) continue;
      final byOrigin = await _readExact(url);
      if (byOrigin != null && byOrigin.trim().isNotEmpty) return byOrigin;
    }
    return null;
  }

  Future<void> writeForProfile(String profileId, String token) =>
      _writeRawKey(_profileStorageKey(profileId), token);

  Future<void> deleteForProfile(String profileId) =>
      _deleteRawKey(_profileStorageKey(profileId));

  Future<String?> _readExact(String baseUrl) async {
    final key = _storageKeyFor(baseUrl);
    if (key == null) return null;
    return _readRawKey(key);
  }

  Future<void> write(String baseUrl, String token) async {
    final key = _storageKeyFor(baseUrl);
    if (key == null) return;
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await delete(baseUrl);
      return;
    }
    if (kIsWeb) {
      await writeWebCredential(key, trimmed);
      return;
    }
    await _storage.write(key: key, value: trimmed);
  }

  Future<void> delete(String baseUrl) async {
    final key = _storageKeyFor(baseUrl);
    if (key == null) return;
    if (kIsWeb) {
      await deleteWebCredential(key);
      return;
    }
    await _storage.delete(key: key);
  }
}

class HermesHealthInfo {
  final bool ok;
  final String status;
  final int? activeRuns;
  final int? activeSessions;
  final String? version;

  const HermesHealthInfo({
    required this.ok,
    required this.status,
    this.activeRuns,
    this.activeSessions,
    this.version,
  });
}

class HermesModelOption {
  final String id;
  final String? ownedBy;
  final String? displayName;

  const HermesModelOption({required this.id, this.ownedBy, this.displayName});
}

class HermesModelCapability {
  final bool fast;
  final bool reasoning;

  const HermesModelCapability({this.fast = false, this.reasoning = false});
}

class HermesProviderModels {
  /// Canonical provider slug (e.g. `custom:newapi`, `nous`). Always use this
  /// for `--provider <slug>` commands; never use `aliases`.
  final String slug;
  final String name;
  final bool isCurrent;
  final bool isUserDefined;
  final bool authenticated;
  final String? source;
  final List<String> models;
  final int totalModels;
  final Map<String, HermesModelCapability> capabilities;
  final List<String> featuredModels;

  const HermesProviderModels({
    required this.slug,
    required this.name,
    this.isCurrent = false,
    this.isUserDefined = false,
    this.authenticated = false,
    this.source,
    required this.models,
    this.totalModels = 0,
    this.capabilities = const {},
    this.featuredModels = const [],
  });

  String get displayName => name.trim().isNotEmpty ? name.trim() : slug;
}

class HermesModelCatalog {
  final String baseUrl;

  /// Profile-configured default model/provider, NOT the active model of any
  /// specific Matrix room.
  final String? defaultModel;
  final String? defaultProvider;
  final List<HermesProviderModels> providers;
  final DateTime fetchedAt;

  const HermesModelCatalog({
    required this.baseUrl,
    this.defaultModel,
    this.defaultProvider,
    required this.providers,
    required this.fetchedAt,
  });

  int get totalModels =>
      providers.fold(0, (sum, provider) => sum + provider.models.length);
}

typedef HermesRoomSession = ({
  HermesSessionStats? stats,
  List<HermesModelOption> models,
});

class HermesSessionStats {
  final String sessionId;
  final String? platform;
  final String? title;
  final String? model;
  final String? provider;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final int? contextTokens;
  final int? contextLimit;
  final double? contextPercent;
  final bool contextEstimated;
  final double? costUsd;
  final int? messageCount;
  final DateTime? updatedAt;

  const HermesSessionStats({
    required this.sessionId,
    this.platform,
    this.title,
    this.model,
    this.provider,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.contextTokens,
    this.contextLimit,
    this.contextPercent,
    this.contextEstimated = false,
    this.costUsd,
    this.messageCount,
    this.updatedAt,
  });

  int get totalTokens => inputTokens + outputTokens;

  double? get effectiveContextPercent {
    if (contextPercent != null) return contextPercent!.clamp(0, 100);
    final limit = contextLimit;
    final used = contextTokens;
    if (limit != null && limit > 0 && used != null && used >= 0) {
      return ((used / limit) * 100).clamp(0, 100);
    }
    return null;
  }

  /// Compact summary of the active session context for the chat quick bar
  /// (never falls back to cumulative billing tokens).
  String? get contextSummary {
    final prefix = contextEstimated ? '~' : '';
    if (contextTokens != null && contextLimit != null && contextLimit! > 0) {
      return '$prefix${formatCompactTokens(contextTokens!)}/${formatCompactTokens(contextLimit!)}';
    }
    final pct = effectiveContextPercent;
    if (pct != null) {
      return 'ctx ${pct.round()}%';
    }
    if (contextTokens != null) {
      return '${prefix}ctx ${formatCompactTokens(contextTokens!)}';
    }
    if (messageCount != null && messageCount! > 0) {
      return '$messageCount msgs';
    }
    return null;
  }

  String get shortModelName => shortHermesModelName(model ?? '');
}

String shortHermesModelName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final colon = trimmed.lastIndexOf(':');
  final afterColon = colon >= 0 && colon + 1 < trimmed.length
      ? trimmed.substring(colon + 1)
      : trimmed;
  final slash = afterColon.lastIndexOf('/');
  return slash >= 0 && slash + 1 < afterColon.length
      ? afterColon.substring(slash + 1)
      : afterColon;
}

class HermesApiClient {
  final Uri baseUri;
  final String? apiKey;
  final http.Client _http;
  final bool _ownsClient;

  HermesApiClient({required this.baseUri, this.apiKey, http.Client? httpClient})
    : _http = httpClient ?? http.Client(),
      _ownsClient = httpClient == null;

  void close() {
    if (_ownsClient) _http.close();
  }

  static Uri? parseBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final normalized =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? trimmed
        : 'http://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  static bool get isConfigured =>
      parseBaseUrl(HermesGatewayEndpointPool.effectiveBaseUrl) != null;

  static Future<HermesApiClient?> fromSettings() async {
    final raw = HermesGatewayEndpointPool.effectiveBaseUrl;
    final uri = parseBaseUrl(raw);
    if (uri == null) return null;
    final key = await HermesApiCredentials.instance.read(raw);
    return HermesApiClient(baseUri: uri, apiKey: key);
  }

  static Uri resolveEndpoint(
    Uri baseUri,
    String path, [
    Map<String, String>? query,
  ]) {
    var basePath = baseUri.path.endsWith('/')
        ? baseUri.path.substring(0, baseUri.path.length - 1)
        : baseUri.path;
    final suffix = path.startsWith('/') ? path : '/$path';
    if ((suffix.startsWith('/api/') || suffix.startsWith('/v1/')) &&
        basePath.endsWith('/v1')) {
      basePath = basePath.substring(0, basePath.length - 3);
    }
    return baseUri.replace(
      path: '$basePath$suffix',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Uri _endpoint(String path, [Map<String, String>? query]) =>
      resolveEndpoint(baseUri, path, query);

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (apiKey != null && apiKey!.trim().isNotEmpty)
      'Authorization': 'Bearer ${apiKey!.trim()}',
  };

  Future<http.Response> _get(String path, [Map<String, String>? query]) {
    return _http
        .get(_endpoint(path, query), headers: _headers)
        .timeout(const Duration(seconds: 8));
  }

  Future<HermesHealthInfo> fetchHealth() async {
    var res = await _get('/health/detailed');
    if (res.statusCode == 404) {
      res = await _get('/health');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw Exception('HTTP ${res.statusCode} (Unauthorized)');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic>) {
      final status = decoded['status']?.toString() ?? 'ok';
      final api = decoded['api_server'] is Map
          ? decoded['api_server'] as Map
          : const {};
      final activeRuns =
          _asInt(decoded['active_runs']) ??
          _asInt(api['active_runs']) ??
          _asInt(decoded['active_agents']) ??
          _asInt(decoded['running_agents']) ??
          _asInt(decoded['active_tasks']);
      final activeSessions =
          _asInt(decoded['active_sessions']) ??
          _asInt(decoded['session_count']);
      return HermesHealthInfo(
        ok: status.toLowerCase() == 'ok' || status.toLowerCase() == 'healthy',
        status: status,
        activeRuns: activeRuns,
        activeSessions: activeSessions,
        version: decoded['version']?.toString(),
      );
    }
    return const HermesHealthInfo(ok: true, status: 'ok');
  }

  /// Fetches the gateway's provider-grouped model catalog from
  /// `/api/model/options`. Always preserves `(slug, modelId)` pairs and ignores
  /// `aliases`. Top-level `model`/`provider` are profile defaults only.
  Future<HermesModelCatalog> fetchModelOptions({
    bool includeUnconfigured = false,
    bool refresh = false,
    String? cacheBaseUrl,
  }) async {
    final query = <String, String>{
      'include_unconfigured': includeUnconfigured ? 'true' : 'false',
      if (refresh) 'refresh': 'true',
    };
    final res = await _get('/api/model/options', query);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw Exception('HTTP ${res.statusCode} (Unauthorized)');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Invalid model options response');
    }

    final defaultModel = decoded['model']?.toString().trim();
    final defaultProvider = decoded['provider']?.toString().trim();
    final rawProviders = decoded['providers'];
    final providers = <HermesProviderModels>[];

    if (rawProviders is List) {
      final seenSlugs = <String>{};
      for (final item in rawProviders) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final slug = map['slug']?.toString().trim() ?? '';
        if (slug.isEmpty || !seenSlugs.add(slug.toLowerCase())) continue;

        final rawModels = map['models'];
        final models = <String>[];
        final seenModels = <String>{};
        if (rawModels is List) {
          for (final entry in rawModels) {
            if (entry is! String) continue;
            final id = entry.trim();
            if (id.isEmpty || !seenModels.add(id.toLowerCase())) continue;
            models.add(id);
          }
        }
        if (models.isEmpty) continue;

        final capabilities = <String, HermesModelCapability>{};
        final rawCaps = map['capabilities'];
        if (rawCaps is Map) {
          for (final entry in rawCaps.entries) {
            final key = entry.key.toString().trim();
            if (key.isEmpty || entry.value is! Map) continue;
            final capMap = entry.value as Map;
            capabilities[key] = HermesModelCapability(
              fast: capMap['fast'] == true,
              reasoning: capMap['reasoning'] == true,
            );
          }
        }

        final featuredModels = <String>[];
        final rawFeatured = map['featured_models'];
        if (rawFeatured is List) {
          for (final entry in rawFeatured) {
            if (entry is String && entry.trim().isNotEmpty) {
              featuredModels.add(entry.trim());
            }
          }
        }

        final name = map['name']?.toString().trim() ?? '';
        final total = _asInt(map['total_models']) ?? models.length;
        providers.add(
          HermesProviderModels(
            slug: slug,
            name: name.isNotEmpty ? name : slug,
            isCurrent: map['is_current'] == true,
            isUserDefined: map['is_user_defined'] == true,
            authenticated: map['authenticated'] == true,
            source: map['source']?.toString().trim(),
            models: List.unmodifiable(models),
            totalModels: total,
            capabilities: Map.unmodifiable(capabilities),
            featuredModels: List.unmodifiable(featuredModels),
          ),
        );
      }
    }

    return HermesModelCatalog(
      baseUrl: cacheBaseUrl ?? AppSettings.hermesApiBaseUrl.value.trim(),
      defaultModel: defaultModel?.isNotEmpty == true ? defaultModel : null,
      defaultProvider: defaultProvider?.isNotEmpty == true
          ? defaultProvider
          : null,
      providers: List.unmodifiable(providers),
      fetchedAt: DateTime.now(),
    );
  }

  static const _knownProviderPrefixes = <String>{
    'custom',
    'openrouter',
    'openai',
    'anthropic',
    'google',
    'deepseek',
    'nous',
  };

  static const _ignoredVirtualModels = <String>{
    'hermes',
    'hermes-agent',
    'default',
  };

  static ({String id, String? provider})? _normalizeDiscoveredModel(
    String raw,
    String? provider,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (_ignoredVirtualModels.contains(trimmed.toLowerCase())) return null;
    final colon = trimmed.indexOf(':');
    if (colon > 0 && colon + 1 < trimmed.length) {
      final prefix = trimmed.substring(0, colon).toLowerCase();
      if (_knownProviderPrefixes.contains(prefix)) {
        final pure = trimmed.substring(colon + 1).trim();
        if (pure.isEmpty ||
            _ignoredVirtualModels.contains(pure.toLowerCase())) {
          return null;
        }
        return (
          id: pure,
          provider: provider?.isNotEmpty == true ? provider : prefix,
        );
      }
    }
    return (id: trimmed, provider: provider);
  }

  static List<HermesModelOption> _discoverModels(
    List<Map<String, dynamic>> rows,
  ) {
    final seen = <String>{};
    final discovered = <HermesModelOption>[];
    for (final row in rows) {
      final modelConfig = row['model_config'] is Map
          ? Map<String, dynamic>.from(row['model_config'] as Map)
          : const <String, dynamic>{};
      final rawModel = (row['model'] ?? modelConfig['model'])?.toString() ?? '';
      final rawProvider = (row['provider'] ?? modelConfig['provider'])
          ?.toString()
          .trim();
      final normalized = _normalizeDiscoveredModel(rawModel, rawProvider);
      if (normalized == null) continue;
      if (!seen.add(normalized.id.toLowerCase())) continue;
      discovered.add(
        HermesModelOption(id: normalized.id, ownedBy: normalized.provider),
      );
    }
    return discovered;
  }

  Future<HermesRoomSession> fetchRoomSession(
    String roomId, {
    String? userId,
    String? threadId,
    String? reportedSessionId,
  }) async {
    bool matches(Map<String, dynamic> row) =>
        _matrixRoomMatch(row, roomId, userId, threadId);
    if (reportedSessionId != null) {
      final detail = await _fetchSessionDetail(reportedSessionId);
      if (detail != null) {
        final id = detail['id'] ?? detail['session_id'];
        final hasRoute = _sessionOrigin(detail).any(
          (origin) => [
            'session_key',
            'room_id',
            'chat_id',
            'channel_id',
            'thread_id',
          ].any((key) => origin[key] != null),
        );
        final source = detail['source'] ?? detail['platform'];
        if (id == reportedSessionId &&
            (source == null || source == 'matrix') &&
            (!hasRoute || matches(detail)) &&
            _asDateTime(detail['ended_at']) == null) {
          return (
            stats: _parseSession(detail),
            models: _discoverModels([detail]),
          );
        }
      }
    }
    final rows = await _fetchSessionRows(matches);
    final options = _discoverModels(rows);
    final open = rows
        .where((row) => _asDateTime(row['ended_at']) == null)
        .toList();
    final routes = open
        .map((row) => row['session_key'])
        .whereType<String>()
        .toSet();
    // Do not pick across multiple live routes/profiles for the same conversation.
    if (routes.length > 1 ||
        (open.length > 1 && open.any((row) => row['session_key'] is! String))) {
      return (stats: null, models: options);
    }
    final candidates =
        open
            .where(
              (row) => routes.isEmpty || routes.contains(row['session_key']),
            )
            .toList()
          ..sort(
            (a, b) => (_sessionUpdatedAt(b)?.millisecondsSinceEpoch ?? 0)
                .compareTo(_sessionUpdatedAt(a)?.millisecondsSinceEpoch ?? 0),
          );
    final chosen = candidates.firstOrNull;
    if (chosen == null) return (stats: null, models: options);

    var stats = _parseSession(chosen);
    if (stats.sessionId.isNotEmpty &&
        (stats.model == null ||
            (stats.contextTokens == null &&
                stats.effectiveContextPercent == null))) {
      final detail = await _fetchSessionDetail(stats.sessionId);
      if (detail != null) {
        final detailId = detail['id'] ?? detail['session_id'];
        final merged = <String, dynamic>{...chosen, ...detail};
        if ((detailId == null || detailId == stats.sessionId) &&
            matches(merged)) {
          if (_asDateTime(merged['ended_at']) != null) {
            return (stats: null, models: options);
          }
          stats = _parseSession(merged);
          return (stats: stats, models: _discoverModels([merged, ...rows]));
        }
      }
    }
    return (stats: stats, models: options);
  }

  Future<List<Map<String, dynamic>>> fetchSessionMessages(
    String sessionId, {
    int offset = 0,
    int limit = 50,
  }) async {
    final res = await _get(
      '/api/sessions/${Uri.encodeComponent(sessionId)}/messages',
      {'limit': '$limit', 'offset': '$offset', 'order': 'latest'},
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final rows = switch (decoded) {
      {'data': final List rows} => rows,
      {'messages': final List rows} => rows,
      _ => throw const FormatException('Invalid message response'),
    };
    return rows.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>?> _fetchSessionDetail(String sessionId) async {
    final encodedId = Uri.encodeComponent(sessionId);
    for (final path in [
      '/api/sessions/$encodedId',
      '/v1/sessions/$encodedId',
    ]) {
      try {
        final res = await _get(path);
        if (res.statusCode == 404) continue;
        if (res.statusCode < 200 || res.statusCode >= 300) continue;
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          if (map['session'] is Map) {
            return {
              ...map,
              ...Map<String, dynamic>.from(map['session'] as Map),
            };
          }
          return map;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _fetchSessionRows(
    bool Function(Map<String, dynamic>) matches,
  ) async {
    const limit = 50;
    var foundValidList = false;
    String? error;
    for (final path in ['/api/sessions', '/v1/sessions']) {
      for (final filter in [
        {'source': 'matrix'},
        <String, String>{},
      ]) {
        final matched = <Map<String, dynamic>>[];
        var offset = 0;
        // Bound background polling; unscoped legacy APIs may ignore filters/offset.
        for (var page = 0; page < 3; page++) {
          final http.Response res;
          try {
            res = await _get(path, {
              ...filter,
              'limit': '$limit',
              'order': 'recent',
              if (offset > 0) 'offset': '$offset',
            });
          } catch (_) {
            error ??= 'Connection failed';
            break;
          }
          if (res.statusCode == 404) break;
          if (res.statusCode < 200 || res.statusCode >= 300) {
            error ??= 'HTTP ${res.statusCode}';
            break;
          }
          try {
            final decoded = jsonDecode(utf8.decode(res.bodyBytes));
            final rawList = switch (decoded) {
              {'sessions': final List list} => list,
              {'data': final List list} => list,
              {'items': final List list} => list,
              final List list => list,
              _ => null,
            };
            if (rawList == null) {
              error ??= 'Invalid session response';
              break;
            }
            foundValidList = true;
            final rows = rawList.whereType<Map<String, dynamic>>();
            matched.addAll(rows.where(matches));
            final nextOffset = offset + rawList.length;
            final hasMore = switch (decoded) {
              {'has_more': true} => true,
              {'total': final int total} => nextOffset < total,
              _ => false,
            };
            // The public gateway's projection omits room routing on every page.
            if (rawList.isEmpty ||
                !hasMore ||
                (decoded is Map &&
                    decoded['object'] == 'list' &&
                    !rows.any(
                      (row) =>
                          row.containsKey('session_key') ||
                          _sessionOrigin(row).any(
                            (origin) => origin.keys.any(
                              (key) => const {
                                'room_id',
                                'chat_id',
                                'channel_id',
                              }.contains(key),
                            ),
                          ),
                    ))) {
              break;
            }
            offset = nextOffset;
          } on FormatException {
            error ??= 'Invalid session response';
            break;
          }
        }
        if (matched.isNotEmpty) return matched;
      }
    }
    if (!foundValidList) throw Exception(error ?? 'HTTP 404 (/sessions)');
    return const [];
  }

  static Map _jsonObject(Object? value) {
    if (value is Map) return value;
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return decoded;
      } on FormatException {
        // Some servers omit origin data on session summaries.
      }
    }
    return const {};
  }

  static Iterable<Map> _sessionOrigin(Map<String, dynamic> row) sync* {
    final metadata = _jsonObject(row['metadata']);
    yield row;
    yield _jsonObject(row['origin_json']);
    yield _jsonObject(row['origin']);
    yield metadata;
    yield _jsonObject(metadata['origin']);
  }

  // Hermes Matrix keys: agent:<profile>:matrix:<dm|group>:<roomId>
  // followed by an optional thread event ID and/or per-user MXID.
  static final _matrixSessionKey = RegExp(r'^agent:[^:]+:matrix:(dm|group):');

  static bool _matrixRoomMatch(
    Map<String, dynamic> row,
    String roomId,
    String? userId,
    String? threadId,
  ) {
    var isMatrix = false;
    var hasMatrixRoom = false;
    var hasThread = threadId == null;
    var hasUser = false;
    final chatTypes = <String>{};
    final key = row['session_key'];
    final prefix = key is String ? _matrixSessionKey.firstMatch(key) : null;
    if (key is String && prefix != null) {
      final expected = threadId == null ? roomId : '$roomId:$threadId';
      final routing = key.substring(prefix.end);
      if (routing != expected &&
          (prefix[1] != 'group' ||
              userId == null ||
              routing != '$expected:$userId')) {
        return false;
      }
      isMatrix = hasMatrixRoom = hasThread = true;
    }
    for (final origin in _sessionOrigin(row)) {
      for (final platform in [
        origin['platform'],
        origin['source'],
      ].whereType<String>()) {
        if (platform.isEmpty) continue;
        if (platform.toLowerCase() != 'matrix') return false;
        isMatrix = true;
      }
      for (final id in [
        origin['room_id'],
        origin['chat_id'],
        origin['channel_id'],
      ].whereType<String>()) {
        if (id.isEmpty) continue;
        if (id != roomId) return false;
        hasMatrixRoom = true;
      }
      final originThread = origin['thread_id'];
      if (originThread is String && originThread.isNotEmpty) {
        if (originThread != threadId) return false;
        hasThread = true;
      }
      if (prefix == null) {
        final chatType = origin['chat_type'];
        if (chatType is String && chatType.isNotEmpty) {
          chatTypes.add(chatType.toLowerCase());
        }
        final sender = origin['user_id'];
        if (sender is String && sender.isNotEmpty) {
          if (sender != userId) return false;
          hasUser = true;
        }
      }
    }
    // Without a routing key, a room ID alone does not identify a group lane.
    final isDirect = chatTypes.length == 1 && chatTypes.contains('dm');
    return isMatrix &&
        hasMatrixRoom &&
        hasThread &&
        (prefix != null || isDirect || hasUser);
  }

  static DateTime? _sessionUpdatedAt(Map<String, dynamic> row) => _asDateTime(
    row['updated_at'] ??
        row['last_active'] ??
        row['ended_at'] ??
        row['started_at'],
  );

  static HermesSessionStats _parseSession(Map<String, dynamic> row) {
    final modelConfig = row['model_config'] is Map
        ? Map<String, dynamic>.from(row['model_config'] as Map)
        : const <String, dynamic>{};
    final usage = row['usage'] is Map
        ? Map<String, dynamic>.from(row['usage'] as Map)
        : const <String, dynamic>{};

    final model = (row['model'] ?? modelConfig['model'])?.toString().trim();
    final provider = (row['provider'] ?? modelConfig['provider'])
        ?.toString()
        .trim();

    final inputTokens =
        _asInt(row['input_tokens']) ??
        _asInt(usage['input_tokens']) ??
        _asInt(usage['prompt_tokens']) ??
        0;
    final outputTokens =
        _asInt(row['output_tokens']) ??
        _asInt(usage['output_tokens']) ??
        _asInt(usage['completion_tokens']) ??
        0;
    final cacheReadTokens =
        _asInt(row['cache_read_tokens']) ??
        _asInt(usage['cache_read_tokens']) ??
        0;
    final cacheWriteTokens =
        _asInt(row['cache_write_tokens']) ??
        _asInt(usage['cache_write_tokens']) ??
        0;
    final reasoningTokens =
        _asInt(row['reasoning_tokens']) ??
        _asInt(usage['reasoning_tokens']) ??
        0;

    var contextTokens =
        _asInt(row['context_tokens']) ??
        _asInt(row['last_prompt_tokens']) ??
        _asInt(row['current_context_tokens']) ??
        _asInt(row['prompt_tokens']) ??
        _asInt(usage['context_tokens']) ??
        _asInt(usage['last_prompt_tokens']);
    final contextLimit =
        _asInt(row['context_limit']) ??
        _asInt(row['context_window']) ??
        _asInt(row['context_length']) ??
        _asInt(row['max_context_tokens']) ??
        _asInt(modelConfig['context_length']) ??
        _asInt(modelConfig['context_window']) ??
        _asInt(modelConfig['max_context_tokens']);
    final contextPercent =
        _asDouble(row['window_usage_percent']) ??
        _asDouble(row['context_window_percent']) ??
        _asDouble(row['context_percent']) ??
        _asDouble(row['context_usage_percent']);

    var contextEstimated = false;
    final rawMessages = row['messages'];
    if (contextTokens == null &&
        rawMessages is List &&
        rawMessages.isNotEmpty) {
      for (var i = rawMessages.length - 1; i >= 0; i--) {
        final msg = rawMessages[i];
        if (msg is! Map) continue;
        final msgUsage = msg['usage'] is Map
            ? Map<String, dynamic>.from(msg['usage'] as Map)
            : const <String, dynamic>{};
        final promptTok =
            _asInt(msg['prompt_tokens']) ??
            _asInt(msg['context_tokens']) ??
            _asInt(msgUsage['prompt_tokens']) ??
            _asInt(msgUsage['input_tokens']);
        if (promptTok != null && promptTok > 0) {
          contextTokens = promptTok;
          break;
        }
      }
      if (contextTokens == null) {
        var totalChars = 0;
        for (final msg in rawMessages) {
          if (msg is! Map) continue;
          final content = msg['content'];
          if (content is String) {
            totalChars += content.length;
          } else if (content != null) {
            totalChars += content.toString().length;
          }
        }
        if (totalChars > 0) {
          contextTokens = (totalChars / 3.5).round();
          contextEstimated = true;
        }
      }
    }

    final costUsd =
        _asDouble(row['estimated_cost']) ??
        _asDouble(row['estimated_cost_usd']) ??
        _asDouble(row['cost_usd']) ??
        _asDouble(row['total_cost']) ??
        _asDouble(usage['cost_usd']);

    final messageCount =
        _asInt(row['message_count']) ??
        _asInt(row['turn_count']) ??
        (rawMessages is List ? rawMessages.length : null);

    return HermesSessionStats(
      sessionId: (row['id'] ?? row['session_id'] ?? '').toString(),
      platform: (row['platform'] ?? row['source'])?.toString(),
      title: row['title']?.toString(),
      model: model?.isNotEmpty == true ? model : null,
      provider: provider?.isNotEmpty == true ? provider : null,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cacheReadTokens: cacheReadTokens,
      cacheWriteTokens: cacheWriteTokens,
      reasoningTokens: reasoningTokens,
      contextTokens: contextTokens,
      contextLimit: contextLimit,
      contextPercent: contextPercent,
      contextEstimated: contextEstimated,
      costUsd: costUsd,
      messageCount: messageCount,
      updatedAt: _sessionUpdatedAt(row),
    );
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is num) {
      final ms = value > 100000000000 ? value.toInt() : (value * 1000).toInt();
      return ms.abs() <= 8640000000000000
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : null;
    }
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    return null;
  }
}

String formatCompactTokens(int tokens) {
  if (tokens >= 1000000) {
    return '${(tokens / 1000000).toStringAsFixed(1)}M';
  }
  if (tokens >= 1000) {
    return '${(tokens / 1000).toStringAsFixed(tokens >= 10000 ? 0 : 1)}k';
  }
  return '$tokens';
}

String formatHermesDuration(Duration duration) {
  final ms = duration.inMilliseconds;
  if (ms < 1000) return '${ms}ms';
  final secs = ms / 1000.0;
  if (secs < 60) return '${secs.toStringAsFixed(secs < 10 ? 1 : 0)}s';
  final mins = duration.inMinutes;
  final remSecs = duration.inSeconds % 60;
  return '${mins}m ${remSecs}s';
}

/// Manages Local and Remote Hermes Gateway URLs with automatic failover
/// (preferring Local when in `auto` mode), keeping `AppSettings.hermesApiBaseUrl`
/// synchronized as the currently active endpoint.
class HermesGatewayEndpointPool {
  static const modeAuto = 'auto';
  static const modeLocal = 'local';
  static const modeRemote = 'remote';

  static DateTime? _lastFailoverAt;

  static String get mode {
    final raw = AppSettings.hermesApiEndpointMode.value.trim().toLowerCase();
    if (raw == modeLocal || raw == modeRemote) return raw;
    return modeAuto;
  }

  static bool isLocalAddress(String rawUrl) {
    final uri = HermesApiClient.parseBaseUrl(rawUrl);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host.endsWith('.local') ||
        host.endsWith('.lan')) {
      return true;
    }
    if (host.startsWith('10.') || host.startsWith('192.168.')) return true;
    final m172 = RegExp(r'^172\.(\d+)\.').firstMatch(host);
    if (m172 != null) {
      final second = int.tryParse(m172[1]!) ?? 0;
      if (second >= 16 && second <= 31) return true;
    }
    return false;
  }

  static String get localUrl {
    final explicit = AppSettings.hermesApiLocalUrl.value.trim();
    if (explicit.isNotEmpty) return explicit;
    final legacy = AppSettings.hermesApiBaseUrl.value.trim();
    if (legacy.isNotEmpty &&
        AppSettings.hermesApiRemoteUrl.value.trim().isEmpty &&
        isLocalAddress(legacy)) {
      return legacy;
    }
    return '';
  }

  static String get remoteUrl {
    final explicit = AppSettings.hermesApiRemoteUrl.value.trim();
    if (explicit.isNotEmpty) return explicit;
    final legacy = AppSettings.hermesApiBaseUrl.value.trim();
    if (legacy.isNotEmpty &&
        AppSettings.hermesApiLocalUrl.value.trim().isEmpty &&
        !isLocalAddress(legacy)) {
      return legacy;
    }
    return '';
  }

  static List<String> configuredUrls() {
    final urls = <String>[];
    final seen = <String>{};
    for (final raw in [
      localUrl,
      remoteUrl,
      AppSettings.hermesApiBaseUrl.value.trim(),
    ]) {
      if (raw.isNotEmpty && seen.add(raw)) {
        urls.add(raw);
      }
    }
    return urls;
  }

  static String get effectiveBaseUrl {
    final l = localUrl;
    final r = remoteUrl;
    final active = AppSettings.hermesApiBaseUrl.value.trim();
    switch (mode) {
      case modeLocal:
        return l.isNotEmpty ? l : active;
      case modeRemote:
        return r.isNotEmpty ? r : active;
      case modeAuto:
      default:
        if (active.isNotEmpty && (active == l || active == r)) {
          return active;
        }
        if (l.isNotEmpty) return l;
        if (r.isNotEmpty) return r;
        return active;
    }
  }

  static String? alternateUrlFor(String currentUrl) {
    if (mode != modeAuto) return null;
    final l = localUrl;
    final r = remoteUrl;
    if (l.isEmpty || r.isEmpty || l == r) return null;
    return currentUrl.trim() == l ? r : l;
  }

  static Future<({bool ok, int latencyMs, String? detail})> probeEndpoint(
    String rawUrl, {
    String? apiKey,
    Duration timeout = const Duration(seconds: 3),
    http.Client? httpClient,
  }) async {
    final uri = HermesApiClient.parseBaseUrl(rawUrl);
    if (uri == null) {
      return (ok: false, latencyMs: 0, detail: 'Invalid URL');
    }
    final key = apiKey ?? await HermesApiCredentials.instance.read(rawUrl);
    final client = HermesApiClient(
      baseUri: uri,
      apiKey: key,
      httpClient: httpClient,
    );
    final sw = Stopwatch()..start();
    try {
      final health = await client.fetchHealth().timeout(timeout);
      sw.stop();
      return (
        ok: health.ok,
        latencyMs: sw.elapsedMilliseconds,
        detail: health.version,
      );
    } catch (e) {
      sw.stop();
      final rawDetail = e.toString().replaceFirst('Exception: ', '');
      final detail =
          kIsWeb &&
              (rawDetail.contains('Failed to fetch') ||
                  rawDetail.contains('XMLHttpRequest'))
          ? 'CORS blocked or unreachable (enable Access-Control-Allow-Origin on proxy)'
          : rawDetail;
      return (
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        detail: detail,
      );
    } finally {
      client.close();
    }
  }

  /// In `auto` mode, when the current endpoint fails due to network/timeout,
  /// probes the alternate endpoint and switches `hermesApiBaseUrl` if reachable.
  static Future<String?> tryFailover(
    String failedUrl, {
    http.Client? httpClient,
  }) async {
    final alt = alternateUrlFor(failedUrl);
    if (alt == null) return null;
    final now = DateTime.now();
    if (_lastFailoverAt != null &&
        now.difference(_lastFailoverAt!) < const Duration(seconds: 10)) {
      return null;
    }
    _lastFailoverAt = now;
    final probe = await probeEndpoint(alt, httpClient: httpClient);
    if (!probe.ok) return null;
    await AppSettings.hermesApiBaseUrl.setItem(alt);
    hermesGatewayModelCatalog.value = null;
    hermesGatewayRevision.value++;
    hermesConfigRevision.value++;
    return alt;
  }

  static Future<void> saveConfig({
    required String local,
    required String remote,
    required String endpointMode,
    required String apiKey,
  }) async {
    final trimmedLocal = local.trim();
    final trimmedRemote = remote.trim();
    final normalizedMode = (endpointMode == modeLocal ||
            endpointMode == modeRemote)
        ? endpointMode
        : modeAuto;

    await AppSettings.hermesApiLocalUrl.setItem(trimmedLocal);
    await AppSettings.hermesApiRemoteUrl.setItem(trimmedRemote);
    await AppSettings.hermesApiEndpointMode.setItem(normalizedMode);

    final nextActive = switch (normalizedMode) {
      modeLocal => trimmedLocal,
      modeRemote => trimmedRemote,
      _ => trimmedLocal.isNotEmpty ? trimmedLocal : trimmedRemote,
    };
    await AppSettings.hermesApiBaseUrl.setItem(nextActive);

    final trimmedKey = apiKey.trim();
    for (final url in {trimmedLocal, trimmedRemote}) {
      if (url.isNotEmpty) {
        await HermesApiCredentials.instance.write(url, trimmedKey);
      }
    }
    hermesGatewayModelCatalog.value = null;
    hermesGatewayRevision.value++;
    hermesConfigRevision.value++;
  }
}

Future<bool> showHermesApiConfigDialog(BuildContext context) async {
  final l10n = L10n.of(context);
  final initialLocal = HermesGatewayEndpointPool.localUrl;
  final initialRemote = HermesGatewayEndpointPool.remoteUrl;
  var selectedMode = HermesGatewayEndpointPool.mode;
  final initialKeySource = HermesGatewayEndpointPool.effectiveBaseUrl;
  final initialKey = initialKeySource.isEmpty
      ? ''
      : (await HermesApiCredentials.instance.read(initialKeySource) ?? '');
  if (!context.mounted) return false;

  final localController = TextEditingController(text: initialLocal);
  final remoteController = TextEditingController(text: initialRemote);
  final keyController = TextEditingController(text: initialKey);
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
          if (context.mounted) {
            setState(() => testing = false);
          }
        }

        return AlertDialog(
          title: Text(l10n.hermesApiSettingsTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.hermesApiSetupHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
                Row(
                  children: [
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
                await HermesGatewayEndpointPool.saveConfig(
                  local: localController.text,
                  remote: remoteController.text,
                  endpointMode: selectedMode,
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

  localController.dispose();
  remoteController.dispose();
  keyController.dispose();
  return saved == true;
}
