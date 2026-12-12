// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/cipher.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/widgets/app_lock.dart';
import 'package:fluffychat/widgets/lock_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SecureStorage extends TestFlutterSecureStoragePlatform {
  _SecureStorage() : super({});

  final group = <String, String>{};
  final events = <String>[];
  bool failRead = false;
  bool returnNull = false;
  bool failGroupWrite = false;
  bool dropGroupWrite = false;
  int writeCount = 0;
  int deleteCount = 0;

  Map<String, String> values(Map<String, String> options) =>
      options.containsKey('groupId') ? group : data;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    events.add(options.containsKey('groupId') ? 'read-group' : 'read-legacy');
    if (failRead) throw PlatformException(code: 'unavailable');
    if (returnNull) return null;
    return values(options)[key];
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => values(options).containsKey(key);

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    writeCount++;
    final isGroup = options.containsKey('groupId');
    events.add(isGroup ? 'write-group' : 'write-legacy');
    if (isGroup && failGroupWrite) {
      throw PlatformException(code: 'write-failed');
    }
    if (!(isGroup && dropGroupWrite)) values(options)[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    deleteCount++;
    events.add(
      options.containsKey('groupId') ? 'delete-group' : 'delete-legacy',
    );
    values(options).remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _SecureStorage storage;
  late FlutterSecureStoragePlatform previousStorage;

  setUp(() {
    previousStorage = FlutterSecureStoragePlatform.instance;
    storage = _SecureStorage();
    FlutterSecureStoragePlatform.instance = storage;
  });

  tearDown(() {
    FlutterSecureStoragePlatform.instance = previousStorage;
    debugDefaultTargetPlatformOverride = null;
  });

  test('read failure preserves an existing key', () async {
    storage.data['database_password'] = 'existing-key';
    storage.failRead = true;

    await expectLater(
      getDatabaseCipher(canCreatePassword: () async => true),
      throwsA(isA<PlatformException>()),
    );
    expect(storage.data['database_password'], 'existing-key');
    expect(storage.deleteCount, 0);
    expect(storage.writeCount, 0);
  });

  test('Android storage does not reset or migrate data automatically', () {
    for (final storage in [secureStorage, sharedDatabaseSecureStorage]) {
      final options = storage.aOptions.toMap();
      expect(options['resetOnError'], 'false');
      expect(options['migrateOnAlgorithmChange'], 'false');
    }
  });

  test('a null read cannot overwrite a key that still exists', () async {
    storage.data['database_password'] = 'existing-key';
    storage.returnNull = true;

    await expectLater(
      getDatabaseCipher(canCreatePassword: () async => true),
      throwsStateError,
    );
    expect(storage.data['database_password'], 'existing-key');
    expect(storage.deleteCount, 0);
    expect(storage.writeCount, 0);
  });

  test('concurrent accounts receive the same newly created key', () async {
    final keys = await Future.wait([
      getDatabaseCipher(canCreatePassword: () async => true),
      getDatabaseCipher(canCreatePassword: () async => true),
    ]);

    expect(keys.first, keys.last);
    expect(storage.data['database_password'], keys.first);
    expect(storage.writeCount, 1);
  });

  test('iOS migration retains the old key when writing fails', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    storage.data['database_password'] = 'legacy-key';
    storage.failGroupWrite = true;

    await expectLater(
      getDatabaseCipher(canCreatePassword: () async => false, isIOS: true),
      throwsA(isA<PlatformException>()),
    );
    expect(storage.data['database_password'], 'legacy-key');
    expect(storage.deleteCount, 0);
  });

  test('iOS migration retains the old key when verification fails', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    storage.data['database_password'] = 'legacy-key';
    storage.dropGroupWrite = true;

    await expectLater(
      getDatabaseCipher(canCreatePassword: () async => false, isIOS: true),
      throwsStateError,
    );
    expect(storage.data['database_password'], 'legacy-key');
    expect(storage.deleteCount, 0);
  });

  test(
    'iOS migration verifies the new location before deleting the old',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      storage.data['database_password'] = 'legacy-key';

      expect(
        await getDatabaseCipher(
          canCreatePassword: () async => false,
          isIOS: true,
        ),
        'legacy-key',
      );
      expect(storage.group['database_password'], 'legacy-key');
      expect(storage.data['database_password'], isNull);
      expect(storage.events, [
        'read-group',
        'read-legacy',
        'write-group',
        'read-group',
        'delete-legacy',
      ]);
    },
  );

  testWidgets('an unreadable app lock keeps the session behind recovery', (
    tester,
  ) async {
    storage.data['chat.fluffy.app_lock'] = '1234';
    storage.failRead = true;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [
          ...L10n.localizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
          ...GlobalCupertinoLocalizations.delegates,
        ],
        supportedLocales: L10n.supportedLocales,
        home: const AppLockWidget(
          pincode: null,
          useBiometrics: false,
          isLoggedIn: true,
          storageUnavailable: true,
          child: Text('session content'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('session content'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('session content'), findsNothing);

    storage.failRead = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byType(LockScreen), findsOneWidget);
  });
}
