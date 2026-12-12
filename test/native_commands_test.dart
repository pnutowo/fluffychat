// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/native_commands.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default native command configuration is empty', () {
    final configuration = NativeCommandConfiguration.decode(
      NativeCommandConfiguration.defaultEncoded,
    );

    expect(configuration.disabled, isEmpty);
    expect(configuration.hidden, isEmpty);
    expect(configuration.aliases, isEmpty);
  });

  test('send cannot be disabled or hidden', () {
    final configuration = NativeCommandConfiguration.decode(
      '{"disabled":["send","me"],"hidden":["send","me"],"aliases":{}}',
    );

    expect(configuration.disabled, {'me'});
    expect(configuration.hidden, {'me'});
    expect(configuration.isEnabled('send'), isTrue);
    expect(configuration.isVisible('send'), isTrue);
  });

  test('configuration names and aliases are normalized', () {
    final configuration = NativeCommandConfiguration.decode(
      '{"disabled":[" ME "],"hidden":["/HTML"],"aliases":{"/SHRUG":"/PLAIN","ME":"plain","bad alias":"me"}}',
    );

    expect(configuration.disabled, {'me'});
    expect(configuration.hidden, {'html'});
    expect(configuration.aliases, {'shrug': 'plain'});
  });

  test('canonical native commands take precedence over aliases', () {
    final configuration = NativeCommandConfiguration(aliases: {'shrug': 'me'});

    expect(configuration.resolveNativeCommand('me', ['me']), 'me');
    expect(configuration.resolveNativeCommand('shrug', ['me']), 'me');
    expect(configuration.resolveNativeCommand('missing', ['me']), isNull);
  });

  test('configuration encoding is stable and excludes send', () {
    final configuration = NativeCommandConfiguration(
      disabled: ['send', 'html'],
      hidden: ['me'],
      aliases: {'shrug': 'me'},
    );

    expect(
      configuration.encode(),
      '{"disabled":["html"],"hidden":["me"],"aliases":{"shrug":"me"}}',
    );
  });

  test('slash command names can be extracted and replaced', () {
    expect(extractSlashCommandName('/STATUS now'), 'status');
    expect(extractSlashCommandName('/shrug-test'), 'shrug-test');
    expect(extractSlashCommandName('hello /status'), isNull);
    expect(replaceSlashCommandName('/shrug hello', 'me'), '/me hello');
  });
}
