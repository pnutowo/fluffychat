// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/builder.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.directory, {this.failTemporaryPath = true});

  final String directory;
  final bool failTemporaryPath;

  @override
  Future<String?> getApplicationSupportPath() async => directory;

  @override
  Future<String?> getLibraryPath() async => directory;

  @override
  Future<String?> getTemporaryPath() async {
    if (failTemporaryPath) {
      throw const FileSystemException('Temporary directory unavailable');
    }
    return directory;
  }

  @override
  Future<String?> getApplicationCachePath() => getTemporaryPath();
}

class _FakeNotifications extends FlutterLocalNotificationsPlatform {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'temporary storage failure does not delete the session database',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'fluffychat-db-test-',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() async {
        PathProviderPlatform.instance = previousPathProvider;
        await directory.delete(recursive: true);
      });

      FlutterLocalNotificationsPlatform.instance = _FakeNotifications();
      FlutterSecureStorage.setMockInitialValues({
        'database_password': 'test-key',
      });
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);

      final file = File(path.join(directory.path, 'test-client.sqlite'));
      const original = 'existing session data';
      await file.writeAsString(original);

      await expectLater(
        flutterMatrixSdkDatabaseBuilder('test-client'),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.message,
            'message',
            'Temporary directory unavailable',
          ),
        ),
      );
      expect(await file.readAsString(), original);
    },
  );

  test('database open failure keeps the original file for recovery', () async {
    final directory = await Directory.systemTemp.createTemp(
      'fluffychat-db-test-',
    );
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPathProvider(
      directory.path,
      failTemporaryPath: false,
    );
    addTearDown(() async {
      PathProviderPlatform.instance = previousPathProvider;
      await directory.delete(recursive: true);
    });

    FlutterLocalNotificationsPlatform.instance = _FakeNotifications();
    FlutterSecureStorage.setMockInitialValues({
      'database_password': 'test-key',
    });
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);

    final file = File(path.join(directory.path, 'corrupt-client.sqlite'));
    const original = 'existing session data that is not an SQLite database';
    await file.writeAsString(original);

    await expectLater(
      flutterMatrixSdkDatabaseBuilder('corrupt-client'),
      throwsA(isA<Exception>()),
    );
    expect(await file.readAsString(), original);
  });

  test(
    'missing key does not replace a key needed by another account',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'fluffychat-db-test-',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() async {
        PathProviderPlatform.instance = previousPathProvider;
        await directory.delete(recursive: true);
      });

      FlutterLocalNotificationsPlatform.instance = _FakeNotifications();
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({
        ClientManager.clientNamespace: ['existing-client'],
      });
      await AppSettings.init(loadWebConfigFile: false);
      final file = File(path.join(directory.path, 'existing-client.sqlite'));
      const original = 'existing encrypted session data';
      await file.writeAsString(original);

      await expectLater(
        flutterMatrixSdkDatabaseBuilder('new-client'),
        throwsStateError,
      );
      expect(await file.readAsString(), original);
      expect(
        await const FlutterSecureStorage().read(key: 'database_password'),
        isNull,
      );
    },
  );

  test('a corrupt account does not prevent another database opening', () async {
    final directory = await Directory.systemTemp.createTemp(
      'fluffychat-db-test-',
    );
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPathProvider(
      directory.path,
      failTemporaryPath: false,
    );
    addTearDown(() async {
      PathProviderPlatform.instance = previousPathProvider;
      await directory.delete(recursive: true);
    });
    FlutterLocalNotificationsPlatform.instance = _FakeNotifications();
    FlutterSecureStorage.setMockInitialValues({
      'database_password': 'test-key',
    });
    SharedPreferences.setMockInitialValues({
      ClientManager.clientNamespace: ['bad-client', 'good-client'],
    });
    final store = await AppSettings.init(loadWebConfigFile: false);
    await store.setStringList(ClientManager.clientNamespace, [
      'bad-client',
      'good-client',
    ]);
    final badFile = File(path.join(directory.path, 'bad-client.sqlite'));
    const original = 'corrupt but preserved session data';
    await badFile.writeAsString(original);

    final result = await ClientManager.getClients(
      store: store,
      initialize: false,
    );
    addTearDown(() async {
      for (final client in result.clients) {
        await client.dispose();
        client.httpClient.close();
      }
    });

    expect(result.clients.map((client) => client.clientName), ['good-client']);
    expect(result.unavailableClientNames, ['bad-client']);
    expect(store.getStringList(ClientManager.clientNamespace), [
      'bad-client',
      'good-client',
    ]);
    expect(await badFile.readAsString(), original);
  });
}
