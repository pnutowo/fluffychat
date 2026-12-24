// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/utils/init_with_restore.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HomeserverEndpointState { reachable, unavailable, wrongAccount }

enum HomeserverEndpointTlsMode { strict, pinSha256, insecure }

class HomeserverEndpointTlsRule {
  final HomeserverEndpointTlsMode mode;
  final String? pinnedSha256;
  final String? subject;
  final String? issuer;
  final DateTime? expiresAt;

  const HomeserverEndpointTlsRule._({
    required this.mode,
    this.pinnedSha256,
    this.subject,
    this.issuer,
    this.expiresAt,
  });

  static const strict = HomeserverEndpointTlsRule._(
    mode: HomeserverEndpointTlsMode.strict,
  );

  static const insecure = HomeserverEndpointTlsRule._(
    mode: HomeserverEndpointTlsMode.insecure,
  );

  factory HomeserverEndpointTlsRule.pinSha256(
    String sha256, {
    String? subject,
    String? issuer,
    DateTime? expiresAt,
  }) {
    final normalized = normalizeSha256(sha256);
    if (normalized == null) {
      throw ArgumentError.value(sha256, 'sha256', 'Invalid SHA-256 digest');
    }
    return HomeserverEndpointTlsRule._(
      mode: HomeserverEndpointTlsMode.pinSha256,
      pinnedSha256: normalized,
      subject: subject?.trim().isEmpty == true ? null : subject?.trim(),
      issuer: issuer?.trim().isEmpty == true ? null : issuer?.trim(),
      expiresAt: expiresAt?.toUtc(),
    );
  }

  static HomeserverEndpointTlsRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final modeName = raw['mode']?.toString();
    switch (modeName) {
      case 'strict':
        return strict;
      case 'insecure':
        return insecure;
      case 'pin_sha256':
      case 'pinSha256':
        final normalized = normalizeSha256(raw['sha256']?.toString());
        if (normalized == null) return null;
        final rawExpires = raw['expires_at']?.toString();
        return HomeserverEndpointTlsRule._(
          mode: HomeserverEndpointTlsMode.pinSha256,
          pinnedSha256: normalized,
          subject: raw['subject']?.toString(),
          issuer: raw['issuer']?.toString(),
          expiresAt: rawExpires == null ? null : DateTime.tryParse(rawExpires),
        );
      default:
        return null;
    }
  }

  bool get isStrict => mode == HomeserverEndpointTlsMode.strict;

  bool matchesCertificate(List<int> derBytes) {
    switch (mode) {
      case HomeserverEndpointTlsMode.strict:
        return false;
      case HomeserverEndpointTlsMode.insecure:
        return true;
      case HomeserverEndpointTlsMode.pinSha256:
        final expected = pinnedSha256;
        if (expected == null || derBytes.isEmpty) return false;
        return formatSha256(derBytes) == expected;
    }
  }

  Map<String, Object?> toJson() => switch (mode) {
    HomeserverEndpointTlsMode.strict => {'mode': 'strict'},
    HomeserverEndpointTlsMode.insecure => {'mode': 'insecure'},
    HomeserverEndpointTlsMode.pinSha256 => {
      'mode': 'pin_sha256',
      'sha256': pinnedSha256,
      if (subject != null) 'subject': subject,
      if (issuer != null) 'issuer': issuer,
      if (expiresAt != null) 'expires_at': expiresAt!.toUtc().toIso8601String(),
    },
  };

  static String? normalizeSha256(String? raw) {
    if (raw == null) return null;
    final hex = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
    if (hex.length != 64) return null;
    final buffer = StringBuffer();
    for (var i = 0; i < 64; i += 2) {
      if (i > 0) buffer.write(':');
      buffer.write(hex.substring(i, i + 2));
    }
    return buffer.toString();
  }

  static String formatSha256(List<int> bytes) {
    final digest = _sha256Bytes(bytes);
    final buffer = StringBuffer();
    for (var i = 0; i < digest.length; i++) {
      if (i > 0) buffer.write(':');
      buffer.write(digest[i].toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buffer.toString();
  }

  static List<int> _sha256Bytes(List<int> input) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
      0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
      0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
      0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
      0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
      0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
      0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
      0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
      0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];
    int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final bitLength = input.length * 8;
    final padded = List<int>.from(input)..add(0x80);
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (var shift = 56; shift >= 0; shift -= 8) {
      padded.add((bitLength >>> shift) & 0xff);
    }

    final w = List<int>.filled(64, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        final j = offset + i * 4;
        w[i] =
            ((padded[j] & 0xff) << 24) |
            ((padded[j + 1] & 0xff) << 16) |
            ((padded[j + 2] & 0xff) << 8) |
            (padded[j + 3] & 0xff);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;
        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final out = <int>[];
    for (final word in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      out
        ..add((word >>> 24) & 0xff)
        ..add((word >>> 16) & 0xff)
        ..add((word >>> 8) & 0xff)
        ..add(word & 0xff);
    }
    return out;
  }
}

class HomeserverEndpointCertificateInfo {
  final String host;
  final int port;
  final String sha256;
  final String subject;
  final String issuer;
  final DateTime startValidity;
  final DateTime endValidity;
  final bool isSystemTrusted;

  const HomeserverEndpointCertificateInfo({
    required this.host,
    required this.port,
    required this.sha256,
    required this.subject,
    required this.issuer,
    required this.startValidity,
    required this.endValidity,
    required this.isSystemTrusted,
  });
}

/// Process-wide per-client lookup used by `HttpClient.badCertificateCallback`.
/// Rules are strictly scoped to each `(clientName, host, port)` tuple.
abstract class HomeserverEndpointTlsRegistry {
  static final _rulesByClient = <String, Map<String, HomeserverEndpointTlsRule>>{};

  static String hostPortKey(String host, int port) {
    final normalizedHost = host
        .trim()
        .toLowerCase()
        .replaceAll('[', '')
        .replaceAll(']', '');
    final effectivePort = port > 0 ? port : 443;
    return '$normalizedHost:$effectivePort';
  }

