// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// Caches only the expensive, language-independent body conversion. Event
/// localization is deliberately repeated because it can depend on room state.
class ChatPreviewCache {
  ChatPreviewCache({this.maxEntries = 64, this.maxCharacters = 1024 * 1024})
    : assert(maxEntries > 0),
      assert(maxCharacters > 0);

  final int maxEntries;
  final int maxCharacters;
  final Map<_BodyKey, String> _entries = <_BodyKey, String>{};
  int _characters = 0;

  String localizedBody(Event event, MatrixLocalizations i18n) {
    // Redaction text depends on the redactor's current profile and send status.
    if (event.redactedBecause != null) {
      return event.calcLocalizedBody(
        i18n,
        hideReply: true,
        hideEdit: true,
        plaintextBody: true,
        removeMarkdown: true,
      );
    }

    final key = _BodyKey.fromEvent(event);
    var body = _entries.remove(key);
    if (body != null) {
      _characters -= key.characters + body.length;
    } else {
      body = event.calcUnlocalizedBody(
        hideReply: true,
        hideEdit: true,
        plaintextBody: true,
        removeMarkdown: true,
      );
    }
    final size = key.characters + body.length;
    if (size <= maxCharacters) {
      while (_entries.isNotEmpty &&
          (_entries.length >= maxEntries ||
              _characters + size > maxCharacters)) {
        final first = _entries.keys.first;
        _characters -= first.characters + _entries.remove(first)!.length;
      }
      _entries[key] = body;
      _characters += size;
    }

    final callback = EventLocalizations.localizationsMap[event.type];
    return callback?.call(event, i18n, body) ?? i18n.unknownEvent(event.type);
  }
}

/// Values read by the SDK's calcUnlocalizedBody with the options above.
/// Strings are immutable snapshots, including when event content is mutated.
class _BodyKey {
  final String type;
  final String? body;
  final String? format;
  final String? formattedBody;
  final String? relationshipType;
  final bool hasNewContent;
  final String? newBody;
  final String? newFormat;
  final String? newFormattedBody;

  const _BodyKey({
    required this.type,
    this.body,
    this.format,
    this.formattedBody,
    this.relationshipType,
    required this.hasNewContent,
    this.newBody,
    this.newFormat,
    this.newFormattedBody,
  });

  factory _BodyKey.fromEvent(Event event) {
    final content = event.content;
    final edit = content.tryGetMap<String, Object?>('m.new_content');
    String? stringValue(Object? value) => value is String ? value : null;
    return _BodyKey(
      type: event.type,
      body: stringValue(content['body']),
      format: stringValue(content['format']),
      formattedBody: stringValue(content['formatted_body']),
      relationshipType: event.relationshipType,
      hasNewContent: edit != null,
      newBody: stringValue(edit?['body']),
      newFormat: stringValue(edit?['format']),
      newFormattedBody: stringValue(edit?['formatted_body']),
    );
  }

  int get characters =>
      type.length +
      (body?.length ?? 0) +
      (format?.length ?? 0) +
      (formattedBody?.length ?? 0) +
      (relationshipType?.length ?? 0) +
      (newBody?.length ?? 0) +
      (newFormat?.length ?? 0) +
      (newFormattedBody?.length ?? 0);

  @override
  bool operator ==(Object other) =>
      other is _BodyKey &&
      type == other.type &&
      body == other.body &&
      format == other.format &&
      formattedBody == other.formattedBody &&
      relationshipType == other.relationshipType &&
      hasNewContent == other.hasNewContent &&
      newBody == other.newBody &&
      newFormat == other.newFormat &&
      newFormattedBody == other.newFormattedBody;

  @override
  int get hashCode => Object.hash(
    type,
    body,
    format,
    formattedBody,
    relationshipType,
    hasNewContent,
    newBody,
    newFormat,
    newFormattedBody,
  );
}
