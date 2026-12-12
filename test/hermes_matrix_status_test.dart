// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _FakeStreamClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;

  _FakeStreamClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

void main() {
  test('parses live Matrix status snapshot and never renders unknown cost as \$0', () {
    final snap = HermesMatrixStatusSnapshot.fromJson(
      {
        'schema_version': 1,
        'gateway_epoch': 7,
        'revision': 2,
        'cursor': 'd7fd0575c1374eacbbabd46edb5c5cd5:2',
        'server_time': '2026-11-24T12:54:12.896717+00:00',
        'scope': {
          'profile': 'primary',
          'platform': 'matrix',
          'room_id': '!exampleRoom:example.org',
          'thread_id': null,
          'user_id': '@alice:example.org',
        },
        'binding': {
          'status': 'bound',
          'session_id': '20261124_092720_49a25cdc',
          'lineage_root_id': '20261124_092720_49a25cdc',
          'segment_id': '20261124_125628_1242bf',
          'lane_id': '6d20c590e8e9482a9520ecc0781b1adb',
          'generation': 1,
        },
        'model': {
          'selected': {
            'model': 'gpt-6.1-sol',
            'provider': 'custom:newapi',
            'source': 'session_override',
            'applies_to': 'next_run',
          },
          'executing': {
            'model': 'gpt-6.1-sol',
            'provider': 'custom:newapi',
            'fallback': false,
          },
        },
        'context': {
          'context_tokens': 266100,
          'context_limit': 400000,
          'measurement': 'provider_usage',
          'window_usage_percent': 66.525,
          'compression_count': 1,
        },
        'usage': {
          'session': {
            'input_tokens': 430236,
            'output_tokens': 28672,
            'cache_read_tokens': 9693184,
            'cache_write_tokens': 0,
            'reasoning_tokens': 1877,
            'prompt_tokens': 10123420,
            'total_tokens': 10152092,
            'api_calls': 55,
            'cost': {
              'currency': 'USD',
              'actual': null,
              'estimated': 0.0,
              'status': 'unknown',
              'source': 'none',
            },
          },
          'run': {
            'input_tokens': 4803,
            'output_tokens': 434,
            'cache_read_tokens': 789248,
            'cache_write_tokens': 0,
            'reasoning_tokens': 20,
            'prompt_tokens': 794051,
            'total_tokens': 794485,
            'api_calls': 3,
            'cost': {
              'currency': 'USD',
              'actual': null,
              'estimated': 0.0,
              'status': 'unknown',
              'source': 'none',
            },
          },
          'pending_request': {
            'request_id': 'req_3',
            'usage_status': 'pending',
          },
        },
        'runtime': {
          'state': 'running',
          'phase': 'tool',
          'active_tools': [
            {'tool_call_id': 'call_1', 'name': 'web_search'},
          ],
          'run_id': 'run_1',
          'queue_depth': 1,
          'elapsed_ms': 29414,
          'phase_elapsed_ms': 1200,
        },
        'freshness': {'source': 'live', 'stale': false},
      },
      receivedMonoMs: 10000,
    );

    expect(snap, isNotNull);
    expect(snap!.binding.isBound, isTrue);
    expect(snap.binding.sessionId, '20261124_092720_49a25cdc');
    expect(snap.selectedModel?.model, 'gpt-6.1-sol');
    expect(snap.selectedModel?.provider, 'custom:newapi');
    expect(snap.context.isMeasured, isTrue);
    expect(snap.context.quickBarSummary, '67%');
    expect(snap.context.compressionCount, 1);
    expect(snap.sessionUsage?.cost.formattedKnownCost, isNull);
    expect(snap.runUsage?.cost.formattedKnownCost, isNull);
    expect(snap.sessionUsage?.cacheHitRate, closeTo(95.75, 0.1));
    expect(snap.runUsage?.cacheHitRate, closeTo(99.4, 0.1));
    expect(snap.pendingRequestId, 'req_3');
    expect(snap.runtime.isRunning, isTrue);
    expect(snap.runtime.activeTools.single.name, 'web_search');

    // Anchored monotonic elapsed advances while running, freezes when stale.
    expect(snap.liveElapsed(nowMonoMs: 12500), const Duration(milliseconds: 31914));
    expect(
      snap.liveElapsed(nowMonoMs: 12500, stale: true),
      const Duration(milliseconds: 29414),
    );
  });

  test('unknown context during compression never masquerades as 0%', () {
    final snap = HermesMatrixStatusSnapshot.fromJson({
      'schema_version': 1,
      'gateway_epoch': 7,
      'revision': 5,
      'binding': {'status': 'unbound', 'session_id': null, 'lane_id': 'l1'},
      'context': {
        'context_tokens': null,
        'context_limit': 400000,
        'measurement': 'unknown',
      },
      'runtime': {'state': 'unbound'},
    });

    expect(snap, isNotNull);
    expect(snap!.binding.isBound, isFalse);
    expect(snap.context.isUnknown, isTrue);
    expect(snap.context.quickBarSummary, isNull);
    expect(snap.toLegacySessionStats(), isNull);
  });

  test('parseHermesSseStream ignores keepalive comments and parses frames', () async {
    var activityCount = 0;
    final raw = [
      ': keepalive\n\n',
      'id: cur:1\nevent: status.snapshot\ndata: {"snapshot":{"revision":1}}\n\n',
      ': keepalive\n',
      'id: cur:2\nevent: status.updated\ndata: {"reason":"usage.settled",\ndata: "snapshot":{"revision":2}}\n\n',
    ];
    final events = await parseHermesSseStream(
      Stream.fromIterable(raw.map(utf8.encode)),
      onActivity: () => activityCount++,
    ).toList();

    expect(activityCount, 4);
    expect(events.length, 2);
    expect(events[0].id, 'cur:1');
    expect(events[0].event, 'status.snapshot');
    expect(events[1].id, 'cur:2');
    expect(events[1].event, 'status.updated');
    expect(events[1].data, '{"reason":"usage.settled",\n"snapshot":{"revision":2}}');
  });

  test('shouldApplyHermesStatusSnapshot deduplicates by epoch, lane and revision', () {
    HermesMatrixStatusSnapshot makeSnap({
      String epoch = '7',
      String lane = 'lane-a',
      int gen = 1,
      int rev = 1,
    }) => HermesMatrixStatusSnapshot(
      schemaVersion: 1,
      gatewayEpoch: epoch,
      revision: rev,
      binding: HermesMatrixBindingInfo(
        status: 'bound',
        sessionId: 's1',
        laneId: lane,
        generation: gen,
      ),
      context: const HermesMatrixContextInfo(),
      runtime: const HermesMatrixRuntimeInfo(state: 'idle'),
      receivedMonoMs: 0,
    );

    final base = makeSnap(rev: 5);
    expect(shouldApplyHermesStatusSnapshot(base, makeSnap(rev: 5)), isFalse);
    expect(shouldApplyHermesStatusSnapshot(base, makeSnap(rev: 4)), isFalse);
    expect(shouldApplyHermesStatusSnapshot(base, makeSnap(rev: 6)), isTrue);
    expect(
      shouldApplyHermesStatusSnapshot(base, makeSnap(epoch: '8', rev: 1)),
      isTrue,
    );
    expect(
      shouldApplyHermesStatusSnapshot(base, makeSnap(lane: 'lane-b', rev: 1)),
      isTrue,
    );
    expect(
      shouldApplyHermesStatusSnapshot(base, makeSnap(rev: 1), forceBaseline: true),
      isTrue,
    );
  });

  test('service fetches REST snapshot, streams SSE updates, and strips /v1', () async {
    final requestedUris = <Uri>[];
    final sseController = StreamController<List<int>>();

    final service = HermesMatrixStatusService.forTesting(
      readApiKey: (_) async => 'secret-key',
      clientFactory: () => _FakeStreamClient((request) async {
        requestedUris.add(request.url);
        expect(request.headers['Authorization'], 'Bearer secret-key');
        if (request.url.path.endsWith('/api/matrix/status')) {
          final body = jsonEncode({
            'schema_version': 1,
            'gateway_epoch': 7,
            'revision': 1,
            'cursor': 'c:1',
            'binding': {
              'status': 'bound',
              'session_id': 'sess_1',
              'lane_id': 'lane_1',
              'generation': 1,
            },
            'model': {
              'selected': {'model': 'gpt-6.1-sol', 'provider': 'custom:newapi'},
            },
            'context': {'measurement': 'unknown'},
            'runtime': {'state': 'idle'},
            'freshness': {'source': 'live', 'stale': false},
          });
          return http.StreamedResponse(
            Stream.value(utf8.encode(body)),
            200,
          );
        }
        return http.StreamedResponse(sseController.stream, 200);
      }),
    );

    const key = (
      baseUrl: 'http://127.0.0.1:8642/p/primary/v1',
      roomId: '!room:example.test',
      threadId: null,
      userId: '@root:example.test',
    );
    final listenable = service.watchLane(key);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(requestedUris.first.path, '/p/primary/api/matrix/status');
    expect(listenable.value.snapshot?.binding.sessionId, 'sess_1');
    expect(listenable.value.connectionState, HermesMatrixConnectionState.connected);

    sseController.add(
      utf8.encode(
        'id: c:2\nevent: status.updated\ndata: ${jsonEncode({
          'reason': 'usage.settled',
          'snapshot': {
            'schema_version': 1,
            'gateway_epoch': 7,
            'revision': 2,
            'cursor': 'c:2',
            'binding': {
              'status': 'bound',
              'session_id': 'sess_1',
              'lane_id': 'lane_1',
              'generation': 1,
            },
            'model': {
              'selected': {'model': 'gpt-6.1-terra', 'provider': 'custom:newapi'},
            },
            'context': {
              'context_tokens': 100000,
              'context_limit': 400000,
              'measurement': 'provider_usage',
              'window_usage_percent': 25.0,
            },
            'runtime': {'state': 'running', 'phase': 'reasoning', 'elapsed_ms': 4200},
            'freshness': {'source': 'live', 'stale': false},
          },
        })}\n\n',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(listenable.value.snapshot?.revision, 2);
    expect(listenable.value.snapshot?.selectedModel?.model, 'gpt-6.1-terra');
    expect(listenable.value.snapshot?.context.quickBarSummary, '25%');
    expect(listenable.value.snapshot?.runtime.phase, 'reasoning');

    service.unwatchLane(key);
    await sseController.close();
    service.disposeAll();
  });

  test('service marks 404 gateways as unsupported for graceful fallback', () async {
    final service = HermesMatrixStatusService.forTesting(
      readApiKey: (_) async => null,
      clientFactory: () => _FakeStreamClient(
        (_) async => http.StreamedResponse(Stream.value(utf8.encode('Not Found')), 404),
      ),
    );

    const key = (
      baseUrl: 'http://127.0.0.1:8642',
      roomId: '!room:example.test',
      threadId: null,
      userId: '@root:example.test',
    );
    final listenable = service.watchLane(key);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(listenable.value.isUnsupported, isTrue);

    service.unwatchLane(key);
    service.disposeAll();
  });

  test('carries over last measured context during tool loop, clears on compression', () async {
    final sseController = StreamController<List<int>>();
    final service = HermesMatrixStatusService.forTesting(
      readApiKey: (_) async => 'secret-key',
      clientFactory: () => _FakeStreamClient((request) async {
        if (request.url.path.endsWith('/api/matrix/status')) {
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                jsonEncode({
                  'schema_version': 1,
                  'gateway_epoch': 7,
                  'revision': 1,
                  'cursor': 'c:1',
                  'binding': {
                    'status': 'bound',
                    'session_id': 'sess_1',
                    'segment_id': 'seg_1',
                    'lane_id': 'lane_1',
                    'generation': 1,
                  },
                  'context': {
                    'context_tokens': 88000,
                    'context_limit': 400000,
                    'measurement': 'provider_usage',
                    'window_usage_percent': 22.0,
                    'compression_count': 0,
                  },
                  'runtime': {'state': 'running', 'phase': 'preparing'},
                  'freshness': {'source': 'live', 'stale': false},
                }),
              ),
            ),
            200,
          );
        }
        return http.StreamedResponse(sseController.stream, 200);
      }),
    );

    const key = (
      baseUrl: 'http://127.0.0.1:8642/p/primary',
      roomId: '!room:example.test',
      threadId: null,
      userId: '@root:example.test',
    );
    final listenable = service.watchLane(key);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(listenable.value.effectiveContext?.info.quickBarSummary, '22%');
    expect(listenable.value.effectiveContext?.carriedOver, isFalse);

    // Next tool step temporarily reports unknown context in the same segment.
    sseController.add(
      utf8.encode(
        'id: c:2\nevent: status.updated\ndata: ${jsonEncode({
          'reason': 'tool.started',
          'snapshot': {
            'schema_version': 1,
            'gateway_epoch': 7,
            'revision': 2,
            'cursor': 'c:2',
            'binding': {
              'status': 'bound',
              'session_id': 'sess_1',
              'segment_id': 'seg_1',
              'lane_id': 'lane_1',
              'generation': 1,
            },
            'context': {
              'context_tokens': null,
              'context_limit': 400000,
              'measurement': 'unknown',
              'compression_count': 0,
            },
            'runtime': {'state': 'running', 'phase': 'tool'},
            'freshness': {'source': 'live', 'stale': false},
          },
        })}\n\n',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(listenable.value.effectiveContext?.info.quickBarSummary, '22%');
    expect(listenable.value.effectiveContext?.carriedOver, isTrue);

    // Entering compressing phase must clear carried-over context immediately.
    sseController.add(
      utf8.encode(
        'id: c:3\nevent: status.updated\ndata: ${jsonEncode({
          'reason': 'run.phase_changed',
          'snapshot': {
            'schema_version': 1,
            'gateway_epoch': 7,
            'revision': 3,
            'cursor': 'c:3',
            'binding': {
              'status': 'bound',
              'session_id': 'sess_1',
              'segment_id': 'seg_1',
              'lane_id': 'lane_1',
              'generation': 1,
            },
            'context': {
              'context_tokens': null,
              'context_limit': 400000,
              'measurement': 'unknown',
              'compression_count': 0,
            },
            'runtime': {'state': 'running', 'phase': 'compressing'},
            'freshness': {'source': 'live', 'stale': false},
          },
        })}\n\n',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(listenable.value.effectiveContext?.info.isUnknown, isTrue);

    service.unwatchLane(key);
    await sseController.close();
    service.disposeAll();
  });

  test('uses dedicated sseClientFactory for SSE event stream requests', () async {
    final restPaths = <String>[];
    final ssePaths = <String>[];
    final sseController = StreamController<List<int>>();

    final service = HermesMatrixStatusService.forTesting(
      clientFactory: () => _FakeStreamClient((req) async {
        restPaths.add(req.url.path);
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              jsonEncode({
                'schema_version': 1,
                'gateway_epoch': 1,
                'revision': 1,
                'cursor': 'c:1',
                'binding': {'status': 'bound', 'lane_id': 'lane_sse'},
                'runtime': {'state': 'idle', 'phase': 'idle'},
                'freshness': {'source': 'live', 'stale': false},
              }),
            ),
          ),
          200,
        );
      }),
      sseClientFactory: () => _FakeStreamClient((req) async {
        ssePaths.add(req.url.path);
        return http.StreamedResponse(sseController.stream, 200);
      }),
      readApiKey: (_) async => 'secret-token',
    );

    const key = (
      baseUrl: 'https://hermes.example.test',
      roomId: '!room:example.test',
      threadId: null,
      userId: '@u:example.test',
    );

    final listenable = service.watchLane(key);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(restPaths, ['/api/matrix/status']);
    expect(ssePaths, ['/api/matrix/status/events']);
    expect(
      listenable.value.connectionState,
      HermesMatrixConnectionState.connected,
    );

    service.unwatchLane(key);
    await sseController.close();
    service.disposeAll();
  });
}