  static void syncPool(String clientName, HomeserverEndpointPool pool) {
    final next = <String, HomeserverEndpointTlsRule>{};
    for (final entry in pool.tlsRules.entries) {
      final uri = HomeserverEndpointPool.parseEndpoint(entry.key);
      if (uri == null || uri.scheme != 'https' || entry.value.isStrict) {
        continue;
      }
      final port = uri.hasPort ? uri.port : 443;
      next[hostPortKey(uri.host, port)] = entry.value;
    }
    if (next.isEmpty) {
      _rulesByClient.remove(clientName);
    } else {
      _rulesByClient[clientName] = next;
    }
  }

  static void clearClient(String clientName) =>
      _rulesByClient.remove(clientName);

  static bool allowsCertificate({
    required String clientName,
    required List<int> derBytes,
    required String host,
    required int port,
  }) {
    final clientRules = _rulesByClient[clientName];
    if (clientRules == null || clientRules.isEmpty) return false;
    final rule = clientRules[hostPortKey(host, port)];
    if (rule == null) return false;
    return rule.matchesCertificate(derBytes);
  }
}

class HomeserverEndpointProbe {
  final Uri endpoint;
  final HomeserverEndpointState state;
  final Duration? latency;
  final HomeserverEndpointSwitchResult? failure;

  const HomeserverEndpointProbe({
    required this.endpoint,
    required this.state,
    this.latency,
    this.failure,
  });

  bool get isReachable => state == HomeserverEndpointState.reachable;
}

/// A locally stored, ordered list of trusted client-server API endpoints for
/// one Matrix client. The entries identify alternate network paths to the
/// same homeserver; they do not change the Matrix server name or account.
class HomeserverEndpointPool {
  final List<Uri> endpoints;
  final Uri? activeEndpoint;
  final bool autoFailover;
  final Map<String, HomeserverEndpointTlsRule> tlsRules;

  const HomeserverEndpointPool._({
    required this.endpoints,
    required this.activeEndpoint,
    required this.autoFailover,
    required this.tlsRules,
  });

  factory HomeserverEndpointPool({
    Iterable<Uri> endpoints = const [],
    Uri? activeEndpoint,
    bool autoFailover = true,
    Map<String, HomeserverEndpointTlsRule> tlsRules = const {},
  }) {
    final normalizedEndpoints = _uniqueEndpoints(endpoints);
    final normalizedActive = activeEndpoint == null
        ? null
        : normalizeEndpoint(activeEndpoint);
    if (normalizedActive != null &&
        !normalizedEndpoints.any(
          (endpoint) => endpoint.toString() == normalizedActive.toString(),
        )) {
      normalizedEndpoints.insert(0, normalizedActive);
    }
    final validHttpsKeys = normalizedEndpoints
        .where((e) => e.scheme == 'https')
        .map((e) => e.toString())
        .toSet();
    final filteredRules = <String, HomeserverEndpointTlsRule>{};
    for (final entry in tlsRules.entries) {
      final key = parseEndpoint(entry.key)?.toString();
      if (key == null ||
          !validHttpsKeys.contains(key) ||
          entry.value.isStrict) {
        continue;
      }
      filteredRules[key] = entry.value;
    }
    return HomeserverEndpointPool._(
      endpoints: List.unmodifiable(normalizedEndpoints),
      activeEndpoint:
          normalizedActive ??
          (normalizedEndpoints.isEmpty ? null : normalizedEndpoints.first),
      autoFailover: autoFailover,
      tlsRules: Map.unmodifiable(filteredRules),
    );
  }

  factory HomeserverEndpointPool.fromJson(Map<String, Object?> json) {
    final rawEndpoints = json['endpoints'];
    final endpoints = rawEndpoints is List
        ? rawEndpoints
              .whereType<String>()
              .map(parseEndpoint)
              .whereType<Uri>()
              .toList(growable: false)
        : const <Uri>[];
    final rawActiveEndpoint = json['active_endpoint'];
    final rawTlsRules = json['tls_rules'];
    final parsedTlsRules = <String, HomeserverEndpointTlsRule>{};
    if (rawTlsRules is Map) {
      for (final entry in rawTlsRules.entries) {
        final key = entry.key?.toString();
        if (key == null) continue;
        final rule = HomeserverEndpointTlsRule.fromJson(entry.value);
        if (rule != null && !rule.isStrict) {
          parsedTlsRules[key] = rule;
        }
      }
    }
    return HomeserverEndpointPool(
      endpoints: endpoints,
      activeEndpoint: rawActiveEndpoint is String
          ? parseEndpoint(rawActiveEndpoint)
          : null,
      autoFailover: json['auto_failover'] != false,
      tlsRules: parsedTlsRules,
    );
  }

