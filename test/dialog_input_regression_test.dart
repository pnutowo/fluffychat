// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });
  testWidgets('input dialog forwards autocorrect and survives closing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTextInputDialog(
                context: context,
                title: 'Input',
                autocorrect: false,
                minLines: 4,
                maxLines: 8,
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
    expect(
      tester.widget<TextField>(find.byType(TextField)).autocorrect,
      isFalse,
    );
    expect(
      tester
          .widget<AlertDialog>(
            find.byWidgetPredicate((widget) => widget is AlertDialog),
          )
          .scrollable,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'updated');
    await tester.tap(find.text('Ok'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
