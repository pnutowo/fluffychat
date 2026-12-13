// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffychat/utils/notifications/background_push.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('UnifiedPush diagnostic helpers', () {
    test('extractUnifiedPushTestNonce parses plain-text and JSON payloads', () {
      expect(
        BackgroundPush.extractUnifiedPushTestNonce(
          Uint8List.fromList(utf8.encode('fluffychat_up_test:abc_123')),
        ),
        'abc_123',
      );
      expect(
        BackgroundPush.extractUnifiedPushTestNonce(
          Uint8List.fromList(
            utf8.encode(jsonEncode({'fluffychat_up_test': 'json_nonce'})),
          ),
        ),
        'json_nonce',
      );
      // Normal Matrix push notification must not be intercepted.
      expect(
        BackgroundPush.extractUnifiedPushTestNonce(
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'notification': {'event_id': '\$evt1', 'room_id': '!room:test'},
              }),
            ),
          ),
        ),
        isNull,
      );
    });

    test('expectedDeviceAppId truncates at 64 characters per Matrix spec', () {
      final shortId = BackgroundPush.expectedDeviceAppId('DEV123');
      expect(shortId.endsWith('.DEV123'), isTrue);
      expect(shortId.length, lessThanOrEqualTo(64));

      final longId = BackgroundPush.expectedDeviceAppId('X' * 80);
      expect(longId.length, 64);
    });

    test('probeMatrixGateway prefers reachable self-hosted gateway', () async {
      final client = MockClient((request) async {
        if (request.url.toString() ==
            'https://push.example.org/_matrix/push/v1/notify') {
          return http.Response(
            jsonEncode({
              'unifiedpush': {'gateway': 'matrix'},
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final result = await BackgroundPush.probeMatrixGateway(
        'https://push.example.org/UP?token=secret',
        httpClient: client,
      );
      expect(result.reachable, isTrue);
      expect(result.isSelfHosted, isTrue);
      expect(
        result.gatewayUrl,
        'https://push.example.org/_matrix/push/v1/notify',
      );
    });

    test(
      'probeMatrixGateway falls back to official UnifiedPush Matrix gateway',
      () async {
        final client = MockClient((request) async {
          if (request.url.toString() ==
              BackgroundPush.defaultUnifiedPushGatewayUrl) {
            return http.Response(jsonEncode({'gateway': 'matrix'}), 200);
          }
          return http.Response('not found', 404);
        });

        final result = await BackgroundPush.probeMatrixGateway(
          'https://ntfy.example.org/up12345?up=1',
          httpClient: client,
        );
        expect(result.reachable, isTrue);
        expect(result.isSelfHosted, isFalse);
        expect(result.gatewayUrl, BackgroundPush.defaultUnifiedPushGatewayUrl);
      },
    );

    test(
      'runUnifiedPushLoopbackTest resolves delivered when callback arrives',
      () async {
        final push = BackgroundPush.clientOnly(const []);
        var acceptedStatus = 0;
        final client = MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.headers['TTL'], '60');
          final bodyBytes = Uint8List.fromList(request.bodyBytes);
          Future<void>.delayed(const Duration(milliseconds: 20), () {
            expect(push.handleTestUnifiedPushPayload(bodyBytes), isTrue);
          });
          return http.Response('ok', 200);
        });

        final result = await push.runUnifiedPushLoopbackTest(
          endpoint: 'https://ntfy.example.org/up12345?up=1',
          httpClient: client,
          receiveTimeout: const Duration(seconds: 2),
          onServerAccepted: (status) => acceptedStatus = status,
        );

        expect(acceptedStatus, 200);
        expect(result.status, UnifiedPushLoopbackStatus.delivered);
        expect(result.httpStatusCode, 200);
        expect(result.roundTripMs, isNotNull);
        expect(push.pendingTests, isEmpty);
      },
    );

    test(
      'runUnifiedPushLoopbackTest distinguishes HTTP error vs receive timeout',
      () async {
        final push = BackgroundPush.clientOnly(const []);

        final httpFail = await push.runUnifiedPushLoopbackTest(
          endpoint: 'https://ntfy.example.org/up12345?up=1',
          httpClient: MockClient((_) async => http.Response('gone', 410)),
        );
        expect(httpFail.status, UnifiedPushLoopbackStatus.httpError);
        expect(httpFail.httpStatusCode, 410);

        final timeoutResult = await push.runUnifiedPushLoopbackTest(
          endpoint: 'https://ntfy.example.org/up12345?up=1',
          httpClient: MockClient((_) async => http.Response('ok', 202)),
          receiveTimeout: const Duration(milliseconds: 80),
        );
        expect(timeoutResult.status, UnifiedPushLoopbackStatus.receiveTimeout);
        expect(timeoutResult.httpStatusCode, 202);
        expect(push.pendingTests, isEmpty);
      },
    );
  });
}
