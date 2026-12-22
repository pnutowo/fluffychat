// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings_features/settings_features_view.dart';
import 'package:fluffychat/pages/settings_style/settings_style.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends Client {
  _Client() : super('test', database: _Database());

  // The style preview builds a status message for the signed in user.
  @override
  UserId? get userID => const UserId('@test:example.org');
}

class _MatrixState extends MatrixState {
  @override
  final Client client = _Client();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets('appearance offers style selection and theme', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    await AppSettings.messageStyle.setItem('grok');

    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _MatrixState(),
        child: ThemeBuilder(
          builder: (_, mode, _) => MaterialApp(
            themeMode: mode,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: const SettingsStyle(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Interface style'), findsOneWidget);
    // The style is offered as two picture tiles rather than a switch.
    expect(find.text('Grok style'), findsOneWidget);
    expect(find.text('Classic'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();

    expect(AppSettings.messageStyle.value, 'classic');
  });

  testWidgets('feature switches do not duplicate appearance controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    await AppSettings.messageStyle.setItem('grok');

    await tester.pumpWidget(
      ThemeBuilder(
        builder: (_, mode, _) => MaterialApp(
          themeMode: mode,
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: const SettingsFeaturesView(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Interface style'), findsNothing);
    expect(find.text('Grok style'), findsNothing);
    expect(find.text('Classic'), findsNothing);
    expect(
      tester.widget<GrokPage>(find.byType(GrokPage)).scrollBehindHeader,
      isTrue,
    );
    expect(
      tester
          .widget<MaxWidthBody>(find.byType(MaxWidthBody))
          .scrollBehindGrokHeader,
      isTrue,
    );
  });
}
