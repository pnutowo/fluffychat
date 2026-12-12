// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/empty_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets('maxMessageWidthFor scales in desktop column mode only', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    double? narrowOwn;
    double? narrowIncoming;
    double? wideOwn;
    double? wideIncoming;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(411, 800)),
        child: Builder(
          builder: (context) {
            narrowOwn = FluffyThemes.maxMessageWidthFor(
              context,
              ownMessage: true,
            );
            narrowIncoming = FluffyThemes.maxMessageWidthFor(
              context,
              ownMessage: false,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(narrowOwn, 343.0);
    expect(narrowIncoming, 343.0);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1280, 800)),
        child: Builder(
          builder: (context) {
            wideOwn = FluffyThemes.maxMessageWidthFor(
              context,
              ownMessage: true,
            );
            wideIncoming = FluffyThemes.maxMessageWidthFor(
              context,
              ownMessage: false,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(wideOwn, FluffyThemes.columnWidth * 1.45);
    expect(wideIncoming, FluffyThemes.columnWidth * 1.8);

    await AppSettings.messageStyle.setItem('classic');
    double? classicWidth;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1280, 800)),
        child: Builder(
          builder: (context) {
            classicWidth = FluffyThemes.maxMessageWidthFor(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(classicWidth, FluffyThemes.columnWidth * 1.5);
  });

  testWidgets('GrokPage hides redundant back button on top-level desktop settings pane', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');

    GoRouter buildRouter(String initialLocation) => GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/rooms/settings/style',
          builder: (context, state) => const GrokPage(
            title: 'Style',
            scrollBehindHeader: true,
            body: SizedBox.shrink(),
          ),
        ),
        GoRoute(
          path: '/rooms/settings/features/hermes',
          builder: (context, state) => const GrokPage(
            title: 'Hermes',
            scrollBehindHeader: true,
            body: SizedBox.shrink(),
          ),
        ),
      ],
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Top-level settings subpage in column mode hides back arrow.
    await tester.pumpWidget(
      MaterialApp.router(routerConfig: buildRouter('/rooms/settings/style')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Style'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);

    // Level-2 nested settings subpage keeps back arrow.
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: buildRouter('/rooms/settings/features/hermes'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hermes'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    // Narrow mobile screen keeps back arrow on top-level settings subpage.
    tester.view.physicalSize = const Size(411, 800);
    await tester.pumpWidget(
      MaterialApp.router(routerConfig: buildRouter('/rooms/settings/style')),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
  });

  testWidgets('EmptyPage matches Grok chat and settings surfaces', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    final darkTheme = ThemeData.dark();

    await tester.pumpWidget(
      MaterialApp(theme: darkTheme, home: const EmptyPage()),
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      darkTheme.chatRootColor,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: const EmptyPage(isSettings: true),
      ),
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      darkTheme.grokBackgroundColor,
    );
  });
}
