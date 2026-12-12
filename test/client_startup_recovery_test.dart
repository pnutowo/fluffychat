// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings/pending_sessions_page.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:fluffychat/widgets/session_startup_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends SessionPreservingClient {
  _Client(super.clientName, {this.loggedIn = false})
    : super(database: _Database());

  final bool loggedIn;

  @override
  bool isLogged() => loggedIn;
}

Widget _localized(Widget child) => MaterialApp(
  locale: const Locale('zh'),
  localizationsDelegates: [
    ...L10n.localizationsDelegates,
    ...GlobalMaterialLocalizations.delegates,
    ...GlobalCupertinoLocalizations.delegates,
  ],
  supportedLocales: L10n.supportedLocales,
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences store;
  final clients = <_Client>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      ClientManager.clientNamespace: ['unavailable', 'healthy'],
    });
    store = await AppSettings.init(loadWebConfigFile: false);
    await store.setStringList(ClientManager.clientNamespace, [
      'unavailable',
      'healthy',
    ]);
    await store.remove(SessionDatabaseUnavailable.storageKey('unavailable'));
  });

  tearDown(() {
    for (final client in clients) {
      client.httpClient.close();
    }
    clients.clear();
  });

  test(
    'one inaccessible database preserves its name and other clients',
    () async {
      final attempts = <String>[];
      final result = await ClientManager.getClients(
        store: store,
        initialize: false,
        clientFactory: (name, _) async {
          attempts.add(name);
          if (name == 'unavailable') throw StateError('database unavailable');
          final client = _Client(name);
          clients.add(client);
          return client;
        },
      );

      expect(result.clients.map((client) => client.clientName), ['healthy']);
      expect(result.unavailableClientNames, ['unavailable']);
      expect(store.getStringList(ClientManager.clientNamespace), [
        'unavailable',
        'healthy',
      ]);
      expect(
        store.getBool(SessionDatabaseUnavailable.storageKey('unavailable')),
        isTrue,
      );

      attempts.clear();
      await ClientManager.getClients(
        store: store,
        initialize: false,
        clientFactory: (name, _) async {
          attempts.add(name);
          final client = _Client(name);
          clients.add(client);
          return client;
        },
      );
      expect(attempts, ['healthy']);
    },
  );

  testWidgets('all inaccessible sessions show the recovery screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      _localized(
        SessionStartupGate(
          clients: [],
          unavailableClientNames: ['unavailable'],
          store: store,
          builder: (_) => const Text('ready'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ready'), findsNothing);
    expect(find.textContaining('部分账号初始化失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('a healthy account can open when another is inaccessible', (
    tester,
  ) async {
    final healthy = _Client('healthy', loggedIn: true);
    clients.add(healthy);
    await tester.pumpWidget(
      _localized(
        SessionStartupGate(
          clients: [healthy],
          unavailableClientNames: ['unavailable'],
          store: store,
          builder: (ready) =>
              Scaffold(body: Text('ready: ${ready.single.clientName}')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ready: healthy'), findsOneWidget);
    expect(find.textContaining('部分账号初始化失败'), findsOneWidget);
  });

  testWidgets('pending sessions can be scheduled for a new attempt', (
    tester,
  ) async {
    await store.setBool(
      SessionDatabaseUnavailable.storageKey('unavailable'),
      true,
    );
    await tester.pumpWidget(_localized(PendingSessionsPage(store: store)));
    await tester.pumpAndSettle();

    expect(find.text('unavailable'), findsOneWidget);
    await tester.tap(find.text('下次启动重试'));
    await tester.pumpAndSettle();
    expect(
      store.getBool(SessionDatabaseUnavailable.storageKey('unavailable')),
      isNull,
    );
    expect(
      store.getStringList(ClientManager.clientNamespace),
      contains('unavailable'),
    );

    final result = await ClientManager.getClients(
      store: store,
      initialize: false,
      clientFactory: (name, _) async {
        final client = _Client(name);
        clients.add(client);
        return client;
      },
    );
    expect(result.clients.map((client) => client.clientName), [
      'unavailable',
      'healthy',
    ]);
  });
}
