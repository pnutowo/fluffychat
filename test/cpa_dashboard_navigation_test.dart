// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/routes.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/cpa_dashboard/cpa_dashboard_page.dart';
import 'package:fluffychat/utils/cpa_management.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const url = 'https://cpa.example.com';
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.messageStyle.setItem('classic');
    await AppSettings.cpaManagementBaseUrl.setItem(url);
    await CpaManagementCredentials.instance.write(url, 'test-only');
  });

  test('CPA URLs retain the rooms or settings parent on back', () {
    final router = GoRouter(routes: AppRoutes.routes);
    addTearDown(router.dispose);
    for (final parent in ['/rooms', '/rooms/settings']) {
      final uri = Uri.parse('$parent/cpa');
      final match = router.configuration.findMatch(uri);
      expect(match.fullPath, uri.path);
      expect(match.remove(match.last).uri.path, parent);
    }
  });

  testWidgets(
    'wide standalone CPA returns to caller and keeps data on refresh failure',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var requests = 0;
      final pending = Completer<http.Response>();
      final client = MockClient((request) async {
        requests++;
        if (requests == 1) {
          return http.Response(
            '[{"name":"one.json","provider":"claude"},{"name":"two.json","provider":"codex"}]',
            200,
          );
        }
        if (requests == 2) return pending.future;
        return http.Response('[{"name":"two.json","provider":"codex"}]', 200);
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const CpaDashboardPage()),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsOneWidget);
        final first = find.text('one.json');
        final second = find.text('two.json');
        expect(tester.getTopLeft(first).dy, tester.getTopLeft(second).dy);
        expect(
          tester.getTopLeft(first).dx,
          lessThan(tester.getTopLeft(second).dx),
        );
        await tester.binding.setSurfaceSize(const Size(360, 900));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(first).dy,
          lessThan(tester.getTopLeft(second).dy),
        );
        await tester.binding.setSurfaceSize(const Size(1100, 900));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Claude (1)'));
        await tester.pumpAndSettle();
        final refresh = tester
            .widget<RefreshIndicator>(
              find.byWidgetPredicate((w) => w is RefreshIndicator),
            )
            .onRefresh;
        final loading = refresh();
        await refresh();
        await tester.pump();
        expect(requests, 2);
        pending.complete(http.Response('', 503));
        await loading;
        await tester.pumpAndSettle();
        final l10n = L10n.of(tester.element(find.byType(CpaDashboardPage)));
        expect(find.text(l10n.cpaStaleData), findsOneWidget);
        expect(find.text('Claude (1)'), findsOneWidget);
        await refresh();
        await tester.pumpAndSettle();
        expect(find.text(l10n.cpaNoMatchingAccounts), findsNothing);
        expect(find.text(l10n.cpaStaleData), findsNothing);
        expect(requests, 3);
        expect(find.text('Codex (1)'), findsNothing);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);

        await AppSettings.messageStyle.setItem('grok');
        await tester.binding.setSurfaceSize(const Size(360, 740));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(CpaDashboardPage), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);
      }, () => client);
    },
  );
}