  static Uri? parseEndpoint(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return null;
    }
    if (uri.query.isNotEmpty || uri.fragment.isNotEmpty) return null;

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && !(scheme == 'http' && _allowsHttp(uri.host))) {
      return null;
    }

    final path = uri.path.isEmpty
        ? '/'
        : uri.path.endsWith('/')
        ? uri.path
        : '${uri.path}/';
    return uri.replace(
      scheme: scheme,
      host: uri.host.toLowerCase(),
      path: path,
      query: null,
      fragment: null,
    );
  }

  static Uri? normalizeEndpoint(Uri endpoint) =>
      parseEndpoint(endpoint.toString());

  static bool _allowsHttp(String host) {
    final normalized = host.toLowerCase();
    if (normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1') {
      return true;
    }
    if (normalized.contains(':')) {
      try {
        final bytes = Uri.parseIPv6Address(normalized);
        return (bytes[0] & 0xfe) == 0xfc;
      } on FormatException {
        return false;
      }
    }
    try {
      final bytes = Uri.parseIPv4Address(normalized);
      return bytes[0] == 10 ||
          (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
          (bytes[0] == 192 && bytes[1] == 168);
    } on FormatException {
      return false;
    }
  }

  static List<Uri> _uniqueEndpoints(Iterable<Uri> endpoints) {
    final unique = <String, Uri>{};
    for (final endpoint in endpoints) {
      final normalizedEndpoint = normalizeEndpoint(endpoint);
      if (normalizedEndpoint == null) continue;
      unique.putIfAbsent(
        normalizedEndpoint.toString(),
        () => normalizedEndpoint,
      );
    }
    return unique.values.toList(growable: true);
  }

  bool contains(Uri endpoint) {
    final normalizedEndpoint = normalizeEndpoint(endpoint);
    if (normalizedEndpoint == null) return false;
    return endpoints.any(
      (item) => item.toString() == normalizedEndpoint.toString(),
    );
  }

  HomeserverEndpointTlsRule tlsRuleFor(Uri endpoint) {
    final normalized = normalizeEndpoint(endpoint);
    if (normalized == null) return HomeserverEndpointTlsRule.strict;
    return tlsRules[normalized.toString()] ?? HomeserverEndpointTlsRule.strict;
  }

  HomeserverEndpointPool withTlsRule(
    Uri endpoint,
    HomeserverEndpointTlsRule? rule,
  ) {
    final normalizedEndpoint = normalizeEndpoint(endpoint);
    if (normalizedEndpoint == null ||
        normalizedEndpoint.scheme != 'https' ||
        !contains(normalizedEndpoint)) {
      return this;
    }
    final nextRules = Map<String, HomeserverEndpointTlsRule>.from(tlsRules);
    if (rule == null || rule.isStrict) {
      nextRules.remove(normalizedEndpoint.toString());
    } else {
      nextRules[normalizedEndpoint.toString()] = rule;
    }
    return HomeserverEndpointPool(
      endpoints: endpoints,
      activeEndpoint: activeEndpoint,
      autoFailover: autoFailover,
      tlsRules: nextRules,
    );
  }

  HomeserverEndpointPool withEndpointAdded(Uri endpoint) {
    final normalizedEndpoint = normalizeEndpoint(endpoint);
    if (normalizedEndpoint == null || contains(normalizedEndpoint)) return this;
    return HomeserverEndpointPool(
      endpoints: [...endpoints, normalizedEndpoint],
      activeEndpoint: activeEndpoint ?? normalizedEndpoint,
      autoFailover: autoFailover,
      tlsRules: tlsRules,
    );
  }

  HomeserverEndpointPool withEndpointRemoved(Uri endpoint) {
    final normalizedEndpoint = normalizeEndpoint(endpoint);
    if (normalizedEndpoint == null) return this;
    final nextEndpoints = endpoints
        .where((item) => item.toString() != normalizedEndpoint.toString())
        .toList(growable: false);
    final nextActiveEndpoint =
        activeEndpoint?.toString() == normalizedEndpoint.toString()
        ? (nextEndpoints.isEmpty ? null : nextEndpoints.first)
        : activeEndpoint;
    final nextRules = Map<String, HomeserverEndpointTlsRule>.from(tlsRules)
      ..remove(normalizedEndpoint.toString());
    return HomeserverEndpointPool(
      endpoints: nextEndpoints,
      activeEndpoint: nextActiveEndpoint,
      autoFailover: autoFailover,
      tlsRules: nextRules,
    );
  }

  HomeserverEndpointPool withEndpointMoved(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= endpoints.length ||
        newIndex < 0 ||
        newIndex >= endpoints.length ||
        oldIndex == newIndex) {
      return this;
    }
    final nextEndpoints = List<Uri>.from(endpoints);
    final endpoint = nextEndpoints.removeAt(oldIndex);
    nextEndpoints.insert(newIndex, endpoint);
    return HomeserverEndpointPool(
      endpoints: nextEndpoints,
      activeEndpoint: activeEndpoint,
      autoFailover: autoFailover,
      tlsRules: tlsRules,
    );
  }

  HomeserverEndpointPool withActiveEndpoint(Uri endpoint) =>
      HomeserverEndpointPool(
        endpoints: [endpoint, ...endpoints],
        activeEndpoint: endpoint,
        autoFailover: autoFailover,
        tlsRules: tlsRules,
      );

  HomeserverEndpointPool withAutoFailover(bool value) => HomeserverEndpointPool(
    endpoints: endpoints,
    activeEndpoint: activeEndpoint,
    autoFailover: value,
    tlsRules: tlsRules,
  );

  List<Uri> candidates({Uri? currentEndpoint}) =>
      _uniqueEndpoints([?activeEndpoint, ?currentEndpoint, ...endpoints]);

  Map<String, Object?> toJson() => {
    'endpoints': endpoints.map((endpoint) => endpoint.toString()).toList(),
    if (activeEndpoint != null) 'active_endpoint': activeEndpoint.toString(),
    'auto_failover': autoFailover,
    if (tlsRules.isNotEmpty)
      'tls_rules': {
        for (final entry in tlsRules.entries) entry.key: entry.value.toJson(),
      },
  };
}

enum HomeserverEndpointSwitchResult {
  switched,
  alreadyActive,
  invalidEndpoint,
  unavailable,
  wrongAccount,
  failed,
  dnsFailure,
  timedOut,
  tlsFailure,
  credentialsExpired,
  serverRejected,
  invalidResponse,
  sessionChanged,
  storageFailure,
}

enum HomeserverAutomaticFailoverTrigger { appResumed, syncConnectionError }

class HomeserverEndpointPoolUnreachableException implements Exception {
  final String message;

  const HomeserverEndpointPoolUnreachableException([
    this.message = 'No reachable trusted endpoint for token refresh',
  ]);

  @override
  String toString() => 'HomeserverEndpointPoolUnreachableException: $message';
}

/// Keeps automatic endpoint checks from repeatedly probing an unstable
/// network. This state intentionally stays in memory so a fresh app start can
/// immediately select a usable endpoint again.
class HomeserverAutomaticFailoverPolicy {
  final Duration automaticCheckCooldown;
  final Duration failedAttemptInitialDelay;
  final Duration failedAttemptMaxDelay;
  final Duration switchCooldown;
  final int syncConnectionErrorsBeforeCheck;
  final _states = <String, _AutomaticFailoverState>{};

