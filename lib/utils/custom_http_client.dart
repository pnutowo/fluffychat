// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/isrg_x1.dart';
import 'package:fluffychat/config/isrg_x2.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/retry.dart' as retry;
import 'package:matrix/matrix.dart';

/// Custom HTTP client that adds the ISRG Root certificates used by Let's
/// Encrypt. Older Android versions may not include these roots in their
/// trust store, so we ship them ourselves to ensure TLS connections to
/// Let's Encrypt–signed servers continue to work.
class CustomHttpClient {
  static const _proxyChannel = MethodChannel('chat.fluffy/system_proxy');

  static HttpClient customHttpClient() {
    final context = SecurityContext.defaultContext;

    try {
      context.setTrustedCertificatesBytes(utf8.encode(ISRG_X1));
      context.setTrustedCertificatesBytes(utf8.encode(ISRG_X2));
    } on TlsException catch (e) {
      if (e.osError != null &&
          e.osError!.message.contains('CERT_ALREADY_IN_HASH_TABLE')) {
      } else {
        rethrow;
      }
    }

    return HttpClient(context: context);
  }

  static Future<http.Client> createHTTPClient({String? clientName}) async {
    late final http.Client client;
    if (!kIsWeb) {
      final ioClient = PlatformInfos.isAndroid
          ? customHttpClient()
          : HttpClient();
      if (PlatformInfos.isAndroid) {
        final proxy = await _systemProxy();
        if (proxy != null) {
          ioClient.findProxy = (uri) => _proxyFor(uri, proxy);
        }
      }
      if (clientName != null) {
        ioClient.badCertificateCallback = (cert, host, port) =>
            HomeserverEndpointTlsRegistry.allowsCertificate(
              clientName: clientName,
              derBytes: cert.der,
              host: host,
              port: port,
            );
      }
      client = IOClient(ioClient);
    } else {
      client = http.Client();
    }
    return _KeyUploadDiagnosticsClient(retry.RetryClient(client));
  }

  /// Connects to an HTTPS endpoint solely to read its presented X.509
  /// certificate without sending any Matrix credentials. Uses the same proxy
  /// configuration as normal client traffic and aborts the handshake on
  /// untrusted certificates before any HTTP request is transmitted.
  static Future<HomeserverEndpointCertificateInfo?> inspectEndpointCertificate(
    Uri endpoint, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (kIsWeb || endpoint.scheme != 'https' || endpoint.host.isEmpty) {
      return null;
    }
    final port = endpoint.hasPort ? endpoint.port : 443;
    final ioClient = PlatformInfos.isAndroid
        ? customHttpClient()
        : HttpClient();
    ioClient.connectionTimeout = timeout;
    if (PlatformInfos.isAndroid) {
      final proxy = await _systemProxy();
      if (proxy != null) {
        ioClient.findProxy = (uri) => _proxyFor(uri, proxy);
      }
    }
    X509Certificate? badCert;
    ioClient.badCertificateCallback = (cert, host, certPort) {
      badCert = cert;
      // Abort before sending any HTTP bytes.
      return false;
    };
    try {
      final probeUri = endpoint.resolveUri(
        Uri(path: '_matrix/client/versions'),
      );
      final req = await ioClient.headUrl(probeUri).timeout(timeout);
      final resp = await req.close().timeout(timeout);
      final cert = resp.certificate;
      await resp.drain<void>();
      if (cert != null) {
        return HomeserverEndpointCertificateInfo(
          host: endpoint.host,
          port: port,
          sha256: HomeserverEndpointTlsRule.formatSha256(cert.der),
          subject: cert.subject,
          issuer: cert.issuer,
          startValidity: cert.startValidity,
          endValidity: cert.endValidity,
          isSystemTrusted: true,
        );
      }
      return null;
    } on Object {
      final cert = badCert;
      if (cert != null) {
        return HomeserverEndpointCertificateInfo(
          host: endpoint.host,
          port: port,
          sha256: HomeserverEndpointTlsRule.formatSha256(cert.der),
          subject: cert.subject,
          issuer: cert.issuer,
          startValidity: cert.startValidity,
          endValidity: cert.endValidity,
          isSystemTrusted: false,
        );
      }
      rethrow;
    } finally {
      ioClient.close(force: true);
    }
  }

  static Future<Map<String, Object?>?> _systemProxy() async {
    try {
      final proxy = await _proxyChannel.invokeMapMethod<String, Object?>(
        'getDefaultProxy',
      );
      if (proxy == null || proxy['host'] is! String || proxy['port'] is! int) {
        return null;
      }
      return proxy;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static String _proxyFor(Uri uri, Map<String, Object?> proxy) {
    final host = uri.host.toLowerCase();
    final rawExclusions = proxy['exclusions'];
    final exclusions = rawExclusions is List
        ? rawExclusions.whereType<String>()
        : const <String>[];
    for (final exclusion in exclusions) {
      final pattern = exclusion.trim().toLowerCase();
      if (pattern.isEmpty) continue;
      if (pattern == '<local>' && !host.contains('.')) return 'DIRECT';
      final escapedPattern = RegExp.escape(pattern).replaceAll(r'\*', '.*');
      final regex = RegExp('^$escapedPattern\$');
      if (regex.hasMatch(host)) return 'DIRECT';
    }
    final proxyHost = proxy['host'] as String;
    if (host == proxyHost.toLowerCase()) return 'DIRECT';
    final formattedHost = proxyHost.contains(':') ? '[$proxyHost]' : proxyHost;
    return 'PROXY $formattedHost:${proxy['port']}';
  }
}

/// Preserve the response for the SDK while exposing the outcome it otherwise
/// reduces to "Upload key failed". Never log headers, keys, or response bodies.
class _KeyUploadDiagnosticsClient extends http.BaseClient {
  final http.Client _inner;

  _KeyUploadDiagnosticsClient(this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'POST' ||
        !RegExp(
          r'/_matrix/client/[^/]+/keys/upload$',
        ).hasMatch(request.url.path)) {
      return _inner.send(request);
    }
    final endpoint = '${request.url.origin}${request.url.path}';
    int? submittedKeyCount;
    if (request is http.Request) {
      try {
        final body = jsonDecode(request.body);
        if (body is Map && body['one_time_keys'] is Map) {
          submittedKeyCount = (body['one_time_keys'] as Map).length;
        }
      } on Object {
        // Diagnostics must not affect sending the request.
      }
    }
    Logs().i(
      'Matrix key upload started: $endpoint submitted=$submittedKeyCount',
    );
    late http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      Logs().w(
        'Matrix key upload transport failed: $endpoint (${error.runtimeType})',
      );
      rethrow;
    }
    final bytes = await response.stream.toBytes();
    String? errorCode;
    int? keyCount;
    bool? softLogout;
    try {
      final body = jsonDecode(utf8.decode(bytes));
      if (body is Map) {
        final code = body['errcode'];
        if (code is String && RegExp(r'^M_[A-Z_]{1,64}$').hasMatch(code)) {
          errorCode = code;
        }
        final counts = body['one_time_key_counts'];
        if (body['soft_logout'] is bool) {
          softLogout = body['soft_logout'] as bool;
        }
        if (counts is Map && counts['signed_curve25519'] is int) {
          keyCount = counts['signed_curve25519'] as int;
        }
      }
    } on Object {
      // Malformed responses must still reach the SDK unchanged.
    }
    Logs().i(
      'Matrix key upload result: $endpoint status=${response.statusCode} '
      'errcode=${errorCode ?? "none"} soft_logout=$softLogout '
      'signed_curve25519=${keyCount ?? "missing"}',
    );
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}
