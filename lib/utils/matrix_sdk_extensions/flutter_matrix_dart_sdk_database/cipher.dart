// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:synchronized/synchronized.dart';

const _passwordStorageKey = 'database_password';

final _cipherLock = Lock();

Future<String> getDatabaseCipher({
  required Future<bool> Function() canCreatePassword,
  @visibleForTesting bool? isIOS,
}) => _cipherLock.synchronized(() async {
  const storage = sharedDatabaseSecureStorage;
  var password = await storage.read(key: _passwordStorageKey);
  if (password != null) return password;

  if (isIOS ?? PlatformInfos.isIOS) {
    const legacyStorage = secureStorage;
    final legacyPassword = await legacyStorage.read(key: _passwordStorageKey);
    if (legacyPassword != null) {
      Logs().i('Migrate database key location on iOS...');
      await storage.write(key: _passwordStorageKey, value: legacyPassword);
      if (await storage.read(key: _passwordStorageKey) != legacyPassword) {
        throw StateError('Unable to verify the migrated database key');
      }
      try {
        await legacyStorage.delete(key: _passwordStorageKey);
      } catch (error, stack) {
        Logs().w('Unable to remove the old database key', error, stack);
      }
      return legacyPassword;
    }
  }

  if (await storage.containsKey(key: _passwordStorageKey) ||
      !await canCreatePassword()) {
    throw StateError('Database encryption key is unavailable');
  }
  final rng = Random.secure();
  final list = Uint8List(32);
  list.setAll(0, Iterable.generate(list.length, (i) => rng.nextInt(256)));
  final newPassword = base64UrlEncode(list);
  await storage.write(key: _passwordStorageKey, value: newPassword);
  password = await storage.read(key: _passwordStorageKey);
  if (password != newPassword) {
    throw StateError('Unable to verify the new database key');
  }
  return newPassword;
});
