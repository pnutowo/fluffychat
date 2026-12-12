// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings/settings.dart';
import 'package:fluffychat/pages/settings/settings_view.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MatrixState extends MatrixState {
  @override
  final Client client = Client('test', database: _Database());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    await AppSettings.init(loadWebConfigFile: false);
  });

  for (final style in ['grok', 'classic']) {
    testWidgets('settings home row affordances in $style', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.resetPhysicalSize);
      await AppSettings.messageStyle.setItem(style);
      final controller = SettingsController()
        ..accountManageUrl = Uri.parse('https://example.org');
      final router = GoRouter(
        initialLocation: '/rooms/settings',
        routes: [
          GoRoute(
            path: '/rooms/settings',
            builder: (_, _) => SettingsView(controller),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: _MatrixState(),
          child: ThemeBuilder(
            builder: (_, mode, _) => MaterialApp.router(
              themeMode: mode,
              routerConfig: router,
              localizationsDelegates: L10n.localizationsDelegates,
              supportedLocales: L10n.supportedLocales,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      if (style == 'grok') {
        GrokRow row(String title) =>
            tester.widget<GrokRow>(find.widgetWithText(GrokRow, title));
        expect(row('Notifications').chevron, isNull);
        expect(
          (row('Manage account').trailing! as Icon).icon,
          Icons.open_in_new_outlined,
        );
        expect(row('Change your style').subtitle, 'Grok style · Dark');
        expect(row('Extensions').subtitle, isNull);
        expect(
          row('CPA quota dashboard').subtitle,
          'Not configured. Tap to set the dashboard URL.',
        );
        expect(
          row('Sessions awaiting recovery').subtitle,
          'No sessions awaiting recovery.',
        );
        await tester.scrollUntilVisible(
          find.text('Logout'),
          300,
          scrollable: find.descendant(
            of: find.byKey(const Key('SettingsListViewContent')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(row('Privacy').chevron, isFalse);
        expect(
          (row('Privacy').trailing! as Icon).icon,
          Icons.open_in_new_rounded,
        );
        expect(row('About').chevron, isFalse);
        expect(row('Logout').chevron, isFalse);
        expect(row('Logout').destructive, isTrue);
      } else {
        expect(
          tester
              .widget<ListTile>(
                find.widgetWithText(ListTile, 'Change your style'),
              )
              .subtitle,
          isNull,
        );
        await tester.scrollUntilVisible(
          find.text('Logout'),
          300,
          scrollable: find.descendant(
            of: find.byKey(const Key('SettingsListViewContent')),
            matching: find.byType(Scrollable),
          ),
        );
        final tile = tester.widget<ListTile>(
          find.widgetWithText(ListTile, 'Privacy'),
        );
        expect(tile.trailing, isNull);
        final logout = tester.widget<ListTile>(
          find.widgetWithText(ListTile, 'Logout'),
        );
        expect(logout.trailing, isNull);
        expect(logout.textColor, isNull);
      }
    });
  }
}
