// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings_guide/settings_guide_page.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.messageStyle.setItem('grok');
    await AppSettings.cpaQuotaDashboard.setItem(true);
    await AppSettings.cpaManagementBaseUrl.setItem('');
    await HermesGatewayProfileStore.saveProfiles(const []);
  });

  Widget buildApp(GoRouter router) => ThemeBuilder(
    builder: (_, mode, _) => MaterialApp.router(
      themeMode: mode,
      routerConfig: router,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      locale: const Locale('en'),
    ),
  );

  testWidgets('renders checklist, switches style live, and pushes/pops cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: '/rooms/settings/guide',
      routes: [
        GoRoute(
          path: '/rooms/settings/guide',
          builder: (_, _) => const SettingsGuidePage(),
        ),
        GoRoute(
          path: '/rooms/settings/style',
          builder: (_, _) => const GrokPage(
            title: 'Style Route',
            scrollBehindHeader: true,
            body: SizedBox.shrink(),
          ),
        ),
        GoRoute(
          path: '/rooms/settings/features/hermes',
          builder: (_, _) => const GrokPage(
            title: 'Hermes Route',
            scrollBehindHeader: true,
            body: SizedBox.shrink(),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(buildApp(router));
    await tester.pumpAndSettle();

    expect(find.text('Quick start guide'), findsOneWidget);
    expect(find.text('Welcome to FluffyChat'), findsOneWidget);
    expect(find.textContaining('Grok Edition'), findsNothing);
    expect(find.text('Switch back anytime'), findsNothing);
    expect(find.text('Feature checklist'), findsOneWidget);
    expect(find.text('Hermes Gateway API Guide'), findsOneWidget);

    // Inline style switcher updates MessageStyle live.
    expect(MessageStyle.current, MessageStyle.grok);
    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    expect(MessageStyle.current, MessageStyle.classic);
    await tester.tap(find.text('Grok style'));
    await tester.pumpAndSettle();
    expect(MessageStyle.current, MessageStyle.grok);

    // Pushing a 3-segment sibling settings page from Guide on desktop column
    // mode still shows a back button that pops straight back to Guide.
    await tester.tap(find.text('Change your style'));
    await tester.pumpAndSettle();
    expect(find.text('Style Route'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to FluffyChat'), findsOneWidget);

    // Live checklist updates automatically when Hermes & CPA are configured.
    await HermesGatewayProfileStore.saveProfiles(const [
      HermesGatewayProfile(
        id: 'demo',
        name: 'Demo',
        remoteUrl: 'https://hermes.example.org',
      ),
    ]);
    await AppSettings.cpaManagementBaseUrl.setItem('https://cpa.example.com');
    hermesGatewayRevision.value++;
    await tester.pumpAndSettle();

    expect(find.text('1 profile configured'), findsOneWidget);
    expect(find.text('Connected · cpa.example.com'), findsOneWidget);

    // Tapping a 4-segment checklist item pushes & pops back to Guide cleanly.
    await tester.tap(find.text('1 profile configured'));
    await tester.pumpAndSettle();
    expect(find.text('Hermes Route'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to FluffyChat'), findsOneWidget);
  });
}
