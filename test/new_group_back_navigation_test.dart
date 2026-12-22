// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'light'});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.messageStyle.setItem('grok');
  });

  GoRouter buildRouter(String initialLocation) => GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        builder: (_, _, child) => child,
        routes: [
          GoRoute(
            path: '/rooms',
            builder: (context, state) {
              final spaceId = state.uri.queryParameters['spaceId'];
              return Scaffold(
                body: Column(
                  children: [
                    Text(
                      spaceId == null ? 'Rooms Root' : 'Space View: $spaceId',
                    ),
                    TextButton(
                      onPressed: () => context.go('/rooms/newprivatechat'),
                      child: const Text('Open New Chat'),
                    ),
                    if (spaceId != null)
                      TextButton(
                        onPressed: () => context.push(
                          '/rooms/newgroup?space_id=$spaceId',
                        ),
                        child: const Text('Add Group In Space'),
                      ),
                  ],
                ),
              );
            },
            routes: [
              GoRoute(
                path: 'newprivatechat',
                builder: (context, _) => GrokPage(
                  title: 'New Chat',
                  body: Column(
                    children: [
                      TextButton(
                        onPressed: () => context.push('/rooms/newgroup'),
                        child: const Text('Create Group'),
                      ),
                      TextButton(
                        onPressed: () => context.push('/rooms/newspace'),
                        child: const Text('Create Space'),
                      ),
                    ],
                  ),
                ),
              ),
              GoRoute(
                path: 'newgroup',
                builder: (_, state) => GrokPage(
                  title:
                      'New Group ${state.uri.queryParameters['space_id'] ?? ''}',
                  body: const SizedBox.shrink(),
                ),
              ),
              GoRoute(
                path: 'newspace',
                builder: (_, _) => const GrokPage(
                  title: 'New Space',
                  body: SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  Widget buildApp(GoRouter router) => ThemeBuilder(
    builder: (_, mode, _) => MaterialApp.router(
      themeMode: mode,
      routerConfig: router,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      locale: const Locale('en'),
    ),
  );

  testWidgets(
    'mobile back from new group/space without creating returns to new chat',
    (tester) async {
      tester.view.physicalSize = const Size(411, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = buildRouter('/rooms');
      addTearDown(router.dispose);

      await tester.pumpWidget(buildApp(router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open New Chat'));
      await tester.pumpAndSettle();
      expect(find.text('New Chat'), findsOneWidget);

      await tester.tap(find.text('Create Group'));
      await tester.pumpAndSettle();
      expect(find.textContaining('New Group'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('New Chat'), findsOneWidget);

      await tester.tap(find.text('Create Space'));
      await tester.pumpAndSettle();
      expect(find.text('New Space'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('New Chat'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Rooms Root'), findsOneWidget);
    },
  );

  testWidgets(
    'desktop column mode shows back button on pushed new group and restores spaceId',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = buildRouter('/rooms?spaceId=!space1:example.test');
      addTearDown(router.dispose);

      await tester.pumpWidget(buildApp(router));
      await tester.pumpAndSettle();
      expect(find.text('Space View: !space1:example.test'), findsOneWidget);

      await tester.tap(find.text('Add Group In Space'));
      await tester.pumpAndSettle();
      expect(find.text('New Group !space1:example.test'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Space View: !space1:example.test'), findsOneWidget);

      // Direct navigation via go() on desktop hides the default leading arrow.
      router.go('/rooms/newgroup');
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_back), findsNothing);
    },
  );
}
