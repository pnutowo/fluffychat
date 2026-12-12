// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/hermes_model_picker.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/hermes_model_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const roomA = (
  userId: '@me:example.test',
  roomId: '!a:example.test',
  threadId: null,
);
const roomB = (
  userId: '@me:example.test',
  roomId: '!b:example.test',
  threadId: null,
);
const threadA = (
  userId: '@me:example.test',
  roomId: '!a:example.test',
  threadId: r'$root',
);
const otherAccount = (
  userId: '@other:example.test',
  roomId: '!a:example.test',
  threadId: null,
);

class _ChatController extends ChatController {
  _ChatController(this.hermesConversation, this.models, this.report);

  @override
  final HermesConversation hermesConversation;
  final List<HermesModelRequest> models;
  final HermesModelRequest? report;

  @override
  List<HermesModelRequest> hermesModelCommandsFromTimeline() => models;

  @override
  HermesModelRequest? hermesModelReportFromTimeline() => report;

  @override
  HermesGatewayProfile? get hermesGatewayProfile => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  setUp(() async {
    await AppSettings.hermesRoomModelHistory.setItem('{}');
    await AppSettings.hermesFavoriteModels.setItem('[]');
    await AppSettings.hermesApiBaseUrl.setItem('');
    hermesGatewayModelCatalog.value = null;
  });

