// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/matrix.dart';
import 'settings_homeserver_view.dart';

typedef HomeserverVersionInfo = ({
  String name,
  String version,
  Uri? federationBaseUrl,
});

class SettingsHomeserver extends StatefulWidget {
  const SettingsHomeserver({super.key});

  @override
  SettingsHomeserverController createState() => SettingsHomeserverController();
}

class SettingsHomeserverController extends State<SettingsHomeserver> {
  Client get client => Matrix.of(context).client;

  Future<GetWellknownSupportResponse>? _supportInfoFuture;
  Future<HomeserverVersionInfo>? _serverInfoFuture;
  Future<DiscoveryInformation>? _wellKnownFuture;
  String? _cachedHomeserverKey;

  Future<GetWellknownSupportResponse> get supportInfoFuture {
    _ensureFutures();
    return _supportInfoFuture!;
  }

  Future<HomeserverVersionInfo> get serverInfoFuture {
    _ensureFutures();
    return _serverInfoFuture!;
  }

  Future<DiscoveryInformation> get wellKnownFuture {
    _ensureFutures();
    return _wellKnownFuture!;
  }

  void _ensureFutures() {
    final key = '${client.userID ?? ''}|${client.homeserver ?? ''}';
    if (_cachedHomeserverKey == key &&
        _supportInfoFuture != null &&
        _serverInfoFuture != null &&
        _wellKnownFuture != null) {
      return;
    }
    _cachedHomeserverKey = key;
    _supportInfoFuture = fetchSupportInfo();
    _serverInfoFuture = fetchServerInfo();
    _wellKnownFuture = fetchWellKnown();
  }

  Future<GetWellknownSupportResponse> fetchSupportInfo() async {
    final homeserver = client.homeserver;
    if (homeserver == null) return GetWellknownSupportResponse();
    try {
      final response = await client.httpClient.get(
        homeserver.resolve('.well-known/matrix/support'),
      );
      if (response.statusCode == 404) {
        return GetWellknownSupportResponse();
      }
      if (response.statusCode != 200) {
        Logs().w(
          'Unable to fetch server support info: HTTP ${response.statusCode}',
        );
        if (kIsWeb) return GetWellknownSupportResponse();
        throw Exception('HTTP ${response.statusCode}');
      }
      return GetWellknownSupportResponse.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>,
      );
    } catch (e, s) {
      if (kIsWeb) {
        Logs().d('Skipping unavailable Web support well-known', e, s);
        return GetWellknownSupportResponse();
      }
      rethrow;
    }
  }

  Future<HomeserverVersionInfo> fetchServerInfo() async {
    final domain = client.userID?.domain ?? client.homeserver?.host ?? '';
    if (kIsWeb) {
      // Federation endpoints (`/.well-known/matrix/server` and port 8448
      // `/_matrix/federation/v1/version`) are server-to-server APIs without
      // browser CORS headers. Query the standard CORS-enabled Matrix
      // Client-Server `/_matrix/client/versions` endpoint instead.
      var specLabel = 'Matrix';
      try {
        final versions = await client.getVersions();
        if (versions.versions.isNotEmpty) {
          specLabel = 'Matrix ${versions.versions.last}';
        }
      } catch (e, s) {
        Logs().d('Unable to fetch Matrix client versions on Web', e, s);
      }
      return (
        name: domain.isNotEmpty ? domain : 'Homeserver',
        version: specLabel,
        federationBaseUrl: null,
      );
    }

    final httpClient = client.httpClient;
    var federationBaseUrl = Uri(host: domain, port: 8448, scheme: 'https');
    try {
      final serverWellKnownResult = await httpClient.get(
        Uri.https(domain, '/.well-known/matrix/server'),
      );
      final serverWellKnown = jsonDecode(serverWellKnownResult.body);
      federationBaseUrl = Uri.https(serverWellKnown['m.server']);
    } catch (e, s) {
      Logs().w(
        'Unable to fetch federation base uri. Use $federationBaseUrl',
        e,
        s,
      );
    }

    final serverVersionResult = await http.get(
      federationBaseUrl.resolveUri(Uri(path: '/_matrix/federation/v1/version')),
    );
    final {
      'server': {'name': String name, 'version': String version},
    } = Map<String, Map<String, dynamic>>.from(
      jsonDecode(serverVersionResult.body),
    );

    return (name: name, version: version, federationBaseUrl: federationBaseUrl);
  }

  Future<DiscoveryInformation> fetchWellKnown() async {
    try {
      return await client.getWellknown();
    } catch (e, s) {
      final homeserver = client.homeserver;
      if (homeserver != null) {
        Logs().d('Falling back to active homeserver URL for well-known', e, s);
        return DiscoveryInformation(
          mHomeserver: HomeserverInformation(baseUrl: homeserver),
        );
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => SettingsHomeserverView(this);
}
