// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// Incremented whenever the user edits, adds, removes, or reorders quick bar
/// actions so open chat rooms update immediately.
final ValueNotifier<int> hermesQuickActionsRevision = ValueNotifier<int>(0);

/// Incremented whenever Hermes API config or favorite/recent models change.
final ValueNotifier<int> hermesConfigRevision = ValueNotifier<int>(0);

/// Extracts a model switch from a Matrix message, with an optional mention
/// and a plain-text reply fallback. A bare `/model` is only a status query.
String? parseHermesModelCommand(String message) {
  final body = message.replaceFirst(_matrixReplyFallback, '').trim();
  return _hermesModelCommand.firstMatch(body)?[1];
}

/// Formats the arguments after `/model ` for a Matrix model switch command.
/// Defaults to `--session` so room-level switches (including CPA, favorites,
/// and recents) do not overwrite the global profile default. When [provider]
/// (a Hermes provider slug such as `custom:newapi`) is given, passes
/// `--provider <slug> --session` separately so model IDs containing colons are
/// never misparsed as provider prefixes.
String formatHermesModelSwitchArgs(
  String modelId, {
  String? provider,
  bool sessionOnly = true,
}) {
  final trimmedModel = modelId.trim();
  final trimmedProvider = provider?.trim() ?? '';
  final parts = <String>[trimmedModel];
  if (trimmedProvider.isNotEmpty) {
    parts.add('--provider $trimmedProvider');
  }
  final hasSessionFlag = RegExp(
    r'(?:^|\s)--session(?:\s|$)',
  ).hasMatch(trimmedModel);
  if ((sessionOnly || trimmedProvider.isNotEmpty) && !hasSessionFlag) {
    parts.add('--session');
  }
  return parts.join(' ');
}

bool isHermesModelQuery(String message) => _hermesModelQuery.hasMatch(
  message.replaceFirst(_matrixReplyFallback, '').trim(),
);

final _hermesModelQuery = RegExp(
  r'^(?:(?:@\S+|\[[^\]]+\]\(https://matrix\.to/#/[^)]+\))[:,]?\s+)?/model$',
  caseSensitive: false,
);

final _hermesStatusQuery = RegExp(
  _hermesModelQuery.pattern.replaceFirst('/model', '/status'),
  caseSensitive: false,
);

bool isHermesStatusQuery(String message) => _hermesStatusQuery.hasMatch(
  message.replaceFirst(_matrixReplyFallback, '').trim(),
);

final _hermesSessionBoundary = RegExp(
  _hermesModelQuery.pattern.replaceFirst(
    '/model',
    r'/(?:new|reset|resume)(?:\s.*)?',
  ),
  caseSensitive: false,
);

bool isHermesSessionBoundary(String message) => _hermesSessionBoundary.hasMatch(
  message.replaceFirst(_matrixReplyFallback, '').trim(),
);

typedef HermesStatusReport = ({
  String sessionId,
  String? model,
  String? roomId,
  String? threadId,
  bool hasThread,
  int? contextTokens,
  int? contextLimit,
  double? contextPercent,
});

final _hermesStatusContextRatio = RegExp(
  r'~?([\d,]+)\s*/\s*([\d,]+)(?:\s*\(([\d.]+)%\))?',
);
final _hermesStatusContextPercentOnly = RegExp(r'~?([\d.]+)%');

