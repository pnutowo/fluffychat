// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/utils/web_credential_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class CpaManagementCredentials {
  static final instance = CpaManagementCredentials._();
  static const _storageKeyPrefix = 'chat.fluffy.cpa_management_key.';

  CpaManagementCredentials._();

  static const _storage = secureStorage;

  String? _storageKeyFor(String baseUrl) {
    final uri = CpaManagementApi.parseBaseUrl(baseUrl);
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
    final storageKey = _storageKeyFor(baseUrl);
    if (storageKey == null) return null;
    if (kIsWeb) return readWebCredential(storageKey);
    return _storage.read(key: storageKey);
  }

  Future<void> write(String baseUrl, String key) async {
    final storageKey = _storageKeyFor(baseUrl);
    if (storageKey == null) {
      throw const CpaManagementException(CpaManagementError.invalidBaseUrl);
    }
    final trimmedKey = key.trim();
    if (trimmedKey.isEmpty) {
      await delete(baseUrl);
      return;
    }
    if (kIsWeb) {
      await writeWebCredential(storageKey, trimmedKey);
      return;
    }
    await _storage.write(key: storageKey, value: trimmedKey);
  }

  Future<void> delete(String baseUrl) async {
    final storageKey = _storageKeyFor(baseUrl);
    if (storageKey == null) return;
    if (kIsWeb) {
      await deleteWebCredential(storageKey);
      return;
    }
    await _storage.delete(key: storageKey);
  }
}

enum CpaManagementError {
  invalidBaseUrl,
  unauthorized,
  notFound,
  invalidResponse,
  connection,
  secureStorage,
}

enum CpaQuotaProvider { codex, claude, kimi, antigravity, xai }

enum CpaQuotaState { loading, loaded, unsupported, unavailable, error }

enum CpaPlanTier { plain, premium, elite }

enum CpaCodexCreditOverageStatus {
  unknown,
  writing,
  allowed,
  blocked,
  unconfirmed,
}

class CpaQuotaWindow {
  final String id;
  final String label;
  final double? usedPercent;
  final double? usedValue;
  final double? limitValue;
  final DateTime? resetAt;

  const CpaQuotaWindow({
    this.id = '',
    required this.label,
    required this.usedPercent,
    this.usedValue,
    this.limitValue,
    this.resetAt,
  });

  double? get remainingPercent => usedPercent == null
      ? null
      : (100 - usedPercent!).clamp(0, 100).toDouble();
}

class CpaAntigravityBucket {
  final String id;
  final String label;
  final String? window;
  final double remainingFraction;
  final DateTime? resetAt;
  final String? description;

  const CpaAntigravityBucket({
    required this.id,
    required this.label,
    this.window,
    required this.remainingFraction,
    this.resetAt,
    this.description,
  });

  double get remainingPercent =>
      (remainingFraction * 100).clamp(0, 100).toDouble();

  double get usedPercent =>
      ((1 - remainingFraction) * 100).clamp(0, 100).toDouble();
}

class CpaAntigravityGroup {
  final String id;
  final String label;
  final String? description;
  final List<String> models;
  final List<CpaAntigravityBucket> buckets;

  const CpaAntigravityGroup({
    required this.id,
    required this.label,
    this.description,
    this.models = const [],
    required this.buckets,
  });

  bool shouldShowQuotaAvailable(CpaAntigravityBucket bucket) {
    if (bucket.remainingFraction < 0.999999) return false;
    final key = resolveAntigravityBucketKey(bucket.label, bucket.window);
    if (key != 'five_hour') return true;
    return !buckets.any(
      (item) =>
          resolveAntigravityBucketKey(item.label, item.window) == 'weekly' &&
          item.remainingFraction <= 0,
    );
  }
}

class CpaAntigravityQuota {
  final List<CpaAntigravityGroup> groups;
  final String? planCode;
  final String? tierName;
  final int? serverTimeOffsetMs;

  const CpaAntigravityQuota({
    required this.groups,
    this.planCode,
    this.tierName,
    this.serverTimeOffsetMs,
  });
}

class CpaCodexResetCredit {
  final String id;
  final String status;
  final DateTime? grantedAt;
  final DateTime? expiresAt;

  const CpaCodexResetCredit({
    required this.id,
    required this.status,
    this.grantedAt,
    this.expiresAt,
  });
}

class CpaCodexQuota {
  final String? planType;
  final DateTime? subscriptionActiveUntil;
  final String? creditBalance;
  final bool creditsUnlimited;
  final int? resetCreditsAvailableCount;
  final List<CpaCodexResetCredit> resetCredits;
  final String? resetCreditsError;

  const CpaCodexQuota({
    this.planType,
    this.subscriptionActiveUntil,
    this.creditBalance,
    this.creditsUnlimited = false,
    this.resetCreditsAvailableCount,
    this.resetCredits = const [],
    this.resetCreditsError,
  });

  bool get canResetQuota => (resetCreditsAvailableCount ?? 0) > 0;
}

class CpaXaiProductUsage {
  final String product;
  final double? usagePercent;

  const CpaXaiProductUsage({required this.product, this.usagePercent});
}

class CpaXaiQuota {
  final bool isPaidHealth;
  final String? planLabel;
  final CpaPlanTier planTier;
  final String periodType; // 'weekly', 'monthly', 'unknown'
  final double? usagePercent;
  final DateTime? periodEnd;
  final List<CpaXaiProductUsage> productUsage;
  final double? monthlyLimitCents;
  final double? usedCents;
  final double? includedUsedCents;
  final double? monthlyUsedPercent;
  final double? onDemandCapCents;
  final double? onDemandUsedCents;
  final double? onDemandUsedPercent;
  final double? prepaidBalanceCents;
  final DateTime? billingPeriodEnd;

  const CpaXaiQuota({
    this.isPaidHealth = false,
    this.planLabel,
    this.planTier = CpaPlanTier.plain,
    this.periodType = 'unknown',
    this.usagePercent,
    this.periodEnd,
    this.productUsage = const [],
    this.monthlyLimitCents,
    this.usedCents,
    this.includedUsedCents,
    this.monthlyUsedPercent,
    this.onDemandCapCents,
    this.onDemandUsedCents,
    this.onDemandUsedPercent,
    this.prepaidBalanceCents,
    this.billingPeriodEnd,
  });

  double? get remainingPercent => usagePercent == null
      ? null
      : (100 - usagePercent!).clamp(0, 100).toDouble();

  double? get monthlyRemainingPercent => monthlyUsedPercent == null
      ? null
      : (100 - monthlyUsedPercent!).clamp(0, 100).toDouble();

  double? get onDemandRemainingPercent => onDemandUsedPercent == null
      ? null
      : (100 - onDemandUsedPercent!).clamp(0, 100).toDouble();
}

class CpaClaudeExtraUsage {
  final bool? isEnabled;
  final double? monthlyLimitCents;
  final double? usedCreditsCents;
  final double? utilization;
  final String currency;
  final bool spendLimitReached;
  final String? disabledReason;

  const CpaClaudeExtraUsage({
    this.isEnabled,
    this.monthlyLimitCents,
    this.usedCreditsCents,
    this.utilization,
    this.currency = 'USD',
    this.spendLimitReached = false,
    this.disabledReason,
  });
}

class CpaClaudeQuota {
  final String? planCode;
  final CpaClaudeExtraUsage? extraUsage;

  const CpaClaudeQuota({this.planCode, this.extraUsage});
}

class CpaQuotaInfo {
  final CpaQuotaState state;
  final CpaQuotaProvider? provider;
  final List<CpaQuotaWindow> windows;
  final String? planLabel;
  final CpaPlanTier planTier;
  final int? errorStatus;
  final String? errorMessage;
  final CpaAntigravityQuota? antigravity;
  final CpaCodexQuota? codex;
  final CpaXaiQuota? xai;
  final CpaClaudeQuota? claude;

  const CpaQuotaInfo({
    required this.state,
    required this.provider,
    this.windows = const [],
    this.planLabel,
    this.planTier = CpaPlanTier.plain,
    this.errorStatus,
    this.errorMessage,
    this.antigravity,
    this.codex,
    this.xai,
    this.claude,
  });

  const CpaQuotaInfo.loaded({
    required CpaQuotaProvider provider,
    required List<CpaQuotaWindow> windows,
    String? planLabel,
    CpaPlanTier planTier = CpaPlanTier.plain,
    CpaAntigravityQuota? antigravity,
    CpaCodexQuota? codex,
    CpaXaiQuota? xai,
    CpaClaudeQuota? claude,
  }) : this(
         state: CpaQuotaState.loaded,
         provider: provider,
         windows: windows,
         planLabel: planLabel,
         planTier: planTier,
         antigravity: antigravity,
         codex: codex,
         xai: xai,
         claude: claude,
       );

  const CpaQuotaInfo.loading({CpaQuotaProvider? provider})
    : this(state: CpaQuotaState.loading, provider: provider);

  const CpaQuotaInfo.unsupported({CpaQuotaProvider? provider})
    : this(state: CpaQuotaState.unsupported, provider: provider);

  const CpaQuotaInfo.unavailable({required CpaQuotaProvider provider})
    : this(state: CpaQuotaState.unavailable, provider: provider);

  const CpaQuotaInfo.error({
    required CpaQuotaProvider provider,
    int? errorStatus,
    String? errorMessage,
  }) : this(
         state: CpaQuotaState.error,
         provider: provider,
         errorStatus: errorStatus,
         errorMessage: errorMessage,
       );

  bool get hasQuotaData {
    if (state != CpaQuotaState.loaded) return false;
    if (windows.isNotEmpty) return true;
    if (antigravity != null && antigravity!.groups.isNotEmpty) return true;
    if (xai != null) return true;
    if (claude?.extraUsage != null) return true;
    return false;
  }

  bool get hasExhaustedQuota {
    if (state != CpaQuotaState.loaded) return false;
    if (windows.any((w) => (w.remainingPercent ?? 100) <= 0)) return true;
    if (antigravity != null &&
        antigravity!.groups.any(
          (g) => g.buckets.any((b) => b.remainingFraction <= 0),
        )) {
      return true;
    }
    if (xai != null &&
        ((xai!.remainingPercent ?? 100) <= 0 ||
            (xai!.monthlyRemainingPercent ?? 100) <= 0)) {
      return true;
    }
    return false;
  }
}

class CpaAccountQuota {
  final CpaAuthFile account;
  final CpaQuotaInfo quota;

  const CpaAccountQuota({required this.account, required this.quota});
}

class CpaManagementException implements Exception {
  final CpaManagementError error;

  const CpaManagementException(this.error);

  @override
  String toString() => 'CpaManagementException($error)';
}

class CpaActionException implements Exception {
  final String message;
  final int? statusCode;

  const CpaActionException(this.message, {this.statusCode});

  @override
  String toString() =>
      statusCode != null ? 'HTTP $statusCode: $message' : message;
}

class CpaManagementApi {
  final String baseUrl;
  final String managementKey;
  final http.Client _client;

  static final http.Client _defaultClient = http.Client();

  static const _codexUsageUrl = 'https://chatgpt.com/backend-api/wham/usage';
  static const _codexSubscriptionUrl =
      'https://chatgpt.com/backend-api/subscriptions';
  static const _codexResetCreditsUrl =
      'https://chatgpt.com/backend-api/wham/rate-limit-reset-credits';
  static const _codexResetCreditsConsumeUrl =
      'https://chatgpt.com/backend-api/wham/rate-limit-reset-credits/consume';
  static const _codexAccountUserSettingUrl =
      'https://chatgpt.com/backend-api/settings/account_user_setting';
  static const _codexCreditOverageFeature =
      'can_consume_personal_credits_chatpass';

  static const _claudeUsageUrl = 'https://api.anthropic.com/api/oauth/usage';
  static const _claudeProfileUrl =
      'https://api.anthropic.com/api/oauth/profile';

  static const _kimiUsageUrl = 'https://api.kimi.com/coding/v1/usages';

