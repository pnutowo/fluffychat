// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AG-PL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets('sheet content scrolls behind a tappable close button', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GrokSheet(
          title: 'Details',
          scrollBehindHeader: true,
          onClose: () => closed = true,
          body: ListView(
            padding: const EdgeInsets.only(top: GrokStyle.floatingHeaderExtent),
            children: [
              for (var i = 0; i < 30; i++)
                SizedBox(height: 60, child: Text('Row $i')),
            ],
          ),
        ),
      ),
    );
    final close = find.byTooltip('Close');
    final top = tester.getTopLeft(close).dy;
    final row = find.text('Row 0');
    final initial = tester.getTopLeft(row).dy;
    await tester.drag(find.byType(ListView), const Offset(0, -90));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(close).dy, top);
    expect(tester.getTopLeft(row).dy, lessThan(initial - 50));
    expect(tester.getTopLeft(row).dy, lessThan(tester.getBottomLeft(close).dy));
    await tester.tap(close);
    expect(closed, isTrue);
  });

  testWidgets('classic sheet retains its app bar', (tester) async {
    await AppSettings.messageStyle.setItem('classic');
    await tester.pumpWidget(
      const MaterialApp(
        home: GrokSheet(
          title: 'Details',
          scrollBehindHeader: true,
          body: Text('Content'),
        ),
      ),
    );
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Content'), findsOneWidget);
  });
}
