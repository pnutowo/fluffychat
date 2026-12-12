// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recognizes manual model switches, mentions, and Matrix replies', () {
    expect(parseHermesModelCommand('/model custom:gpt-5'), 'custom:gpt-5');
    expect(
      parseHermesModelCommand('@hermes: /MODEL provider/model'),
      'provider/model',
    );
    expect(
      parseHermesModelCommand(
        '[Hermes Bot](https://matrix.to/#/@bot:example.org) /model sample-model',
      ),
      'sample-model',
    );
    expect(
      parseHermesModelCommand(
        '> <@u:example.org> hello\r\n\r\n/model new-model',
      ),
      'new-model',
    );
    expect(parseHermesModelCommand('/model'), isNull);
    expect(parseHermesModelCommand('/model-not-a-command test'), isNull);
    expect(parseHermesModelCommand('/model\nnot-a-command'), isNull);
    expect(parseHermesModelCommand('/model gpt-5 --session'), 'gpt-5');
    expect(
      parseHermesModelCommand(
        '/model gpt-6.1-terra --provider custom:newapi --session',
      ),
      'gpt-6.1-terra',
    );
  });

  test('formatHermesModelSwitchArgs appends --session by default', () {
    expect(formatHermesModelSwitchArgs('gpt-5.4'), 'gpt-5.4 --session');
    expect(
      formatHermesModelSwitchArgs('gpt-5.4 --session'),
      'gpt-5.4 --session',
    );
    expect(
      formatHermesModelSwitchArgs('gpt-6.1-terra', provider: 'custom:newapi'),
      'gpt-6.1-terra --provider custom:newapi --session',
    );
    expect(
      formatHermesModelSwitchArgs('gpt-5.4', sessionOnly: false),
      'gpt-5.4',
    );
  });

  test('recognizes only structured Hermes status and switch replies', () {
    expect(isHermesModelQuery('@hermes: /MODEL'), isTrue);
    expect(isHermesModelQuery('/model other'), isFalse);
    expect(
      parseHermesModelReport(
        '⚙ **Model configuration**\nCurrent model: `some/model`\nProvider: custom',
      ),
      (modelId: 'some/model', switched: false),
    );
    expect(parseHermesModelReport('已切换模型为 `gpt-5`\n提供方：custom'), (
      modelId: 'gpt-5',
      switched: true,
    ));
    expect(
      parseHermesModelReport('Here is the current model: `example`'),
      isNull,
    );
    expect(parseHermesModelReport('Model switched to `unconfirmed`'), isNull);
  });

  test('migration preserves entries, aliases, and later deletions', () async {
    const old =
        '[{"name":"custom","description":"My hint","extra":42},{"name":"RESET","description":"mine"}]';
    SharedPreferences.setMockInitialValues({
      AppSettings.hermesCommands.key: old,
      AppSettings.nativeCommandSettings.key: '{"aliases":{"restart":"me"}}',
    });
    final store = await SharedPreferences.getInstance();
    await AppSettings.migrateHermesCommands(store);
    final migrated =
        jsonDecode(store.getString(AppSettings.hermesCommands.key)!) as List;
    expect(migrated.take(2).toList(), jsonDecode(old));
    expect(
      migrated.map((e) => (e as Map)['name'].toString().toLowerCase()),
      isNot(contains('restart')),
    );
    expect(
      store.getInt(AppSettings.hermesCommandsMigrationVersion.key),
      HermesCommand.currentMigrationVersion,
    );
    await store.setString(AppSettings.hermesCommands.key, '[]');
    await AppSettings.migrateHermesCommands(store);
    expect(store.getString(AppSettings.hermesCommands.key), '[]');
  });

  test(
    'migration appends missing commands once and preserves custom fields',
    () async {
      SharedPreferences.setMockInitialValues({
        AppSettings.hermesCommands.key:
            '[{"name":"custom","description":"mine","extra":1}]',
      });
      final store = await SharedPreferences.getInstance();
      await AppSettings.migrateHermesCommands(store);
      final migrated =
          jsonDecode(store.getString(AppSettings.hermesCommands.key)!) as List;
      expect(migrated.first, {
        'name': 'custom',
        'description': 'mine',
        'extra': 1,
      });
      expect(
        migrated.map((e) => (e as Map)['name']),
        containsAll(['reset', 'restart', 'model', 'stop', 'compress', 'help']),
      );
      await store.setString(AppSettings.hermesCommands.key, '[]');
      await AppSettings.migrateHermesCommands(store);
      expect(store.getString(AppSettings.hermesCommands.key), '[]');
    },
  );

  test(
    'unsaved commands use defaults unless a native alias conflicts',
    () async {
      SharedPreferences.setMockInitialValues({
        AppSettings.nativeCommandSettings.key: '{"aliases":{"reset":"me"}}',
      });
      final store = await SharedPreferences.getInstance();
      await AppSettings.migrateHermesCommands(store);
      final names = HermesCommand.decode(
        store.getString(AppSettings.hermesCommands.key)!,
      ).map((c) => c.name).toList();
      expect(names, isNot(contains('reset')));
      expect(names, containsAll(['status', 'new', 'restart', 'model', 'stop']));
    },
  );

  test('migration handles an empty saved list only once', () async {
    SharedPreferences.setMockInitialValues({
      AppSettings.hermesCommands.key: '[]',
    });
    final store = await SharedPreferences.getInstance();
    await AppSettings.migrateHermesCommands(store);
    expect(
      HermesCommand.decode(
        store.getString(AppSettings.hermesCommands.key)!,
      ).map((c) => c.name),
      containsAll(['reset', 'restart', 'model', 'stop', 'help']),
    );
    await store.setString(AppSettings.hermesCommands.key, '[]');
    await AppSettings.migrateHermesCommands(store);
    expect(store.getString(AppSettings.hermesCommands.key), '[]');
  });

  test('invalid native settings do not migrate commands', () async {
    SharedPreferences.setMockInitialValues({
      AppSettings.hermesCommands.key: '[]',
      AppSettings.nativeCommandSettings.key: 'broken',
    });
    final store = await SharedPreferences.getInstance();
    await AppSettings.migrateHermesCommands(store);
    expect(store.getString(AppSettings.hermesCommands.key), '[]');
    expect(
      store.getInt(AppSettings.hermesCommandsMigrationVersion.key),
      isNull,
    );
  });

  test('migration does not overwrite malformed configuration', () async {
    SharedPreferences.setMockInitialValues({
      AppSettings.hermesCommands.key: 'invalid',
    });
    final store = await SharedPreferences.getInstance();
    await AppSettings.migrateHermesCommands(store);
    expect(store.getString(AppSettings.hermesCommands.key), 'invalid');
    expect(
      store.getInt(AppSettings.hermesCommandsMigrationVersion.key),
      isNull,
    );
  });
  test('default Hermes commands include built-in commands', () {
    final commands = HermesCommand.decode(HermesCommand.defaultEncoded);

    expect(
      commands.map((command) => command.name).toList(),
      HermesCommand.defaults.map((command) => command.name).toList(),
    );
  });

  test('command names accept optional slash, hyphens, and normalize case', () {
    expect(HermesCommand.normalizeName(' /STATUS '), 'status');
    expect(HermesCommand.normalizeName('/new'), 'new');
    expect(HermesCommand.normalizeName('/code-review'), 'code-review');
    expect(HermesCommand.normalizeName('with space'), isNull);
    expect(HermesCommand.normalizeName('-leading'), isNull);
    expect(HermesCommand.normalizeName('/'), isNull);
  });

  test('HermesBotHelper parses configured bot IDs', () {
    expect(
      HermesBotHelper.parseConfiguredBotIds(
        ' @Hermes:example.com, invalid; @agent:foo.bar ',
      ),
      {'@hermes:example.com', '@agent:foo.bar'},
    );
  });

  test('HermesQuickAction encode and decode preserve order and mode', () {
    const actions = [
      HermesQuickAction(command: 'code-review', immediate: false),
      HermesQuickAction(command: 'status', immediate: true),
    ];
    final decoded = HermesQuickAction.decode(HermesQuickAction.encode(actions));
    expect(decoded.map((a) => a.command).toList(), ['code-review', 'status']);
    expect(decoded.map((a) => a.immediate).toList(), [false, true]);
    expect(HermesQuickAction.decode('[]'), isEmpty);
  });

  test(
    'HermesModelPreset encode and decode deduplicate case-insensitively',
    () {
      const presets = [
        HermesModelPreset(id: 'custom:gpt-5.4', label: 'GPT 5.4'),
        HermesModelPreset(id: 'anthropic:claude-sonnet-4-6'),
      ];
      final decoded = HermesModelPreset.decodeList(
        HermesModelPreset.encodeList(presets),
      );
      expect(decoded.map((m) => m.id).toList(), [
        'custom:gpt-5.4',
        'anthropic:claude-sonnet-4-6',
      ]);
      expect(decoded.first.displayLabel, 'GPT 5.4');
      final recents = HermesModelPreset.decodeRecentIds(
        HermesModelPreset.encodeRecentIds([
          'gpt-5.4',
          'GPT-5.4',
          'claude-sonnet',
        ]),
      );
      expect(recents, ['gpt-5.4', 'claude-sonnet']);
    },
  );

  test('encode and decode preserve custom descriptions', () {
    const commands = [
      HermesCommand(name: 'status', description: 'Show status'),
      HermesCommand(name: 'new'),
    ];

    final decoded = HermesCommand.decode(HermesCommand.encode(commands));

    expect(decoded.map((command) => command.name).toList(), ['status', 'new']);
    expect(decoded.map((command) => command.description).toList(), [
      'Show status',
      '',
    ]);
  });

  test('decode removes duplicate and invalid commands', () {
    final commands = HermesCommand.decode(
      '[{"name":"STATUS"},{"name":"status"},{"name":"bad command"},{"name":"new"}]',
    );

    expect(commands.map((command) => command.name).toList(), ['status', 'new']);
  });

  test('an explicitly empty configuration stays empty', () {
    expect(HermesCommand.decode('[]'), isEmpty);
  });

  test('a malformed configuration falls back to editable defaults', () {
    final commands = HermesCommand.decode('not json');

    commands.add(const HermesCommand(name: 'custom'));

    expect(commands.map((command) => command.name), [
      ...HermesCommand.defaults.map((command) => command.name),
      'custom',
    ]);
  });
}
