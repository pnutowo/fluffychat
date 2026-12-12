// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

Future<String?> readWebCredential(String key) async => null;

Future<void> writeWebCredential(String key, String value) async {}

Future<void> deleteWebCredential(String key) async {}

void setWebCredentialSessions(
  Iterable<String> sessionMaterials, {
  bool purgeSessionEncryptedWhenEmpty = false,
}) {}
