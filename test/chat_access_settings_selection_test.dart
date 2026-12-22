// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_access_settings/chat_access_settings_controller.dart';
import 'package:fluffychat/pages/chat_access_settings/chat_access_settings_page.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Room extends Room {
  _Room(Client client) : super(id: RoomId('!room:example.org'), client: client);
  bool allowed = true;
  @override
  HistoryVisibility get historyVisibility => HistoryVisibility.shared;
  @override
  JoinRules get joinRules => JoinRules.invite;
  @override
  bool get canChangeHistoryVisibility => allowed;
  @override
  bool get canChangeJoinRules => allowed;
}

class _Controller extends ChatAccessSettingsController {
  @override
  final _Room room;
  _Controller(this.room);
  HistoryVisibility? historyChanged;
  JoinRules? joinChanged;
  @override
  List<JoinRules> get availableJoinRules => [
    JoinRules.public,
    JoinRules.invite,
  ];
  @override
  Set<Room> get knownSpaceParents => {};
  @override
  Future<void> setHistoryVisibility(HistoryVisibility? value) async {
    historyChanged = value;
  }

  @override
  Future<void> setJoinRule(JoinRules? value) async {
    joinChanged = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  for (final style in ['grok', 'classic']) {
    testWidgets('access choices preserve selection and permissions in $style', (
      tester,
    ) async {
      await AppSettings.messageStyle.setItem(style);
      final room = _Room(Client('test', database: _Database()));
      final controller = _Controller(room);
      Future<void> pump() async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: ChatAccessSettingsPageView(controller),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pump();
      if (style == 'grok') {
        expect(find.byType(RadioListTile<HistoryVisibility>), findsNothing);
        expect(find.byIcon(Icons.check), findsNWidgets(2));
        expect(find.byType(GrokCard), findsWidgets);
        final choices = tester
            .widgetList<GrokRow>(find.byType(GrokRow))
            .where((row) => row.onTap != null)
            .toList();
        expect(choices.length, greaterThanOrEqualTo(2));
        choices.first.onTap!();
        expect(controller.historyChanged, isNotNull);
        room.allowed = false;
        await pump();
        final disabled = tester
            .widgetList<GrokRow>(find.byType(GrokRow))
            .where((row) => row.title == choices.first.title)
            .single;
        expect(disabled.onTap, isNull);
      } else {
        expect(find.byType(RadioListTile<HistoryVisibility>), findsWidgets);
        expect(find.byIcon(Icons.check), findsNothing);
      }
    });
  }
}
