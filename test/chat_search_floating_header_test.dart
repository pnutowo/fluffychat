// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Models the search page's nested scroll layout without a Matrix room.
Widget searchHarness({bool emptyMessages = false}) => MaterialApp(
  home: DefaultTabController(
    length: 3,
    child: GrokPage(
      title: 'Search',
      scrollBehindHeader: true,
      leading: IconButton(
        key: const Key('fixed-header'),
        onPressed: () {},
        icon: const Icon(Icons.arrow_back),
      ),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: GrokStyle.floatingHeaderExtent),
                const GrokSearchField(hintText: 'Search'),
                const TabBar(
                  tabs: [
                    Tab(text: 'Messages'),
                    Tab(text: 'Gallery'),
                    Tab(text: 'Files'),
                  ],
                ),
              ],
            ),
          ),
        ],
        body: TabBarView(
          children: [
            if (emptyMessages)
              const CustomScrollView(
                key: PageStorageKey('messages'),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: Text('Empty messages')),
                  ),
                ],
              )
            else
              resultList('messages'),
            resultList('gallery'),
            resultList('files'),
          ],
        ),
      ),
    ),
  ),
);

Widget resultList(String name) => ListView.builder(
  key: PageStorageKey(name),
  itemCount: 50,
  itemBuilder: (context, index) =>
      SizedBox(height: 60, child: Text('$name $index')),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.messageStyle.setItem('grok');
  });

  testWidgets(
    'search header scrolls behind fixed control and tabs retain positions',
    (tester) async {
      await tester.pumpWidget(searchHarness());
      final fixed = find.byKey(const Key('fixed-header'));
      final field = find.byType(GrokSearchField);
      final initialFixed = tester.getTopLeft(fixed).dy;
      expect(
        tester.getTopLeft(field).dy,
        greaterThan(tester.getBottomLeft(fixed).dy),
      );

      await tester.drag(
        find.byKey(const PageStorageKey('messages')),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(fixed).dy, initialFixed);
      expect(
        tester.getTopLeft(field).dy,
        lessThan(tester.getBottomLeft(fixed).dy),
      );

      await tester.drag(
        find.byKey(const PageStorageKey('messages')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      final messages = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey('messages')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final messageOffset = messages.position.pixels;
      expect(messageOffset, greaterThan(0));
      await tester.drag(find.byType(TabBarView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('gallery 0'), findsOneWidget);
      await tester.drag(
        find.byKey(const PageStorageKey('gallery')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(TabBarView), const Offset(500, 0));
      await tester.pumpAndSettle();
      final restored = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey('messages')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(restored.position.pixels, closeTo(messageOffset, 0.1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty messages scroll with keyboard inset without overflow', (
    tester,
  ) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(searchHarness(emptyMessages: true));
    expect(find.text('Empty messages'), findsOneWidget);
    final fixed = find.byKey(const Key('fixed-header'));
    final top = tester.getTopLeft(fixed).dy;
    final field = find.byType(GrokSearchField);
    final initial = tester.getTopLeft(field).dy;
    await tester.drag(
      find.byKey(const PageStorageKey('messages')),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(fixed).dy, top);
    expect(tester.getTopLeft(field).dy, lessThan(initial));
    expect(tester.takeException(), isNull);
  });
}