  HomeserverAutomaticFailoverPolicy({
    this.automaticCheckCooldown = const Duration(seconds: 20),
    this.failedAttemptInitialDelay = const Duration(seconds: 30),
    this.failedAttemptMaxDelay = const Duration(minutes: 5),
    this.switchCooldown = const Duration(minutes: 1),
    this.syncConnectionErrorsBeforeCheck = 2,
  });

  bool shouldRun(
    String clientName, {
    required HomeserverAutomaticFailoverTrigger trigger,
    required DateTime now,
  }) {
    final state = _states.putIfAbsent(clientName, _AutomaticFailoverState.new);
    if (trigger == HomeserverAutomaticFailoverTrigger.syncConnectionError) {
      state.consecutiveSyncConnectionErrors++;
      if (state.consecutiveSyncConnectionErrors <
          syncConnectionErrorsBeforeCheck) {
        return false;
      }
    }

    if ((state.retryAt?.isAfter(now) ?? false) ||
        (state.switchCooldownUntil?.isAfter(now) ?? false)) {
      return false;
    }
    final lastAutomaticCheckAt = state.lastAutomaticCheckAt;
    if (lastAutomaticCheckAt != null &&
        now.difference(lastAutomaticCheckAt) < automaticCheckCooldown) {
      return false;
    }

    if (trigger == HomeserverAutomaticFailoverTrigger.syncConnectionError) {
      state.consecutiveSyncConnectionErrors = 0;
    }
    state.lastAutomaticCheckAt = now;
    return true;
  }

  void recordSyncSuccess(String clientName) {
    final state = _states[clientName];
    if (state == null) return;
    state.consecutiveSyncConnectionErrors = 0;
    state.failedAttemptCount = 0;
    state.retryAt = null;
  }

  void recordAutomaticFailure(String clientName, {required DateTime now}) {
    final state = _states.putIfAbsent(clientName, _AutomaticFailoverState.new);
    state.consecutiveSyncConnectionErrors = 0;
    state.failedAttemptCount++;
    state.retryAt = now.add(_retryDelayFor(state.failedAttemptCount));
  }

  void recordAutomaticSwitch(String clientName, {required DateTime now}) {
    final state = _states.putIfAbsent(clientName, _AutomaticFailoverState.new);
    state.consecutiveSyncConnectionErrors = 0;
    state.failedAttemptCount = 0;
    state.retryAt = null;
    state.switchCooldownUntil = now.add(switchCooldown);
  }

  void clear(String clientName) => _states.remove(clientName);

  Duration _retryDelayFor(int failedAttemptCount) {
    var delay = failedAttemptInitialDelay;
    for (
      var attempt = 1;
      attempt < failedAttemptCount && delay < failedAttemptMaxDelay;
      attempt++
    ) {
      final doubled = Duration(milliseconds: delay.inMilliseconds * 2);
      delay = doubled > failedAttemptMaxDelay ? failedAttemptMaxDelay : doubled;
    }
    return delay > failedAttemptMaxDelay ? failedAttemptMaxDelay : delay;
  }
}

class _AutomaticFailoverState {
  DateTime? lastAutomaticCheckAt;
  DateTime? retryAt;
  DateTime? switchCooldownUntil;
  int consecutiveSyncConnectionErrors = 0;
  int failedAttemptCount = 0;
}

/// Persists endpoint pools locally and selects a usable, trusted endpoint
/// before a Matrix client starts synchronizing.
abstract class HomeserverEndpointPoolStore {
  static const _storagePrefix = 'chat.fluffy.homeserver_endpoint_pool.';
  static const _endpointPriorityGrace = Duration(milliseconds: 600);
  static const _startupSelectionTimeout = Duration(seconds: 5);
  static final _automaticFailovers = <String>{};
  static final _automaticFailoverPolicy = HomeserverAutomaticFailoverPolicy();
  static final _switchGenerations = <String, int>{};
  static final _switchOperationTails = <String, Future<void>>{};
  static final _backgroundSyncEnabled = <String, bool>{};

  static String storageKey(String clientName) => '$_storagePrefix$clientName';

  static bool hasPool(SharedPreferences store, String clientName) =>
      store.containsKey(storageKey(clientName));

  static HomeserverEndpointPool read(
    SharedPreferences store,
    String clientName, {
    Uri? fallbackEndpoint,
  }) {
    HomeserverEndpointPool pool;
    final raw = store.getString(storageKey(clientName));
    if (raw == null) {
      pool = HomeserverEndpointPool(
        endpoints: fallbackEndpoint == null ? const [] : [fallbackEndpoint],
        activeEndpoint: fallbackEndpoint,
      );
    } else {
      try {
        final decoded = jsonDecode(raw);
        pool = decoded is Map
            ? HomeserverEndpointPool.fromJson(
                Map<String, Object?>.from(decoded),
              )
            : HomeserverEndpointPool();
      } on Object {
        pool = HomeserverEndpointPool();
      }
      if (fallbackEndpoint != null) {
        pool = pool.withEndpointAdded(fallbackEndpoint);
      }
    }
    HomeserverEndpointTlsRegistry.syncPool(clientName, pool);
    return pool;
  }

  static Future<void> write(
    SharedPreferences store,
    String clientName,
    HomeserverEndpointPool pool,
  ) async {
    if (!pool.autoFailover) clearAutomaticFailoverState(clientName);
    HomeserverEndpointTlsRegistry.syncPool(clientName, pool);
    await store.setString(storageKey(clientName), jsonEncode(pool.toJson()));
  }

  static Future<void> remove(SharedPreferences store, String clientName) async {
    clearAutomaticFailoverState(clientName);
    HomeserverEndpointTlsRegistry.clearClient(clientName);
    await store.remove(storageKey(clientName));
  }

  static void recordSuccessfulSync(String clientName) =>
      _automaticFailoverPolicy.recordSyncSuccess(clientName);

  static void clearAutomaticFailoverState(String clientName) =>
      _automaticFailoverPolicy.clear(clientName);

  static void setBackgroundSyncEnabled(String clientName, bool value) =>
      _backgroundSyncEnabled[clientName] = value;

  static void invalidateSwitches(String clientName) {
    _switchGenerations[clientName] = (_switchGenerations[clientName] ?? 0) + 1;
    clearAutomaticFailoverState(clientName);
  }

