// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _EndpointTestClient extends Client {
  _EndpointTestClient(
    super.clientName, {
    required super.database,
    super.httpClient,
  });

  @override
  UserId? get userID => const UserId('@alice:example.test');

  @override
  DeviceId? get deviceID => const DeviceId('DEVICE');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'switching endpoints retains credentials in SDK secure storage',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final store = await AppSettings.init(loadWebConfigFile: false);
      final secureStore = <String, String>{};
      const name = 'endpoint-secure-storage-test';
      final database = await MatrixSdkDatabase.init(
        name,
        database: await databaseFactoryFfi.openDatabase(
          ':memory:',
          options: OpenDatabaseOptions(singleInstance: false),
        ),
        sqfliteFactory: databaseFactoryFfi,
        secureStorage: (
          read: (key) async => secureStore[key],
          write: (key, value) async => secureStore[key] = value,
          delete: (key) async => secureStore.remove(key),
        ),
      );
      await database.storeClient(
        homeserverUrl: 'https://primary.example.test/',
        token: 'test-access-token',
        refreshToken: 'test-refresh-token',
        userId: const UserId('@alice:example.test'),
        deviceId: const DeviceId('DEVICE'),
        olmAccount: 'test-encryption-account',
      );
      final httpClient = MockClient((request) async {
        if (request.url.path.endsWith('/versions')) {
          return http.Response(
            jsonEncode({
              'versions': ['v1.1'],
            }),
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        return http.Response(
          jsonEncode({'user_id': '@alice:example.test'}),
          200,
        );
      });
      final client =
          _EndpointTestClient(name, database: database, httpClient: httpClient)
            ..accessToken = 'test-access-token'
            ..homeserver = Uri.parse('https://primary.example.test/');
      HomeserverEndpointPoolStore.setBackgroundSyncEnabled(name, false);
      addTearDown(() async {
        HomeserverEndpointPoolStore.clearAutomaticFailoverState(name);
        await client.dispose();
        httpClient.close();
      });

      final result = await HomeserverEndpointPoolStore.switchTo(
        client: client,
        store: store,
        endpoint: Uri.parse('https://backup.example.test/'),
      );

      expect(result, HomeserverEndpointSwitchResult.switched);
      final saved = await database.getClient(name);
      final secure = jsonDecode(secureStore['client_data_$name']!) as Map;
      for (final account in [saved!, secure]) {
        expect(account['homeserver_url'], 'https://backup.example.test/');
        expect(account['token'], 'test-access-token');
        expect(account['refresh_token'], 'test-refresh-token');
      }
      expect(saved['olm_account'], 'test-encryption-account');
      expect(
        secureStore['olm_account_$name'],
        'test-encryption-account',
      );
    },
  );

  group('HomeserverEndpointPool', () {
    test('normalizes trusted HTTPS and local HTTP addresses', () {
      expect(
        HomeserverEndpointPool.parseEndpoint(
          ' https://Matrix.Example.test/base ',
        )?.toString(),
        'https://matrix.example.test/base/',
      );
      expect(
        HomeserverEndpointPool.parseEndpoint(
          'http://localhost:8008',
        )?.toString(),
        'http://localhost:8008/',
      );
      expect(
        HomeserverEndpointPool.parseEndpoint('http://[::1]:8008')?.toString(),
        'http://[::1]:8008/',
      );
    });

    test('allows HTTP only for private IP ranges and loopback', () {
      for (final host in [
        '10.0.0.1',
        '172.16.0.1',
        '172.31.255.254',
        '192.168.1.10',
        '[fc00::1]',
        '[fdff::1]',
        '127.0.0.1',
      ]) {
        expect(
          HomeserverEndpointPool.parseEndpoint('http://$host:8008'),
          isNotNull,
          reason: host,
        );
      }
      for (final host in [
        '172.15.255.255',
        '172.32.0.1',
        '192.169.0.1',
        '8.8.8.8',
        '169.254.1.1',
        '[fe80::1]',
        '[2001:db8::1]',
        '[::ffff:192.168.1.1]',
        'matrix.local',
        '192.168.1.1.example.com',
      ]) {
        expect(
          HomeserverEndpointPool.parseEndpoint('http://$host:8008'),
          isNull,
          reason: host,
        );
      }
    });

    test('rejects untrusted address formats', () {
      expect(
        HomeserverEndpointPool.parseEndpoint('http://matrix.example.test'),
        isNull,
      );
      expect(
        HomeserverEndpointPool.parseEndpoint('https://token@example.test'),
        isNull,
      );
      expect(
        HomeserverEndpointPool.parseEndpoint(
          'https://matrix.example.test?access_token=secret',
        ),
        isNull,
      );
    });

    test('keeps endpoints unique and gives the active address priority', () {
      final primary = Uri.parse('https://primary.example.test/');
      final backup = Uri.parse('https://backup.example.test/');
      final pool = HomeserverEndpointPool(
        endpoints: [backup, primary, backup],
        activeEndpoint: primary,
      );

      expect(pool.endpoints.map((endpoint) => endpoint.toString()), [
        'https://backup.example.test/',
        'https://primary.example.test/',
      ]);
      expect(
        pool
            .candidates(currentEndpoint: backup)
            .map((endpoint) => endpoint.toString()),
        ['https://primary.example.test/', 'https://backup.example.test/'],
      );
    });
  });

  group('HomeserverAutomaticFailoverPolicy', () {
    const clientName = 'test-client';
    final now = DateTime.utc(2026, 1, 1);

    test('cooldowns repeated app-resume checks', () {
      final policy = HomeserverAutomaticFailoverPolicy(
        automaticCheckCooldown: const Duration(seconds: 20),
      );

      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now,
        ),
        isTrue,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 19)),
        ),
        isFalse,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 20)),
        ),
        isTrue,
      );
    });

    test('requires consecutive Sync connection errors before checking', () {
      final policy = HomeserverAutomaticFailoverPolicy(
        automaticCheckCooldown: Duration.zero,
      );

      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.syncConnectionError,
          now: now,
        ),
        isFalse,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.syncConnectionError,
          now: now.add(const Duration(seconds: 3)),
        ),
        isTrue,
      );

      policy.recordSyncSuccess(clientName);
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.syncConnectionError,
          now: now.add(const Duration(seconds: 6)),
        ),
        isFalse,
      );
    });

    test('backs off failed checks exponentially and resets after Sync', () {
      final policy = HomeserverAutomaticFailoverPolicy(
        automaticCheckCooldown: Duration.zero,
        failedAttemptInitialDelay: const Duration(seconds: 30),
        failedAttemptMaxDelay: const Duration(minutes: 2),
      );

      policy.recordAutomaticFailure(clientName, now: now);
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 29)),
        ),
        isFalse,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 30)),
        ),
        isTrue,
      );

      policy.recordAutomaticFailure(
        clientName,
        now: now.add(const Duration(seconds: 30)),
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 89)),
        ),
        isFalse,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 90)),
        ),
        isTrue,
      );

      policy.recordSyncSuccess(clientName);
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 91)),
        ),
        isTrue,
      );
    });

    test('keeps a newly switched endpoint in a short cooldown', () {
      final policy = HomeserverAutomaticFailoverPolicy(
        automaticCheckCooldown: Duration.zero,
        switchCooldown: const Duration(minutes: 1),
      );

      policy.recordAutomaticSwitch(clientName, now: now);
      policy.recordSyncSuccess(clientName);
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(seconds: 59)),
        ),
        isFalse,
      );
      expect(
        policy.shouldRun(
          clientName,
          trigger: HomeserverAutomaticFailoverTrigger.appResumed,
          now: now.add(const Duration(minutes: 1)),
        ),
        isTrue,
      );
    });
  });

  group('HomeserverEndpointPoolStore probes', () {
    test('checks the Matrix versions endpoint without a token', () async {
      final httpClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          'https://matrix.example.test/base/_matrix/client/versions',
        );
        expect(request.headers.containsKey('Authorization'), isFalse);
        return http.Response(
          jsonEncode({
            'versions': ['v1.11'],
          }),
          200,
        );
      });

      final probe = await HomeserverEndpointPoolStore.probe(
        Uri.parse('https://matrix.example.test/base/'),
        httpClient,
      );

      expect(probe.state, HomeserverEndpointState.reachable);
      expect(probe.latency, isNotNull);
    });

    test('requires the same Matrix account before switching', () async {
      final httpClient = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://matrix.example.test/_matrix/client/v3/account/whoami',
        );
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        return http.Response(
          jsonEncode({'user_id': '@alice:example.test'}),
          200,
        );
      });

      final verified = await HomeserverEndpointPoolStore.verifyAccount(
        Uri.parse('https://matrix.example.test/'),
        httpClient,
        accessToken: 'test-access-token',
        expectedUserId: '@alice:example.test',
      );
      expect(verified, HomeserverEndpointState.reachable);

      final wrongAccount = await HomeserverEndpointPoolStore.verifyAccount(
        Uri.parse('https://matrix.example.test/'),
        httpClient,
        accessToken: 'test-access-token',
        expectedUserId: '@bob:example.test',
      );
      expect(wrongAccount, HomeserverEndpointState.wrongAccount);
    });

    test('keeps the higher-priority endpoint when probes overlap', () async {
      final primary = Uri.parse('https://primary.example.test/');
      final backup = Uri.parse('https://backup.example.test/');
      final primaryResult = Completer<bool>();
      final backupResult = Completer<bool>();
      final selection = HomeserverEndpointPoolStore.findFirstUsableEndpoint(
        [primary, backup],
        (endpoint) =>
            endpoint == primary ? primaryResult.future : backupResult.future,
        maxConcurrentProbes: 2,
      );
      var selectionCompleted = false;
      unawaited(selection.then((_) => selectionCompleted = true));

      backupResult.complete(true);
      await Future<void>.delayed(Duration.zero);
      expect(selectionCompleted, isFalse);

      primaryResult.complete(true);
      expect(await selection, primary);
    });

    test('uses a reachable backup after the priority grace period', () async {
      final primary = Uri.parse('https://primary.example.test/');
      final backup = Uri.parse('https://backup.example.test/');
      final primaryResult = Completer<bool>();
      final backupResult = Completer<bool>();

      final selection = HomeserverEndpointPoolStore.findFirstUsableEndpoint(
        [primary, backup],
        (endpoint) =>
            endpoint == primary ? primaryResult.future : backupResult.future,
        maxConcurrentProbes: 2,
        priorityGrace: const Duration(milliseconds: 10),
      );

      backupResult.complete(true);
      expect(await selection, backup);
    });

    test('verifies only the selected endpoint account', () async {
      final primary = Uri.parse('https://primary.example.test/');
      final backup = Uri.parse('https://backup.example.test/');
      final tertiary = Uri.parse('https://tertiary.example.test/');
      final verifiedEndpoints = <Uri>[];

      final selection =
          await HomeserverEndpointPoolStore.findFirstVerifiedEndpoint(
            [primary, backup, tertiary],
            isReachable: (_) async => true,
            isAccountVerified: (endpoint) async {
              verifiedEndpoints.add(endpoint);
              return true;
            },
          );

      expect(selection, primary);
      expect(verifiedEndpoints, [primary]);
    });

    test(
      'verifies a backup only after the preferred account check fails',
      () async {
        final primary = Uri.parse('https://primary.example.test/');
        final backup = Uri.parse('https://backup.example.test/');
        final primaryVerification = Completer<bool>();
        final verifiedEndpoints = <Uri>[];

        final selection = HomeserverEndpointPoolStore.findFirstVerifiedEndpoint(
          [primary, backup],
          isReachable: (_) async => true,
          isAccountVerified: (endpoint) {
            verifiedEndpoints.add(endpoint);
            return endpoint == primary
                ? primaryVerification.future
                : Future.value(true);
          },
        );

        await Future<void>.delayed(Duration.zero);
        expect(verifiedEndpoints, [primary]);

        primaryVerification.complete(false);
        expect(await selection, backup);
        expect(verifiedEndpoints, [primary, backup]);
      },
    );

    test('stops endpoint selection at the supplied time budget', () async {
      final neverCompletes = Completer<bool>();
      final verificationCalls = <Uri>[];
      final selection =
          await HomeserverEndpointPoolStore.findFirstVerifiedEndpoint(
            [Uri.parse('https://primary.example.test/')],
            isReachable: (_) => neverCompletes.future,
            isAccountVerified: (endpoint) async {
              verificationCalls.add(endpoint);
              return true;
            },
            timeout: const Duration(milliseconds: 10),
          );

      expect(selection, isNull);
      expect(verificationCalls, isEmpty);
    });

    test('limits concurrent endpoint probes', () async {
      final endpoints = List.generate(
        4,
        (index) => Uri.parse('https://$index.example.test/'),
      );
      final results = {
        for (final endpoint in endpoints) endpoint: Completer<bool>(),
      };
      final started = <Uri>[];
      final selection = HomeserverEndpointPoolStore.findFirstUsableEndpoint(
        endpoints,
        (endpoint) {
          started.add(endpoint);
          return results[endpoint]!.future;
        },
      );

      expect(started, endpoints.take(3));
      results[endpoints.first]!.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(started, endpoints);

      results[endpoints[1]]!.complete(false);
      results[endpoints[2]]!.complete(false);
      results[endpoints[3]]!.complete(true);
      expect(await selection, endpoints[3]);
    });
  });

  group('Per-endpoint TLS pinning and trust registry', () {
    test('computes RFC 6234 SHA-256 fingerprint and normalizes hex', () {
      final abcDigest = HomeserverEndpointTlsRule.formatSha256(
        utf8.encode('abc'),
      );
      expect(
        abcDigest,
        'BA:78:16:BF:8F:01:CF:EA:41:41:40:DE:5D:AE:22:23:'
        'B0:03:61:A3:96:17:7A:9C:B4:10:FF:61:F2:00:15:AD',
      );
      expect(
        HomeserverEndpointTlsRule.normalizeSha256(
          abcDigest.replaceAll(':', '').toLowerCase(),
        ),
        abcDigest,
      );
      expect(HomeserverEndpointTlsRule.normalizeSha256('not-hex'), isNull);
    });

    test('persists TLS rules per endpoint and clears them on removal', () {
      final primary = Uri.parse('https://matrix.example.test/');
      final ipv6 = Uri.parse('https://[240e::1]:8448/');
      final fakeDer = utf8.encode('test-cert-der-bytes');
      final pin = HomeserverEndpointTlsRule.pinSha256(
        HomeserverEndpointTlsRule.formatSha256(fakeDer),
        subject: '/CN=matrix.example.test',
        issuer: '/CN=Test CA',
      );

      final pool = HomeserverEndpointPool(
        endpoints: [primary, ipv6],
        activeEndpoint: primary,
      ).withTlsRule(ipv6, pin);

      final roundTrip = HomeserverEndpointPool.fromJson(pool.toJson());
      expect(roundTrip.tlsRuleFor(primary).isStrict, isTrue);
      expect(
        roundTrip.tlsRuleFor(ipv6).mode,
        HomeserverEndpointTlsMode.pinSha256,
      );
      expect(roundTrip.tlsRuleFor(ipv6).pinnedSha256, pin.pinnedSha256);

      // Moving preserves TLS rule
      final moved = roundTrip.withEndpointMoved(1, 0);
      expect(moved.tlsRuleFor(ipv6).pinnedSha256, pin.pinnedSha256);

      // Removing endpoint drops its TLS rule
      final removed = moved.withEndpointRemoved(ipv6);
      expect(removed.tlsRules, isEmpty);
    });

    test('registry scopes pinned and insecure rules strictly to client+host+port', () {
      const clientA = 'tls-client-a';
      const clientB = 'tls-client-b';
      final ipv6 = Uri.parse('https://[240e::1]:8448/');
      final ddns = Uri.parse('https://ddns.example.test/');
      final goodDer = utf8.encode('good-certificate');
      final badDer = utf8.encode('mitm-certificate');

      final pool = HomeserverEndpointPool(
        endpoints: [ipv6, ddns],
        activeEndpoint: ipv6,
      )
          .withTlsRule(
            ipv6,
            HomeserverEndpointTlsRule.pinSha256(
              HomeserverEndpointTlsRule.formatSha256(goodDer),
            ),
          )
          .withTlsRule(ddns, HomeserverEndpointTlsRule.insecure);

      HomeserverEndpointTlsRegistry.syncPool(clientA, pool);
      addTearDown(() => HomeserverEndpointTlsRegistry.clearClient(clientA));

      // Exact match (both bracketed and unbracketed IPv6) succeeds
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: goodDer,
          host: '240e::1',
          port: 8448,
        ),
        isTrue,
      );
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: goodDer,
          host: '[240e::1]',
          port: 8448,
        ),
        isTrue,
      );
      // Wrong cert bytes rejected
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: badDer,
          host: '240e::1',
          port: 8448,
        ),
        isFalse,
      );
      // Wrong port rejected
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: goodDer,
          host: '240e::1',
          port: 443,
        ),
        isFalse,
      );
      // Different client rejected
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientB,
          derBytes: goodDer,
          host: '240e::1',
          port: 8448,
        ),
        isFalse,
      );
      // Insecure rule allows exact host:443 only
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: badDer,
          host: 'ddns.example.test',
          port: 443,
        ),
        isTrue,
      );
      expect(
        HomeserverEndpointTlsRegistry.allowsCertificate(
          clientName: clientA,
          derBytes: badDer,
          host: 'other.example.test',
          port: 443,
        ),
        isFalse,
      );
    });

    test('probe reports tlsFailure when endpoint raises TlsException', () async {
      final client = MockClient(
        (_) async => throw const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      );
      final probe = await HomeserverEndpointPoolStore.probe(
        Uri.parse('https://bad-cert.example.test/'),
        client,
      );
      expect(probe.state, HomeserverEndpointState.unavailable);
      expect(probe.failure, HomeserverEndpointSwitchResult.tlsFailure);
    });
  });
}