  static const _xaiWeeklyBillingUrl =
      'https://cli-chat-proxy.grok.com/v1/billing?format=credits';
  static const _xaiMonthlyBillingUrl =
      'https://cli-chat-proxy.grok.com/v1/billing';
  static const _xaiUserUrl =
      'https://cli-chat-proxy.grok.com/v1/user?include=subscription';
  static const _xaiSettingsUrl = 'https://cli-chat-proxy.grok.com/v1/settings';
  static const _xaiApiMeUrl = 'https://api.x.ai/v1/me';

  static const _antigravityQuotaUrls = [
    'https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary',
    'https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary',
    'https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary',
  ];
  static const _antigravityCodeAssistUrl =
      'https://daily-cloudcode-pa.googleapis.com/v1internal:loadCodeAssist';

  static const _codexRequestHeaders = {
    'Authorization': 'Bearer \$TOKEN\$',
    'Content-Type': 'application/json',
    'User-Agent':
        'codex-tui/0.149.1 (Mac OS 26.5.2; arm64) iTerm.app/3.6.11 (codex-tui; 0.149.1)',
  };
  static const _claudeRequestHeaders = {
    'User-Agent': 'claude-cli/2.1.280 (external, cli)',
    'Authorization': 'Bearer \$TOKEN\$',
    'Content-Type': 'application/json',
    'anthropic-beta': 'oauth-2025-04-20',
  };
  static const _kimiRequestHeaders = {'Authorization': 'Bearer \$TOKEN\$'};
  static const _xaiRequestHeaders = {
    'Authorization': 'Bearer \$TOKEN\$',
    'x-xai-token-auth': 'xai-grok-cli',
    'x-grok-client-version': '1.0.70',
    'accept': '*/*',
    'user-agent': 'grok-pager/1.0.70 grok-shell/1.0.70 (macos; aarch64)',
  };
  static const _xaiApiRequestHeaders = {
    'Authorization': 'Bearer \$TOKEN\$',
    'accept': 'application/json',
  };
  static const _antigravityRequestHeaders = {
    'Authorization': 'Bearer \$TOKEN\$',
    'Content-Type': 'application/json',
    'User-Agent': 'antigravity/hub/2.23.0 darwin/arm64',
  };

  CpaManagementApi({
    required this.baseUrl,
    required this.managementKey,
    http.Client? client,
  }) : _client = client ?? _defaultClient;