  static bool _automaticFailoverIsStillEnabled(
    SharedPreferences store,
    String clientName,
    Uri endpoint,
  ) {
    if (!hasPool(store, clientName)) return false;
    final pool = read(store, clientName);
    return pool.autoFailover && pool.contains(endpoint);
  }

  static void _restartSyncIfEnabled(Client client) {
    if (_backgroundSyncEnabled[client.clientName] != false) {
      client.backgroundSync = true;
    }
  }

  static Uri _matrixClientUri(Uri endpoint, String action) =>
      endpoint.resolveUri(Uri(path: '_matrix/client/$action'));

  static Future<HomeserverEndpointProbe> probe(
    Uri endpoint,
    http.Client httpClient, {
    Duration timeout = const Duration(seconds: 4),
    void Function(HomeserverEndpointSwitchResult)? onFailure,
  }) async {
    final normalizedEndpoint = HomeserverEndpointPool.normalizeEndpoint(
      endpoint,
    );
    if (normalizedEndpoint == null) {
      return HomeserverEndpointProbe(
        endpoint: endpoint,
        state: HomeserverEndpointState.unavailable,
      );
    }
    final stopwatch = Stopwatch()..start();
    try {
      final response = await httpClient
          .get(
            _matrixClientUri(normalizedEndpoint, 'versions'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        Logs().w('Matrix endpoint probe failed: HTTP ${response.statusCode}');
        onFailure?.call(HomeserverEndpointSwitchResult.serverRejected);
        return HomeserverEndpointProbe(
          endpoint: normalizedEndpoint,
          state: HomeserverEndpointState.unavailable,
          latency: stopwatch.elapsed,
          failure: HomeserverEndpointSwitchResult.serverRejected,
        );
      }
      final decoded = jsonDecode(response.body);
      final versions = decoded is Map ? decoded['versions'] : null;
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          versions is! List) {
        onFailure?.call(HomeserverEndpointSwitchResult.invalidResponse);
        return HomeserverEndpointProbe(
          endpoint: normalizedEndpoint,
          state: HomeserverEndpointState.unavailable,
          latency: stopwatch.elapsed,
          failure: HomeserverEndpointSwitchResult.invalidResponse,
        );
      }
      return HomeserverEndpointProbe(
        endpoint: normalizedEndpoint,
        state: HomeserverEndpointState.reachable,
        latency: stopwatch.elapsed,
      );
    } on Object catch (error) {
      final failure = _endpointRequestFailure(error, 'versions');
      onFailure?.call(failure);
      return HomeserverEndpointProbe(
        endpoint: normalizedEndpoint,
        state: HomeserverEndpointState.unavailable,
        latency: stopwatch.elapsed,
        failure: failure,
      );
    }
  }

  static Future<HomeserverEndpointState> verifyAccount(
    Uri endpoint,
    http.Client httpClient, {
    required String accessToken,
    required String expectedUserId,
    Duration timeout = const Duration(seconds: 4),
    void Function(HomeserverEndpointSwitchResult)? onFailure,
  }) async {
    final normalizedEndpoint = HomeserverEndpointPool.normalizeEndpoint(
      endpoint,
    );
    if (normalizedEndpoint == null) {
      return HomeserverEndpointState.unavailable;
    }
    try {
      final response = await httpClient
          .get(
            _matrixClientUri(normalizedEndpoint, 'v3/account/whoami'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
          )
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        Logs().w(
          'Matrix endpoint account verification failed: HTTP ${response.statusCode}',
        );
        onFailure?.call(
          response.statusCode == 401
              ? HomeserverEndpointSwitchResult.credentialsExpired
              : HomeserverEndpointSwitchResult.serverRejected,
        );
        return HomeserverEndpointState.unavailable;
      }
      final decoded = jsonDecode(response.body);
      final userId = decoded is Map ? decoded['user_id'] : null;
      if (userId is! String) {
        onFailure?.call(HomeserverEndpointSwitchResult.invalidResponse);
        return HomeserverEndpointState.unavailable;
      }
      return userId == expectedUserId
          ? HomeserverEndpointState.reachable
          : HomeserverEndpointState.wrongAccount;
    } on Object catch (error) {
      onFailure?.call(_endpointRequestFailure(error, 'whoami'));
      return HomeserverEndpointState.unavailable;
    }
  }

  static HomeserverEndpointSwitchResult _endpointRequestFailure(
    Object error,
    String stage,
  ) {
    Logs().w('Matrix endpoint $stage failed (${error.runtimeType})');
    if (error is TimeoutException) {
      return HomeserverEndpointSwitchResult.timedOut;
    }
    if (error is TlsException) return HomeserverEndpointSwitchResult.tlsFailure;
    if (error is FormatException) {
      return HomeserverEndpointSwitchResult.invalidResponse;
    }
    final message = error is http.ClientException
        ? error.message
        : error is SocketException
        ? error.message
        : '';
    if (message.toLowerCase().contains('failed host lookup')) {
      return HomeserverEndpointSwitchResult.dnsFailure;
    }
    return HomeserverEndpointSwitchResult.unavailable;
  }

