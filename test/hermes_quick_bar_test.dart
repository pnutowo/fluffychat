// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/hermes_quick_bar.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Room extends Fake implements Room {
  @override
  bool get isExtinct => false;
  @override
  bool get canSendDefaultMessages => true;
  @override
  Membership get membership => Membership.join;
  @override
  bool get isAbandonedDMRoom => false;
}

class _Controller extends ChatController {
  @override
  Room get room => _Room();
  @override
  bool get selectMode => false;
  @override
  bool get hasHermesBot => true;
  @override
  User? get hermesUser => null;
  @override
  bool get isGroupRoomForHermes => false;
  @override
  bool get isHermesTyping => true;
  @override
  bool get isHermesStreaming => true;
  @override
  HermesHealthInfo? get hermesHealth => null;
  HermesSessionStats? _stats;
  @override
  HermesSessionStats? get hermesSessionStats => _stats;
  set stats(HermesSessionStats? value) {
    _stats = value;
    hermesStatusRevision.value++;
  }

  @override
  String? get hermesApiError => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  for (final style in ['grok', 'classic']) {
    testWidgets(
      'keeps quick actions without an automatic stop button in $style',
      (tester) async {
        await AppSettings.messageStyle.setItem(style);
        await AppSettings.hermesQuickBarEnabled.setItem(true);
        await AppSettings.hermesQuickActions.setItem(
          '[{"command":"status"},{"command":"model"}]',
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(body: HermesQuickBar(_Controller())),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.stop_circle_outlined), findsNothing);
        expect(find.text('/status'), findsOneWidget);
        expect(find.text('/model'), findsOneWidget);
        expect(find.byIcon(Icons.insights_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'transitions from icon-only to long model label without overflow',
    (tester) async {
      await AppSettings.messageStyle.setItem('grok');
      await AppSettings.hermesQuickBarEnabled.setItem(true);
      await AppSettings.hermesQuickActions.setItem('[{"command":"status"}]');
      final controller = _Controller();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: HermesQuickBar(controller)),
        ),
      );
      await tester.pumpAndSettle();
      controller.stats = const HermesSessionStats(
        sessionId: 's1',
        model: 'custom:very-long-model-name-2026-thinking',
        contextTokens: 128000,
        contextLimit: 256000,
      );
      await tester.pump();
      final labelFinder = find.text(
        'very-long-model-name-2026-thinking · 128k/256k',
      );
      expect(labelFinder, findsOneWidget);
      final pillFinder = find.ancestor(
        of: labelFinder,
        matching: find.byType(AnimatedContainer),
      );
      final pillRect = tester.getRect(pillFinder.first);
      final labelRect = tester.getRect(labelFinder);
      expect(labelRect.left - pillRect.left, greaterThanOrEqualTo(10));
      expect(pillRect.right - labelRect.right, greaterThanOrEqualTo(10));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(labelFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