  static bool _isPrivateOrLocalHost(String rawHost) {
    var host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return false;
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    final zoneIndex = host.indexOf('%');
    if (zoneIndex != -1) {
      host = host.substring(0, zoneIndex);
    }
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty) return false;

    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.lan') ||
        host.endsWith('.home') ||
        host.endsWith('.home.arpa') ||
        host.endsWith('.internal') ||
        host.endsWith('.localdomain')) {
      return true;
    }

    // Single-label intranet hostnames without dots (e.g. "cpa", "nas").
    if (!host.contains('.') &&
        !host.contains(':') &&
        RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(host)) {
      return true;
    }

    if (_isPrivateOrLocalIpv4(host)) return true;
    if (host.contains(':') && _isPrivateOrLocalIpv6(host)) return true;
    return false;
  }

  static bool _isPrivateOrLocalIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      if (part.isEmpty || part.length > 3) return false;
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }
    final a = octets[0];
    final b = octets[1];
    // 127.0.0.0/8 (loopback)
    if (a == 127) return true;
    // 10.0.0.0/8 (RFC 1918)
    if (a == 10) return true;
    // 172.16.0.0/12 (RFC 1918)
    if (a == 172 && b >= 16 && b <= 31) return true;
    // 192.168.0.0/16 (RFC 1918)
    if (a == 192 && b == 168) return true;
    // 100.64.0.0/10 (RFC 6598 CGNAT / Tailscale)
    if (a == 100 && b >= 64 && b <= 127) return true;
    // 169.254.0.0/16 (link-local)
    if (a == 169 && b == 254) return true;
    return false;
  }

  static bool _isPrivateOrLocalIpv6(String host) {
    // Handle IPv4-mapped IPv6 (e.g. ::ffff:192.168.1.10 or ::ffff:c0a8:10a).
    const v4Prefix = '::ffff:';
    if (host.startsWith(v4Prefix)) {
      final tail = host.substring(v4Prefix.length);
      if (tail.contains('.')) {
        return _isPrivateOrLocalIpv4(tail);
      }
      final hexParts = tail.split(':');
      if (hexParts.length == 2) {
        final hi = int.tryParse(hexParts[0], radix: 16);
        final lo = int.tryParse(hexParts[1], radix: 16);
        if (hi != null &&
            lo != null &&
            hi >= 0 &&
            hi <= 0xFFFF &&
            lo >= 0 &&
            lo <= 0xFFFF) {
          final dotted =
              '${(hi >> 8) & 0xFF}.${hi & 0xFF}.${(lo >> 8) & 0xFF}.${lo & 0xFF}';
          return _isPrivateOrLocalIpv4(dotted);
        }
      }
    }

    // Parse full 8-hextet IPv6 form.
    final halves = host.split('::');
    if (halves.length > 2) return false;
    final left = halves[0].isEmpty ? <String>[] : halves[0].split(':');
    final right = halves.length == 2 && halves[1].isNotEmpty
        ? halves[1].split(':')
        : <String>[];
    final missing = 8 - left.length - right.length;
    if (halves.length == 1 && missing != 0) return false;
    if (halves.length == 2 && missing < 0) return false;

    final groups = <int>[];
    for (final part in left) {
      final value = int.tryParse(part, radix: 16);
      if (value == null || value < 0 || value > 0xFFFF) return false;
      groups.add(value);
    }
    for (var i = 0; i < missing; i++) {
      groups.add(0);
    }
    for (final part in right) {
      final value = int.tryParse(part, radix: 16);
      if (value == null || value < 0 || value > 0xFFFF) return false;
      groups.add(value);
    }
    if (groups.length != 8) return false;

    // Loopback ::1
    final isLoopback =
        groups.sublist(0, 7).every((g) => g == 0) && groups[7] == 1;
    if (isLoopback) return true;
    // Unique local fc00::/7 (includes Tailscale fd7a:115c:a1e0::/48)
    if ((groups[0] & 0xFE00) == 0xFC00) return true;
    // Link-local fe80::/10
    if ((groups[0] & 0xFFC0) == 0xFE80) return true;
    return false;
  }

  static Uri? _parseAllowedUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return null;
    }
    if (!{'http', 'https'}.contains(uri.scheme.toLowerCase())) return null;
    if (uri.fragment.isNotEmpty || uri.hasQuery) return null;
    if (uri.scheme.toLowerCase() == 'http' &&
        !_isPrivateOrLocalHost(uri.host)) {
      return null;
    }
    return uri.replace(
      scheme: uri.scheme.toLowerCase(),
      host: uri.host.toLowerCase(),
      fragment: null,
      query: null,
    );
  }

  static bool isLoopbackHost(String rawHost) {
    var host = rawHost.trim().toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    return host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == '::1' ||
        host.startsWith('127.');
  }

  /// Returns true when a Web app served over HTTPS tries to call a non-loopback
  /// HTTP CPA server, which browsers block as Mixed Content.
  static bool isWebMixedContentBlocked({
    required String pageOrigin,
    required String targetBaseUrl,
  }) {
    final pageUri = Uri.tryParse(pageOrigin.trim());
    final targetUri = parseBaseUrl(targetBaseUrl);
    if (pageUri == null || targetUri == null) return false;
    if (pageUri.scheme.toLowerCase() != 'https') return false;
    if (targetUri.scheme.toLowerCase() != 'http') return false;
    return !isLoopbackHost(targetUri.host);
  }

  /// Returns true when a remotely hosted Web app points at a loopback CPA URL
  /// (`127.0.0.1` / `localhost`), which reaches the browser machine instead of
  /// the remote server.
  static bool isRemoteWebPointingToLoopback({
    required String pageOrigin,
    required String targetBaseUrl,
  }) {
    final pageUri = Uri.tryParse(pageOrigin.trim());
    final targetUri = parseBaseUrl(targetBaseUrl);
    if (pageUri == null || targetUri == null) return false;
    if (pageUri.host.isEmpty || isLoopbackHost(pageUri.host)) return false;
    return isLoopbackHost(targetUri.host);
  }

  static Uri? parseBaseUrl(String raw) {
    final uri = _parseAllowedUrl(raw);
    if (uri == null || (uri.path.isNotEmpty && uri.path != '/')) return null;
    return uri;
  }

  static bool isAllowedBaseUrl(String raw) => parseBaseUrl(raw) != null;

  static Uri? parseManagementPageUrl(String raw) => _parseAllowedUrl(raw);

  static bool isAllowedManagementPageUrl(String raw) =>
      parseManagementPageUrl(raw) != null;

  static Uri? managementPageUri(String raw) {
    final baseUri = parseBaseUrl(raw);
    return baseUri?.replace(path: '/management.html');
  }

  static Uri? resolveManagementPageUrl({
    required String baseUrl,
    String customUrl = '',
  }) {
    final trimmed = customUrl.trim();
    if (trimmed.isEmpty) return managementPageUri(baseUrl);
    return parseManagementPageUrl(trimmed);
  }

  Future<List<CpaAuthFile>> fetchAuthFiles() async {
    final baseUri = parseBaseUrl(baseUrl);
    if (baseUri == null) {
      throw const CpaManagementException(CpaManagementError.invalidBaseUrl);
    }
    if (managementKey.trim().isEmpty) {
      throw const CpaManagementException(CpaManagementError.unauthorized);
    }

    final uri = baseUri.replace(path: '/v0/management/auth-files');
    final response = await _get(uri);
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const CpaManagementException(CpaManagementError.unauthorized);
    }
    if (response.statusCode == 404) {
      throw const CpaManagementException(CpaManagementError.notFound);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CpaManagementException(CpaManagementError.connection);
    }

    final decoded = _decodeJson(response);
    final rawFiles = decoded is Map ? decoded['files'] : decoded;
    if (rawFiles is! List) {
      throw const CpaManagementException(CpaManagementError.invalidResponse);
    }

    return rawFiles
        .whereType<Map>()
        .map((file) => CpaAuthFile.fromJson(Map<String, dynamic>.from(file)))
        .toList(growable: false);
  }

  Future<List<CpaAccountQuota>> fetchAccountsWithQuotas() async {
    final accounts = await fetchAuthFiles();
    if (accounts.isEmpty) return const [];
    return fetchQuotas(accounts);
  }

  /// Queries `/v0/management/auth-files/models?name=<file>` across active
  /// auth files (prioritizing distinct providers), falling back to
  /// `/v0/management/model-definitions/<channel>` when an auth file returns no
  /// models, and returns deduplicated upstream model IDs exposed by CPA.
  Future<List<CpaModelInfo>> fetchAvailableModels({
    List<CpaAuthFile>? authFiles,
  }) async {
    final baseUri = parseBaseUrl(baseUrl);
    if (baseUri == null) {
      throw const CpaManagementException(CpaManagementError.invalidBaseUrl);
    }
    if (managementKey.trim().isEmpty) {
      throw const CpaManagementException(CpaManagementError.unauthorized);
    }

    final files = authFiles ?? await fetchAuthFiles();
    final active = files
        .where((f) => !f.isDisabled && !f.unavailable)
        .toList();
    final pool = active.isNotEmpty ? active : files;

    final perProviderCount = <String, int>{};
    final selected = <CpaAuthFile>[];
    final providersInPool = <String>{};
    for (final file in pool) {
      final providerKey = file.provider.trim().toLowerCase();
      if (providerKey.isNotEmpty) providersInPool.add(providerKey);
      final name = file.name.trim();
      if (name.isEmpty) continue;
      final count = perProviderCount[providerKey] ?? 0;
      if (count >= 2) continue;
      perProviderCount[providerKey] = count + 1;
      selected.add(file);
      if (selected.length >= 12) break;
    }

    final modelsByKey = <String, CpaModelInfo>{};
    var receivedList = false;
    CpaManagementException? firstError;
    void collectResponse(http.Response response, String? fallbackProvider) {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CpaManagementException(switch (response.statusCode) {
          401 || 403 => CpaManagementError.unauthorized,
          404 => CpaManagementError.notFound,
          _ => CpaManagementError.connection,
        });
      }
      final decoded = _decodeJson(response);
      final rawList = decoded is Map
          ? (decoded['models'] ?? decoded['data'])
          : decoded;
      if (rawList is! List) {
        throw const CpaManagementException(CpaManagementError.invalidResponse);
      }
      receivedList = true;
      for (final item in rawList) {
        String? id;
        String? displayName;
        String? ownedBy;
        if (item is String) {
          id = item.trim();
        } else if (item is Map) {
          id = (item['id'] ?? item['name'] ?? item['model'])?.toString().trim();
          displayName = item['display_name']?.toString().trim();
          ownedBy = (item['owned_by'] ?? item['provider'])?.toString().trim();
        }
        if (id == null || id.isEmpty) continue;
        final key = id.toLowerCase();
        modelsByKey.putIfAbsent(
          key,
          () => CpaModelInfo(
            id: id!,
            displayName: displayName?.isNotEmpty == true ? displayName : null,
            ownedBy: ownedBy?.isNotEmpty == true
                ? ownedBy
                : (fallbackProvider?.isNotEmpty == true
                      ? fallbackProvider
                      : null),
          ),
        );
      }
    }

    if (selected.isNotEmpty) {
      var nextIndex = 0;
      final workerCount = selected.length < 3 ? selected.length : 3;

      Future<void> worker() async {
        while (true) {
          final idx = nextIndex++;
          if (idx >= selected.length) return;
          final file = selected[idx];
          final uri = baseUri.replace(
            path: '/v0/management/auth-files/models',
            queryParameters: {'name': file.name},
          );
          try {
            collectResponse(await _get(uri), file.provider.trim());
          } on CpaManagementException catch (error) {
            if (firstError == null ||
                firstError!.error == CpaManagementError.notFound) {
              firstError = error;
            }
          }
        }
      }

      await Future.wait(List.generate(workerCount, (_) => worker()));
    }

    // Fallback to `/v0/management/model-definitions/<channel>` when
    // `auth-files/models` is unavailable or returned no models.
    if (modelsByKey.isEmpty) {
      final channels = <String>{
        for (final p in providersInPool) _normalizeCpaChannel(p),
        if (providersInPool.isEmpty) ...[
          'codex',
          'claude',
          'gemini',
          'antigravity',
          'kimi',
          'xai',
        ],
      }.where((c) => c.isNotEmpty).toList();

      for (final channel in channels) {
        try {
          final uri = baseUri.replace(
            path: '/v0/management/model-definitions/$channel',
          );
          collectResponse(await _get(uri), channel);
        } on CpaManagementException catch (error) {
          if (firstError == null ||
              firstError!.error == CpaManagementError.notFound) {
            firstError = error;
          }
        }
      }
    }

    if (!receivedList && firstError != null) throw firstError!;

    final result = modelsByKey.values.toList()
      ..sort((a, b) {
        final p = (a.ownedBy ?? '').toLowerCase().compareTo(
          (b.ownedBy ?? '').toLowerCase(),
        );
        if (p != 0) return p;
        return a.id.toLowerCase().compareTo(b.id.toLowerCase());
      });
    return result;
  }

  static String _normalizeCpaChannel(String provider) =>
      switch (provider.trim().toLowerCase()) {
        'openai' || 'chatgpt' => 'codex',
        'anthropic' => 'claude',
        'google' || 'gemini-cli' => 'gemini',
        final other => other,
      };

  Future<List<CpaAccountQuota>> fetchQuotas(
    List<CpaAuthFile> accounts, {
    void Function(int index, CpaAccountQuota accountQuota)? onAccount,
  }) async {
    final results = List<CpaAccountQuota?>.filled(accounts.length, null);
    var nextIndex = 0;
    final workerCount = accounts.length < 3 ? accounts.length : 3;

    Future<void> worker() async {
      while (true) {
        final index = nextIndex++;
        if (index >= accounts.length) return;
        final accountQuota = await fetchAccountQuota(accounts[index]);
        results[index] = accountQuota;
        onAccount?.call(index, accountQuota);
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    return results.cast<CpaAccountQuota>();
  }

  Future<CpaAccountQuota> fetchAccountQuota(CpaAuthFile account) async {
    final provider = account.quotaProvider;
    if (provider == null) {
      return CpaAccountQuota(
        account: account,
        quota: const CpaQuotaInfo.unsupported(),
      );
    }
    if (!account.canQueryQuota) {
      return CpaAccountQuota(
        account: account,
        quota: CpaQuotaInfo.unavailable(provider: provider),
      );
    }

    try {
      final quota = switch (provider) {
        CpaQuotaProvider.codex => await _fetchCodexQuota(account),
        CpaQuotaProvider.claude => await _fetchClaudeQuota(account),
        CpaQuotaProvider.kimi => await _fetchKimiQuota(account),
        CpaQuotaProvider.antigravity => await _fetchAntigravityQuota(account),
        CpaQuotaProvider.xai => await _fetchXaiQuota(account),
      };
      return CpaAccountQuota(account: account, quota: quota);
    } on CpaManagementException catch (error) {
      final isGlobalConfigurationError =
          error.error == CpaManagementError.invalidBaseUrl ||
          error.error == CpaManagementError.unauthorized ||
          error.error == CpaManagementError.notFound;
      if (isGlobalConfigurationError) rethrow;
      return CpaAccountQuota(
        account: account,
        quota: CpaQuotaInfo.error(provider: provider),
      );
    } on _CpaQuotaDataException catch (error) {
      return CpaAccountQuota(
        account: account,
        quota: CpaQuotaInfo.error(
          provider: provider,
          errorStatus: error.statusCode,
          errorMessage: error.message,
        ),
      );
    } on Object {
      return CpaAccountQuota(
        account: account,
        quota: CpaQuotaInfo.error(provider: provider),
      );
    }
  }

  /// Consumes one Codex rate-limit reset credit for [account], then re-fetches
  /// its quota snapshot.
  Future<CpaAccountQuota> resetCodexQuota(CpaAuthFile account) async {
    if (account.authIndex.isEmpty) {
      throw const CpaActionException('Missing auth index');
    }
    final headers = _buildCodexHeaders(account);
    final response = await _callProvider(
      account: account,
      method: 'POST',
      url: _codexResetCreditsConsumeUrl,
      headers: headers,
      data: jsonEncode({'redeem_request_id': _generateUuidV4()}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CpaActionException(
        _extractApiCallError(response),
        statusCode: response.statusCode,
      );
    }
    final payload = _jsonMap(response.body);
    final code = _stringValue(payload?['code']);
    if (code != 'reset' && code != 'already_redeemed') {
      throw const CpaActionException('Reset was not confirmed by Codex');
    }
    return fetchAccountQuota(account);
  }

  /// Writes the account-user Codex "use credits after the usage limit" setting
  /// (`can_consume_personal_credits_chatpass`) and returns the confirmed value.
  Future<bool> setCodexCreditOverage(CpaAuthFile account, bool enabled) async {
    if (account.authIndex.isEmpty || account.chatgptAccountId.isEmpty) {
      throw const CpaActionException('Missing account metadata');
    }
    final headers = _buildCodexHeaders(account);
    final url =
        '$_codexAccountUserSettingUrl?feature=$_codexCreditOverageFeature&value=$enabled';
    final response = await _callProvider(
      account: account,
      method: 'PATCH',
      url: url,
      headers: headers,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CpaActionException(
        _extractApiCallError(response),
        statusCode: response.statusCode,
      );
    }
    final payload = _jsonMap(response.body);
    final confirmed = payload?[_codexCreditOverageFeature];
    if (confirmed is bool && confirmed == enabled) {
      return confirmed;
    }
    throw CpaActionException(
      _extractApiCallError(response),
      statusCode: response.statusCode,
    );
  }

  Future<_CpaApiCallResponse> _callProvider({
    required CpaAuthFile account,
    required String method,
    required String url,
    required Map<String, String> headers,
    String? data,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final baseUri = parseBaseUrl(baseUrl);
    if (baseUri == null) {
      throw const CpaManagementException(CpaManagementError.invalidBaseUrl);
    }
    if (managementKey.trim().isEmpty) {
      throw const CpaManagementException(CpaManagementError.unauthorized);
    }

    final uri = baseUri.replace(path: '/v0/management/api-call');
    final request = <String, Object?>{
      'auth_index': account.authIndex,
      'method': method,
      'url': url,
      'header': headers,
    };
    if (data != null) request['data'] = data;
    final response = await _postJson(uri, request, timeout: timeout);
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const CpaManagementException(CpaManagementError.unauthorized);
    }
    if (response.statusCode == 404) {
      throw const CpaManagementException(CpaManagementError.notFound);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CpaManagementException(CpaManagementError.connection);
    }

    final decoded = _decodeJson(response);
    if (decoded is! Map) {
      throw const CpaManagementException(CpaManagementError.invalidResponse);
    }
    final statusCode = _intValue(
      decoded['status_code'] ?? decoded['statusCode'],
    );
    if (statusCode <= 0) {
      throw const CpaManagementException(CpaManagementError.invalidResponse);
    }
    return _CpaApiCallResponse(
      statusCode: statusCode,
      body: decoded['body'],
      headers: _parseHeaderMap(decoded['header']),
    );
  }

  Future<http.Response> _postJson(
    Uri uri,
    Map<String, Object?> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      return await _client
          .post(
            uri,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${managementKey.trim()}',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on Object {
      throw const CpaManagementException(CpaManagementError.connection);
    }
  }

  Map<String, String> _buildCodexHeaders(CpaAuthFile account) {
    final headers = <String, String>{..._codexRequestHeaders};
    if (account.chatgptAccountId.isNotEmpty) {
      headers['Chatgpt-Account-Id'] = account.chatgptAccountId;
    }
    return headers;
  }

  Future<DateTime?> _fetchCodexSubscriptionActiveUntil(
    CpaAuthFile account,
    Map<String, String> headers,
  ) async {
    if (account.chatgptAccountId.isEmpty) return null;
    try {
      final response = await _callProvider(
        account: account,
        method: 'GET',
        url:
            '$_codexSubscriptionUrl?account_id=${Uri.encodeQueryComponent(account.chatgptAccountId)}',
        headers: headers,
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final payload = _jsonMap(response.body);
      if (payload == null) return null;
      return _timestamp(payload['active_until'] ?? payload['activeUntil']);
    } on CpaManagementException {
      return null;
    } on Object {
      return null;
    }
  }

  Future<_CodexResetCreditsResult> _fetchCodexResetCredits(
    CpaAuthFile account,
    Map<String, String> headers,
  ) async {
    try {
      final response = await _callProvider(
        account: account,
        method: 'GET',
        url: _codexResetCreditsUrl,
        headers: {
          ...headers,
          'Accept': 'application/json',
          'OpenAI-Beta': 'codex-1',
          'Originator': 'Codex Desktop',
        },
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _CodexResetCreditsResult(error: _extractApiCallError(response));
      }
      return _parseCodexResetCredits(response.body);
    } on Object {
      return const _CodexResetCreditsResult();
    }
  }

  Future<CpaQuotaInfo> _fetchCodexQuota(CpaAuthFile account) async {
    final headers = _buildCodexHeaders(account);

    final usageFuture = _callProvider(
      account: account,
      method: 'GET',
      url: _codexUsageUrl,
      headers: headers,
    );
    final subscriptionFuture = _fetchCodexSubscriptionActiveUntil(
      account,
      headers,
    );
    final resetCreditsFuture = _fetchCodexResetCredits(account, headers);

    final response = await usageFuture;
    _ensureProviderSuccess(response);
    final payload = _jsonMap(response.body);
    if (payload == null) throw const _CpaQuotaDataException();

    final liveActiveUntil = await subscriptionFuture;
    final liveResetCredits = await resetCreditsFuture;

    final windows = <CpaQuotaWindow>[];
    _appendClassifiedCodexWindows(
      windows,
      _jsonMap(payload['rate_limit'] ?? payload['rateLimit']),
      prefix: '',
      idPrefix: 'code',
    );
    _appendClassifiedCodexWindows(
      windows,
      _jsonMap(
        payload['code_review_rate_limit'] ?? payload['codeReviewRateLimit'],
      ),
      prefix: 'Code review · ',
      idPrefix: 'code-review',
    );
    final additional =
        payload['additional_rate_limits'] ?? payload['additionalRateLimits'];
    if (additional is List) {
      for (var index = 0; index < additional.length; index++) {
        final item = _jsonMap(additional[index]);
        if (item == null) continue;
        final name = _stringValue(
          item['limit_name'] ??
              item['limitName'] ??
              item['metered_feature'] ??
              item['meteredFeature'],
        );
        _appendClassifiedCodexWindows(
          windows,
          _jsonMap(item['rate_limit'] ?? item['rateLimit']),
          prefix: name.isEmpty ? 'Additional · ' : '$name · ',
          idPrefix: 'additional-$index',
        );
      }
    }

    final planTypeRaw = _stringValue(
      payload['plan_type'] ?? payload['planType'],
    ).toLowerCase();
    final planType = planTypeRaw.isNotEmpty
        ? planTypeRaw
        : (account.planType.isNotEmpty ? account.planType.toLowerCase() : null);

    final creditsMap = _jsonMap(payload['credits']);
    final creditsUnlimited = creditsMap?['unlimited'] == true;
    final rawBalance = creditsMap?['balance'];
    String? creditBalance;
    if (rawBalance is num && rawBalance.isFinite) {
      creditBalance = rawBalance == rawBalance.roundToDouble()
          ? rawBalance.toInt().toString()
          : rawBalance.toString();
    } else if (rawBalance is String) {
      final trimmed = rawBalance.trim();
      if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(trimmed)) {
        creditBalance = trimmed;
      }
    }

    final usageResetCredits = _parseCodexResetCredits(
      payload['rate_limit_reset_credits'] ?? payload['rateLimitResetCredits'],
    );
    final sortedCredits = [...liveResetCredits.credits]
      ..sort((a, b) {
        final aMs = a.expiresAt?.millisecondsSinceEpoch ?? 1 << 62;
        final bMs = b.expiresAt?.millisecondsSinceEpoch ?? 1 << 62;
        return aMs.compareTo(bMs);
      });
    final availableCount =
        liveResetCredits.availableCount ??
        (sortedCredits.isNotEmpty ? sortedCredits.length : null) ??
        usageResetCredits.availableCount;

    final subscriptionActiveUntil =
        liveActiveUntil ?? account.subscriptionActiveUntil;

    if (windows.isEmpty && planType == null && creditBalance == null) {
      throw const _CpaQuotaDataException();
    }

    final codexQuota = CpaCodexQuota(
      planType: planType,
      subscriptionActiveUntil: subscriptionActiveUntil,
      creditBalance: creditBalance,
      creditsUnlimited: creditsUnlimited,
      resetCreditsAvailableCount: availableCount,
      resetCredits: sortedCredits,
      resetCreditsError: liveResetCredits.error,
    );

    return CpaQuotaInfo.loaded(
      provider: CpaQuotaProvider.codex,
      windows: windows,
      planLabel: _formatCodexPlanLabel(planType),
      planTier: _resolveCodexPlanTier(planType),
      codex: codexQuota,
    );
  }

  Future<String?> _fetchClaudePlanCode(CpaAuthFile account) async {
    try {
      final response = await _callProvider(
        account: account,
        method: 'GET',
        url: _claudeProfileUrl,
        headers: _claudeRequestHeaders,
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final profile = _jsonMap(response.body);
      if (profile == null) return null;

      final org = _jsonMap(profile['organization']);
      final acct = _jsonMap(profile['account']);
      final orgType = _stringValue(org?['organization_type']).toLowerCase();
      final subStatus = _stringValue(org?['subscription_status']).toLowerCase();
      if (orgType == 'claude_team' && subStatus == 'active') {
        return 'team';
      }
      final rateTier = _stringValue(
        org?['rate_limit_tier'] ?? org?['rateLimitTier'],
      ).toLowerCase();
      if (rateTier.endsWith('claude_max_20x')) return 'max20';
      if (rateTier.endsWith('claude_max_5x')) return 'max5';
      if (_nullableBoolValue(acct?['has_claude_max']) == true) return 'max';
      if (_nullableBoolValue(acct?['has_claude_pro']) == true) return 'pro';
      if (_nullableBoolValue(acct?['has_claude_max']) == false &&
          _nullableBoolValue(acct?['has_claude_pro']) == false) {
        return 'free';
      }
      return null;
    } on Object {
      return null;
    }
  }

  Future<CpaQuotaInfo> _fetchClaudeQuota(CpaAuthFile account) async {
    final usageFuture = _callProvider(
      account: account,
      method: 'GET',
      url: _claudeUsageUrl,
      headers: {..._claudeRequestHeaders, 'Accept': 'application/json'},
    );
    final profileFuture = _fetchClaudePlanCode(account);

    final response = await usageFuture;
    _ensureProviderSuccess(response);
    final payload = _jsonMap(response.body);
    if (payload == null) throw const _CpaQuotaDataException();

    final planCode = await profileFuture;

    final windows = <CpaQuotaWindow>[];
    const namedWindows = {
      'five_hour': '5-hour',
      'seven_day': '7-day',
      'seven_day_oauth_apps': '7-day · OAuth apps',
      'seven_day_opus': '7-day · Opus',
      'seven_day_sonnet': '7-day · Sonnet',
      'seven_day_cowork': '7-day · Cowork',
    };
    for (final entry in namedWindows.entries) {
      final window = _jsonMap(payload[entry.key]);
      if (window == null) continue;
      final usedPercent = _numberValue(window['utilization']);
      final resetAt = _timestamp(window['resets_at'] ?? window['resetsAt']);
      if (usedPercent == null && resetAt == null) continue;
      windows.add(
        CpaQuotaWindow(
          id: entry.key,
          label: entry.value,
          usedPercent: _clampPercent(usedPercent),
          resetAt: resetAt,
        ),
      );
    }

    var addedFable = false;
    final limits = payload['limits'];
    if (limits is List) {
      for (final item in limits) {
        final limit = _jsonMap(item);
        final scope = _jsonMap(limit?['scope']);
        final model = _jsonMap(scope?['model']);
        final modelName = _stringValue(
          model?['display_name'] ?? model?['displayName'],
        );
        final kind = _stringValue(limit?['kind']).toLowerCase();
        final percent = _numberValue(limit?['percent']);
        if (!kind.contains('weekly') ||
            !{'fable', 'fable 5'}.contains(modelName.toLowerCase()) ||
            percent == null) {
          continue;
        }
        addedFable = true;
        windows.add(
          CpaQuotaWindow(
            id: 'seven-day-fable',
            label: '7-day · Fable',
            usedPercent: _clampPercent(percent),
            resetAt: _timestamp(limit?['resets_at'] ?? limit?['resetsAt']),
          ),
        );
      }
    }
    if (!addedFable) {
      final iguana = _jsonMap(payload['iguana_necktie']);
      if (iguana != null) {
        final usedPercent = _numberValue(iguana['utilization']);
        final resetAt = _timestamp(iguana['resets_at'] ?? iguana['resetsAt']);
        if (usedPercent != null || resetAt != null) {
          windows.add(
            CpaQuotaWindow(
              id: 'seven-day-fable',
              label: '7-day · Fable',
              usedPercent: _clampPercent(usedPercent),
              resetAt: resetAt,
            ),
          );
        }
      }
    }

    CpaClaudeExtraUsage? extraUsage;
    final extraRaw = _jsonMap(payload['extra_usage'] ?? payload['extraUsage']);
    if (extraRaw != null) {
      final isEnabled = _nullableBoolValue(
        extraRaw['is_enabled'] ?? extraRaw['isEnabled'],
      );
      final monthlyLimit = _numberValue(
        extraRaw['monthly_limit'] ?? extraRaw['monthlyLimit'],
      );
      final usedCredits = _numberValue(
        extraRaw['used_credits'] ?? extraRaw['usedCredits'],
      );
      final utilization = _numberValue(extraRaw['utilization']);
      final currency = _stringValue(extraRaw['currency']);
      final disabledReason = _stringValue(
        extraRaw['disabled_reason'] ?? extraRaw['disabledReason'],
      );
      extraUsage = CpaClaudeExtraUsage(
        isEnabled: isEnabled,
        monthlyLimitCents: monthlyLimit,
        usedCreditsCents: usedCredits,
        utilization: _clampPercent(utilization),
        currency: currency.isEmpty ? 'USD' : currency,
        spendLimitReached: _boolValue(
          extraRaw['spend_limit_reached'] ?? extraRaw['spendLimitReached'],
        ),
        disabledReason: disabledReason.isEmpty ? null : disabledReason,
      );
    }

    if (windows.isEmpty && extraUsage == null) {
      throw const _CpaQuotaDataException();
    }

    final (planLabel, planTier) = _formatClaudePlan(planCode);
    return CpaQuotaInfo.loaded(
      provider: CpaQuotaProvider.claude,
      windows: windows,
      planLabel: planLabel,
      planTier: planTier,
      claude: CpaClaudeQuota(planCode: planCode, extraUsage: extraUsage),
    );
  }

  Future<CpaQuotaInfo> _fetchKimiQuota(CpaAuthFile account) async {
    final response = await _callProvider(
      account: account,
      method: 'GET',
      url: _kimiUsageUrl,
      headers: _kimiRequestHeaders,
    );
    _ensureProviderSuccess(response);
    final payload = _jsonMap(response.body);
    if (payload == null) throw const _CpaQuotaDataException();

    final windows = <CpaQuotaWindow>[];
    final limits = payload['limits'];
    if (limits is List) {
      for (var index = 0; index < limits.length; index++) {
        final item = _jsonMap(limits[index]);
        if (item == null) continue;
        final detail = _jsonMap(item['detail']) ?? item;
        final windowMap = _jsonMap(item['window']) ?? const {};
        final used = _numberValue(detail['used'] ?? item['used']);
        final limit = _numberValue(detail['limit'] ?? item['limit']);
        final remaining = _numberValue(
          detail['remaining'] ?? item['remaining'],
        );
        final resolvedUsed =
            used ??
            (remaining != null && limit != null ? limit - remaining : null);
        if (resolvedUsed == null && limit == null) continue;
        final explicitLabel = _stringValue(
          item['name'] ??
              item['title'] ??
              item['scope'] ??
              detail['name'] ??
              detail['title'],
        );
        final duration = _numberValue(
          windowMap['duration'] ?? item['duration'] ?? detail['duration'],
        );
        final timeUnit = _stringValue(
          windowMap['timeUnit'] ?? item['timeUnit'] ?? detail['timeUnit'],
        );
        final label = explicitLabel.isNotEmpty
            ? explicitLabel
            : (duration != null && duration > 0
                  ? _formatKimiDurationWindow(duration.toInt(), timeUnit)
                  : 'Limit ${index + 1}');
        windows.add(
          CpaQuotaWindow(
            id: 'limit-$index',
            label: label,
            usedPercent: resolvedUsed != null && limit != null && limit > 0
                ? _clampPercent(resolvedUsed / limit * 100)
                : (resolvedUsed != null && resolvedUsed > 0 ? 100 : null),
            usedValue: resolvedUsed,
            limitValue: limit,
            resetAt: _kimiResetAt(detail, item),
          ),
        );
      }
    }

    final usage = _jsonMap(payload['usage']);
    if (usage != null) {
      final used = _numberValue(usage['used']);
      final limit = _numberValue(usage['limit']);
      final remaining = _numberValue(usage['remaining']);
      final resolvedUsed =
          used ??
          (remaining != null && limit != null ? limit - remaining : null);
      if (resolvedUsed != null || limit != null) {
        windows.add(
          CpaQuotaWindow(
            id: 'summary',
            label: 'weekly',
            usedPercent: resolvedUsed != null && limit != null && limit > 0
                ? _clampPercent(resolvedUsed / limit * 100)
                : null,
            usedValue: resolvedUsed,
            limitValue: limit,
            resetAt: _kimiResetAt(usage, usage),
          ),
        );
      }
    }

    final usages = _jsonMap(payload['usages']);
    final monthly = _jsonMap(usages?['limit_month_total']);
    final monthlyRatio = _numberValue(monthly?['used_ratio']);
    if (monthly != null && monthlyRatio != null) {
      final usedPct = (monthlyRatio * 100).clamp(0, 100).toDouble();
      windows.add(
        CpaQuotaWindow(
          id: 'monthly',
          label: 'monthly',
          usedPercent: usedPct,
          usedValue: usedPct.roundToDouble(),
          limitValue: 100,
          resetAt: _kimiResetAt(monthly, monthly),
        ),
      );
    }

    if (windows.isEmpty) throw const _CpaQuotaDataException();
    return CpaQuotaInfo.loaded(
      provider: CpaQuotaProvider.kimi,
      windows: windows,
    );
  }

  Future<({String? planCode, String? tierName})?> _fetchAntigravitySubscription(
    CpaAuthFile account,
  ) async {
    try {
      final response = await _callProvider(
        account: account,
        method: 'POST',
        url: _antigravityCodeAssistUrl,
        headers: _antigravityRequestHeaders,
        data: jsonEncode({
          'metadata': {'ideType': 'ANTIGRAVITY'},
        }),
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final payload = _jsonMap(response.body);
      if (payload == null) return null;
      final currentTier = _jsonMap(
        payload['currentTier'] ?? payload['current_tier'],
      );
      final paidTier = _jsonMap(payload['paidTier'] ?? payload['paid_tier']);
      final paidId = _stringValue(paidTier?['id']);
      final effectiveTier = paidId.isNotEmpty ? paidTier : currentTier;
      final tierId = _stringValue(effectiveTier?['id']);
      final tierName = _stringValue(effectiveTier?['name']);
      if (tierId.isEmpty && tierName.isEmpty) return null;

      final planCode = switch (tierId) {
        'free-tier' => 'free',
        'g1-pro-tier' => 'pro',
        'g1-ultra-tier' => 'ultra',
        'g1-ultra-lite-tier' => 'ultra-lite',
        _ => null,
      };
      return (planCode: planCode, tierName: tierName.isEmpty ? null : tierName);
    } on Object {
      return null;
    }
  }

  Future<CpaQuotaInfo> _fetchAntigravityQuota(CpaAuthFile account) async {
    if (account.projectId.isEmpty) {
      throw const _CpaQuotaDataException(message: 'Missing project ID');
    }

    final subscriptionFuture = _fetchAntigravitySubscription(account);
    final requestBody = jsonEncode({'project': account.projectId});

    var hadSuccess = false;
    int? lastStatus;
    String? lastError;
    int? serverTimeOffsetMs;
    final collectedGroups = <String, _MutableAntigravityGroup>{};

    for (final url in _antigravityQuotaUrls) {
      try {
        final response = await _callProvider(
          account: account,
          method: 'POST',
          url: url,
          headers: _antigravityRequestHeaders,
          data: requestBody,
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          lastStatus = response.statusCode;
          lastError = _extractApiCallError(response);
          continue;
        }
        hadSuccess = true;
        final payload = _jsonMap(response.body);
        final groups = _parseAntigravityGroups(payload);
        if (groups.isEmpty) continue;

        if (collectedGroups.isEmpty) {
          serverTimeOffsetMs = _resolveServerTimeOffsetMs(response.headers);
        }

        for (final group in groups) {
          final existing = collectedGroups[group.id];
          if (existing == null) {
            collectedGroups[group.id] = _MutableAntigravityGroup(
              id: group.id,
              label: group.label,
              description: group.description,
              models: group.models,
              buckets: [...group.buckets],
            );
          } else {
            final seenIds = existing.buckets.map((b) => b.id).toSet();
            existing.buckets.addAll(
              group.buckets.where((b) => !seenIds.contains(b.id)),
            );
            existing.buckets.sort(_compareAntigravityBuckets);
          }
        }

        // Daily hosts can return a partial Claude/GPT-only summary. Keep
        // querying fallback hosts and merging buckets until a Gemini pool is
        // present.
        final hasGemini = collectedGroups.values.any(
          (group) => group.buckets.any(
            (bucket) => bucket.id.toLowerCase().startsWith('gemini-'),
          ),
        );
        if (hasGemini) break;
      } on CpaManagementException {
        rethrow;
      } on Object {
        // Try the next official endpoint variant.
      }
    }

    if (!hadSuccess) {
      throw _CpaQuotaDataException(statusCode: lastStatus, message: lastError);
    }

    final subscription = await subscriptionFuture;
    final groups = collectedGroups.values
        .map(
          (g) => CpaAntigravityGroup(
            id: g.id,
            label: g.label,
            description: g.description,
            models: g.models,
            buckets: g.buckets,
          ),
        )
        .toList(growable: false);

    // Put Gemini group before Claude/GPT group for consistent ordering.
    groups.sort((a, b) {
      int order(CpaAntigravityGroup g) {
        final key = resolveAntigravityGroupKey(g.label);
        if (key == 'gemini') return 0;
        if (key == 'claude_gpt') return 1;
        return 2;
      }

      final diff = order(a).compareTo(order(b));
      return diff != 0 ? diff : a.label.compareTo(b.label);
    });

    final windows = <CpaQuotaWindow>[
      for (final group in groups)
        for (final bucket in group.buckets)
          CpaQuotaWindow(
            id: bucket.id,
            label: [
              group.label,
              bucket.label,
            ].where((s) => s.isNotEmpty).join(' · '),
            usedPercent: bucket.usedPercent,
            resetAt: bucket.resetAt,
          ),
    ];

    final (planLabel, planTier) = _formatAntigravityPlan(
      subscription?.planCode,
      subscription?.tierName,
    );

    return CpaQuotaInfo.loaded(
      provider: CpaQuotaProvider.antigravity,
      windows: windows,
      planLabel: planLabel,
      planTier: planTier,
      antigravity: CpaAntigravityQuota(
        groups: groups,
        planCode: subscription?.planCode,
        tierName: subscription?.tierName,
        serverTimeOffsetMs: serverTimeOffsetMs,
      ),
    );
  }

  Map<String, String> _buildXaiHeaders(CpaAuthFile account) {
    final headers = <String, String>{..._xaiRequestHeaders};
    if (account.xaiUserId.isNotEmpty) {
      headers['x-userid'] = account.xaiUserId;
    }
    return headers;
  }

  Future<({CpaXaiQuota? summary, int? statusCode, String? error})>
  _fetchXaiBillingEndpoint(
    CpaAuthFile account,
    String url,
    Map<String, String> headers,
  ) async {
    try {
      final response = await _callProvider(
        account: account,
        method: 'GET',
        url: url,
        headers: headers,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return (
          summary: null,
          statusCode: response.statusCode,
          error: _extractApiCallError(response),
        );
      }
      final payload = _jsonMap(response.body);
      final config = _jsonMap(payload?['config']) ?? payload;
      return (
        summary: _parseXaiBillingSummary(config),
        statusCode: response.statusCode,
        error: null,
      );
    } on CpaManagementException {
      rethrow;
    } on Object {
      return (summary: null, statusCode: null, error: null);
    }
  }

  Future<({String label, CpaPlanTier tier})?> _fetchXaiSubscription(
    CpaAuthFile account,
  ) async {
    Future<Map<String, dynamic>?> fetchMap(String url) async {
      try {
        final res = await _callProvider(
          account: account,
          method: 'GET',
          url: url,
          headers: _xaiRequestHeaders,
          timeout: const Duration(seconds: 8),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) return null;
        return _jsonMap(res.body);
      } on Object {
        return null;
      }
    }

    final results = await Future.wait([
      fetchMap(_xaiUserUrl),
      fetchMap(_xaiSettingsUrl),
    ]);
    final user = results[0];
    final settings = results[1];
    final tier = _stringValue(
      user?['subscriptionTier'] ?? user?['subscription_tier'],
    );
    final display = _stringValue(
      settings?['subscription_tier_display'] ??
          settings?['subscriptionTierDisplay'],
    );
    final label = display.isNotEmpty ? display : tier;
    if (label.isEmpty) return null;
    final key = '$display $tier'.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '',
    );
    final planTier = key.contains('heavy')
        ? CpaPlanTier.elite
        : (key.contains('supergrok') || key.contains('premium'))
        ? CpaPlanTier.premium
        : CpaPlanTier.plain;
    return (label: label, tier: planTier);
  }

  Future<CpaQuotaInfo?> _tryFetchXaiPaidHealth(CpaAuthFile account) async {
    try {
      final response = await _callProvider(
        account: account,
        method: 'GET',
        url: _xaiApiMeUrl,
        headers: _xaiApiRequestHeaders,
        timeout: const Duration(seconds: 10),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      const xai = CpaXaiQuota(
        isPaidHealth: true,
        planLabel: 'Paid',
        planTier: CpaPlanTier.plain,
      );
      return const CpaQuotaInfo.loaded(
        provider: CpaQuotaProvider.xai,
        windows: [],
        planLabel: 'Paid',
        xai: xai,
      );
    } on Object {
      return null;
    }
  }

  Future<CpaQuotaInfo> _fetchXaiQuota(CpaAuthFile account) async {
    if (account.isPaidXai) {
      final paid = await _tryFetchXaiPaidHealth(account);
      if (paid != null) return paid;
    }

    final headers = _buildXaiHeaders(account);
    final weeklyFuture = _fetchXaiBillingEndpoint(
      account,
      _xaiWeeklyBillingUrl,
      headers,
    );
    final monthlyFuture = _fetchXaiBillingEndpoint(
      account,
      _xaiMonthlyBillingUrl,
      headers,
    );
    final subscriptionFuture = _fetchXaiSubscription(account);

    final weeklyRes = await weeklyFuture;
    final monthlyRes = await monthlyFuture;
    final subscription = await subscriptionFuture;

    var merged = _mergeXaiBilling(weeklyRes.summary, monthlyRes.summary);
    if (merged == null) {
      final paidFallback = await _tryFetchXaiPaidHealth(account);
      if (paidFallback != null) return paidFallback;
      throw _CpaQuotaDataException(
        statusCode: weeklyRes.statusCode ?? monthlyRes.statusCode,
        message: weeklyRes.error ?? monthlyRes.error,
      );
    }

    if (subscription != null) {
      merged = CpaXaiQuota(
        isPaidHealth: merged.isPaidHealth,
        planLabel: subscription.label,
        planTier: subscription.tier,
        periodType: merged.periodType,
        usagePercent: merged.usagePercent,
        periodEnd: merged.periodEnd,
        productUsage: merged.productUsage,
        monthlyLimitCents: merged.monthlyLimitCents,
        usedCents: merged.usedCents,
        includedUsedCents: merged.includedUsedCents,
        monthlyUsedPercent: merged.monthlyUsedPercent,
        onDemandCapCents: merged.onDemandCapCents,
        onDemandUsedCents: merged.onDemandUsedCents,
        onDemandUsedPercent: merged.onDemandUsedPercent,
        prepaidBalanceCents: merged.prepaidBalanceCents,
        billingPeriodEnd: merged.billingPeriodEnd,
      );
    }

    final windows = <CpaQuotaWindow>[];
    if (merged.periodType == 'weekly' ||
        merged.usagePercent != null ||
        merged.productUsage.isNotEmpty) {
      windows.add(
        CpaQuotaWindow(
          id: 'xai:weekly',
          label: merged.periodType == 'monthly' ? 'monthly' : 'weekly',
          usedPercent: _clampPercent(merged.usagePercent),
          resetAt: merged.periodEnd,
        ),
      );
    }
    if (merged.monthlyUsedPercent != null) {
      windows.add(
        CpaQuotaWindow(
          id: 'xai:monthly',
          label: 'monthly',
          usedPercent: _clampPercent(merged.monthlyUsedPercent),
          resetAt: merged.billingPeriodEnd,
        ),
      );
    }

    return CpaQuotaInfo.loaded(
      provider: CpaQuotaProvider.xai,
      windows: windows,
      planLabel: merged.planLabel,
      planTier: merged.planTier,
      xai: merged,
    );
  }

  void _appendClassifiedCodexWindows(
    List<CpaQuotaWindow> windows,
    Map<String, dynamic>? rateLimit, {
    required String prefix,
    required String idPrefix,
  }) {
    if (rateLimit == null) return;
    const fiveHourSeconds = 18000;
    const weekSeconds = 604800;
    const minMonthSeconds = 28 * 24 * 60 * 60;
    const maxMonthSeconds = 31 * 24 * 60 * 60;

    final allowed = rateLimit['allowed'];
    final limitReached =
        rateLimit['limit_reached'] ?? rateLimit['limitReached'];
    final primaryWindow = _jsonMap(
      rateLimit['primary_window'] ?? rateLimit['primaryWindow'],
    );
    final secondaryWindow = _jsonMap(
      rateLimit['secondary_window'] ?? rateLimit['secondaryWindow'],
    );

    double? secondsOf(Map<String, dynamic>? w) =>
        _numberValue(w?['limit_window_seconds'] ?? w?['limitWindowSeconds']);

    bool isMonthly(Map<String, dynamic>? w) {
      final s = secondsOf(w);
      return s != null && s >= minMonthSeconds && s <= maxMonthSeconds;
    }

    Map<String, dynamic>? fiveHourWindow;
    Map<String, dynamic>? longWindow;

    for (final w in [primaryWindow, secondaryWindow]) {
      if (w == null) continue;
      final s = secondsOf(w);
      if (s != null &&
          (s - fiveHourSeconds).abs() < 1 &&
          fiveHourWindow == null) {
        fiveHourWindow = w;
      } else if (((s != null && (s - weekSeconds).abs() < 1) || isMonthly(w)) &&
          longWindow == null) {
        longWindow = w;
      }
    }
    fiveHourWindow ??=
        primaryWindow != null && !identical(primaryWindow, longWindow)
        ? primaryWindow
        : null;
    longWindow ??=
        secondaryWindow != null && !identical(secondaryWindow, fiveHourWindow)
        ? secondaryWindow
        : null;

    _appendCodexWindow(
      windows,
      fiveHourWindow,
      id: '$idPrefix-five-hour',
      label: '${prefix}5-hour',
      allowed: allowed,
      limitReached: limitReached,
    );
    _appendCodexWindow(
      windows,
      longWindow,
      id: isMonthly(longWindow) ? '$idPrefix-monthly' : '$idPrefix-weekly',
      label: isMonthly(longWindow) ? '${prefix}monthly' : '${prefix}7-day',
      allowed: allowed,
      limitReached: limitReached,
    );
  }

  void _appendCodexWindow(
    List<CpaQuotaWindow> windows,
    Map<String, dynamic>? window, {
    required String id,
    required String label,
    required Object? allowed,
    required Object? limitReached,
  }) {
    if (window == null) return;
    final used = _numberValue(window['used_percent'] ?? window['usedPercent']);
    final isLimitReached =
        _boolValue(limitReached) || _isExplicitlyFalse(allowed);
    final resetAt =
        _timestamp(window['reset_at'] ?? window['resetAt']) ??
        _relativeTimestamp(
          window['reset_after_seconds'] ?? window['resetAfterSeconds'],
        );
    if (used == null && !isLimitReached && resetAt == null) return;
    windows.add(
      CpaQuotaWindow(
        id: id,
        label: label,
        usedPercent: _clampPercent(used ?? (isLimitReached ? 100 : null)),
        resetAt: resetAt,
      ),
    );
  }

  List<CpaAntigravityGroup> _parseAntigravityGroups(
    Map<String, dynamic>? payload,
  ) {
    final result = <CpaAntigravityGroup>[];
    final groups = payload?['groups'];
    if (groups is! List) return result;

    for (var groupIndex = 0; groupIndex < groups.length; groupIndex++) {
      final group = _jsonMap(groups[groupIndex]);
      if (group == null) continue;
      final rawBuckets = group['buckets'];
      if (rawBuckets is! List) continue;

      final groupLabel = _stringValue(
        group['displayName'] ?? group['display_name'],
      );
      final resolvedGroupLabel = groupLabel.isEmpty
          ? 'Quota Group ${groupIndex + 1}'
          : groupLabel;
      final groupId = _toStableId(
        resolvedGroupLabel,
        'quota-group-${groupIndex + 1}',
      );
      final description = _stringValue(group['description']);
      final models = resolveAntigravityGroupModels(
        resolvedGroupLabel,
        description.isEmpty ? null : description,
      );

      final parsedBuckets = <CpaAntigravityBucket>[];
      for (
        var bucketIndex = 0;
        bucketIndex < rawBuckets.length;
        bucketIndex++
      ) {
        final bucket = _jsonMap(rawBuckets[bucketIndex]);
        if (bucket == null) continue;
        final remaining = _quotaFraction(
          bucket['remainingFraction'] ?? bucket['remaining_fraction'],
        );
        if (remaining == null) continue;

        final window = _stringValue(bucket['window']);
        final rawId = _stringValue(bucket['bucketId'] ?? bucket['bucket_id']);
        final id = rawId.isNotEmpty
            ? rawId
            : '$groupId-${window.isEmpty ? 'bucket' : window}-${bucketIndex + 1}';
        final bucketLabel = _stringValue(
          bucket['displayName'] ??
              bucket['display_name'] ??
              bucket['description'] ??
              (window.isNotEmpty ? window : id),
        );
        final bucketDescription = _stringValue(bucket['description']);
        parsedBuckets.add(
          CpaAntigravityBucket(
            id: id,
            label: bucketLabel.isEmpty ? id : bucketLabel,
            window: window.isEmpty ? null : window,
            remainingFraction: remaining.clamp(0, 1).toDouble(),
            resetAt: _timestamp(bucket['resetTime'] ?? bucket['reset_time']),
            description: bucketDescription.isEmpty ? null : bucketDescription,
          ),
        );
      }

      if (parsedBuckets.isEmpty) continue;
      parsedBuckets.sort(_compareAntigravityBuckets);
      result.add(
        CpaAntigravityGroup(
          id: groupId,
          label: resolvedGroupLabel,
          description: description.isEmpty ? null : description,
          models: models,
          buckets: parsedBuckets,
        ),
      );
    }
    return result;
  }

  CpaXaiQuota? _parseXaiBillingSummary(Map<String, dynamic>? config) {
    if (config == null) return null;
    final currentPeriod = _jsonMap(
      config['currentPeriod'] ?? config['current_period'],
    );
    final rawPeriodType = _stringValue(currentPeriod?['type']).toLowerCase();
    final detectedPeriodType = rawPeriodType.contains('weekly')
        ? 'weekly'
        : rawPeriodType.contains('monthly')
        ? 'monthly'
        : 'unknown';

    final creditUsagePercent = _numberValue(
      config['creditUsagePercent'] ?? config['credit_usage_percent'],
    );
    final periodEnd = _timestamp(
      currentPeriod?['end'] ??
          config['billingPeriodEnd'] ??
          config['billing_period_end'],
    );
    final billingPeriodEnd = _timestamp(
      config['billingPeriodEnd'] ?? config['billing_period_end'],
    );

    final productUsage = <CpaXaiProductUsage>[];
    final rawProducts = config['productUsage'] ?? config['product_usage'];
    if (rawProducts is List) {
      for (var index = 0; index < rawProducts.length; index++) {
        final item = _jsonMap(rawProducts[index]);
        if (item == null) continue;
        final product = _stringValue(item['product']);
        final percent = _numberValue(
          item['usagePercent'] ?? item['usage_percent'],
        );
        productUsage.add(
          CpaXaiProductUsage(
            product: product.isEmpty ? 'Product ${index + 1}' : product,
            usagePercent: _clampPercent(percent),
          ),
        );
      }
    }

    final monthlyLimitCents = _xaiCents(
      config['monthlyLimit'] ?? config['monthly_limit'],
    );
    final usedCents = _xaiCents(config['used']);
    final onDemandCapCents = _xaiCents(
      config['onDemandCap'] ?? config['on_demand_cap'],
    );
    final explicitOnDemandUsedCents = _xaiCents(
      config['onDemandUsed'] ?? config['on_demand_used'],
    );
    final prepaidBalanceCents = _xaiCents(
      config['prepaidBalance'] ?? config['prepaid_balance'],
    );

    final includedUsedCents = usedCents == null
        ? null
        : (monthlyLimitCents != null && monthlyLimitCents > 0
              ? min(usedCents, monthlyLimitCents)
              : usedCents);
    final derivedOnDemandUsed = usedCents != null && monthlyLimitCents != null
        ? max(0.0, usedCents - monthlyLimitCents)
        : null;
    final onDemandUsedCents = explicitOnDemandUsedCents ?? derivedOnDemandUsed;
    final monthlyUsedPercent =
        monthlyLimitCents != null &&
            monthlyLimitCents > 0 &&
            includedUsedCents != null
        ? _clampPercent(includedUsedCents / monthlyLimitCents * 100)
        : null;
    final onDemandUsedPercent =
        onDemandCapCents != null &&
            onDemandCapCents > 0 &&
            onDemandUsedCents != null
        ? _clampPercent(onDemandUsedCents / onDemandCapCents * 100)
        : null;

    final hasWeeklyData =
        creditUsagePercent != null ||
        detectedPeriodType == 'weekly' ||
        productUsage.isNotEmpty;
    final hasMonthlyData =
        monthlyLimitCents != null ||
        usedCents != null ||
        (!hasWeeklyData &&
            (onDemandCapCents != null || billingPeriodEnd != null));

    if (!hasWeeklyData && !hasMonthlyData) return null;

    return CpaXaiQuota(
      periodType: hasWeeklyData
          ? (detectedPeriodType == 'unknown' ? 'weekly' : detectedPeriodType)
          : 'monthly',
      usagePercent: hasWeeklyData
          ? _clampPercent(creditUsagePercent)
          : monthlyUsedPercent,
      periodEnd: hasWeeklyData ? periodEnd : billingPeriodEnd,
      productUsage: productUsage,
      monthlyLimitCents: monthlyLimitCents,
      usedCents: usedCents,
      includedUsedCents: includedUsedCents,
      monthlyUsedPercent: monthlyUsedPercent,
      onDemandCapCents: onDemandCapCents,
      onDemandUsedCents: onDemandUsedCents,
      onDemandUsedPercent: onDemandUsedPercent,
      prepaidBalanceCents: prepaidBalanceCents,
      billingPeriodEnd: hasMonthlyData ? billingPeriodEnd : null,
    );
  }

  CpaXaiQuota? _mergeXaiBilling(CpaXaiQuota? primary, CpaXaiQuota? fallback) {
    if (primary == null) return fallback;
    if (fallback == null) return primary;

    final periodSource = primary.periodType != 'unknown'
        ? primary
        : (fallback.periodType != 'unknown' ? fallback : primary);

    return CpaXaiQuota(
      periodType: periodSource.periodType,
      usagePercent: periodSource.usagePercent,
      periodEnd: periodSource.periodEnd,
      productUsage: primary.productUsage.isNotEmpty
          ? primary.productUsage
          : fallback.productUsage,
      monthlyLimitCents:
          primary.monthlyLimitCents ?? fallback.monthlyLimitCents,
      usedCents: primary.usedCents ?? fallback.usedCents,
      includedUsedCents:
          primary.includedUsedCents ?? fallback.includedUsedCents,
      monthlyUsedPercent:
          primary.monthlyUsedPercent ?? fallback.monthlyUsedPercent,
      onDemandCapCents: primary.onDemandCapCents ?? fallback.onDemandCapCents,
      onDemandUsedCents:
          primary.onDemandUsedCents ?? fallback.onDemandUsedCents,
      onDemandUsedPercent:
          primary.onDemandUsedPercent ?? fallback.onDemandUsedPercent,
      prepaidBalanceCents:
          primary.prepaidBalanceCents ?? fallback.prepaidBalanceCents,
      planLabel: primary.planLabel ?? fallback.planLabel,
      planTier: primary.planLabel != null
          ? primary.planTier
          : fallback.planTier,
      billingPeriodEnd: primary.billingPeriodEnd ?? fallback.billingPeriodEnd,
    );
  }

  DateTime? _kimiResetAt(
    Map<String, dynamic> primary,
    Map<String, dynamic> fallback,
  ) {
    final absolute =
        primary['reset_at'] ??
        primary['resetAt'] ??
        primary['reset_time'] ??
        primary['resetTime'] ??
        fallback['reset_at'] ??
        fallback['resetAt'] ??
        fallback['reset_time'] ??
        fallback['resetTime'];
    return _timestamp(absolute) ??
        _relativeTimestamp(
          primary['reset_in'] ??
              primary['resetIn'] ??
              primary['ttl'] ??
              fallback['reset_in'] ??
              fallback['resetIn'] ??
              fallback['ttl'],
        );
  }

  void _ensureProviderSuccess(_CpaApiCallResponse response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _CpaQuotaDataException(
        statusCode: response.statusCode,
        message: _extractApiCallError(response),
      );
    }
  }

  Future<http.Response> _get(Uri uri) async {
    try {
      return await _client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer ${managementKey.trim()}',
            },
          )
          .timeout(const Duration(seconds: 10));
    } on Object {
      throw const CpaManagementException(CpaManagementError.connection);
    }
  }

  Object? _decodeJson(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on Object {
      throw const CpaManagementException(CpaManagementError.invalidResponse);
    }
  }
}

class CpaModelInfo {
  final String id;
  final String? displayName;
  final String? ownedBy;

  const CpaModelInfo({required this.id, this.displayName, this.ownedBy});
}

class CpaAuthFile {
  final String id;
  final String authIndex;
  final String name;
  final String email;
  final String provider;
  final String accountType;
  final String projectId;
  final String chatgptAccountId;
  final String planType;
  final DateTime? subscriptionActiveUntil;
  final String xaiUserId;
  final bool isPaidXai;
  final String status;
  final String statusMessage;
  final String lastRefresh;
  final bool disabled;
  final bool unavailable;
  final int success;
  final int failed;
  final List<CpaRequestBucket> recentRequests;

  const CpaAuthFile({
    required this.id,
    required this.authIndex,
    required this.name,
    required this.email,
    required this.provider,
    required this.accountType,
    required this.projectId,
    required this.chatgptAccountId,
    this.planType = '',
    this.subscriptionActiveUntil,
    this.xaiUserId = '',
    this.isPaidXai = false,
    required this.status,
    required this.statusMessage,
    required this.lastRefresh,
    required this.disabled,
    required this.unavailable,
    required this.success,
    required this.failed,
    required this.recentRequests,
  });

  factory CpaAuthFile.fromJson(Map<String, dynamic> json) {
    final recentRequests = json['recent_requests'];
    final metadata = _jsonMap(json['metadata']);
    final attributes = _jsonMap(json['attributes']);
    final subscription = _jsonMap(json['subscription']);
    final metadataSub = _jsonMap(metadata?['subscription']);
    final attributesSub = _jsonMap(attributes?['subscription']);

    // Extract non-secret claims from id_token without retaining any secret token.
    final idTokenClaims = _parseIdTokenClaims(json['id_token']);
    final metadataIdTokenClaims = _parseIdTokenClaims(metadata?['id_token']);
    final attributesIdTokenClaims = _parseIdTokenClaims(
      attributes?['id_token'],
    );

    final projectId = _firstNonEmpty([
      json['project_id'],
      json['projectId'],
      metadata?['project_id'],
      metadata?['projectId'],
      attributes?['project_id'],
      attributes?['projectId'],
      attributes?['gemini_virtual_project'],
    ]);

    final chatgptAccountId = _firstNonEmpty([
      json['chatgpt_account_id'],
      json['chatgptAccountId'],
      metadata?['chatgpt_account_id'],
      metadata?['chatgptAccountId'],
      attributes?['chatgpt_account_id'],
      attributes?['chatgptAccountId'],
      idTokenClaims?['chatgpt_account_id'],
      idTokenClaims?['chatgptAccountId'],
      metadataIdTokenClaims?['chatgpt_account_id'],
      attributesIdTokenClaims?['chatgpt_account_id'],
    ]);

    final planType = _firstNonEmpty([
      json['plan_type'],
      json['planType'],
      metadata?['plan_type'],
      metadata?['planType'],
      attributes?['plan_type'],
      attributes?['planType'],
      idTokenClaims?['chatgpt_plan_type'],
      idTokenClaims?['plan_type'],
      metadataIdTokenClaims?['chatgpt_plan_type'],
      metadataIdTokenClaims?['plan_type'],
    ]).toLowerCase();

    final subscriptionActiveUntil = _firstTimestamp([
      json['chatgpt_subscription_active_until'],
      json['chatgptSubscriptionActiveUntil'],
      json['subscription_active_until'],
      json['subscriptionActiveUntil'],
      subscription?['active_until'],
      subscription?['activeUntil'],
      idTokenClaims?['chatgpt_subscription_active_until'],
      idTokenClaims?['chatgptSubscriptionActiveUntil'],
      metadata?['chatgpt_subscription_active_until'],
      metadata?['subscription_active_until'],
      metadataSub?['active_until'],
      metadataIdTokenClaims?['chatgpt_subscription_active_until'],
      attributes?['chatgpt_subscription_active_until'],
      attributes?['subscription_active_until'],
      attributesSub?['active_until'],
      attributesIdTokenClaims?['chatgpt_subscription_active_until'],
    ]);

    final oauthMap = _jsonMap(
      json['oauth'] ?? metadata?['oauth'] ?? attributes?['oauth'],
    );
    final userMap = _jsonMap(
      json['user'] ?? metadata?['user'] ?? attributes?['user'],
    );
    final xaiUserId = _firstNonEmpty([
      json['sub'],
      json['subject'],
      json['user_id'],
      json['userId'],
      metadata?['sub'],
      metadata?['subject'],
      metadata?['user_id'],
      metadata?['userId'],
      attributes?['sub'],
      attributes?['subject'],
      attributes?['user_id'],
      attributes?['userId'],
      oauthMap?['sub'],
      oauthMap?['subject'],
      userMap?['sub'],
      userMap?['id'],
    ]);

    final usesOfficialApi =
        _boolValue(json['using_api'] ?? json['usingApi']) ||
        _boolValue(metadata?['using_api'] ?? metadata?['usingApi']) ||
        _boolValue(attributes?['using_api'] ?? attributes?['usingApi']);
    final prefix = _firstNonEmpty([
      json['prefix'],
      metadata?['prefix'],
      attributes?['prefix'],
    ]).toLowerCase();
    final isPaidXai = usesOfficialApi && prefix == 'paid';

    return CpaAuthFile(
      id: _stringValue(json['id']),
      authIndex: _stringValue(json['auth_index'] ?? json['authIndex']),
      name: _stringValue(json['name']),
      email: _stringValue(json['email']),
      provider: _stringValue(json['provider']),
      accountType: _stringValue(
        json['account_type'] ?? json['type'] ?? json['provider'],
      ),
      projectId: projectId,
      chatgptAccountId: chatgptAccountId,
      planType: planType,
      subscriptionActiveUntil: subscriptionActiveUntil,
      xaiUserId: xaiUserId,
      isPaidXai: isPaidXai,
      status: _stringValue(json['status']),
      statusMessage: _stringValue(
        json['status_message'] ?? json['statusMessage'],
      ),
      lastRefresh: _stringValue(
        json['last_refresh'] ?? json['lastRefreshedAt'],
      ),
      disabled: _boolValue(json['disabled']),
      unavailable: _boolValue(json['unavailable']),
      success: _intValue(json['success']),
      failed: _intValue(json['failed']),
      recentRequests: recentRequests is List
          ? recentRequests
                .whereType<Map>()
                .map(
                  (bucket) => CpaRequestBucket.fromJson(
                    Map<String, dynamic>.from(bucket),
                  ),
                )
                .toList(growable: false)
          : const [],
    );
  }

  String get displayName {
    for (final value in [name, email, id, authIndex]) {
      if (value.isNotEmpty) return value;
    }
    return 'CPA account';
  }

  String get providerName {
    final value = provider.isNotEmpty ? provider : accountType;
    return value.isEmpty ? 'CPA' : value;
  }

  CpaQuotaProvider? get quotaProvider {
    final raw = (provider.isNotEmpty ? provider : accountType)
        .trim()
        .toLowerCase()
        .replaceAll('_', '-');
    return switch (raw) {
      'codex' || 'openai-codex' => CpaQuotaProvider.codex,
      'claude' || 'anthropic' || 'claude-code' => CpaQuotaProvider.claude,
      'kimi' => CpaQuotaProvider.kimi,
      'antigravity' => CpaQuotaProvider.antigravity,
      'xai' || 'x-ai' || 'grok' => CpaQuotaProvider.xai,
      _ => null,
    };
  }

  bool get isDisabled => disabled || status.trim().toLowerCase() == 'disabled';

  bool get isUnavailable => isDisabled || unavailable;

  /// Whether this auth file can be queried for live quota through CPA's
  /// management `api-call` proxy. Accounts marked `unavailable` because of a
  /// temporary rate-limit/quota exhaustion still have a valid `authIndex` and
  /// can report 0% remaining quota and reset timers.
  bool get canQueryQuota => !isDisabled && authIndex.isNotEmpty;

  /// True when CPA's `statusMessage` reports a quota / rate-limit exhaustion
  /// (e.g. Codex `usage_limit_reached`, Claude `rate_limit_error`, HTTP 429).
  bool get isQuotaExhaustedStatus {
    final raw = statusMessage.trim();
    if (raw.isEmpty) return false;
    final lower = raw.toLowerCase();
    if (lower.contains('usage_limit_reached') ||
        lower.contains('usage limit has been reached') ||
        lower.contains('rate_limit_exceeded') ||
        lower.contains('rate_limit_error') ||
        lower.contains('quota_exceeded') ||
        lower.contains('insufficient_quota') ||
        lower.contains('resource_exhausted') ||
        lower.contains('limit_reached')) {
      return true;
    }
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final error = decoded['error'];
          final type =
              (error is Map
                      ? (error['type'] ?? error['code'])
                      : (decoded['type'] ?? decoded['code']))
                  ?.toString()
                  .toLowerCase();
          if (type != null &&
              (type.contains('limit') || type.contains('quota'))) {
            return true;
          }
        }
      } catch (_) {}
    }
    return false;
  }

  DateTime? get lastRefreshAt => _timestamp(lastRefresh);
}

