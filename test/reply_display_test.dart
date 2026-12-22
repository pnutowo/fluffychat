// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/events/reply_content.dart';
import 'package:fluffychat/pages/chat/reply_display.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controller extends ChatController {
  String? jumpedTo;
  bool closed = false;

  @override
  Future<void> scrollToEventId(
    String eventId, {
    bool highlightEvent = true,
    bool timelineReloaded = false,
  }) async {
    jumpedTo = eventId;
  }

  @override
  void cancelReplyEventAction() {
    closed = true;
    replyEvent = null;
    editEvent = null;
  }
}

class _Event extends Event {
  _Event(Room room, String body)
    : super(
        room: room,
        eventId: EventId(r'$original'),
        senderId: UserId('@sender:example.org'),
        originServerTs: DateTime.utc(2025),
        type: EventTypes.Message,
        content: {'msgtype': 'm.text', 'body': body},
      );

  @override
  Future<User?> fetchSenderUser() async => senderFromMemoryOrFallback;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Room room;
  late Timeline timeline;
  late _Controller controller;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });
  setUp(() {
    room = Room(
      id: RoomId('!room:example.org'),
      client: Client('test', database: _Database()),
    );
    timeline = Timeline(room: room, chunk: TimelineChunk(events: []));
    controller = _Controller()..timeline = timeline;
  });
  tearDown(() => timeline.cancelSubscriptions());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 260, child: ReplyDisplay(controller)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Grok reply shows sender and ellipsizes long text, jumps and closes',
    (tester) async {
      await AppSettings.messageStyle.setItem('grok');
      controller.replyEvent = _Event(room, 'long message ' * 100);
      await pump(tester);
      final text = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan != null,
        ),
      );
      expect(text.textSpan!.toPlainText(), startsWith('Sender: '));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byWidget(text));
      expect(controller.jumpedTo, r'$original');
      await tester.tap(find.byIcon(Icons.close));
      expect(controller.closed, isTrue);
    },
  );

  testWidgets('Grok editing remains distinct and does not jump', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('grok');
    controller.editEvent = _Event(room, 'edited text');
    await pump(tester);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(
      find.textContaining('edited text', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('edited text', findRichText: true));
    expect(controller.jumpedTo, isNull);
    await tester.tap(find.byIcon(Icons.close));
    expect(controller.closed, isTrue);
  });

  testWidgets('classic keeps reply content and long edit text fits', (
    tester,
  ) async {
    await AppSettings.messageStyle.setItem('classic');
    controller.replyEvent = _Event(room, 'classic reply');
    await pump(tester);
    expect(find.byType(ReplyContent), findsOneWidget);
    controller.replyEvent = null;
    controller.editEvent = _Event(room, 'classic long edit ' * 100);
    await pump(tester);
    expect(find.byIcon(Icons.edit), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.close));
    expect(controller.closed, isTrue);
  });
}
