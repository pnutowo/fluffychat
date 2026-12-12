// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// These settings must be used on every Android access to the shared storage:
// the plugin can otherwise delete all entries after a key or migration error.
const _androidOptions = AndroidOptions(
  resetOnError: false,
  migrateOnAlgorithmChange: false,
);

const secureStorage = FlutterSecureStorage(aOptions: _androidOptions);

const sharedDatabaseSecureStorage = FlutterSecureStorage(
  aOptions: _androidOptions,
  iOptions: IOSOptions(
    groupId: 'group.im.fluffychat.app',
    accessibility: .first_unlock,
  ),
);
