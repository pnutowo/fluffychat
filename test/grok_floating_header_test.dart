// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets('scrollable content moves behind fixed header', (tester) async {
    await AppSettings.messageStyle.setItem('grok');
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GrokPage(
          title: 'Settings',
          scrollBehindHeader: true,
          leading: IconButton(
            key: const Key('fixed-header'),
            onPressed: () => tapped = true,
            icon: const Icon(Icons.close),
          ),
          body: MaxWidthBody(
            scrollBehindGrokHeader: true,
            child: Column(
              children: [
                for (var i = 0; i < 30; i++)
                  SizedBox(height: 60, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      ),
    );
    final header = find.byKey(const Key('fixed-header'));
    final headerTop = tester.getTopLeft(header).dy;
    final row = find.text('Row 0');
    final initialTop = tester.getTopLeft(row).dy;
    expect(initialTop, greaterThan(tester.getBottomLeft(header).dy));

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -90));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header).dy, headerTop);
    expect(tester.getTopLeft(row).dy, lessThan(initialTop - 50));
    expect(
      tester.getTopLeft(row).dy,
      lessThan(tester.getBottomLeft(header).dy),
    );
    await tester.tap(header);
    expect(tapped, isTrue);
  });

  testWidgets('classic style retains its app bar', (tester) async {
    await AppSettings.messageStyle.setItem('classic');
    await tester.pumpWidget(
      const MaterialApp(
        home: GrokPage(
          title: 'Settings',
          scrollBehindHeader: true,
          body: MaxWidthBody(
            scrollBehindGrokHeader: true,
            child: Text('Content'),
          ),
        ),
      ),
    );
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Content'), findsOneWidget);
  });
}
