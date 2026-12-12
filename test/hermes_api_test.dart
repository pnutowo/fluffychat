// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const roomA = '!Room:example.test';
const roomB = '!Room:example.test.evil';
const user = '@me:example.test';
const thread = r'$thread:example.test';

HermesApiClient clientFor(MockClient mock) => HermesApiClient(
  baseUri: Uri.parse('https://example.test'),
  httpClient: mock,
);

http.Response jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'room, case, source, thread, sender and ended transcript stay separate',
    () async {
      final rows = <Map<String, Object>>[
        {
          'id': 'wrong',
          'source': 'matrix',
          'chat_id': roomB,
          'title': roomA,
          'model': 'wrong-model',
        },
        {
          'id': 'wrong-case',
          'source': 'matrix',
          'chat_id': roomA.toLowerCase(),
          'model': 'wrong-case',
        },
        {
          'id': 'wrong-source',
          'source': 'telegram',
          'chat_id': roomA,
          'model': 'wrong-source',
        },
        {
          'id': 'conflicting',
          'source': 'matrix',
          'chat_id': roomA,
          'origin_json': jsonEncode({'platform': 'matrix', 'chat_id': roomB}),
          'model': 'conflicting',
        },
        {
          'id': 'wrong-user',
          'source': 'matrix',
          'session_key': 'agent:main:matrix:group:$roomA:@other:example.test',
          'model': 'wrong-user',
        },
        {
          'id': 'thread',
          'source': 'matrix',
          'session_key': 'agent:main:matrix:group:$roomA:$thread',
          'model': 'thread-model',
          'context_tokens': 450,
        },
        {
          'id': 'ended',
          'source': 'matrix',
          'session_key': 'agent:main:matrix:group:$roomA:$user',
          'model': 'custom:old-model',
          'ended_at': 1763866800,
          'context_tokens': 420,
        },
        {
          'id': 'active',
          'source': 'matrix',
          'session_key': 'agent:main:matrix:group:$roomA:$user',
          'model': 'custom:room-model',
          'context_tokens': 1000,
        },
      ];
      final api = clientFor(
        MockClient((request) async {
          expect(request.url.path, '/api/sessions');
          expect(request.url.queryParameters['source'], 'matrix');
          return jsonResponse({'sessions': rows});
        }),
      );
      final main = await api.fetchRoomSession(roomA, userId: user);
      expect(main.stats?.sessionId, 'active');
      expect(main.stats?.contextTokens, 1000);
      expect(main.models.map((m) => m.id), ['old-model', 'room-model']);
      final inThread = await api.fetchRoomSession(
        roomA,
        userId: user,
        threadId: thread,
      );
      expect(inThread.stats?.model, 'thread-model');
      expect(inThread.models.map((m) => m.id), ['thread-model']);
    },
  );

  test(
    'public Gateway projection without room binding yields no model or statistics',
    () async {
      final api = clientFor(
        MockClient((request) async {
          expect(request.url.path, endsWith('/sessions'));
          return jsonResponse({
            'object': 'list',
            'data': [
              {
                'id': 'unlinked-transcript',
                'source': 'matrix',
                'user_id': user,
                'title': roomA,
                'model': 'unlinked-model',
              },
            ],
            'has_more': true,
          });
        }),
      );
      final result = await api.fetchRoomSession(roomA, userId: user);
      expect(result.stats, isNull);
      expect(result.models, isEmpty);
    },
  );

  test('room metadata alone cannot identify a group participant', () async {
    final api = clientFor(
      MockClient(
        (request) async => jsonResponse({
          'sessions': [
            {
              'id': 'other-user',
              'source': 'matrix',
              'chat_id': roomA,
              'user_id': '@other:example.test',
              'model': 'other-model',
            },
            {
              'id': 'room-only',
              'source': 'matrix',
              'chat_id': roomA,
              'model': 'unknown-model',
            },
            {
              'id': 'own',
              'source': 'matrix',
              'chat_id': roomA,
              'user_id': user,
              'model': 'own-model',
              'context_tokens': 120,
            },
          ],
        }),
      ),
    );
    final result = await api.fetchRoomSession(roomA, userId: user);
    expect(result.stats?.sessionId, 'own');
    expect(result.models.map((model) => model.id), ['own-model']);
  });

  test(
    'can find a room on a later dashboard page and validates detail',
    () async {
      final api = clientFor(
        MockClient((request) async {
          if (request.url.path.endsWith('/ours')) {
            return jsonResponse({
              'session': {'id': 'ours', 'model': 'wrong', 'chat_id': roomB},
            });
          }
          if (request.url.queryParameters['offset'] == '1') {
            return jsonResponse({
              'sessions': [
                {
                  'id': 'ours',
                  'origin_json': jsonEncode({
                    'platform': 'matrix',
                    'chat_id': roomA,
                    'chat_type': 'dm',
                  }),
                  'model': 'ours-model',
                },
              ],
              'total': 2,
            });
          }
          return jsonResponse({
            'sessions': [
              {
                'id': 'theirs',
                'source': 'matrix',
                'chat_id': roomB,
                'model': 'theirs-model',
              },
            ],
            'total': 2,
          });
        }),
      );
      final result = await api.fetchRoomSession(roomA, userId: user);
      expect(result.stats?.sessionId, 'ours');
      expect(result.stats?.model, 'ours-model');
      expect(result.models.map((m) => m.id), ['ours-model']);
    },
  );

  test('does not choose one of multiple matching profiles', () async {
    final api = clientFor(
      MockClient(
        (request) async => jsonResponse({
          'sessions': [
            {
              'id': 'first',
              'session_key': 'agent:main:matrix:dm:$roomA',
              'model': 'first-model',
            },
            {
              'id': 'second',
              'session_key': 'agent:other:matrix:dm:$roomA',
              'model': 'second-model',
            },
          ],
        }),
      ),
    );
    expect((await api.fetchRoomSession(roomA, userId: user)).stats, isNull);
  });

  test(
    'reads a Bot-bound public session by exact ID, not by room title',
    () async {
      final api = clientFor(
        MockClient((request) async {
          expect(request.url.path, '/api/sessions/bot-session');
          return jsonResponse({
            'session': {
              'id': 'bot-session',
              'source': 'matrix',
              'model': 'bound-model',
              'input_tokens': 20,
              'output_tokens': 10,
            },
          });
        }),
      );
      final result = await api.fetchRoomSession(
        roomA,
        userId: user,
        reportedSessionId: 'bot-session',
      );
      expect(result.stats?.sessionId, 'bot-session');
      expect(result.stats?.model, 'bound-model');
      expect(result.stats?.totalTokens, 30);
    },
  );

  for (final detail in [
    {'id': 'different-id', 'source': 'matrix'},
    {'id': 'bound', 'source': 'telegram'},
    {'id': 'bound', 'source': 'matrix', 'chat_id': roomB},
    {'id': 'bound', 'source': 'matrix', 'ended_at': 1763866800},
  ]) {
    test('rejects conflicting or ended Bot-bound detail: $detail', () async {
      final api = clientFor(
        MockClient((request) async {
          return request.url.path.endsWith('/bound')
              ? jsonResponse({
                  'session': {...detail, 'model': 'wrong'},
                })
              : jsonResponse({'sessions': []});
        }),
      );
      final result = await api.fetchRoomSession(
        roomA,
        userId: user,
        reportedSessionId: 'bound',
      );
      expect(result.stats, isNull);
      expect(result.models, isEmpty);
    });
  }

  test('parses nested Gateway health metrics', () async {
    final api = clientFor(
      MockClient(
        (_) async => jsonResponse({
          'status': 'ok',
          'active_agents': 2,
          'api_server': {'active_runs': 3},
        }),
      ),
    );
    expect((await api.fetchHealth()).activeRuns, 3);
  });

  test(
    'reads only the requested session message page and reports HTTP failures',
    () async {
      final api = clientFor(
        MockClient((request) async {
          expect(request.url.path, '/api/sessions/bound/messages');
          expect(request.url.queryParameters, {
            'offset': '50',
            'limit': '50',
            'order': 'latest',
          });
          return jsonResponse({
            'data': [
              {'role': 'assistant', 'content': 'reply'},
            ],
          });
        }),
      );
      expect(
        (await api.fetchSessionMessages('bound', offset: 50)).single['content'],
        'reply',
      );
      final denied = clientFor(MockClient((_) async => http.Response('', 403)));
      await expectLater(denied.fetchSessionMessages('bound'), throwsException);
    },
  );

  test(
    'fetches provider-grouped model options, ignores aliases, and strips trailing /v1',
    () async {
      late Uri capturedUri;
      final api = HermesApiClient(
        baseUri: Uri.parse('http://127.0.0.1:8642/p/primary/v1'),
        apiKey: 'secret-key',
        httpClient: MockClient((request) async {
          capturedUri = request.url;
          expect(request.headers['Authorization'], 'Bearer secret-key');
          return jsonResponse({
            'model': 'gpt-6.1-terra',
            'provider': 'custom:newapi',
            'providers': [
              {
                'slug': 'custom:newapi',
                'name': 'newapi',
                'is_current': true,
                'is_user_defined': true,
                'authenticated': true,
                'source': 'user-config',
                'models': ['ahq-chaos-low', 'gpt-6.1-terra', 'grok-4.7'],
                'total_models': 97,
                'capabilities': {
                  'gpt-6.1-terra': {'fast': false, 'reasoning': true},
                },
                'featured_models': [],
                'aliases': ['custom:custom:newapi', 'custom:newapi'],
              },
              {
                'slug': 'custom:newapi-chat',
                'name': 'newapi-chat',
                'models': ['gpt-6.1-terra'],
              },
            ],
          });
        }),
      );

      final catalog = await api.fetchModelOptions(
        includeUnconfigured: false,
        refresh: true,
      );
      expect(capturedUri.path, '/p/primary/api/model/options');
      expect(capturedUri.queryParameters, {
        'include_unconfigured': 'false',
        'refresh': 'true',
      });
      expect(catalog.defaultModel, 'gpt-6.1-terra');
      expect(catalog.defaultProvider, 'custom:newapi');
      expect(catalog.providers.map((p) => p.slug), [
        'custom:newapi',
        'custom:newapi-chat',
      ]);
      expect(catalog.providers.first.displayName, 'newapi');
      expect(
        catalog.providers.first.capabilities['gpt-6.1-terra']?.reasoning,
        isTrue,
      );
      expect(catalog.providers.last.models, ['gpt-6.1-terra']);
    },
  );

  test('HermesGatewayEndpointPool classifies local vs remote addresses', () {
    expect(
      HermesGatewayEndpointPool.isLocalAddress('http://127.0.0.1:8642/p/a'),
      isTrue,
    );
    expect(
      HermesGatewayEndpointPool.isLocalAddress('http://192.168.1.20:8642'),
      isTrue,
    );
    expect(
      HermesGatewayEndpointPool.isLocalAddress('http://10.0.0.5:8642'),
      isTrue,
    );
    expect(
      HermesGatewayEndpointPool.isLocalAddress('https://hermes.example.com'),
      isFalse,
    );
  });

  test('HermesGatewayProfileStore resolves room override > bot match > default', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await HermesGatewayProfileStore.saveProfiles(const [
      HermesGatewayProfile(
        id: 'p_default',
        name: 'Default',
        remoteUrl: 'https://default.example.test/p/main',
        activeUrl: 'https://default.example.test/p/main',
        isDefault: true,
      ),
      HermesGatewayProfile(
        id: 'p_taste',
        name: 'primary',
        localUrl: 'http://192.168.1.5:8642/p/primary',
        remoteUrl: 'https://hermes.example.test/p/primary',
        activeUrl: 'http://192.168.1.5:8642/p/primary',
        botIds: ['@bot01:matrix.example.test'],
      ),
    ]);

    // Bot match wins over default.
    expect(
      HermesGatewayProfileStore.resolveForRoom(
        roomId: '!roomA:example.test',
        botUserId: '@bot01:matrix.example.test',
      )?.id,
      'p_taste',
    );
    // Unknown bot falls back to default.
    expect(
      HermesGatewayProfileStore.resolveForRoom(
        roomId: '!roomB:example.test',
        botUserId: '@other:matrix.example.test',
      )?.id,
      'p_default',
    );
    // Explicit per-room override wins over bot match.
    await HermesGatewayProfileStore.setRoomBinding(
      '!roomA:example.test',
      'p_default',
    );
    expect(
      HermesGatewayProfileStore.resolveForRoom(
        roomId: '!roomA:example.test',
        botUserId: '@bot01:matrix.example.test',
      )?.id,
      'p_default',
    );
  });
}
