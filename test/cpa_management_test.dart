// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/utils/cpa_management.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('CpaManagementApi base URL validation', () {
    test('allows local and private-network HTTP CPA servers', () {
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://127.0.0.1:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://localhost:8317'),
        isTrue,
      );
      expect(CpaManagementApi.isAllowedBaseUrl('http://[::1]:8317'), isTrue);
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://192.168.1.10:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://10.0.0.5:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://172.16.0.1:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://172.31.255.254:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://100.64.0.1:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://[fd7a:115c:a1e0::1]:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://[fe80::1]:8317'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://nas.local:8317'),
        isTrue,
      );
      expect(CpaManagementApi.isAllowedBaseUrl('http://cpa:8317'), isTrue);
      expect(
        CpaManagementApi.isAllowedManagementPageUrl(
          'http://192.168.1.10:8317/management.html',
        ),
        isTrue,
      );
    });

    test('requires HTTPS for public CPA servers', () {
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://cpa.example.com:8317'),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://8.8.8.8:8317'),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://172.32.0.1:8317'),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://100.128.0.1:8317'),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('http://[2001:db8::1]:8317'),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('https://cpa.example.com'),
        isTrue,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('https://cpa.example.com/cpa'),
        isFalse,
      );
    });

    test('rejects URLs that could carry hidden connection data', () {
      expect(
        CpaManagementApi.isAllowedBaseUrl(
          'https://user:password@cpa.example.com',
        ),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedBaseUrl('https://cpa.example.com?key=secret'),
        isFalse,
      );
    });

    test('builds management page URL without adding credentials', () {
      final uri = CpaManagementApi.managementPageUri('http://127.0.0.1:8317');

      expect(uri.toString(), 'http://127.0.0.1:8317/management.html');
    });

    test('uses the CPA server page unless a custom management page is set', () {
      expect(
        CpaManagementApi.resolveManagementPageUrl(
          baseUrl: 'http://127.0.0.1:8317',
        )?.toString(),
        'http://127.0.0.1:8317/management.html',
      );
      expect(
        CpaManagementApi.resolveManagementPageUrl(
          baseUrl: 'http://127.0.0.1:8317',
          customUrl: 'https://cpa.example.com/management.html',
        )?.toString(),
        'https://cpa.example.com/management.html',
      );
      expect(
        CpaManagementApi.resolveManagementPageUrl(
          baseUrl: 'http://127.0.0.1:8317',
          customUrl: 'http://cpa.example.com/management.html',
        ),
        isNull,
      );
    });

    test('applies the same secure URL policy to custom management pages', () {
      expect(
        CpaManagementApi.parseManagementPageUrl(
          'https://cpa.example.com/management.html',
        )?.toString(),
        'https://cpa.example.com/management.html',
      );
      expect(
        CpaManagementApi.isAllowedManagementPageUrl(
          'http://cpa.example.com/management.html',
        ),
        isFalse,
      );
      expect(
        CpaManagementApi.isAllowedManagementPageUrl(
          'http://127.0.0.1:8317/management.html',
        ),
        isTrue,
      );
    });
  });

  test(
    'uses CPA model definitions if auth-file models are unavailable',
    () async {
      final api = CpaManagementApi(
        baseUrl: 'https://cpa.example.com',
        managementKey: 'key',
        client: MockClient(
          (request) async => switch (request.url.path) {
            '/v0/management/auth-files/models' => http.Response(
              'not found',
              404,
            ),
            '/v0/management/model-definitions/codex' => http.Response(
              '{"models":[{"id":"sample-model"}]}',
              200,
            ),
            _ => throw StateError('Unexpected model endpoint'),
          },
        ),
      );
      final models = await api.fetchAvailableModels(
        authFiles: [
          CpaAuthFile.fromJson({'name': 'codex.json', 'provider': 'codex'}),
        ],
      );
      expect(models.single.id, 'sample-model');
    },
  );

  test(
    'reports a rejected CPA key instead of returning an empty list',
    () async {
      final api = CpaManagementApi(
        baseUrl: 'https://cpa.example.com',
        managementKey: 'key',
        client: MockClient((_) async => http.Response('forbidden', 403)),
      );
      await expectLater(
        api.fetchAvailableModels(
          authFiles: [
            CpaAuthFile.fromJson({'name': 'codex.json', 'provider': 'codex'}),
          ],
        ),
        throwsA(
          isA<CpaManagementException>().having(
            (e) => e.error,
            'error',
            CpaManagementError.unauthorized,
          ),
        ),
      );
    },
  );

  test('parses only non-secret auth file metadata', () {
    final account = CpaAuthFile.fromJson({
      'auth_index': 'a1b2',
      'name': 'account.json',
      'email': 'user@example.com',
      'account_type': 'codex',
      'account': 'sk-secret-must-not-be-retained',
      'status': 'active',
      'last_refresh': '2030-01-02T03:04:05Z',
      'disabled': false,
      'unavailable': false,
      'success': '12',
      'failed': 2,
      'recent_requests': [
        {'time': '12:00-12:10', 'success': 3, 'failed': 1},
      ],
      'access_token': 'must-not-be-consumed',
    });

    expect(account.displayName, 'account.json');
    expect(account.providerName, 'codex');
    expect(account.quotaProvider, CpaQuotaProvider.codex);
    expect(account.displayName, isNot(contains('sk-secret')));
    expect(account.success, 12);
    expect(account.failed, 2);
    expect(account.lastRefreshAt?.toUtc(), DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(account.recentRequests.single.success, 3);
    expect(account.recentRequests.single.failed, 1);
  });

  test('loads provider quota through safe, fixed api-call requests', () async {
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer management-secret');
      if (request.url.path.endsWith('/auth-files')) {
        return http.Response(
          jsonEncode({
            'files': [
              {
                'auth_index': 'codex-index',
                'name': 'codex.json',
                'provider': 'codex',
                'email': 'codex@example.com',
                'status': 'ready',
              },
              {
                'auth_index': 'claude-index',
                'name': 'claude.json',
                'provider': 'claude',
                'email': 'claude@example.com',
                'status': 'ready',
              },
              {
                'auth_index': 'kimi-index',
                'name': 'kimi.json',
                'provider': 'kimi',
                'status': 'ready',
              },
            ],
          }),
          200,
        );
      }

      final requestBody = jsonDecode(request.body) as Map<String, dynamic>;
      expect(requestBody['auth_index'], isNotEmpty);
      expect(requestBody['data'], isNull);
      expect(request.body, isNot(contains('management-secret')));
      expect(request.body, isNot(contains('sk-secret')));

      final url = requestBody['url'] as String;
      expect(requestBody['header']['Authorization'], 'Bearer \$TOKEN\$');
      final providerBody = switch (url) {
        'https://chatgpt.com/backend-api/wham/usage' => {
          'plan_type': 'plus',
          'credits': {'balance': '0', 'unlimited': false},
          'rate_limit': {
            'primary_window': {
              'used_percent': 23,
              'limit_window_seconds': 18000,
              'reset_after_seconds': 3600,
            },
            'secondary_window': {
              'used_percent': 42,
              'limit_window_seconds': 604800,
              'reset_after_seconds': 7200,
            },
          },
        },
        'https://chatgpt.com/backend-api/wham/rate-limit-reset-credits' => {
          'available_count': 2,
          'credits': [
            {
              'id': 'rc-1',
              'reset_type': 'codex_rate_limits',
              'status': 'available',
              'expires_at': '2030-01-10T00:00:00Z',
            },
          ],
        },
        'https://api.anthropic.com/api/oauth/usage' => {
          'five_hour': {
            'utilization': 12.5,
            'resets_at': '2030-01-01T00:00:00Z',
          },
          'seven_day': {'utilization': 34, 'resets_at': '2030-01-02T00:00:00Z'},
        },
        'https://api.anthropic.com/api/oauth/profile' => {
          'account': {'has_claude_pro': true},
        },
        'https://api.kimi.com/coding/v1/usages' => {
          'limits': [
            {
              'name': 'weekly requests',
              'detail': {'used': 25, 'limit': 100, 'reset_in': 3600},
            },
          ],
        },
        _ => throw StateError('Unexpected quota URL: $url'),
      };
      return http.Response(
        jsonEncode({'status_code': 200, 'body': jsonEncode(providerBody)}),
        200,
      );
    });

    final api = CpaManagementApi(
      baseUrl: 'http://127.0.0.1:8317',
      managementKey: 'management-secret',
      client: client,
    );
    final authFiles = await api.fetchAuthFiles();
    var quotaFutureCompleted = false;
    final completedProviders = <String>[];
    final accounts = await api.fetchQuotas(
      authFiles,
      onAccount: (index, accountQuota) {
        expect(index, inInclusiveRange(0, authFiles.length - 1));
        expect(quotaFutureCompleted, isFalse);
        completedProviders.add(accountQuota.account.providerName);
      },
    );
    quotaFutureCompleted = true;

    final byProvider = {
      for (final account in accounts) account.account.providerName: account,
    };
    expect(completedProviders, containsAll(['codex', 'claude', 'kimi']));
    expect(byProvider['codex']!.quota.state, CpaQuotaState.loaded);
    expect(byProvider['codex']!.quota.windows, hasLength(2));
    expect(byProvider['codex']!.quota.windows.first.usedPercent, 23);
    expect(byProvider['claude']!.quota.windows.first.usedPercent, 12.5);
    expect(byProvider['kimi']!.quota.windows.single.usedValue, 25);
    expect(byProvider['kimi']!.quota.windows.single.limitValue, 100);
  });

  test(
    'keeps quota loading incremental when one account request fails',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/v0/management/api-call');
        final requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        if (requestBody['auth_index'] == 'broken') {
          return http.Response('temporary management outage', 503);
        }
        return http.Response(
          jsonEncode({
            'status_code': 200,
            'body': jsonEncode({
              'rate_limit': {
                'primary_window': {
                  'used_percent': 10,
                  'limit_window_seconds': 18000,
                  'reset_after_seconds': 3600,
                },
              },
            }),
          }),
          200,
        );
      });
      final api = CpaManagementApi(
        baseUrl: 'http://127.0.0.1:8317',
        managementKey: 'management-secret',
        client: client,
      );
      final authFiles = ['broken', 'first', 'second', 'third']
          .map(
            (authIndex) => CpaAuthFile.fromJson({
              'auth_index': authIndex,
              'name': '$authIndex.json',
              'provider': 'codex',
              'status': 'ready',
            }),
          )
          .toList(growable: false);
      final completedIndexes = <int>[];

      final accounts = await api.fetchQuotas(
        authFiles,
        onAccount: (index, _) => completedIndexes.add(index),
      );

      expect(completedIndexes, containsAll([0, 1, 2, 3]));
      expect(completedIndexes, hasLength(authFiles.length));
      expect(accounts.map((account) => account.quota.state), [
        CpaQuotaState.error,
        CpaQuotaState.loaded,
        CpaQuotaState.loaded,
        CpaQuotaState.loaded,
      ]);
    },
  );

  test(
    'merges Antigravity Gemini and Claude/GPT pools across fallback hosts',
    () async {
      final client = MockClient((request) async {
        final requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        final url = requestBody['url'] as String;
        if (url.contains('loadCodeAssist')) {
          return http.Response(
            jsonEncode({
              'status_code': 200,
              'body': jsonEncode({
                'paidTier': {'id': 'g1-pro-tier', 'name': 'Google AI Pro'},
              }),
            }),
            200,
          );
        }
        if (url.contains('daily-cloudcode-pa.googleapis.com')) {
          return http.Response(
            jsonEncode({
              'status_code': 200,
              'body': jsonEncode({
                'groups': [
                  {
                    'displayName': 'Claude and GPT models',
                    'buckets': [
                      {
                        'bucketId': 'claude-5h',
                        'displayName': 'Five Hour Limit Remaining',
                        'window': '5h',
                        'remainingFraction': 1.0,
                      },
                    ],
                  },
                ],
              }),
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'status_code': 200,
            'body': jsonEncode({
              'groups': [
                {
                  'displayName': 'Gemini models',
                  'description': 'Models within this group: Gemini 2.5 Pro',
                  'buckets': [
                    {
                      'bucketId': 'gemini-5h',
                      'displayName': 'Five Hour Limit Remaining',
                      'window': '5h',
                      'remainingFraction': 1.0,
                    },
                    {
                      'bucketId': 'gemini-weekly',
                      'displayName': 'Weekly Limit Remaining',
                      'window': 'weekly',
                      'remainingFraction': 0.8,
                    },
                  ],
                },
              ],
            }),
          }),
          200,
        );
      });

      final api = CpaManagementApi(
        baseUrl: 'http://127.0.0.1:8317',
        managementKey: 'management-secret',
        client: client,
      );
      final account = CpaAuthFile.fromJson({
        'auth_index': 'ag-1',
        'name': 'antigravity-user@gmail.com.json',
        'provider': 'antigravity',
        'project_id': 'proj-123',
        'status': 'active',
      });

      final result = await api.fetchAccountQuota(account);
      expect(result.quota.state, CpaQuotaState.loaded);
      expect(result.quota.planLabel, 'Pro');
      expect(result.quota.antigravity?.groups, hasLength(2));
      expect(result.quota.antigravity!.groups.first.label, 'Gemini models');
      expect(
        result.quota.antigravity!.groups.first.models,
        containsAll(['Gemini 2.5 Pro', 'Gemini Argon']),
      );
    },
  );

  test(
    'merges xAI weekly and monthly billing with SuperGrok subscription',
    () async {
      final client = MockClient((request) async {
        final requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        final url = requestBody['url'] as String;
        final body = switch (url) {
          'https://cli-chat-proxy.grok.com/v1/billing?format=credits' => {
            'config': {
              'currentPeriod': {
                'type': 'WEEKLY',
                'end': '2030-01-10T00:00:00Z',
              },
              'creditUsagePercent': 96,
              'productUsage': [
                {'product': 'GrokBuild', 'usagePercent': 96},
                {'product': 'GrokChat', 'usagePercent': null},
              ],
            },
          },
          'https://cli-chat-proxy.grok.com/v1/billing' => {
            'config': {
              'monthlyLimit': {'val': 0},
              'used': {'val': 0},
              'billingPeriodEnd': '2030-02-01T00:00:00Z',
            },
          },
          'https://cli-chat-proxy.grok.com/v1/user?include=subscription' => {
            'subscriptionTier': 'SUPERGROK',
          },
          'https://cli-chat-proxy.grok.com/v1/settings' => {
            'subscription_tier_display': 'SuperGrok',
          },
          _ => throw StateError('Unexpected xAI URL: $url'),
        };
        return http.Response(
          jsonEncode({'status_code': 200, 'body': jsonEncode(body)}),
          200,
        );
      });

      final api = CpaManagementApi(
        baseUrl: 'http://127.0.0.1:8317',
        managementKey: 'management-secret',
        client: client,
      );
      final account = CpaAuthFile.fromJson({
        'auth_index': 'xai-1',
        'name': 'xai-user@icloud.com.json',
        'provider': 'xai',
        'status': 'active',
      });

      final result = await api.fetchAccountQuota(account);
      expect(result.quota.state, CpaQuotaState.loaded);
      expect(result.quota.planLabel, 'SuperGrok');
      expect(result.quota.planTier, CpaPlanTier.premium);
      expect(result.quota.xai?.remainingPercent, 4);
      expect(result.quota.xai?.productUsage, hasLength(2));
      expect(result.quota.xai?.productUsage.last.usagePercent, isNull);
    },
  );

  test('marks disabled auth files and skips querying their quota', () async {
    var apiCalls = 0;
    final api = CpaManagementApi(
      baseUrl: 'https://cpa.example.com',
      managementKey: 'key',
      client: MockClient((request) async {
        if (request.url.path == '/v0/management/api-call') {
          apiCalls++;
        }
        return http.Response('{}', 200);
      }),
    );

    final byFlag = CpaAuthFile.fromJson(const {
      'id': '1',
      'auth_index': 'idx_1',
      'provider': 'codex',
      'disabled': true,
      'status': 'active',
    });
    final byStatus = CpaAuthFile.fromJson(const {
      'id': '2',
      'auth_index': 'idx_2',
      'provider': 'claude',
      'disabled': false,
      'status': 'disabled',
    });
    final enabled = CpaAuthFile.fromJson(const {
      'id': '3',
      'auth_index': 'idx_3',
      'provider': 'codex',
      'disabled': false,
      'status': 'active',
    });

    expect(byFlag.isDisabled, isTrue);
    expect(byStatus.isDisabled, isTrue);
    expect(enabled.isDisabled, isFalse);

    final q1 = await api.fetchAccountQuota(byFlag);
    final q2 = await api.fetchAccountQuota(byStatus);
    expect(q1.quota.state, CpaQuotaState.unavailable);
    expect(q2.quota.state, CpaQuotaState.unavailable);
    expect(apiCalls, 0);
  });

  test(
    'still queries live quota for temporarily unavailable rate-limited accounts',
    () async {
      final api = CpaManagementApi(
        baseUrl: 'https://cpa.example.com',
        managementKey: 'key',
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final url = body['url'] as String;
          final providerBody = switch (url) {
            'https://chatgpt.com/backend-api/wham/usage' => {
              'plan_type': 'team',
              'rate_limit': {
                'allowed': false,
                'limit_reached': true,
                'primary_window': {
                  'used_percent': 100,
                  'limit_window_seconds': 18000,
                  'reset_at': 1796245155,
                },
                'secondary_window': {
                  'used_percent': 16,
                  'limit_window_seconds': 604800,
                  'reset_at': 1796802120,
                },
              },
            },
            'https://chatgpt.com/backend-api/wham/rate-limit-reset-credits' => {
              'available_count': 2,
              'credits': [],
            },
            _ => throw StateError('Unexpected quota URL: $url'),
          };
          return http.Response(
            jsonEncode({
              'status_code': 200,
              'body': jsonEncode(providerBody),
            }),
            200,
          );
        }),
      );

      final account = CpaAuthFile.fromJson(const {
        'id': 'codex-1',
        'auth_index': 'idx_codex_1',
        'name': 'codex-team.json',
        'provider': 'codex',
        'disabled': false,
        'unavailable': true,
        'status': 'error',
        'status_message':
            '{"error":{"type":"usage_limit_reached","message":"The usage limit has been reached","plan_type":"team","resets_at":1796245155,"limit_window_minutes":300,"resets_in_seconds":12416}}',
      });

      expect(account.isDisabled, isFalse);
      expect(account.unavailable, isTrue);
      expect(account.canQueryQuota, isTrue);
      expect(account.isQuotaExhaustedStatus, isTrue);

      final result = await api.fetchAccountQuota(account);
      expect(result.quota.state, CpaQuotaState.loaded);
      expect(result.quota.hasQuotaData, isTrue);
      expect(result.quota.hasExhaustedQuota, isTrue);
      expect(result.quota.windows, hasLength(2));
      expect(result.quota.windows.first.remainingPercent, 0);
      expect(result.quota.windows.last.remainingPercent, 84);
      expect(result.quota.codex?.resetCreditsAvailableCount, 2);
      expect(result.quota.codex?.canResetQuota, isTrue);
    },
  );

  group('CpaManagementApi Web browser diagnostics', () {
    test('detects HTTPS page calling non-loopback HTTP CPA as Mixed Content', () {
      expect(
        CpaManagementApi.isWebMixedContentBlocked(
          pageOrigin: 'https://chat.example.com',
          targetBaseUrl: 'http://192.168.1.100:8317',
        ),
        isTrue,
      );
      expect(
        CpaManagementApi.isWebMixedContentBlocked(
          pageOrigin: 'https://chat.example.com',
          targetBaseUrl: 'http://127.0.0.1:8317',
        ),
        isFalse,
      );
      expect(
        CpaManagementApi.isWebMixedContentBlocked(
          pageOrigin: 'http://192.168.1.100:8080',
          targetBaseUrl: 'http://192.168.1.100:8317',
        ),
        isFalse,
      );
      expect(
        CpaManagementApi.isWebMixedContentBlocked(
          pageOrigin: 'https://chat.example.com',
          targetBaseUrl: 'https://cpa.example.com',
        ),
        isFalse,
      );
    });

    test('detects remotely hosted Web app pointing to loopback CPA URL', () {
      expect(
        CpaManagementApi.isRemoteWebPointingToLoopback(
          pageOrigin: 'https://chat.example.com',
          targetBaseUrl: 'http://127.0.0.1:8317',
        ),
        isTrue,
      );
      expect(
        CpaManagementApi.isRemoteWebPointingToLoopback(
          pageOrigin: 'http://192.168.1.100:8080',
          targetBaseUrl: 'http://localhost:8317',
        ),
        isTrue,
      );
      expect(
        CpaManagementApi.isRemoteWebPointingToLoopback(
          pageOrigin: 'http://localhost:8080',
          targetBaseUrl: 'http://127.0.0.1:8317',
        ),
        isFalse,
      );
      expect(
        CpaManagementApi.isRemoteWebPointingToLoopback(
          pageOrigin: 'https://chat.example.com',
          targetBaseUrl: 'https://cpa.example.com',
        ),
        isFalse,
      );
    });
  });
}
