// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:fluffychat/utils/custom_image_resizer.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/utils/init_with_restore.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:matrix/encryption/utils/key_verification.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'matrix_sdk_extensions/flutter_matrix_dart_sdk_database/builder.dart';
import 'matrix_sdk_extensions/on_soft_logout.dart';

class ClientLoadResult {
  final List<Client> clients;
  final List<String> unavailableClientNames;

  ClientLoadResult(this.clients, this.unavailableClientNames);
}

abstract class ClientManager {
  static const String clientNamespace = 'im.fluffychat.store.clients';
  static bool _loggingConfigured = false;

  static void configureLogging() {
    if (_loggingConfigured) return;
    _loggingConfigured = true;
    final logs = Logs();
    final previous = logs.onLog;
    logs.level = Level.info;
    // SDK adds events before applying its console level. Drop verbose/debug
    // events before export callbacks too: these can contain decrypted secrets.
    logs.outputEvents.removeWhere(
      (event) => event.level.index > Level.info.index,
    );
    logs.onLog = (event) {
      if (event.level.index > Level.info.index) {
        // addLogEvent appends this event immediately before invoking onLog.
        logs.outputEvents.removeLast();
        return;
      }
      previous?.call(event);
    };
  }

  static Future<ClientLoadResult> getClients({
    bool initialize = true,
    required SharedPreferences store,
    @visibleForTesting
    Future<Client> Function(String, SharedPreferences)? clientFactory,
  }) async {
    final clientNames = <String>{};
    try {
      final clientNamesList = store.getStringList(clientNamespace) ?? [];
      clientNames.addAll(clientNamesList);
    } catch (e, s) {
      Logs().w('Client names in store are corrupted', e, s);
      await store.remove(clientNamespace);
    }
    if (clientNames.isEmpty) {
      clientNames.add(PlatformInfos.appDisplayName);
      await store.setStringList(clientNamespace, clientNames.toList());
    }
    final unavailableClientNames = <String>[];
    final results = await Future.wait(
      clientNames.map((name) async {
        if (store.getBool(SessionDatabaseUnavailable.storageKey(name)) ==
            true) {
          return (name: name, client: null as Client?);
        }
        try {
          final client = await (clientFactory ?? createClient)(name, store);
          return (name: name, client: client as Client?);
        } catch (error, stack) {
          Logs().w('[$name] Unable to open session database', error, stack);
          await store.setBool(
            SessionDatabaseUnavailable.storageKey(name),
            true,
          );
          return (name: name, client: null as Client?);
        }
      }),
    );
    final clients = <Client>[];
    for (final result in results) {
      final client = result.client;
      if (client == null) {
        unavailableClientNames.add(result.name);
      } else {
        clients.add(client);
      }
    }
    if (initialize) {
      await Future.wait(clients.map((client) => _initClient(client, store)));
    }
    if (initialize && clients.length > 1 && clients.any((c) => !c.isLogged())) {
      final loggedOutClients = clients
          .where(
            (c) =>
                !c.isLogged() &&
                !(c is SessionPreservingClient && c.startupFailed),
          )
          .toList();
      for (final client in loggedOutClients) {
        Logs().w(
          'Multi account is enabled but client ${client.userID} is not logged in. Removing...',
        );
        clientNames.remove(client.clientName);
        clients.remove(client);
      }
      await store.setStringList(clientNamespace, clientNames.toList());
    }
    return ClientLoadResult(clients, unavailableClientNames);
  }

  static Future<void> addClientNameToStore(
    String clientName,
    SharedPreferences store,
  ) async {
    final clientNamesList = store.getStringList(clientNamespace) ?? [];
    clientNamesList.add(clientName);
    await store.setStringList(clientNamespace, clientNamesList);
  }

  static Future<void> removeClientNameFromStore(
    String clientName,
    SharedPreferences store,
  ) async {
    final clientNamesList = store.getStringList(clientNamespace) ?? [];
    clientNamesList.remove(clientName);
    await store.setStringList(clientNamespace, clientNamesList);
    await store.remove(SessionDatabaseUnavailable.storageKey(clientName));
    await HomeserverEndpointPoolStore.remove(store, clientName);
  }

