// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/command_hints.dart';
import 'package:fluffychat/pages/chat/hermes_command_hints.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _arb(String locale) =>
    jsonDecode(File('lib/l10n/intl_$locale.arb').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final english = _arb('en');
  const locales = {
    'zh': Locale('zh'),
    'zh_Hant': Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  };

  for (final entry in locales.entries) {
    group(entry.key, () {
      late L10n l10n;
      late Map<String, dynamic> messages;

      setUpAll(() async {
        messages = _arb(entry.key);
        l10n = await L10n.delegate.load(entry.value);
      });

      test('command page messages have Chinese translations', () {
        // Command examples and the alias mapping are intentionally language-neutral.
        const unchanged = {
          'hermesCommandNameHint',
          'nativeCommandAliasNameHint',
          'nativeCommandAliasTargetHint',
          'nativeCommandAliasMapping',
        };
        final keys = english.keys.where(
          (key) =>
              key.startsWith('commandHint_') ||
              key.startsWith('chatCommandsSettings') ||
              key.startsWith('nativeCommand') ||
              key.startsWith('hermesCommand') ||
              key.startsWith('showNativeCommand') ||
              key.startsWith('hideNativeCommand') ||
              key.startsWith('addNativeCommand') ||
              key.startsWith('editNativeCommand') ||
              key.startsWith('deleteNativeCommand') ||
              key.startsWith('addHermesCommand') ||
              key.startsWith('editHermesCommand') ||
              key.startsWith('deleteHermesCommand'),
        );
        expect(keys, isNotEmpty);
        for (final key in keys) {
          expect(
            messages[key],
            isA<String>(),
            reason: '${entry.key}: $key missing',
          );
          expect((messages[key] as String).trim(), isNotEmpty, reason: key);
          if (!unchanged.contains(key)) {
            expect(
              messages[key],
              isNot(english[key]),
              reason: '${entry.key}: $key falls back to English',
            );
          }
        }
      });

      test('every native command hint uses the localized message', () {
        for (final key in english.keys.where(
          (key) => key.startsWith('commandHint_'),
        )) {
          final command = key.substring('commandHint_'.length);
          expect(commandHint(l10n, command), messages[key], reason: command);
        }
        expect(commandHint(l10n, 'unknown_command'), isEmpty);
        expect(commandExample('op'), '/op <matrix-id> <power-level>');
        expect(commandExample('html'), '/html <message>');
        expect(commandExample('send'), '/send');
        expect(commandHint(l10n, 'create'), contains('--no-encryption'));
        expect(commandHint(l10n, 'dm'), contains('--no-encryption'));
      });

      test('Hermes defaults, generic hint, and custom descriptions', () {
        final defaults = HermesCommand.decode(HermesCommand.defaultEncoded);
        expect(
          hermesCommandHint(l10n, defaults[0]),
          messages['hermesCommandStatusDescription'],
        );
        expect(
          hermesCommandHint(l10n, defaults[1]),
          messages['hermesCommandNewDescription'],
        );
        expect(
          hermesCommandHint(l10n, defaults[2]),
          messages['hermesCommandResetDescription'],
        );
        expect(
          hermesCommandHint(l10n, defaults[3]),
          messages['hermesCommandRestartDescription'],
        );
        const other = HermesCommand(name: 'custom');
        expect(
          hermesCommandHint(l10n, other),
          messages['hermesCommandGenericDescription'],
        );
        expect(hermesCommandExample(other), '/custom');
        const custom = 'My own 描述 /status {literal}';
        for (final name in ['status', 'new', 'reset', 'restart', 'custom']) {
          final command = HermesCommand(name: name, description: custom);
          final decoded = HermesCommand.decode(
            HermesCommand.encode([command]),
          ).single;
          expect(decoded.description, custom);
          expect(hermesCommandHint(l10n, decoded), custom);
        }
        expect(
          hermesCommandHint(
            l10n,
            const HermesCommand(name: 'status', description: '  \n '),
          ),
          messages['hermesCommandStatusDescription'],
        );
      });

      test('parameterized messages retain their command placeholders', () {
        expect(
          l10n.hermesCommandDeleteConfirmation('status'),
          contains('/status'),
        );
        expect(
          l10n.nativeCommandDisabledDescription('kick'),
          contains('/kick'),
        );
        expect(
          l10n.nativeCommandAliasDeleteConfirmation('wave'),
          contains('/wave'),
        );
        final mapping = l10n.nativeCommandAliasMapping('wave', 'me');
        expect(mapping, contains('/wave'));
        expect(mapping, contains('/me'));
        for (final key in [
          'hermesCommandDeleteConfirmation',
          'nativeCommandDisabledDescription',
          'nativeCommandAliasDeleteConfirmation',
          'nativeCommandAliasMapping',
        ]) {
          final placeholders = RegExp(
            r'\{\w+\}',
          ).allMatches(english[key] as String).map((m) => m.group(0)).toSet();
          final translated = RegExp(
            r'\{\w+\}',
          ).allMatches(messages[key] as String).map((m) => m.group(0)).toSet();
          expect(translated, placeholders, reason: key);
        }
      });
    });
  }
}
