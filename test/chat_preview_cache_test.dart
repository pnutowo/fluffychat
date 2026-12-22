// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat_list/chat_preview_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

class _Database implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CountingEvent extends Event {
  CountingEvent({
    required super.room,
    required super.content,
    super.type = EventTypes.Message,
  }) : super(
         eventId: EventId(r'$event'),
         senderId: UserId('@sender:example.org'),
         originServerTs: DateTime.utc(2025),
       );

  int conversions = 0;

  @override
  String calcUnlocalizedBody({
    bool hideReply = false,
    bool hideEdit = false,
    bool plaintextBody = false,
    bool removeMarkdown = false,
  }) {
    conversions++;
    return super.calcUnlocalizedBody(
      hideReply: hideReply,
      hideEdit: hideEdit,
      plaintextBody: plaintextBody,
      removeMarkdown: removeMarkdown,
    );
  }
}

void main() {
  late Room room;
  late ChatPreviewCache cache;
  final i18n = MatrixDefaultLocalizations();

  setUp(() {
    room = Room(
      id: RoomId('!room:example.org'),
      client: Client('test', database: _Database()),
    );
    cache = ChatPreviewCache();
  });

  test('reuses conversion while preserving localized output', () {
    final event = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': '**hello**'},
    );
    final expected = event.calcLocalizedBody(
      i18n,
      hideReply: true,
      hideEdit: true,
      plaintextBody: true,
      removeMarkdown: true,
    );
    event.conversions = 0;
    expect(cache.localizedBody(event, i18n), expected);
    expect(cache.localizedBody(event, i18n), expected);
    expect(event.conversions, 1);
  });

  test('content changes with same event ID invalidate cached conversion', () {
    final event = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': '**first**'},
    );
    expect(cache.localizedBody(event, i18n), 'first');
    event.content['body'] = '*second*';
    expect(cache.localizedBody(event, i18n), 'second');
    expect(event.conversions, 2);
  });

  test('formatted and edited content changes invalidate cached conversion', () {
    final event = CountingEvent(
      room: room,
      content: {
        'msgtype': 'm.text',
        'body': 'fallback',
        'format': 'org.matrix.custom.html',
        'formatted_body': '<b>one</b>',
        'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$old'},
        'm.new_content': {
          'body': 'new',
          'format': 'org.matrix.custom.html',
          'formatted_body': '<b>edited</b>',
        },
      },
    );
    String reference() => event.calcLocalizedBody(
      i18n,
      hideReply: true,
      hideEdit: true,
      plaintextBody: true,
      removeMarkdown: true,
    );
    expect(cache.localizedBody(event, i18n), reference());
    (event.content['m.new_content'] as Map)['formatted_body'] =
        '<i>changed</i>';
    expect(cache.localizedBody(event, i18n), reference());
  });

  test('empty edit content and absent edit content have distinct keys', () {
    final event = CountingEvent(
      room: room,
      content: {
        'msgtype': 'm.text',
        'body': '> <alice> quoted\n\nanswer',
        'format': 'org.matrix.custom.html',
        'formatted_body': '<p>&gt; &lt;alice&gt; quoted<br><br>answer</p>',
        'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$old'},
      },
    );
    String reference() => event.calcLocalizedBody(
      i18n,
      hideReply: true,
      hideEdit: true,
      plaintextBody: true,
      removeMarkdown: true,
    );
    expect(cache.localizedBody(event, i18n), reference());
    event.content['m.new_content'] = <String, Object?>{};
    expect(cache.localizedBody(event, i18n), reference());
    event.content.remove('m.new_content');
    expect(cache.localizedBody(event, i18n), reference());
  });

  test('message type localization remains live on a cache hit', () {
    final event = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': 'hello'},
    );
    expect(cache.localizedBody(event, i18n), 'hello');
    event.content['msgtype'] = 'm.emote';
    expect(cache.localizedBody(event, i18n), '* hello');
    expect(event.conversions, 1);
  });

  test('oversized entries are not retained', () {
    cache = ChatPreviewCache(maxCharacters: 10);
    final event = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': 'a rather long message'},
    );
    cache.localizedBody(event, i18n);
    cache.localizedBody(event, i18n);
    expect(event.conversions, 2);
  });

  test('bounded cache evicts older conversions', () {
    cache = ChatPreviewCache(maxEntries: 1);
    final first = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': 'first'},
    );
    final second = CountingEvent(
      room: room,
      content: {'msgtype': 'm.text', 'body': 'second'},
    );
    cache.localizedBody(first, i18n);
    cache.localizedBody(second, i18n);
    cache.localizedBody(first, i18n);
    expect(first.conversions, 2);
  });
}