class CpaRequestBucket {
  final String time;
  final int success;
  final int failed;

  const CpaRequestBucket({
    required this.time,
    required this.success,
    required this.failed,
  });

  factory CpaRequestBucket.fromJson(Map<String, dynamic> json) {
    return CpaRequestBucket(
      time: _stringValue(json['time']),
      success: _intValue(json['success']),
      failed: _intValue(json['failed']),
    );
  }
}

/// Resolves an Antigravity group display name to a canonical key:
/// `'gemini'`, `'claude_gpt'`, or `null`.
String? resolveAntigravityGroupKey(String label) {
  final normalized = label.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return switch (normalized) {
    'gemini models' => 'gemini',
    'claude and gpt models' => 'claude_gpt',
    _ => null,
  };
}

/// Resolves an Antigravity bucket label/window to a canonical key:
/// `'five_hour'`, `'daily'`, `'weekly'`, `'monthly'`, or `null`.
String? resolveAntigravityBucketKey(String label, String? window) {
  final normalized = label.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final stripped = normalized
      .replaceFirst(RegExp(r'\s*(?:-|:)?\s*remaining$'), '')
      .trim();

  String? matchLabel(String v) => switch (v) {
    '5 hour limit' ||
    '5-hour limit' ||
    'five hour limit' ||
    'five-hour limit' => 'five_hour',
    'daily limit' => 'daily',
    'weekly limit' => 'weekly',
    'monthly limit' => 'monthly',
    _ => null,
  };

  final fromLabel = matchLabel(normalized) ?? matchLabel(stripped);
  if (fromLabel != null) return fromLabel;
  if (window == null || window.trim().isEmpty) return null;
  return switch (window.trim().toLowerCase()) {
    '5h' || 'five-hour' || 'five_hour' => 'five_hour',
    'daily' || 'day' => 'daily',
    'weekly' || 'week' => 'weekly',
    'monthly' || 'month' => 'monthly',
    _ => null,
  };
}