HermesStatusReport? parseHermesStatusReport(String message) {
  final body = message.replaceFirst(_matrixReplyFallback, '').trim();
  final lines = body
      .split('\n')
      .map((line) => line.replaceAll('**', '').replaceAll('`', '').trim())
      .toList();
  if (lines.isEmpty || lines.first != '📊 Hermes Gateway Status') return null;
  String? field(String name) {
    final prefix = '$name:';
    for (final line in lines.skip(1)) {
      if (line.startsWith(prefix)) return line.substring(prefix.length).trim();
    }
    return null;
  }

  final id = field('Session ID');
  if (id == null || !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id)) {
    return null;
  }
  final thread = field('thread_id');
  int? contextTokens;
  int? contextLimit;
  double? contextPercent;
  final contextRaw = field('Context');
  if (contextRaw != null) {
    final ratio = _hermesStatusContextRatio.firstMatch(contextRaw);
    if (ratio != null) {
      contextTokens = int.tryParse(ratio[1]!.replaceAll(',', ''));
      contextLimit = int.tryParse(ratio[2]!.replaceAll(',', ''));
      if (ratio[3] != null) {
        contextPercent = double.tryParse(ratio[3]!);
      } else if (contextTokens != null &&
          contextLimit != null &&
          contextLimit > 0) {
        contextPercent = ((contextTokens / contextLimit) * 100).clamp(0, 100);
      }
    } else {
      final pct = _hermesStatusContextPercentOnly.firstMatch(contextRaw);
      if (pct != null) {
        contextPercent = double.tryParse(pct[1]!)?.clamp(0, 100);
      }
    }
  }
  return (
    sessionId: id,
    model: field('Model')?.split(' ').firstOrNull,
    roomId: field('room_id'),
    threadId: thread == 'none' ? null : thread,
    hasThread: thread != null,
    contextTokens: contextTokens,
    contextLimit: contextLimit,
    contextPercent: contextPercent,
  );
}

/// Recognize only stock Hermes command replies, not arbitrary mentions of a
/// model. The caller must verify the Matrix sender, conversation and command.
({String modelId, bool switched})? parseHermesModelReport(String message) {
  final lines = message
      .replaceFirst(_matrixReplyFallback, '')
      .trim()
      .split('\n');
  if (lines.length < 2) return null;
  final first = lines[0].trim();
  final second = lines[1].trim();
  final switched = _hermesModelSwitched.firstMatch(first);
  if (switched != null && _hermesProviderLine.hasMatch(second)) {
    return (modelId: switched[1]!, switched: true);
  }
  if (first.startsWith('⚙') &&
      lines.length > 2 &&
      _hermesProviderLine.hasMatch(lines[2].trim())) {
    final current = _hermesPickerCurrent.firstMatch(second);
    if (current != null) return (modelId: current[1]!, switched: false);
  }
  if (first.startsWith('⚙')) {
    final current = _hermesListCurrent.firstMatch(second);
    if (current != null) return (modelId: current[1]!, switched: false);
  }
  return null;
}

final _hermesModelSwitched = RegExp(
  r'^(?:Model switched to |已切换模型为 )`([^`\s]+)`$',
);
final _hermesProviderLine = RegExp(r'^(?:Provider: |提供方：)\S');
final _hermesPickerCurrent = RegExp(r'^(?:Current model: |当前模型：)`([^`\s]+)`$');
final _hermesListCurrent = RegExp(
  r'^(?:Current: |当前：)`([^`\s]+)`(?: on \S.+|（.+）)$',
);

final _matrixReplyFallback = RegExp(r'^(?:>[^\r\n]*\r?\n)+\r?\n');
final _hermesModelCommand = RegExp(
  r'^(?:(?:@\S+|\[[^\]]+\]\(https://matrix\.to/#/[^)]+\))[:,]?\s+)?'
  r'/model[ \t]+([^\s]+)(?:[ \t]+--[\w-]+(?:[ \t]+[^\r\n]*)?)?$',
  caseSensitive: false,
);

/// Kept separate from sent history so deleting an item doesn't make an old
/// Matrix event reinsert it the next time the picker opens.
List<String> mergeHermesRecentModels({
  required Iterable<String> recorded,
  required Iterable<String> fromTimeline,
  required Iterable<String> dismissed,
}) {
  final seen = dismissed.map((id) => id.toLowerCase()).toSet();
  return [
    for (final id in [...recorded, ...fromTimeline])
      if (seen.add(id.toLowerCase())) id,
  ].take(10).toList();
}

class HermesModelPreset {
  final String id;
  final String label;

  const HermesModelPreset({required this.id, this.label = ''});

  String get displayLabel => label.trim().isNotEmpty ? label.trim() : id;