  /// Calls [isUsable] for up to [maxConcurrentProbes] addresses at once.
  ///
  /// When a backup responds first, a higher-priority address gets
  /// [priorityGrace] to respond. Otherwise, the reachable backup is used
  /// instead of waiting for an unavailable address to time out.
  static Future<Uri?> findFirstUsableEndpoint(
    List<Uri> endpoints,
    Future<bool> Function(Uri endpoint) isUsable, {
    int maxConcurrentProbes = 3,
    Duration priorityGrace = _endpointPriorityGrace,
    Duration? timeout,
  }) {
    if (endpoints.isEmpty || (timeout != null && timeout <= Duration.zero)) {
      return Future.value(null);
    }

    final completer = Completer<Uri?>();
    final outcomes = List<bool?>.filled(endpoints.length, null);
    var nextIndex = 0;
    var activeCount = 0;
    Timer? priorityTimer;
    Timer? timeoutTimer;

    int? firstUsableIndex() {
      for (var index = 0; index < outcomes.length; index++) {
        if (outcomes[index] == true) return index;
      }
      return null;
    }

    void complete(Uri? endpoint) {
      if (completer.isCompleted) return;
      priorityTimer?.cancel();
      timeoutTimer?.cancel();
      completer.complete(endpoint);
    }

    void resolveOutcomes() {
      if (completer.isCompleted) return;
      final usableIndex = firstUsableIndex();
      if (usableIndex != null) {
        final hasPendingHigherPriorityEndpoint = outcomes
            .take(usableIndex)
            .any((outcome) => outcome == null);
        if (!hasPendingHigherPriorityEndpoint) {
          complete(endpoints[usableIndex]);
          return;
        }
        priorityTimer ??= Timer(priorityGrace, () {
          final fallbackIndex = firstUsableIndex();
          if (fallbackIndex != null) {
            complete(endpoints[fallbackIndex]);
          }
        });
        return;
      }

      if (!completer.isCompleted &&
          nextIndex >= endpoints.length &&
          activeCount == 0) {
        complete(null);
      }
    }

    void startNext() {
      if (nextIndex >= endpoints.length || completer.isCompleted) return;
      final index = nextIndex++;
      final endpoint = endpoints[index];
      activeCount++;
      Future<bool>.sync(() => isUsable(endpoint)).then(
        (usable) {
          activeCount--;
          outcomes[index] = usable;
          resolveOutcomes();
          if (firstUsableIndex() == null) startNext();
        },
        onError: (_, _) {
          activeCount--;
          outcomes[index] = false;
          resolveOutcomes();
          if (firstUsableIndex() == null) startNext();
        },
      );
    }

    if (timeout != null) {
      timeoutTimer = Timer(timeout, () => complete(null));
    }
    final initialProbeCount = maxConcurrentProbes.clamp(1, endpoints.length);
    for (var index = 0; index < initialProbeCount; index++) {
      startNext();
    }
    return completer.future;
  }

  /// Verifies the account only after a reachable endpoint has been selected.
  /// This keeps token-bearing requests serial while the unauthenticated health
  /// probes remain concurrent.
  static Future<Uri?> findFirstVerifiedEndpoint(
    List<Uri> endpoints, {
    required Future<bool> Function(Uri endpoint) isReachable,
    required Future<bool> Function(Uri endpoint) isAccountVerified,
    int maxConcurrentProbes = 3,
    Duration priorityGrace = _endpointPriorityGrace,
    Duration? timeout,
  }) async {
    final remainingEndpoints = List<Uri>.from(endpoints);
    final deadline = timeout == null ? null : DateTime.now().add(timeout);

    while (remainingEndpoints.isNotEmpty) {
      final remainingProbeTime = deadline?.difference(DateTime.now());
      if (remainingProbeTime != null && remainingProbeTime <= Duration.zero) {
        return null;
      }
      final candidate = await findFirstUsableEndpoint(
        remainingEndpoints,
        isReachable,
        maxConcurrentProbes: maxConcurrentProbes,
        priorityGrace: priorityGrace,
        timeout: remainingProbeTime,
      );
      if (candidate == null) return null;

      remainingEndpoints.removeWhere(
        (endpoint) => endpoint.toString() == candidate.toString(),
      );
      final remainingVerificationTime = deadline?.difference(DateTime.now());
      if (remainingVerificationTime != null &&
          remainingVerificationTime <= Duration.zero) {
        return null;
      }

      bool verified;
      try {
        final verification = Future<bool>.sync(
          () => isAccountVerified(candidate),
        );
        verified = remainingVerificationTime == null
            ? await verification
            : await verification.timeout(
                remainingVerificationTime,
                onTimeout: () => false,
              );
      } on Object {
        verified = false;
      }
      if (verified) return candidate;
    }

    return null;
  }

  static Future<Uri?> selectForStartup(
    Client client,
    SharedPreferences store,
  ) async {
    if (!hasPool(store, client.clientName)) return null;
    final account = await client.database.getClient(client.clientName);
    final savedEndpoint = HomeserverEndpointPool.parseEndpoint(
      account?['homeserver_url']?.toString() ?? '',
    );
    final accessToken = account?['token']?.toString();
    final userId = account?['user_id']?.toString();
    if (savedEndpoint == null || accessToken == null || userId == null) {
      return null;
    }

    final pool = read(
      store,
      client.clientName,
      fallbackEndpoint: savedEndpoint,
    );
    if (!pool.autoFailover) return null;
    final candidates = pool.candidates(currentEndpoint: savedEndpoint);
    if (candidates.length < 2) return null;

    final selected = await findFirstVerifiedEndpoint(
      candidates,
      isReachable: (endpoint) async =>
          (await probe(endpoint, client.httpClient)).isReachable,
      isAccountVerified: (endpoint) async =>
          (await verifyAccount(
            endpoint,
            client.httpClient,
            accessToken: accessToken,
            expectedUserId: userId,
          )) ==
          HomeserverEndpointState.reachable,
      timeout: _startupSelectionTimeout,
    );
    if (selected == null) return null;

    if (pool.activeEndpoint?.toString() != selected.toString()) {
      await write(store, client.clientName, pool.withActiveEndpoint(selected));
    }
    return selected;
  }