/// Extracts model names from an Antigravity group's description
/// (`Models within this group: ...`) and appends known shared models.
List<String> resolveAntigravityGroupModels(String label, String? description) {
  if (description == null || description.trim().isEmpty) return const [];
  final match = RegExp(
    r'^models within this group:\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(description.trim());
  if (match == null) return const [];

  final models = match
      .group(1)!
      .split(',')
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toList();
  final groupKey = resolveAntigravityGroupKey(label);
  if (groupKey == 'gemini') {
    final seen = models.map((m) => m.toLowerCase()).toSet();
    if (!seen.contains('gemini argon')) {
      models.add('Gemini Argon');
    }
  }
  return models;
}

class _MutableAntigravityGroup {
  final String id;
  final String label;
  final String? description;
  final List<String> models;
  final List<CpaAntigravityBucket> buckets;

  _MutableAntigravityGroup({
    required this.id,
    required this.label,
    required this.description,
    required this.models,
    required this.buckets,
  });
}

class _CodexResetCreditsResult {
  final int? availableCount;
  final List<CpaCodexResetCredit> credits;
  final String? error;

  const _CodexResetCreditsResult({
    this.availableCount,
    this.credits = const [],
    this.error,
  });
}

class _CpaApiCallResponse {
  final int statusCode;
  final Object? body;
  final Map<String, List<String>> headers;

  const _CpaApiCallResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });
}