  static List<HermesModelPreset> decodeList(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return [];
      final items = <HermesModelPreset>[];
      final seen = <String>{};
      for (final value in decoded) {
        if (value is String) {
          final id = value.trim();
          if (id.isNotEmpty && seen.add(id.toLowerCase())) {
            items.add(HermesModelPreset(id: id));
          }
        } else if (value is Map) {
          final id = (value['id']?.toString() ?? '').trim();
          if (id.isEmpty || !seen.add(id.toLowerCase())) continue;
          final label = (value['label']?.toString() ?? '').trim();
          items.add(HermesModelPreset(id: id, label: label));
        }
      }
      return items;
    } catch (_) {
      return [];
    }
  }

  static String encodeList(Iterable<HermesModelPreset> presets) => jsonEncode(
    presets
        .map(
          (p) => {
            'id': p.id.trim(),
            if (p.label.trim().isNotEmpty) 'label': p.label.trim(),
          },
        )
        .toList(),
  );

  static List<String> decodeRecentIds(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return [];
      final seen = <String>{};
      final items = <String>[];
      for (final value in decoded) {
        final id = value?.toString().trim() ?? '';
        if (id.isNotEmpty && seen.add(id.toLowerCase())) {
          items.add(id);
        }
      }
      return items;
    } catch (_) {
      return [];
    }
  }

  static String encodeRecentIds(Iterable<String> ids, {int maxItems = 10}) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in ids) {
      final id = raw.trim();
      if (id.isEmpty || !seen.add(id.toLowerCase())) continue;
      out.add(id);
      if (out.length >= maxItems) break;
    }
    return jsonEncode(out);
  }
}

class HermesQuickAction {
  final String command;
  final bool immediate;

  const HermesQuickAction({required this.command, this.immediate = true});

  static const List<HermesQuickAction> defaults = [
    HermesQuickAction(command: 'status', immediate: true),
    HermesQuickAction(command: 'model', immediate: false),
    HermesQuickAction(command: 'tasks', immediate: true),
    HermesQuickAction(command: 'skills', immediate: true),
    HermesQuickAction(command: 'compress', immediate: true),
    HermesQuickAction(command: 'retry', immediate: true),
    HermesQuickAction(command: 'new', immediate: false),
  ];

  static const String defaultEncoded =
      '[{"command":"status","immediate":true},'
      '{"command":"model","immediate":false},'
      '{"command":"tasks","immediate":true},'
      '{"command":"skills","immediate":true},'
      '{"command":"compress","immediate":true},'
      '{"command":"retry","immediate":true},'
      '{"command":"new","immediate":false}]';

  static List<HermesQuickAction> decode(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return List.of(defaults);

      final items = <HermesQuickAction>[];
      final seen = <String>{};
      for (final value in decoded) {
        if (value is! Map) continue;
        final name = HermesCommand.normalizeName(
          value['command']?.toString() ?? '',
        );
        if (name == null || !seen.add(name)) continue;
        final immediate = value['immediate'];
        items.add(
          HermesQuickAction(
            command: name,
            immediate: immediate is! bool || immediate,
          ),
        );
      }
      return items;
    } catch (_) {
      return List.of(defaults);
    }
  }

  static String encode(Iterable<HermesQuickAction> actions) => jsonEncode(
    actions
        .map(
          (action) => {
            'command': action.command,
            'immediate': action.immediate,
          },
        )
        .toList(),
  );
}

class HermesCommand {
  final String name;
  final String description;

  const HermesCommand({required this.name, this.description = ''});

  static const int currentMigrationVersion = 3;

  static const String legacyDefaultEncoded =
      '[{"name":"status"},{"name":"new"}]';

  static const List<String> _v1AddedNames = ['reset', 'restart'];

  static const List<String> _v2AddedNames = [
    'model',
    'stop',
    'compress',
    'retry',
    'undo',
    'skills',
    'tasks',
    'bg',
    'steer',
    'btw',
    'usage',
    'cron',
    'yolo',
    'help',
  ];

  static const List<String> _v3AddedNames = ['context'];

  static const List<HermesCommand> defaults = [
    HermesCommand(name: 'status'),
    HermesCommand(name: 'new'),
    HermesCommand(name: 'reset'),
    HermesCommand(name: 'restart'),
    HermesCommand(name: 'model'),
    HermesCommand(name: 'stop'),
    HermesCommand(name: 'compress'),
    HermesCommand(name: 'retry'),
    HermesCommand(name: 'undo'),
    HermesCommand(name: 'skills'),
    HermesCommand(name: 'tasks'),
    HermesCommand(name: 'bg'),
    HermesCommand(name: 'steer'),
    HermesCommand(name: 'btw'),
    HermesCommand(name: 'usage'),
    HermesCommand(name: 'cron'),
    HermesCommand(name: 'yolo'),
    HermesCommand(name: 'context'),
    HermesCommand(name: 'help'),
  ];