  static Future<Uri?> tryAutomaticFailover(
    Client client,
    SharedPreferences store, {
    HomeserverAutomaticFailoverTrigger trigger =
        HomeserverAutomaticFailoverTrigger.appResumed,
  }) async {
    if (!client.isLogged() || !_automaticFailovers.add(client.clientName)) {
      return null;
    }
    final generationAtStart = _switchGenerations[client.clientName] ?? 0;
    try {
      final currentEndpoint = client.homeserver;
      if (currentEndpoint == null || !hasPool(store, client.clientName)) {
        return null;
      }
      final pool = read(
        store,
        client.clientName,
        fallbackEndpoint: currentEndpoint,
      );
      if (!pool.autoFailover) return null;
      if (!_automaticFailoverPolicy.shouldRun(
        client.clientName,
        trigger: trigger,
        now: DateTime.now(),
      )) {
        return null;
      }

      final currentProbe = await probe(currentEndpoint, client.httpClient);
      if (!_automaticFailoverIsStillEnabled(
        store,
        client.clientName,
        currentEndpoint,
      )) {
        return null;
      }
      if (currentProbe.isReachable &&
          trigger != HomeserverAutomaticFailoverTrigger.syncConnectionError) {
        _automaticFailoverPolicy.recordSyncSuccess(client.clientName);
        return null;
      }

      if ((_switchGenerations[client.clientName] ?? 0) != generationAtStart) {
        return null;
      }
      final latestPool = read(store, client.clientName);
      if (!latestPool.autoFailover) return null;
      final currentKey = HomeserverEndpointPool.normalizeEndpoint(
        currentEndpoint,
      )?.toString();
      final candidates = latestPool
          .candidates(currentEndpoint: currentEndpoint)
          .where((endpoint) => endpoint.toString() != currentKey)
          .toList(growable: false);
      final accessToken = client.accessToken;
      final userId = client.userID;
      if (accessToken == null || userId == null) return null;
      final selected = await findFirstVerifiedEndpoint(
        candidates,
        isReachable: (endpoint) async =>
            (await probe(endpoint, client.httpClient)).isReachable,
        isAccountVerified: (endpoint) async =>
            (await verifyAccount(
              endpoint,
              client.httpClient,
              accessToken: accessToken,
              expectedUserId: userId,
            )) ==
            HomeserverEndpointState.reachable,
      );
      if (selected == null) {
        _automaticFailoverPolicy.recordAutomaticFailure(
          client.clientName,
          now: DateTime.now(),
        );
        return null;
      }

      if ((_switchGenerations[client.clientName] ?? 0) != generationAtStart ||
          !_automaticFailoverIsStillEnabled(
            store,
            client.clientName,
            selected,
          )) {
        return null;
      }

      final switchResult = await switchTo(
        client: client,
        store: store,
        endpoint: selected,
        requireEndpointInPool: true,
      );
      final switched =
          switchResult == HomeserverEndpointSwitchResult.switched ||
          switchResult == HomeserverEndpointSwitchResult.alreadyActive;
      if (switched) {
        _automaticFailoverPolicy.recordAutomaticSwitch(
          client.clientName,
          now: DateTime.now(),
        );
        return selected;
      }
      _automaticFailoverPolicy.recordAutomaticFailure(
        client.clientName,
        now: DateTime.now(),
      );
      return null;
    } finally {
      _automaticFailovers.remove(client.clientName);
    }
  }

  /// Select transport before refreshing: an expired access token cannot verify
  /// whoami. Only explicitly trusted pool entries may receive the refresh token.
  /// Never retry a refresh POST: a lost response may already have rotated it.
  static Future<void> refreshSession(
    Client client,
    SharedPreferences store,
  ) async {
    final name = client.clientName;
    final token = client.accessToken;
    final userId = client.userID;
    final deviceId = client.deviceID;
    invalidateSwitches(name);
    final generation = _switchGenerations[name];
    final previous = _switchOperationTails[name] ?? Future<void>.value();
    final completed = Completer<void>();
    _switchOperationTails[name] = completed.future;
    try {
      await previous;
      bool sessionIsCurrent() =>
          client.accessToken == token &&
          token != null &&
          client.userID == userId &&
          client.deviceID == deviceId &&
          _switchGenerations[name] == generation;
      if (!sessionIsCurrent()) {
        throw StateError('Session changed before token refresh');
      }
      final original = client.homeserver;
      var selected = original;
      final pool = read(store, name);
      if (original != null && hasPool(store, name) && pool.autoFailover) {
        final currentProbe = await probe(original, client.httpClient);
        if (!currentProbe.isReachable) {
          selected = await findFirstUsableEndpoint(
            pool
                .candidates(currentEndpoint: original)
                .where((endpoint) => endpoint != original)
                .toList(),
            (endpoint) async =>
                (await probe(endpoint, client.httpClient)).isReachable,
            timeout: _startupSelectionTimeout,
          );
          if (selected == null) {
            throw const HomeserverEndpointPoolUnreachableException();
          }
        }
      }
      if (!sessionIsCurrent()) {
        throw StateError('Session changed during token refresh preparation');
      }
      if (selected != original &&
          !_automaticFailoverIsStillEnabled(store, name, selected!)) {
        throw StateError('Endpoint pool changed before token refresh');
      }
      client.homeserver = selected;
      try {
        await client.refreshAccessToken();
      } on MatrixException catch (error) {
        if (sessionIsCurrent()) client.homeserver = original;
        if (selected != original) {
          // A misconfigured backup must not cause the SDK to clear the original
          // session merely because that backup rejected the refresh token.
          throw StateError(
            'Backup endpoint rejected token refresh: ${error.error}',
          );
        }
        rethrow;
      } catch (_) {
        if (sessionIsCurrent()) client.homeserver = original;
        rethrow;
      }
      // The SDK has persisted the new tokens together with the selected URL.
      if (client.isLogged() &&
          client.userID == userId &&
          client.deviceID == deviceId &&
          client.homeserver == selected) {
        try {
          await client.storeSessionBackup();
          if (selected != null &&
              _automaticFailoverIsStillEnabled(store, name, selected)) {
            await write(
              store,
              name,
              read(store, name).withActiveEndpoint(selected),
            );
          }
        } on Object catch (error, stack) {
          Logs().w(
            'Unable to save refreshed session backup or endpoint',
            error,
            stack,
          );
        }
        if (selected != original) {
          Logs().i('Refreshed Matrix session through trusted backup endpoint');
        }
      }
    } finally {
      completed.complete();
      if (identical(_switchOperationTails[name], completed.future)) {
        _switchOperationTails.remove(name);
      }
    }
  }