class _CpaQuotaDataException implements Exception {
  final int? statusCode;
  final String? message;

  const _CpaQuotaDataException({this.statusCode, this.message});
}

_CodexResetCreditsResult _parseCodexResetCredits(Object? raw) {
  final map = _jsonMap(raw);
  if (map == null) return const _CodexResetCreditsResult();
  final credits = <CpaCodexResetCredit>[];
  final rawCredits = map['credits'];
  if (rawCredits is List) {
    for (final item in rawCredits) {
      final entry = _jsonMap(item);
      if (entry == null) continue;
      final resetType = _stringValue(entry['reset_type'] ?? entry['resetType']);
      if (resetType != 'codex_rate_limits') continue;
      final status = _stringValue(entry['status']);
      if (status != 'available') continue;
      final expiresAt = _timestamp(entry['expires_at'] ?? entry['expiresAt']);
      if (expiresAt == null) continue;
      credits.add(
        CpaCodexResetCredit(
          id: _stringValue(entry['id']),
          status: status,
          grantedAt: _timestamp(entry['granted_at'] ?? entry['grantedAt']),
          expiresAt: expiresAt,
        ),
      );
    }
  }
  final countNum = _numberValue(
    map['available_count'] ?? map['availableCount'],
  );
  return _CodexResetCreditsResult(
    availableCount: countNum?.toInt(),
    credits: credits,
  );
}