  static Future<Uri?> selectPreferredHomeserver(
    Client client,
    SharedPreferences store,
  ) async {
    if (store.getBool(SessionRecoveryRequired.storageKey(client.clientName)) ==
        true) {
      return null;
    }
    try {
      return await HomeserverEndpointPoolStore.selectForStartup(client, store);
    } on Object catch (e, s) {
      Logs().w('Unable to select a Matrix endpoint', e, s);
      return null;
    }
  }

  static Future<void> _initClient(
    Client client,
    SharedPreferences store,
  ) async {
    await client
        .initWithRestore(
          preferredHomeserver: await selectPreferredHomeserver(client, store),
          onMigration: () async {
            final l10n = await lookupL10n(PlatformDispatcher.instance.locale);
            sendInitNotification(
              l10n.databaseMigrationTitle,
              l10n.databaseMigrationBody,
            );
          },
        )
        .catchError((e, s) {
          if (e is SessionRecoveryRequired) {
            Logs().i(
              '[${client.clientName}] Session waiting for manual recovery',
            );
          } else {
            Logs().w(
              '[${client.clientName}] Unable to initialize client',
              e,
              s,
            );
          }
        });
  }

  static NativeImplementations get nativeImplementations => kIsWeb
      ? NativeImplementationsWebWorker(
          Uri.parse('native_executor.js'),
          timeout: const Duration(minutes: 1),
        )
      : NativeImplementationsIsolate(
          compute,
          vodozemacInit: () => vod.init(
            wasmPath:
                './assets/assets/vodozemac/${AppConfig.vodozemacVersion}/',
          ),
        );

  static Future<Client> createClient(
    String clientName,
    SharedPreferences store,
  ) async {
    final shareKeysWith = AppSettings.shareKeysWith.value;
    configureLogging();
    final enableSoftLogout = AppSettings.enableSoftLogout.value;
    // Pre-sync any per-endpoint TLS pin/trust rules before the HTTP client
    // performs startup probes or background push requests.
    HomeserverEndpointPoolStore.read(store, clientName);

    return SessionPreservingClient(
      clientName,
      httpClient: await CustomHttpClient.createHTTPClient(
        clientName: clientName,
      ),
      verificationMethods: {
        KeyVerificationMethod.numbers,
        if (kIsWeb || PlatformInfos.isMobile || PlatformInfos.isLinux)
          KeyVerificationMethod.emoji,
      },
      importantStateEvents: <String>{
        // To make room emotes work
        'im.ponies.room_emotes',
        // To display call state in chat list
        MatrixRtcCallMember.eventType,
      },
      customImageResizer: PlatformInfos.supportsCustomImageResizer
          ? customImageResizer
          : null,
      logLevel: Level.info,
      database: await flutterMatrixSdkDatabaseBuilder(clientName),
      supportedLoginTypes: {
        AuthenticationTypes.password,
        AuthenticationTypes.sso,
      },
      nativeImplementations: nativeImplementations,
      defaultNetworkRequestTimeout: const Duration(minutes: 30),
      enableDehydratedDevices: true,
      shareKeysWith:
          ShareKeysWith.values.singleWhereOrNull(
            (share) => share.name == shareKeysWith,
          ) ??
          ShareKeysWith.all,
      onSoftLogout: enableSoftLogout ? onSoftLogout : null,
      sendTimelineEventTimeout: Duration(
        seconds: AppSettings.sendTimelineEventTimeout.value,
      ),
    );
  }

  static WindowsInitializationSettings get windowsNotificationSettings =>
      WindowsInitializationSettings(
        appName: AppSettings.applicationName.value,
        appUserModelId: AppConfig.appId,
        guid: AppConfig.windowsNotificationGuid,
      );

  static Future<void> sendInitNotification(String title, String body) async {
    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

    await flutterLocalNotificationsPlugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('notifications_icon'),
        iOS: const DarwinInitializationSettings(),
        linux: LinuxInitializationSettings(
          defaultActionName: FluffyChatNotificationActions.open.name,
        ),
        windows: windowsNotificationSettings,
        macOS: const DarwinInitializationSettings(),
      ),
    );

    if (kIsWeb &&
        WebFlutterLocalNotificationsPlugin().permissionStatus != .granted) {
      return;
    }

    await flutterLocalNotificationsPlugin.show(
      id: 0,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'error_message',
          'Error Messages',
          importance: Importance.high,
          priority: Priority.max,
        ),
        iOS: DarwinNotificationDetails(sound: 'notification.caf'),
      ),
    );
  }
}
