// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/grok_search_results.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  Widget page(int count) => MaterialApp(
    home: GrokPage(
      title: 'Search',
      scrollBehindHeader: true,
      body: GrokSearchResults(
        search: const SizedBox(height: 70, child: TextField()),
        results: ListView(
          shrinkWrap: GrokStyle.isActive,
          physics: GrokStyle.isActive
              ? const NeverScrollableScrollPhysics()
              : null,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(height: 60, child: Text('Row $i')),
          ],
        ),
      ),
    ),
  );

  testWidgets('Grok long results and search scroll behind fixed header', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    await tester.pumpWidget(page(30));
    final back = find.byTooltip('Back');
    final initialBack = tester.getTopLeft(back).dy;
    final search = find.byType(TextField);
    final initialSearch = tester.getTopLeft(search).dy;
    expect(initialSearch, greaterThanOrEqualTo(GrokStyle.floatingHeaderExtent));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(back).dy, initialBack);
    expect(tester.getTopLeft(search).dy, lessThan(initialSearch - 50));
    expect(
      tester.getTopLeft(search).dy,
      lessThan(tester.getBottomLeft(back).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Grok short and empty results lay out without errors', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    for (final count in [0, 1]) {
      await tester.pumpWidget(page(count));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('classic keeps search fixed and results scroll independently', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('classic');
    await tester.pumpWidget(page(30));
    final search = find.byType(TextField);
    final initialSearch = tester.getTopLeft(search).dy;
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.getTopLeft(search).dy, initialSearch);
    expect(tester.takeException(), isNull);
  });
}
