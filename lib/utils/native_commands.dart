// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/hermes_commands.dart';

class NativeCommandDefinition {
  final String name;
  final bool dangerous;

  const NativeCommandDefinition(this.name, {this.dangerous = false});
}

const nativeCommandDefinitions = <NativeCommandDefinition>[
  NativeCommandDefinition('send'),
  NativeCommandDefinition('me'),
  NativeCommandDefinition('dm'),
  NativeCommandDefinition('create'),
  NativeCommandDefinition('plain'),
  NativeCommandDefinition('html'),
  NativeCommandDefinition('react'),
  NativeCommandDefinition('join'),
  NativeCommandDefinition('leave'),
  NativeCommandDefinition('op', dangerous: true),
  NativeCommandDefinition('kick', dangerous: true),
  NativeCommandDefinition('ban', dangerous: true),
  NativeCommandDefinition('unban', dangerous: true),
  NativeCommandDefinition('invite'),
  NativeCommandDefinition('myroomnick'),
  NativeCommandDefinition('myroomavatar'),
  NativeCommandDefinition('discardsession', dangerous: true),
  NativeCommandDefinition('clearcache', dangerous: true),
  NativeCommandDefinition('markasdm'),
  NativeCommandDefinition('markasgroup'),
  NativeCommandDefinition('hug'),
  NativeCommandDefinition('googly'),
  NativeCommandDefinition('cuddle'),
  NativeCommandDefinition('sendraw', dangerous: true),
  NativeCommandDefinition('ignore'),
  NativeCommandDefinition('unignore'),
  NativeCommandDefinition('roomupgrade', dangerous: true),
  NativeCommandDefinition('logout', dangerous: true),
  NativeCommandDefinition('logoutall', dangerous: true),
];

class NativeCommandCatalog {
  static NativeCommandDefinition? definitionFor(String name) {
    final normalized = HermesCommand.normalizeName(name);
    if (normalized == null) return null;
    for (final definition in nativeCommandDefinitions) {
      if (definition.name == normalized) return definition;
    }
    return null;
  }

  static bool isNativeName(String name) => definitionFor(name) != null;

  static List<NativeCommandDefinition> forNames(Iterable<String> names) {
    final available = names.map((name) => name.toLowerCase()).toSet();
    final result = nativeCommandDefinitions
        .where((definition) => available.contains(definition.name))
        .toList();
    final known = result.map((definition) => definition.name).toSet();
    for (final name in available) {
      if (!known.contains(name)) {
        result.add(NativeCommandDefinition(name));
      }
    }
    return result;
  }
}

class NativeCommandConfiguration {
  static const defaultEncoded = '{"disabled":[],"hidden":[],"aliases":{}}';

  final Set<String> disabled;
  final Set<String> hidden;
  final Map<String, String> aliases;

  NativeCommandConfiguration({
    Iterable<String> disabled = const [],
    Iterable<String> hidden = const [],
    Map<String, String> aliases = const {},
  }) : disabled = {...disabled},
       hidden = {...hidden},
       aliases = {...aliases};

  static NativeCommandConfiguration get current =>
      decode(AppSettings.nativeCommandSettings.value);

  static NativeCommandConfiguration decode(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return NativeCommandConfiguration();

      final disabled = _decodeNames(decoded['disabled']);
      final hidden = _decodeNames(decoded['hidden']);
      final aliases = <String, String>{};
      final rawAliases = decoded['aliases'];
      if (rawAliases is Map) {
        for (final entry in rawAliases.entries) {
          final alias = HermesCommand.normalizeName(entry.key.toString());
          final target = HermesCommand.normalizeName(entry.value.toString());
          if (alias == null || target == null || alias == target) continue;
          if (NativeCommandCatalog.isNativeName(alias)) continue;
          aliases[alias] = target;
        }
      }

      disabled.remove('send');
      hidden.remove('send');
      return NativeCommandConfiguration(
        disabled: disabled,
        hidden: hidden,
        aliases: aliases,
      );
    } catch (_) {
      return NativeCommandConfiguration();
    }
  }

  static Set<String> _decodeNames(Object? value) {
    if (value is! List) return <String>{};
    return value
        .map((item) => HermesCommand.normalizeName(item.toString()))
        .whereType<String>()
        .toSet();
  }

  String encode() {
    final encodedDisabled =
        disabled
            .map(HermesCommand.normalizeName)
            .whereType<String>()
            .where((name) => name != 'send')
            .toList()
          ..sort();
    final encodedHidden =
        hidden
            .map(HermesCommand.normalizeName)
            .whereType<String>()
            .where((name) => name != 'send')
            .toList()
          ..sort();
    final encodedAliases = <String, String>{};
    for (final entry in aliases.entries) {
      final alias = HermesCommand.normalizeName(entry.key);
      final target = HermesCommand.normalizeName(entry.value);
      if (alias == null || target == null || alias == target) continue;
      if (NativeCommandCatalog.isNativeName(alias)) continue;
      encodedAliases[alias] = target;
    }
    final sortedAliases = Map.fromEntries(
      encodedAliases.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    return jsonEncode({
      'disabled': encodedDisabled,
      'hidden': encodedHidden,
      'aliases': sortedAliases,
    });
  }

  Future<void> save() => AppSettings.nativeCommandSettings.setItem(encode());

  bool isEnabled(String name) {
    final normalized = HermesCommand.normalizeName(name);
    return normalized == 'send' ||
        normalized == null ||
        !disabled.contains(normalized);
  }

  bool isVisible(String name) {
    final normalized = HermesCommand.normalizeName(name);
    return normalized == 'send' ||
        normalized == null ||
        !hidden.contains(normalized);
  }

  bool isSuggested(String name) => isEnabled(name) && isVisible(name);

  String? resolveNativeCommand(
    String name,
    Iterable<String> availableCommands,
  ) {
    final normalized = HermesCommand.normalizeName(name);
    if (normalized == null) return null;
    final available = availableCommands
        .map((command) => command.toLowerCase())
        .toSet();
    if (available.contains(normalized)) return normalized;
    final target = aliases[normalized];
    return target != null && available.contains(target) ? target : null;
  }
}

String? extractSlashCommandName(String message) {
  final match = RegExp(r'^/(\S+)').firstMatch(message);
  return match?[1]?.toLowerCase();
}

String replaceSlashCommandName(String message, String command) =>
    message.replaceFirst(RegExp(r'^/(\S+)'), '/$command');