int _compareAntigravityBuckets(CpaAntigravityBucket a, CpaAntigravityBucket b) {
  int order(CpaAntigravityBucket bucket) {
    return switch (resolveAntigravityBucketKey(bucket.label, bucket.window)) {
      'five_hour' => 0,
      'daily' => 1,
      'weekly' => 2,
      'monthly' => 3,
      _ => 4,
    };
  }

  final diff = order(a).compareTo(order(b));
  return diff != 0 ? diff : a.label.compareTo(b.label);
}

(String?, CpaPlanTier) _formatAntigravityPlan(
  String? planCode,
  String? tierName,
) {
  return switch (planCode) {
    'free' => ('Free', CpaPlanTier.plain),
    'pro' => ('Pro', CpaPlanTier.premium),
    'ultra' => ('Ultra', CpaPlanTier.elite),
    'ultra-lite' => ('Ultra Lite', CpaPlanTier.premium),
    _ => (tierName, CpaPlanTier.plain),
  };
}

String? _formatCodexPlanLabel(String? planType) {
  if (planType == null || planType.isEmpty) return null;
  return switch (planType) {
    'free' => 'Free',
    'plus' => 'Plus',
    'team' => 'Team',
    'pro' => 'Pro',
    'prolite' || 'pro-lite' || 'pro_lite' => 'Pro Lite',
    'promax' || 'pro-max' || 'pro_max' => 'Pro Max',
    'enterprise' => 'Enterprise',
    'edu' => 'Edu',
    'business' => 'Business',
    'self_serve_business_prolite' => 'Business Premium',
    _ => planType[0].toUpperCase() + planType.substring(1),
  };
}

