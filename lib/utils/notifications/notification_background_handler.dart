// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/init_with_restore.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/persistent_error_log.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:go_router/go_router.dart';
import 'package:matrix/matrix.dart';

bool _vodInitialized = false;

extension NotificationResponseJson on NotificationResponse {
  String toJsonString() => jsonEncode({
    'type': notificationResponseType.name,
    'id': id,
    'actionId': actionId,
    'input': input,
    'payload': payload,
    'data': data,
  });

  static NotificationResponse fromJsonString(String jsonString) {
    final json = jsonDecode(jsonString) as Map<String, Object?>;
    return NotificationResponse(
      notificationResponseType: NotificationResponseType.values.singleWhere(
        (t) => t.name == json['type'],
      ),
      id: json['id'] as int?,
      actionId: json['actionId'] as String?,
      input: json['input'] as String?,
      payload: json['payload'] as String?,
      data: json['data'] as Map<String, dynamic>,
    );
  }
}

Future<void> waitForPushIsolateDone() async {
  if (IsolateNameServer.lookupPortByName(AppConfig.pushIsolatePortName) !=
      null) {
    Logs().i('Wait for Push Isolate to be done...');
    await Future.delayed(const Duration(milliseconds: 300));
  }
}

@pragma('vm:entry-point')
Future<void> notificationTapBackground(
  NotificationResponse notificationResponse,
) async {
  final sendPort = IsolateNameServer.lookupPortByName(
    AppConfig.mainIsolatePortName,
  );
  if (sendPort != null) {
    sendPort.send(notificationResponse.toJsonString());
    Logs().i('Notification tap sent to main isolate!');
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  PersistentErrorLog.install(background: true);
  try {
    await _handleNotificationTapBackground(notificationResponse);
  } catch (error, stackTrace) {
    Logs().e('Background notification action failed', error, stackTrace);
    rethrow;
  } finally {
    await PersistentErrorLog.flush();
  }
}

Future<void> _handleNotificationTapBackground(
  NotificationResponse notificationResponse,
) async {
  Logs().i(
    'Main isolate no up - Create temporary client for notification tap intend!',
  );

  final pushIsolateReceivePort = ReceivePort();
  IsolateNameServer.registerPortWithName(
    pushIsolateReceivePort.sendPort,
    AppConfig.pushIsolatePortName,
  );

  if (!_vodInitialized) {
    await vod.init();
    _vodInitialized = true;
  }
  final store = await AppSettings.init();

  final payload = FluffyChatPushPayload.fromString(
    notificationResponse.payload ?? '',
  );
  final clientName = payload.clientName;
  Client? client;
  try {
    client = clientName == null
        ? (await ClientManager.getClients(
            store: store,
            initialize: false,
          )).clients.firstOrNull
        : await ClientManager.createClient(clientName, store);
    if (client == null) {
      Logs().w('Notification action deferred: no available session');
      return;
    }
    await client.abortSync();
    await client.initWithRestore(
      preferredHomeserver: await ClientManager.selectPreferredHomeserver(
        client,
        store,
      ),
    );
    if (!client.isLogged()) return;
    await notificationTap(notificationResponse, clients: [client]);
  } catch (_) {
    if (client is! SessionPreservingClient || !client.startupFailed) rethrow;
    Logs().w('Notification action deferred: startup failed; session preserved');
  } finally {
    await client?.dispose(closeDatabase: false);
    client?.httpClient.close();
    pushIsolateReceivePort.sendPort.send('DONE');
    IsolateNameServer.removePortNameMapping(AppConfig.pushIsolatePortName);
    pushIsolateReceivePort.close();
  }
  return;
}

Future<void> notificationTap(
  NotificationResponse notificationResponse, {
  GoRouter? router,
  required List<Client> clients,
  L10n? l10n,
}) async {
  Logs().d(
    'Notification action handler started',
    notificationResponse.notificationResponseType.name,
  );
  final payload = FluffyChatPushPayload.fromString(
    notificationResponse.payload ?? '',
  );
  final client =
      clients.firstWhereOrNull(
        (client) => client.clientName == payload.clientName,
      ) ??
      clients.first;

  if (!client.isLogged()) return;

  updateSummaryNotification(
    flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
    clientName: client.clientName,
    l10n: await lookupL10n(PlatformDispatcher.instance.locale),
  );

  switch (notificationResponse.notificationResponseType) {
    case NotificationResponseType.selectedNotification:
      final roomId = payload.roomId;
      if (roomId == null) return;

      if (router == null) {
        Logs().v('Ignore select notification action in background mode');
        return;
      }
      Logs().v('Open room from notification tap', roomId);
      await client.roomsLoading;
      await client.accountDataLoading;
      if (client.getRoomById(RoomId(roomId)) == null) {
        await client
            .waitForRoomInSync(RoomId(roomId))
            .timeout(const Duration(seconds: 30));
      }
      router.go('/rooms/$roomId?client=${client.clientName}');
    case NotificationResponseType.selectedNotificationAction:
      final actionType = FluffyChatNotificationActions.values.singleWhereOrNull(
        (action) => action.name == notificationResponse.actionId,
      );
      if (actionType == null) {
        throw Exception('Selected notification with action but no action ID');
      }
      final roomId = payload.roomId;
      if (roomId == null) {
        throw Exception('Selected notification with action but no payload');
      }
      await client.roomsLoading;
      await client.accountDataLoading;
      await client.userDeviceKeysLoading;
      final room = client.getRoomById(RoomId(roomId));
      if (room == null) {
        throw Exception(
          'Selected notification with action but unknown room $roomId',
        );
      }
      switch (actionType) {
        case FluffyChatNotificationActions.markAsRead:
          await room.setReadMarker(
            EventId(payload.eventId ?? room.lastEvent!.eventId),
            mRead: payload.eventId ?? room.lastEvent!.eventId,
            public: AppSettings.sendPublicReadReceipts.value,
          );
        case FluffyChatNotificationActions.reply:
          final input = notificationResponse.input;
          if (input == null || input.isEmpty) {
            throw Exception(
              'Selected notification with reply action but without input',
            );
          }

          await room.sendTextEvent(
            input,
            parseCommands: false,
            displayPendingEvent: false,
          );
        case FluffyChatNotificationActions.mute:
          await room.setPushRuleState(PushRuleState.mentionsOnly);
        case FluffyChatNotificationActions.open:
          router?.go('/rooms/$roomId?client=${client.clientName}');
        case FluffyChatNotificationActions.enterCall:
          router?.go('/rooms/$roomId?client=${client.clientName}&action=call');
      }
    case NotificationResponseType.notificationDismissed:
      return;
  }
}

enum FluffyChatNotificationActions { markAsRead, reply, mute, open, enterCall }

/// iOS needs [foreground] because it suspends the app before the action ran.
DarwinNotificationCategory messageNotificationCategory(
  L10n l10n, {
  bool foreground = false,
}) {
  final options = {if (foreground) DarwinNotificationActionOption.foreground};
  return DarwinNotificationCategory(
    'message',
    options: {DarwinNotificationCategoryOption.hiddenPreviewShowTitle},
    actions: [
      DarwinNotificationAction.text(
        FluffyChatNotificationActions.reply.name,
        l10n.reply,
        buttonTitle: l10n.reply,
        placeholder: l10n.writeAMessage,
        options: options,
      ),
      DarwinNotificationAction.plain(
        FluffyChatNotificationActions.markAsRead.name,
        l10n.markAsRead,
        options: options,
      ),
      DarwinNotificationAction.plain(
        FluffyChatNotificationActions.mute.name,
        l10n.mute,
        options: options,
      ),
    ],
  );
}
