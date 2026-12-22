// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/utils/hermes_model_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

const _botId = UserId('@hermes:example.test');
const _userId = UserId('@me:example.test');
const _roomId = RoomId('!room:example.test');
const _threadId = EventId(r'$thread');

class _Room extends Fake implements Room {
  _Room([this.joinedMembers = 3]);

  final int joinedMembers;

  @override
  RoomId get id => _roomId;

  @override
  RoomSummary get summary =>
      RoomSummary.fromJson({'m.joined_member_count': joinedMembers});
}

class _User extends Fake implements User {
  @override
  UserId get id => _botId;

  @override
  Membership get membership => Membership.join;
}

class _Timeline extends Fake implements Timeline {
  @override
  final List<Event> events;

  _Timeline(this.events);
}

class _Controller extends ChatController {
  _Controller([int joinedMembers = 3]) : room = _Room(joinedMembers);

  @override
  final Room room;

  @override
  User get hermesUser => _User();

  @override
  HermesConversation get hermesConversation =>
      (userId: _userId, roomId: _roomId, threadId: activeThreadId);
}

Event _event(
  String id,
  String sender,
  String body,
  int offset, {
  String? reply,
  String? thread,
  bool fallback = false,
}) => Event(
  eventId: EventId(id),
  room: _Room(),
  senderId: UserId(sender),
  originServerTs: DateTime.utc(2026, 11, 23).add(Duration(seconds: offset)),
  type: EventTypes.Message,
  status: EventStatus.sent,
  content: {
    'msgtype': 'm.text',
    'body': body,
    if (reply != null || thread != null)
      'm.relates_to': {
        if (reply != null) 'm.in_reply_to': {'event_id': reply},
        if (thread != null) ...{'rel_type': 'm.thread', 'event_id': thread},
        if (fallback) 'is_falling_back': true,
      },
  },
);

String _report(String model) => 'Model switched to `$model`\nProvider: custom';

void main() {
  test(
    'only bot reports tied to an own command in the same thread are used',
    () {
      final controller = _Controller()
        ..timeline = _Timeline([
          _event(r'$own', _userId, '/model room-model', 0),
          _event(r'$good', _botId, _report('room-model'), 1, reply: r'$own'),
          _event(
            r'$fake',
            '@other:example.test',
            _report('fake'),
            2,
            reply: r'$own',
          ),
          _event(r'$unrelated', _botId, _report('unrelated'), 3),
          _event(
            r'$thread-own',
            _userId,
            '/model thread-model',
            4,
            thread: _threadId,
          ),
          _event(
            r'$thread-good',
            _botId,
            _report('thread-model'),
            5,
            reply: r'$thread-own',
            thread: _threadId,
            fallback: true,
          ),
          _event(
            r'$thread-root-fallback',
            _botId,
            _report('unlinked-thread-model'),
            6,
            reply: _threadId,
            thread: _threadId,
            fallback: true,
          ),
        ]);
      expect(controller.hermesModelReportFromTimeline()?.modelId, 'room-model');
      expect(
        controller.hermesModelCommandsFromTimeline().map((r) => r.modelId),
        ['room-model'],
      );
      controller.activeThreadId = _threadId;
      expect(
        controller.hermesModelReportFromTimeline()?.modelId,
        'thread-model',
      );
      expect(
        controller.hermesModelCommandsFromTimeline().map((r) => r.modelId),
        ['thread-model'],
      );
    },
  );

  test(
    'standalone picker can confirm a two-member query, not a group query',
    () {
      final picker = _Timeline([
        _event(r'$query', _userId, '/model', 0),
        _event(
          r'$picker',
          _botId,
          '⚙️ **Model Picker**\nCurrent model: `room-model`\nProvider: custom',
          1,
        ),
      ]);
      final direct = _Controller(2)..timeline = picker;
      final group = _Controller()..timeline = picker;

      expect(direct.hermesModelReportFromTimeline()?.modelId, 'room-model');
      expect(group.hermesModelReportFromTimeline(), isNull);
    },
  );

  test('standalone picker is not attributed across intervening messages', () {
    final controller = _Controller(2)
      ..timeline = _Timeline([
        _event(r'$query', _userId, '/model', 0),
        _event(r'$new', _userId, '/new', 1),
        _event(
          r'$picker',
          _botId,
          '⚙️ **Model Picker**\nCurrent model: `old-model`\nProvider: custom',
          2,
        ),
      ]);

    expect(controller.hermesModelReportFromTimeline(), isNull);
  });

  test('accepts a switch whose command is the thread root', () {
    final controller = _Controller()
      ..activeThreadId = _threadId
      ..timeline = _Timeline([
        _event(_threadId, _userId, '/model root-model', 0),
        _event(
          r'$report',
          _botId,
          _report('root-model'),
          1,
          reply: _threadId,
          thread: _threadId,
          fallback: true,
        ),
      ]);
    expect(controller.hermesModelReportFromTimeline()?.modelId, 'root-model');
  });

  test(
    'binds status session only to own command and matching Matrix scope',
    () {
      String status(String id, String room) =>
          '📊 **Hermes Gateway Status**\n\n'
          '**Session ID:** `$id`\nModel: gpt-6.1-terra (custom:newapi)\n'
          'Context: 23,258 / 256,000 (9%)\n'
          'Matrix scope:\nroom_id: $room\nthread_id: none';
      final controller = _Controller()
        ..timeline = _Timeline([
          _event(r'$query', _userId, '/status', 0),
          _event(
            r'$good',
            _botId,
            status('session-own', _roomId),
            1,
            reply: r'$query',
          ),
          _event(
            r'$other-room',
            _botId,
            status('session-other', '!other:test'),
            2,
            reply: r'$query',
          ),
          _event(r'$unlinked', _botId, status('session-unlinked', _roomId), 3),
          _event(r'$other-query', '@other:test', '/status', 4),
          _event(
            r'$other-user',
            _botId,
            status('session-other-user', _roomId),
            5,
            reply: r'$other-query',
          ),
        ]);
      final statusReport = controller.hermesStatusReportFromTimeline()?.report;
      expect(statusReport?.sessionId, 'session-own');
      expect(statusReport?.contextTokens, 23258);
      expect(statusReport?.contextLimit, 256000);
      expect(statusReport?.contextPercent, 9.0);
      expect(
        controller.hermesModelReportFromTimeline()?.modelId,
        'gpt-6.1-terra',
      );
      controller.timeline!.events.add(_event(r'$reset', _userId, '/new', 6));
      expect(controller.hermesStatusReportFromTimeline(), isNull);
    },
  );
}
