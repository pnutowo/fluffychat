// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

class _SessionDatabase implements DatabaseApi {
  final savedSession = <String, dynamic>{'token': 'stored-token'};
  bool failOnRead = false;
  int clearCalls = 0;

  @override
  Future<Map<String, dynamic>?> getClient(String name) async {
    if (failOnRead) throw StateError('Database temporarily unavailable');
    return savedSession;
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    savedSession.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _SessionDatabase database;
  late SessionPreservingClient client;

  setUp(() {
    database = _SessionDatabase();
    client = SessionPreservingClient('test-client', database: database)
      ..accessToken = 'stored-token';
    final subscription = client.onLoginStateChanged.stream.listen(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    addTearDown(() async {
      await subscription.cancel();
      await client.dispose(closeDatabase: false);
      client.httpClient.close();
    });
  });

  test('SDK initialization failure preserves the stored session', () async {
    database.failOnRead = true;

    await expectLater(
      client.preserveSessionDuringStartup(
        () => client.init(onInitStateChanged: client.onStartupInitState),
      ),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'cause',
          contains('Database temporarily unavailable'),
        ),
      ),
    );

    expect(database.clearCalls, 0);
    expect(database.savedSession['token'], 'stored-token');
    expect(client.accessToken, 'stored-token');
    expect(client.startupFailed, isTrue);
    expect(client.isLogged(), isFalse);
    expect(client.syncPending, isFalse);
  });

  test('explicit logout still clears during startup recovery', () async {
    await client.preserveSessionDuringStartup(() async {
      client.onStartupInitState(InitState.error);
      await client.clear(reason: SessionClearReason.logout);
    });

    expect(database.clearCalls, 1);
    expect(database.savedSession, isEmpty);
    expect(client.accessToken, isNull);
    expect(client.onSessionCleared.value, SessionClearReason.logout);
  });

  test('session invalidation clears after failed startup', () async {
    await expectLater(
      client.preserveSessionDuringStartup(() async {
        throw StateError('Startup interrupted');
      }),
      throwsStateError,
    );
    await client.clear(reason: SessionClearReason.unknownToken);

    expect(database.clearCalls, 1);
    expect(database.savedSession, isEmpty);
    expect(client.onSessionCleared.value, SessionClearReason.unknownToken);
  });

  test('token refresh cannot erase uninitialized encryption keys', () async {
    await expectLater(client.refreshAccessToken(), throwsStateError);

    expect(database.savedSession['token'], 'stored-token');
    expect(client.accessToken, 'stored-token');
  });
}