CpaPlanTier _resolveCodexPlanTier(String? planType) {
  if (planType == null || planType.isEmpty) return CpaPlanTier.plain;
  return switch (planType) {
    'promax' || 'pro-max' || 'pro_max' => CpaPlanTier.elite,
    'pro' || 'prolite' || 'pro-lite' || 'pro_lite' => CpaPlanTier.premium,
    _ => CpaPlanTier.plain,
  };
}

(String?, CpaPlanTier) _formatClaudePlan(String? planCode) {
  return switch (planCode) {
    'max20' => ('Max 20x', CpaPlanTier.elite),
    'max5' => ('Max 5x', CpaPlanTier.premium),
    'max' => ('Max', CpaPlanTier.premium),
    'pro' => ('Pro', CpaPlanTier.premium),
    'team' => ('Team', CpaPlanTier.plain),
    'free' => ('Free', CpaPlanTier.plain),
    _ => (null, CpaPlanTier.plain),
  };
}

String _formatKimiDurationWindow(int duration, String rawUnit) {
  final unit = rawUnit.trim().toUpperCase().replaceFirst(
    RegExp(r'^TIME_UNIT_'),
    '',
  );
  final token = switch (unit) {
    'SECONDS' || 'SECOND' => '${duration}s',
    'HOURS' || 'HOUR' => '${duration}h',
    'DAYS' || 'DAY' => '${duration}d',
    'WEEKS' || 'WEEK' => '${duration}w',
    _ => duration % 60 == 0 ? '${duration ~/ 60}h' : '${duration}m',
  };
  return token == '5h' ? '5-hour' : '$token limit';
}

String _extractApiCallError(_CpaApiCallResponse response) {
  final map = _jsonMap(response.body);
  var message = '';
  if (map != null) {
    final err = map['error'];
    if (err is Map && err['message'] is String) {
      message = (err['message'] as String).trim();
    } else if (err is String) {
      message = err.trim();
    }
    if (message.isEmpty && map['message'] is String) {
      message = (map['message'] as String).trim();
    }
  } else if (response.body is String) {
    final text = (response.body as String).trim();
    if (text.length <= 140) message = text;
  }
  if (message.isNotEmpty) {
    return 'HTTP ${response.statusCode}: $message';
  }
  return 'HTTP ${response.statusCode}';
}

Map<String, List<String>> _parseHeaderMap(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, List<String>>{};
  for (final entry in raw.entries) {
    final key = entry.key.toString().toLowerCase();
    final value = entry.value;
    if (value is List) {
      result[key] = value.map((e) => e.toString()).toList(growable: false);
    } else if (value != null) {
      result[key] = [value.toString()];
    }
  }
  return result;
}

int? _resolveServerTimeOffsetMs(Map<String, List<String>> headers) {
  final rawDate = headers['date']?.firstOrNull;
  if (rawDate == null || rawDate.trim().isEmpty) return null;
  final parsed = _parseHttpDate(rawDate);
  if (parsed == null) return null;
  return parsed.millisecondsSinceEpoch - DateTime.now().millisecondsSinceEpoch;
}

/// Pure-Dart RFC 1123 HTTP Date parser (safe on both native & Web).
DateTime? _parseHttpDate(String raw) {
  final trimmed = raw.trim();
  final iso = DateTime.tryParse(trimmed);
  if (iso != null) return iso;
  final match = RegExp(
    r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
  ).firstMatch(trimmed);
  if (match == null) return null;
  const months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final month = months[match.group(2)!.toLowerCase()];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
}

Map<String, dynamic>? _parseIdTokenClaims(Object? raw) {
  if (raw == null) return null;
  Map<String, dynamic>? payload;
  if (raw is Map) {
    payload = Map<String, dynamic>.from(raw);
  } else if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    payload = _jsonMap(trimmed);
    if (payload == null) {
      final parts = trimmed.split('.');
      if (parts.length >= 2) {
        try {
          final normalized = base64Url.normalize(parts[1]);
          final decoded = utf8.decode(base64Url.decode(normalized));
          payload = _jsonMap(decoded);
        } on Object {
          payload = null;
        }
      }
    }
  }
  if (payload == null) return null;
  final nestedAuth = _jsonMap(payload['https://api.openai.com/auth']);
  if (nestedAuth != null) {
    return {...payload, ...nestedAuth};
  }
  return payload;
}

String _generateUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

String _toStableId(String value, String fallback) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return normalized.isEmpty ? fallback : normalized;
}

String _firstNonEmpty(List<Object?> candidates) {
  for (final c in candidates) {
    final value = _stringValue(c);
    if (value.isNotEmpty) return value;
  }
  return '';
}

DateTime? _firstTimestamp(List<Object?> candidates) {
  for (final c in candidates) {
    final value = _timestamp(c);
    if (value != null) return value;
  }
  return null;
}

Map<String, dynamic>? _jsonMap(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on Object {
      return null;
    }
  }
  return null;
}

double? _numberValue(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    return parsed?.isFinite == true ? parsed : null;
  }
  return null;
}

double? _quotaFraction(Object? value) {
  final numeric = _numberValue(value);
  if (numeric != null) return numeric;
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.endsWith('%')) {
      final parsed = double.tryParse(
        trimmed.substring(0, trimmed.length - 1).trim(),
      );
      if (parsed != null && parsed.isFinite) return parsed / 100;
    }
  }
  return null;
}

double? _xaiCents(Object? value) {
  final map = _jsonMap(value);
  return _numberValue(map?['val'] ?? value);
}

bool _boolValue(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  return value?.toString().trim().toLowerCase() == 'true';
}

bool? _nullableBoolValue(Object? value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = value.toString().trim().toLowerCase();
  if (const {'true', '1', 'yes', 'y', 'on'}.contains(s)) return true;
  if (const {'false', '0', 'no', 'n', 'off'}.contains(s)) return false;
  return null;
}

bool _isExplicitlyFalse(Object? value) {
  if (value is bool) return !value;
  if (value is num) return value == 0;
  return value?.toString().trim().toLowerCase() == 'false';
}

double? _clampPercent(double? value) {
  if (value == null || !value.isFinite) return null;
  return value.clamp(0, 100).toDouble();
}

DateTime? _timestamp(Object? value) {
  final numeric = _numberValue(value);
  if (numeric != null && numeric > 0) {
    final milliseconds = numeric < 100000000000 ? numeric * 1000 : numeric;
    return DateTime.fromMillisecondsSinceEpoch(milliseconds.round()).toLocal();
  }
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed == '0') return null;
  final normalized = trimmed.replaceFirstMapped(
    RegExp(r'(\.\d{6})\d+'),
    (match) => match.group(1)!,
  );
  final parsed = DateTime.tryParse(normalized);
  return parsed?.toLocal();
}

DateTime? _relativeTimestamp(Object? value) {
  final seconds = _numberValue(value);
  if (seconds == null || seconds <= 0) return null;
  return DateTime.now().add(Duration(milliseconds: (seconds * 1000).round()));
}

String _stringValue(Object? value) => value?.toString().trim() ?? '';

int _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