  Future<L10n> open(
    WidgetTester tester,
    HermesConversation conversation, {
    List<HermesModelRequest> models = const [],
    HermesModelRequest? report,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: HermesModelPickerPage(
          key: ValueKey(conversation),
          controller: _ChatController(conversation, models, report),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return L10n.of(tester.element(find.byType(HermesModelPickerPage)));
  }

  for (final style in ['grok', 'classic']) {
    testWidgets('renders the empty list and source configuration in $style', (
      tester,
    ) async {
      await AppSettings.messageStyle.setItem(style);
      tester.view.physicalSize = const Size(375, 670);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final l10n = await open(tester, roomA);
      expect(tester.takeException(), isNull);
      expect(find.text(l10n.hermesModelRecent), findsOneWidget);
      expect(find.text(l10n.hermesModelNoRecent), findsOneWidget);
      expect(find.text(l10n.hermesModelCpaNotConfigured), findsOneWidget);
      expect(find.byTooltip(l10n.hermesStatusConfigureApi), findsOneWidget);
    });
  }

  testWidgets('separates room A and B, and clears only the open room', (
    tester,
  ) async {
    final t = DateTime(2026, 11, 23);
    await AppSettings.hermesRecentModels.setItem('["legacy-global"]');
    await AppSettings.hermesDismissedRecentModels.setItem(
      '["room-a-timeline"]',
    );
    await HermesModelHistory.record(roomA, 'room-a-local', t);
    await HermesModelHistory.record(roomB, 'room-b-local', t);
    final fromTimeline = [
      HermesModelRequest(
        'room-a-timeline',
        t.subtract(const Duration(seconds: 1)),
      ),
    ];
    final l10n = await open(tester, roomA, models: fromTimeline);
    expect(find.text('legacy-global'), findsNothing);
    expect(find.text('room-a-timeline'), findsOneWidget);
    expect(find.text('room-a-local'), findsNWidgets(2));
    expect(find.text(l10n.hermesModelLastRequested), findsOneWidget);
    expect(find.text('room-b-local'), findsNothing);
    await tester.tap(find.text(l10n.hermesModelClearRecent));
    await tester.pumpAndSettle();
    expect(find.text('room-a-timeline'), findsNothing);
    expect(find.text(l10n.hermesModelNoRecent), findsOneWidget);
    await open(tester, roomB);
    expect(find.text('room-b-local'), findsNWidgets(2));
    expect(find.text('room-a-local'), findsNothing);
    await open(tester, roomA, models: fromTimeline);
    expect(find.text('room-a-timeline'), findsNothing);
    await HermesModelHistory.record(
      roomA,
      'room-a-timeline',
      t.add(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('room-a-timeline'), findsNWidgets(2));
  });

  testWidgets('labels the bot report instead of claiming a live model', (
    tester,
  ) async {
    final t = DateTime(2026, 11, 23);
    final l10n = await open(
      tester,
      roomA,
      report: HermesModelRequest('reported-model', t),
    );
    expect(find.text(l10n.hermesModelReportedByBot), findsOneWidget);
    expect(find.text('reported-model'), findsOneWidget);
    await HermesModelHistory.record(
      roomA,
      'new-request',
      t.add(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.hermesModelLastRequested), findsOneWidget);
    expect(find.text('reported-model'), findsNothing);
  });

  testWidgets('asks for confirmation before returning a selected model', (
    tester,
  ) async {
    final t = DateTime(2026, 11, 23);
    await HermesModelHistory.record(roomA, 'target-model', t);
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => HermesModelPickerPage(
                      controller: _ChatController(roomA, const [], null),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = L10n.of(tester.element(find.byType(HermesModelPickerPage)));
    await tester.tap(find.text('target-model').last);
    await tester.pumpAndSettle();
    expect(find.text(l10n.hermesModelSwitchConfirmTitle), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.byType(HermesModelPickerPage), findsOneWidget);
    await tester.tap(find.text('target-model').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.hermesStatusSwitchModel));
    await tester.pumpAndSettle();
    expect(picked, 'target-model --session');
  });

  testWidgets('CPA model switch includes --session', (tester) async {
    addTearDown(() => hermesCpaModels.value = const []);
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => HermesModelPickerPage(
                      controller: _ChatController(roomA, const [], null),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    hermesCpaModels.value = const [
      HermesModelOption(id: 'cpa-claude-sonnet', ownedBy: 'codex'),
    ];
    await tester.pumpAndSettle();
    await tester.tap(find.text('cpa-claude-sonnet'));
    await tester.pumpAndSettle();
    final l10n = L10n.of(tester.element(find.byType(HermesModelPickerPage)));
    expect(find.textContaining('cpa-claude-sonnet --session'), findsOneWidget);
    await tester.tap(find.text(l10n.hermesStatusSwitchModel));
    await tester.pumpAndSettle();
    expect(picked, 'cpa-claude-sonnet --session');
  });

  testWidgets('skips switch confirmation dialog when disabled in settings', (
    tester,
  ) async {
    await AppSettings.hermesModelSwitchConfirmEnabled.setItem(false);
    addTearDown(() => AppSettings.hermesModelSwitchConfirmEnabled.setItem(true));
    final t = DateTime(2026, 11, 24);
    await HermesModelHistory.record(roomA, 'instant-model', t);
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => HermesModelPickerPage(
                      controller: _ChatController(roomA, const [], null),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('instant-model').last);
    await tester.pumpAndSettle();
    expect(picked, 'instant-model --session');
  });

  testWidgets('HermesGatewayProfilesPage renders profiles without layout errors', (
    tester,
  ) async {
    await HermesGatewayProfileStore.saveProfiles(const [
      HermesGatewayProfile(
        id: 'p1',
        name: 'primary',
        localUrl: 'http://127.0.0.1:8642/p/primary',
        activeUrl: 'http://127.0.0.1:8642/p/primary',
        botIds: ['@bot01:matrix.example.test'],
        isDefault: true,
      ),
    ]);
    tester.view.physicalSize = const Size(375, 670);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: HermesGatewayProfilesPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('primary'), findsOneWidget);
    expect(find.text('@bot01:matrix.example.test'), findsOneWidget);
  });

  test(
    'recent deletion and requests are scoped to room, thread and account',
    () async {
      final t = DateTime(2026, 11, 23);
      await Future.wait([
        HermesModelHistory.record(roomA, 'same-model', t),
        HermesModelHistory.record(threadA, 'same-model', t),
        HermesModelHistory.record(otherAccount, 'same-model', t),
      ]);
      await HermesModelHistory.remove(roomA, 'SAME-MODEL');
      expect(
        HermesModelHistory.read(
          roomA,
        ).recentModels([HermesModelRequest('same-model', t)]),
        isEmpty,
      );
      expect(
        HermesModelHistory.read(roomA).lastRequestedModel(const []),
        'same-model',
      );
      for (final conversation in [threadA, otherAccount]) {
        expect(HermesModelHistory.read(conversation).recentModels(const []), [
          'same-model',
        ]);
      }
    },
  );

  testWidgets(
    'groups gateway providers, keeps duplicate model IDs across slugs, supports multi-token search and returns --provider --session',
    (tester) async {
      const baseUrl = 'http://127.0.0.1:8642/p/primary';
      await AppSettings.hermesApiBaseUrl.setItem(baseUrl);
      hermesGatewayModelCatalog.value = HermesModelCatalog(
        baseUrl: baseUrl,
        defaultModel: 'gpt-6.1-terra',
        defaultProvider: 'custom:newapi',
        fetchedAt: DateTime(2026, 11, 24),
        providers: const [
          HermesProviderModels(
            slug: 'custom:newapi',
            name: 'newapi',
            isCurrent: true,
            models: ['gpt-6.1-terra', 'grok-4.7'],
            totalModels: 2,
            capabilities: {
              'gpt-6.1-terra': HermesModelCapability(reasoning: true),
            },
          ),
          HermesProviderModels(
            slug: 'custom:newapi-chat',
            name: 'newapi-chat',
            models: ['gpt-6.1-terra'],
            totalModels: 1,
          ),
        ],
      );

      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  picked = await Navigator.of(context).push<String>(
                    MaterialPageRoute(
                      builder: (_) => HermesModelPickerPage(
                        controller: _ChatController(roomA, const [], null),
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Profile default must NOT masquerade as the room's active model.
      expect(find.text('—'), findsOneWidget);
      expect(find.text('newapi · 2'), findsOneWidget);
      expect(find.text('newapi-chat · 1'), findsOneWidget);

      // Searching for the shared model ID shows both provider slugs.
      await tester.enterText(find.byType(TextField), 'gpt-6.1-terra');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('gpt-6.1-terra'),
        ),
        findsNWidgets(2),
      );

      // Multi-token search across provider slug + model name narrows to one.
      await tester.enterText(find.byType(TextField), 'newapi-chat terra');
      await tester.pumpAndSettle();
      expect(find.text('gpt-6.1-terra'), findsOneWidget);

      // Selecting a provider-scoped model emits `--provider <slug> --session`.
      await tester.tap(find.text('gpt-6.1-terra'));
      await tester.pumpAndSettle();
      final l10n = L10n.of(tester.element(find.byType(HermesModelPickerPage)));
      expect(
        find.textContaining(
          'gpt-6.1-terra --provider custom:newapi-chat --session',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.hermesStatusSwitchModel));
      await tester.pumpAndSettle();
      expect(picked, 'gpt-6.1-terra --provider custom:newapi-chat --session');
      expect(
        parseHermesModelCommand('/model $picked'),
        'gpt-6.1-terra',
      );
    },
  );
}
