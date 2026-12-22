// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/chat_input_row.dart';
import 'package:fluffychat/pages/chat/events/message.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database implements DatabaseApi {
  @override
  Future<User?> getUser(String id, Room room) async =>
      User(UserId(id), room: room);
  @override
  Future<CachedPresence?> getPresence(String userId) async => null;
  @override
  Future<void> storePresence(String userId, CachedPresence presence) async {}
  @override
  Future<CachedProfileInformation?> getUserProfile(String userId) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Matrix extends MatrixState {
  @override
  final Client client;
  _Matrix(this.client);
}

class _SelectionController extends ChatController {
  @override
  bool canRedactSelectedEvents = false;
}

class _Room extends Room {
  bool allowed = true;
  String? reaction;
  _Room(Client client) : super(id: RoomId('!room:example.org'), client: client);
  @override
  bool get canSendDefaultMessages => allowed;
  @override
  Future<EventId?> sendReaction(
    EventId eventId,
    String key, {
    String? txid,
  }) async {
    reaction = '$eventId:$key';
    return null;
  }
}

class _Event extends Event {
  _Event(Room room, {super.status = EventStatus.sent})
    : super(
        room: room,
        eventId: EventId(r'$message'),
        senderId: UserId('@sender:example.org'),
        originServerTs: DateTime.utc(2025),
        type: EventTypes.Message,
        content: {'msgtype': 'm.text', 'body': 'Hello message'},
      );
  @override
  Future<User?> fetchSenderUser() async => senderFromMemoryOrFallback;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Client client;
  late _Room room;
  late Timeline timeline;
  late ScrollController scroll;
  var selects = 0;
  var replies = 0;
  String? copied;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });
  setUp(() {
    client = Client('test', database: _Database());
    room = _Room(client);
    timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: []),
    );
    scroll = ScrollController();
    selects = 0;
    replies = 0;
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
  });
  tearDown(() {
    timeline.cancelSubscriptions();
    scroll.dispose();
  });

  Future<void> pump(
    WidgetTester tester, {
    String style = 'grok',
    EventStatus status = EventStatus.sent,
    bool selecting = false,
    void Function(String)? enterThread,
  }) async {
    await AppSettings.messageStyle.setItem(style);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Message(
              _Event(room, status: status),
              bigEmojis: const {},
              onSelect: (_) => selects++,
              onInfoTab: (_) {},
              scrollToEventId: (_) {},
              onSwipe: () => replies++,
              onEdit: () {},
              singleSelected: false,
              timeline: timeline,
              onMention: () {},
              scrollController: scroll,
              colors: const [],
              enterThread: enterThread,
              longPressSelect: selecting,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.longPress(find.text('Hello message', findRichText: true));
    await tester.pumpAndSettle();
  }

  testWidgets('reactions, reply, copy, dismiss and select', (tester) async {
    await pump(tester);
    await open(tester);
    expect(find.byType(GrokActionSheet), findsOneWidget);
    expect(
      find
          .byType(IconButton)
          .evaluate()
          .where((e) => (e.widget as IconButton).tooltip == '👍')
          .length,
      1,
    );
    await tester.tap(find.byTooltip('👍'));
    await tester.pumpAndSettle();
    expect(room.reaction, r'$message:👍');
    expect(find.byType(GrokActionSheet), findsNothing);
    await open(tester);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(replies, 1);
    await open(tester);
    await tester.tap(find.text('Copy to clipboard'));
    await tester.pumpAndSettle();
    expect(copied, 'Hello message');
    await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selects, 0);
    await open(tester);
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(selects, 1);
  });

  testWidgets(
    'Grok thread entry uses the root and selection taps never react',
    (tester) async {
      String? root;
      await pump(tester, enterThread: (id) => root = id);
      await open(tester);
      await tester.tap(find.text('Reply in thread'));
      await tester.pumpAndSettle();
      expect(root, r'$message');
      expect(find.byType(GrokActionSheet), findsNothing);
      await pump(tester, selecting: true);
      await tester.tap(find.text('Hello message', findRichText: true));
      await tester.pumpAndSettle();
      expect(selects, 1);
      expect(room.reaction, isNull);
    },
  );

  testWidgets('selection bar respects count, permissions and failure state', (
    tester,
  ) async {
    final controller = _SelectionController()..timeline = timeline;
    Future<void> show(List<Event> selected, {bool readOnly = false}) async {
      controller.selectedEvents = selected;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          home: Scaffold(
            body: GrokSelectionBar(controller, readOnly: readOnly),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final sent = _Event(room);
    await show([sent]);
    expect(find.byIcon(Icons.reply_rounded), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    controller.canRedactSelectedEvents = true;
    await show([sent, _Event(room)]);
    expect(find.byIcon(Icons.reply_rounded), findsNothing);
    expect(find.byIcon(Icons.forward_outlined), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    controller.canRedactSelectedEvents = false;
    await show([sent], readOnly: true);
    expect(find.byIcon(Icons.copy_outlined), findsOneWidget);
    expect(find.byIcon(Icons.forward_outlined), findsNothing);
    await show([_Event(room, status: EventStatus.error)]);
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(find.byIcon(Icons.delete_forever_outlined), findsOneWidget);
    expect(find.byIcon(Icons.reply_rounded), findsNothing);
  });

  testWidgets('permission and unsent status hide unavailable actions', (
    tester,
  ) async {
    room.allowed = false;
    await pump(tester);
    await open(tester);
    expect(find.byTooltip('👍'), findsNothing);
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Copy to clipboard'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    room.allowed = true;
    await pump(tester, status: EventStatus.error);
    await open(tester);
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Select'), findsOneWidget);
  });

  testWidgets(
    'classic long press selects; selection mode does not open sheet',
    (tester) async {
      await pump(tester, style: 'classic');
      await open(tester);
      expect(selects, 1);
      expect(find.byType(GrokActionSheet), findsNothing);
      await pump(tester, selecting: true);
      await open(tester);
      expect(find.byType(GrokActionSheet), findsNothing);
    },
  );
}
