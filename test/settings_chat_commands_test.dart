// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings_chat_commands/settings_chat_commands.dart';
import 'package:fluffychat/pages/settings_features/settings_features_view.dart';
import 'package:fluffychat/utils/native_commands.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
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
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  for (final style in ['classic', 'grok']) {
    testWidgets('commands entry, navigation and storage in $style', (
      tester,
    ) async {
      await AppSettings.messageStyle.setItem(style);
      await AppSettings.nativeCommandSettings.setItem(
        NativeCommandConfiguration.defaultEncoded,
      );
      final router = GoRouter(
        initialLocation: '/rooms/settings/features',
        routes: [
          GoRoute(
            path: '/rooms/settings/features',
            builder: (_, _) => const SettingsFeaturesView(),
            routes: [
              GoRoute(
                path: 'commands',
                builder: (_, _) => const SettingsChatCommands(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: _MatrixState(),
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chat commands'), findsOneWidget);
      expect(find.text('/send'), findsNothing);
      await tester.ensureVisible(find.text('Chat commands'));
      await tester.tap(find.text('Chat commands'));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/rooms/settings/features/commands',
      );
      expect(find.text('/send'), findsOneWidget);
      final send = find
          .ancestor(of: find.text('/send'), matching: find.byType(ListTile))
          .first;
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: send, matching: find.byType(Switch)),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.descendant(of: send, matching: find.byType(IconButton)),
            )
            .onPressed,
        isNull,
      );
      final me = find
          .ancestor(of: find.text('/me'), matching: find.byType(ListTile))
          .first;
      await tester.ensureVisible(me);
      await tester.tap(find.descendant(of: me, matching: find.byType(Switch)));
      await tester.pumpAndSettle();
      expect(NativeCommandConfiguration.current.isEnabled('me'), isFalse);
      expect(
        find.byType(AppBar),
        style == 'classic' ? findsOneWidget : findsNothing,
      );
      if (style == 'grok') {
        final back = find.byTooltip('Back');
        final before = tester.getTopLeft(back);
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -250),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(back), before);
        expect(find.byType(GrokPage), findsOneWidget);
      }
      router.pop();
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/rooms/settings/features',
      );
    });
  }
}