  static final String defaultEncoded = encode(defaults);

  /// Append new commands once without rewriting existing entries or metadata.
  /// Invalid configurations are left untouched.
  static String? migrateV1(String encoded, Set<String> reservedNames) =>
      migrate(encoded, reservedNames, fromVersion: 0, toVersion: 1);

  static String? migrate(
    String encoded,
    Set<String> reservedNames, {
    required int fromVersion,
    int toVersion = currentMigrationVersion,
  }) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return null;
      final names = <String>{};
      for (final value in decoded) {
        if (value is! Map || value['name'] is! String) return null;
        final name = normalizeName(value['name'] as String);
        if (name == null || !names.add(name)) return null;
      }
      final toAppend = <String>[
        if (fromVersion < 1 && toVersion >= 1) ..._v1AddedNames,
        if (fromVersion < 2 && toVersion >= 2) ..._v2AddedNames,
        if (fromVersion < 3 && toVersion >= 3) ..._v3AddedNames,
      ];
      var changed = false;
      for (final name in toAppend) {
        if (!names.contains(name) && !reservedNames.contains(name)) {
          decoded.add({'name': name});
          names.add(name);
          changed = true;
        }
      }
      return changed ? jsonEncode(decoded) : encoded;
    } catch (_) {
      return null;
    }
  }

  static List<HermesCommand> decode(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return List.of(defaults);

      final commands = <HermesCommand>[];
      final names = <String>{};
      for (final value in decoded) {
        if (value is! Map) continue;
        final name = normalizeName(value['name']?.toString() ?? '');
        if (name == null || !names.add(name)) continue;
        final description = value['description'];
        commands.add(
          HermesCommand(
            name: name,
            description: description is String ? description.trim() : '',
          ),
        );
      }
      return commands;
    } catch (_) {
      return List.of(defaults);
    }
  }

  static String encode(Iterable<HermesCommand> commands) => jsonEncode(
    commands
        .map(
          (command) => {
            'name': command.name,
            if (command.description.trim().isNotEmpty)
              'description': command.description.trim(),
          },
        )
        .toList(),
  );

  /// Normalizes a slash command or skill name. Accepts lowercase letters,
  /// digits, underscores, and hyphens (for hyphenated Hermes skills such as
  /// `/code-review`).
  static String? normalizeName(String value) {
    final name = value.trim().replaceFirst(RegExp(r'^/+'), '').toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(name)) return null;
    return name;
  }
}

/// Identifies Hermes bot participants in a room using optional explicit Matrix
/// IDs or a name heuristic (`hermes` localpart/display name).
class HermesBotHelper {
  const HermesBotHelper._();

  static Set<String> parseConfiguredBotIds(String raw) {
    return raw
        .split(RegExp(r'[\s,;]+'))
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.startsWith('@') && s.contains(':'))
        .toSet();
  }

  static bool isHermesUser(User user, {String configuredRaw = ''}) {
    final configured = parseConfiguredBotIds(configuredRaw);
    final userId = user.id.toLowerCase();
    if (configured.isNotEmpty) {
      return configured.contains(userId);
    }
    final localpart = (user.id.localpart ?? '').toLowerCase();
    if (localpart == 'hermes' ||
        localpart.startsWith('hermes_') ||
        localpart.startsWith('hermes-') ||
        localpart.endsWith('_hermes') ||
        localpart.endsWith('-hermes')) {
      return true;
    }
    final display = (user.displayName ?? '').trim().toLowerCase();
    return display == 'hermes' || display.startsWith('hermes ');
  }

  static User? findHermesUser(Room room, {String configuredRaw = ''}) {
    final selfId = room.client.userID;
    final participants = room.getParticipants();
    for (final user in participants) {
      if (user.id == selfId) continue;
      if (isHermesUser(user, configuredRaw: configuredRaw)) {
        return user;
      }
    }
    return null;
  }
}
