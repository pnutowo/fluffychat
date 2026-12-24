// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(ErrorReporter.resetForTest);

  test('ignores transient offline and web fetch errors', () {
    expect(
      ErrorReporter.shouldIgnoreError(const SocketException('offline')),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(http.ClientException('Failed to fetch')),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(TimeoutException('timed out')),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(SyncConnectionException('sync failed')),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(
        const HomeserverEndpointPoolUnreachableException(),
      ),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(
        Exception('TypeError: Failed to fetch'),
      ),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(Exception('XMLHttpRequest error.')),
      isTrue,
    );
    expect(
      ErrorReporter.shouldIgnoreError(StateError('unexpected logic bug')),
      isFalse,
    );
  });

  testWidgets('never stacks multiple dialogs or spams identical errors', (
    tester,
  ) async {
    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Transient offline errors must open zero dialogs.
    await ErrorReporter(
      capturedContext,
      'Offline check',
    ).onErrorCallback(const HomeserverEndpointPoolUnreachableException());
    await ErrorReporter(
      capturedContext,
      'Web fetch',
    ).onErrorCallback(Exception('XMLHttpRequest error.'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsNothing);

    // Firing multiple genuine errors concurrently must open at most ONE dialog.
    for (var i = 0; i < 5; i++) {
      await ErrorReporter(
        capturedContext,
        'Unexpected bug',
      ).onErrorCallback(StateError('boom $i'));
    }
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsOneWidget);
    expect(find.textContaining('boom 0'), findsOneWidget);
    expect(find.textContaining('boom 1'), findsNothing);

    // Dismissing the dialog releases the lock, while identical error stays
    // throttled within the cooldown window.
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsNothing);

    await ErrorReporter(
      capturedContext,
      'Unexpected bug',
    ).onErrorCallback(StateError('boom 0'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsNothing);

    // A distinct new error can open a dialog once the previous one was closed.
    await ErrorReporter(
      capturedContext,
      'Another bug',
    ).onErrorCallback(StateError('distinct failure'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsOneWidget);
    expect(find.textContaining('distinct failure'), findsOneWidget);
  });
}
