// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  tearDown(() async {
    await AppSettings.store.remove(AppSettings.predictiveBackAnimation.key);
  });

  testWidgets('switch shows default and preserves saved choices', (
    tester,
  ) async {
    Future<void> pumpSwitch() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsSwitchListTile.adaptive(
              key: UniqueKey(),
              title: 'Predictive back',
              setting: AppSettings.predictiveBackAnimation,
              defaultValue: AppSettings.predictiveBackAnimation.defaultValue,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpSwitch();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(AppSettings.predictiveBackAnimation.value, isFalse);
    await pumpSwitch();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(AppSettings.predictiveBackAnimation.value, isTrue);
    await pumpSwitch();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
  });

  testWidgets('Android route animation follows persisted preference', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );

    expect(AppSettings.predictiveBackAnimation.value, isTrue);
    for (final brightness in Brightness.values) {
      expect(
        FluffyThemes.buildTheme(
          context,
          brightness,
        ).pageTransitionsTheme.builders[TargetPlatform.android],
        isA<PredictiveBackPageTransitionsBuilder>(),
      );
    }

    await AppSettings.predictiveBackAnimation.setItem(false);
    for (final brightness in Brightness.values) {
      final builders = FluffyThemes.buildTheme(
        context,
        brightness,
      ).pageTransitionsTheme.builders;
      expect(
        builders[TargetPlatform.android],
        isA<FadeForwardsPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.iOS],
        same(const PageTransitionsTheme().builders[TargetPlatform.iOS]),
      );
    }

    await AppSettings.predictiveBackAnimation.setItem(true);
    expect(
      FluffyThemes.buildTheme(
        context,
        Brightness.light,
      ).pageTransitionsTheme.builders[TargetPlatform.android],
      isA<PredictiveBackPageTransitionsBuilder>(),
    );
  });
}