  static Future<HomeserverEndpointSwitchResult> switchTo({
    required Client client,
    required SharedPreferences store,
    required Uri endpoint,
    bool requireEndpointInPool = false,
  }) {
    final accessToken = client.accessToken;
    final userId = client.userID;
    if (accessToken == null || userId == null) {
      return Future.value(HomeserverEndpointSwitchResult.credentialsExpired);
    }
    final clientName = client.clientName;
    final generation = (_switchGenerations[clientName] ?? 0) + 1;
    _switchGenerations[clientName] = generation;
    final previous = _switchOperationTails[clientName] ?? Future<void>.value();
    final completed = Completer<void>();
    _switchOperationTails[clientName] = completed.future;
    return (() async {
      try {
        await previous;
        return await _switchTo(
          client: client,
          store: store,
          endpoint: endpoint,
          accessToken: accessToken,
          userId: UserId(userId),
          generation: generation,
          requireEndpointInPool: requireEndpointInPool,
        );
      } finally {
        completed.complete();
        if (identical(_switchOperationTails[clientName], completed.future)) {
          _switchOperationTails.remove(clientName);
        }
      }
    })();
  }

  static Future<HomeserverEndpointSwitchResult> _switchTo({
    required Client client,
    required SharedPreferences store,
    required Uri endpoint,
    required String accessToken,
    required String userId,
    required int generation,
    required bool requireEndpointInPool,
  }) async {
    final normalizedEndpoint = HomeserverEndpointPool.normalizeEndpoint(
      endpoint,
    );
    if (normalizedEndpoint == null) {
      return HomeserverEndpointSwitchResult.invalidEndpoint;
    }
    bool hasCurrentSession() =>
        _switchGenerations[client.clientName] == generation &&
        client.isLogged() &&
        client.accessToken == accessToken &&
        client.userID == userId;

    bool canCommit() =>
        hasCurrentSession() &&
        (!requireEndpointInPool ||
            _automaticFailoverIsStillEnabled(
              store,
              client.clientName,
              normalizedEndpoint,
            ));

    if (!canCommit()) return HomeserverEndpointSwitchResult.sessionChanged;
    final previousEndpoint = client.homeserver;
    final isAlreadyActive =
        previousEndpoint != null &&
        HomeserverEndpointPool.normalizeEndpoint(
              previousEndpoint,
            )?.toString() ==
            normalizedEndpoint.toString();
    if (isAlreadyActive) {
      if (!canCommit()) return HomeserverEndpointSwitchResult.sessionChanged;
      final pool = read(
        store,
        client.clientName,
        fallbackEndpoint: normalizedEndpoint,
      );
      try {
        await write(
          store,
          client.clientName,
          pool.withActiveEndpoint(normalizedEndpoint),
        );
      } on Object catch (e, s) {
        Logs().w('Unable to save active Matrix endpoint', e, s);
      }
      return HomeserverEndpointSwitchResult.alreadyActive;
    }

    var failure = HomeserverEndpointSwitchResult.unavailable;
    final probeResult = await probe(
      normalizedEndpoint,
      client.httpClient,
      onFailure: (result) => failure = result,
    );
    if (!canCommit()) return HomeserverEndpointSwitchResult.sessionChanged;
    if (!probeResult.isReachable) {
      return failure;
    }
    final verification = await verifyAccount(
      normalizedEndpoint,
      client.httpClient,
      accessToken: accessToken,
      expectedUserId: userId,
      onFailure: (result) => failure = result,
    );
    if (!canCommit()) return HomeserverEndpointSwitchResult.sessionChanged;
    if (verification == HomeserverEndpointState.wrongAccount) {
      return HomeserverEndpointSwitchResult.wrongAccount;
    }
    if (verification != HomeserverEndpointState.reachable) {
      return failure;
    }

    try {
      final account = await client.database.getClient(client.clientName);
      if (!canCommit()) return HomeserverEndpointSwitchResult.sessionChanged;
      await client.abortSync();
      if (!canCommit()) {
        _restartSyncIfEnabled(client);
        return HomeserverEndpointSwitchResult.sessionChanged;
      }
      final storedOlmAccount =
          account?['user_id'] == userId &&
              account?['device_id'] == client.deviceID
          ? account?.tryGet<String>('olm_account')
          : null;
      final olmAccount =
          client.encryption?.pickledOlmAccount ?? storedOlmAccount;
      if (olmAccount == null || olmAccount.isEmpty) {
        Logs().w('Endpoint switch refused: encryption account unavailable');
        _restartSyncIfEnabled(client);
        return HomeserverEndpointSwitchResult.storageFailure;
      }
      client.homeserver = normalizedEndpoint;
      await client.database.storeClient(
        homeserverUrl: normalizedEndpoint.toString(),
        token: accessToken,
        tokenExpiresAt: client.accessTokenExpiresAt,
        refreshToken: account?['refresh_token']?.toString(),
        userId: UserId(userId),
        deviceId: client.deviceID,
        deviceName: client.deviceName,
        prevBatch: client.prevBatch,
        olmAccount: olmAccount,
        oidcClientId: account?['oidc_client_id']?.toString(),
      );
    } on Object catch (e, s) {
      Logs().w('Unable to switch Matrix endpoint', e, s);
      if (hasCurrentSession()) {
        client.homeserver = previousEndpoint;
        _restartSyncIfEnabled(client);
      }
      return HomeserverEndpointSwitchResult.storageFailure;
    }

    if (!hasCurrentSession()) {
      return HomeserverEndpointSwitchResult.sessionChanged;
    }
    try {
      await client.storeSessionBackup();
    } on Object catch (e, s) {
      Logs().w('Unable to update Matrix session backup', e, s);
    }
    if (!hasCurrentSession()) {
      return HomeserverEndpointSwitchResult.sessionChanged;
    }
    try {
      if (canCommit()) {
        final pool = read(
          store,
          client.clientName,
          fallbackEndpoint: requireEndpointInPool ? null : previousEndpoint,
        );
        final updatedPool = requireEndpointInPool
            ? pool.withActiveEndpoint(normalizedEndpoint)
            : pool
                  .withEndpointAdded(normalizedEndpoint)
                  .withActiveEndpoint(normalizedEndpoint);
        await write(store, client.clientName, updatedPool);
      }
    } on Object catch (e, s) {
      Logs().w('Unable to save Matrix endpoint pool', e, s);
    }
    if (hasCurrentSession()) _restartSyncIfEnabled(client);
    return HomeserverEndpointSwitchResult.switched;
  }
}
