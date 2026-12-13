// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
// Copyright (C) 2020, 2021 Famedly GmbH
// Copyright (C) 2021 Fluffychat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

//<GOOGLE_SERVICES>import 'package:fcm_shared_isolate/fcm_shared_isolate.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/main.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:unifiedpush/unifiedpush.dart';
import 'package:unifiedpush_ui/unifiedpush_ui.dart';

class BackgroundPush {
  static BackgroundPush? _instance;
  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  List<Client> _clients;

  List<Client> get clients => matrix?.widget.clients ?? _clients;

  MatrixState? matrix;
  String? _fcmToken;

  String? get fcmToken => _fcmToken;
  void Function(String errorMsg, {Uri? link})? onFcmError;
  L10n? l10n;

  Future<void> loadLocale() async {
    final context = matrix?.context;
    // inspired by _lookupL10n in .dart_tool/flutter_gen/gen_l10n/l10n.dart
    l10n ??=
        (context != null && context.mounted ? L10n.of(context) : null) ??
        (await L10n.delegate.load(PlatformDispatcher.instance.locale));
  }

  final pendingTests = <String, Completer<void>>{};
  final _endpointUpdatedController = StreamController<String>.broadcast();
  Stream<String> get onUnifiedPushEndpointUpdated =>
      _endpointUpdatedController.stream;

  static const String defaultUnifiedPushGatewayUrl =
      'https://matrix.gateway.unifiedpush.org/_matrix/push/v1/notify';
  static const String unifiedPushTestPrefix = 'fluffychat_up_test:';
  static const int _diagnosticNotificationId = 999001;

  bool firebaseEnabled = false;

  //<GOOGLE_SERVICES>final firebase = FcmSharedIsolate();

  DateTime? lastReceivedPush;

  bool upAction = false;

  Future<void> _init() async {
    //<GOOGLE_SERVICES>firebaseEnabled = true;
    try {
      mainIsolateReceivePort?.listen((message) async {
        try {
          await notificationTap(
            NotificationResponseJson.fromJsonString(message),
            clients: clients,
            router: FluffyChatApp.router,
            l10n: l10n,
          );
        } catch (e, s) {
          Logs().wtf('Main Notification Tap crashed', e, s);
        }
      });
      if (PlatformInfos.isAndroid) {
        final port = ReceivePort();
        IsolateNameServer.removePortNameMapping('background_tab_port');
        IsolateNameServer.registerPortWithName(
          port.sendPort,
          'background_tab_port',
        );
        port.listen((message) async {
          try {
            await notificationTap(
              NotificationResponseJson.fromJsonString(message),
              clients: clients,
              router: FluffyChatApp.router,
              l10n: l10n,
            );
          } catch (e, s) {
            Logs().wtf('Main Notification Tap crashed', e, s);
          }
        });
      }
      await _flutterLocalNotificationsPlugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('notifications_icon'),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (response) => notificationTap(
          response,
          clients: clients,
          router: FluffyChatApp.router,
          l10n: l10n,
        ),
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      Logs().v('Flutter Local Notifications initialized');
      //<GOOGLE_SERVICES>firebase.setListeners(
      //<GOOGLE_SERVICES>  onMessage: (message) => pushHelper(
      //<GOOGLE_SERVICES>    PushNotification.fromJson(
      //<GOOGLE_SERVICES>       message.tryGetMap<String, Object>('data') ?? message,
      //<GOOGLE_SERVICES>    ),
      //<GOOGLE_SERVICES>    clients: clients,
      //<GOOGLE_SERVICES>    l10n: l10n,
      //<GOOGLE_SERVICES>    activeRoomId: matrix?.activeRoomId,
      //<GOOGLE_SERVICES>    flutterLocalNotificationsPlugin: _flutterLocalNotificationsPlugin,
      //<GOOGLE_SERVICES>  ),
      //<GOOGLE_SERVICES>);
      if (Platform.isAndroid) {
        await UnifiedPush.initialize(
          onNewEndpoint: _newUpEndpoint,
          onRegistrationFailed: (_, i) => _upUnregistered(i),
          onUnregistered: _upUnregistered,
          onMessage: _onUpMessage,
        );
      }
    } catch (e, s) {
      Logs().e('Unable to initialize Flutter local notifications', e, s);
    }
  }

  BackgroundPush._(this._clients) {
    _init();
  }

  factory BackgroundPush.clientOnly(List<Client> clients) {
    return _instance ??= BackgroundPush._(clients);
  }

  factory BackgroundPush(
    MatrixState matrix, {
    void Function(String errorMsg, {Uri? link})? onFcmError,
  }) {
    final instance = BackgroundPush.clientOnly(matrix.widget.clients);
    instance.matrix = matrix;
    // ignore: prefer_initializing_formals
    instance.onFcmError = onFcmError;
    return instance;
  }

  /// Makes sure that there is exactly ONE pusher with these settings for this
  /// client and deletes all other pushers if not.
  Future<void> setupPusher({
    required Client client,
    String? gatewayUrl,
    String? token,
  }) async {
    if (PlatformInfos.isIOS) {
      //<GOOGLE_SERVICES>await firebase.requestPermission();
    }
    if (PlatformInfos.isAndroid && !isIntegrationTest) {
      _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
    final appDisplayName = PlatformInfos.appDisplayName;

    final pushers =
        await (client.getPushers().catchError((e) {
          Logs().w('[Push] Unable to request pushers', e);
          return <Pusher>[];
        })) ??
        [];

    // we need the deviceAppId to remove potential legacy pusher
    final thisAppId = expectedDeviceAppId(client.deviceID);
    if (gatewayUrl == null || token == null) {
      Logs().w('[Push] Missing required push credentials');
      return;
    }

    if (pushers.any(
      (currentPusher) =>
          currentPusher.pushkey == token &&
          currentPusher.data.additionalProperties['client_name'] ==
              client.clientName &&
          currentPusher.kind == 'http' &&
          currentPusher.appId == thisAppId &&
          currentPusher.appDisplayName == appDisplayName &&
          currentPusher.deviceDisplayName == client.deviceName &&
          currentPusher.lang == 'en' &&
          currentPusher.data.url.toString() == gatewayUrl &&
          currentPusher.data.format ==
              AppSettings.pushNotificationsPusherFormat.value &&
          currentPusher.data.additionalProperties['data_message'] ==
              pusherDataMessageFormat,
    )) {
      Logs().i('[Push] Pusher already set for ${client.deviceID}');
      return;
    }

    if (!client.isLogged()) return;

    final legacyPushers = pushers.where(
      (pusher) =>
          pusher.appId == thisAppId || // To migrate older app-id format:
          ((pusher.appId == 'chat.fluffy.fluffychat.data_message' ||
                  pusher.appId == 'chat.fluffy.fluffychat') &&
              pusher.pushkey == token),
    );
    for (final pusher in legacyPushers) {
      try {
        await client.deletePusher(pusher);
        Logs().i('[Push] Removed legacy pusher for ${client.deviceID}');
      } catch (err) {
        Logs().w(
          '[Push] Failed to remove old pusher for ${client.deviceID}',
          err,
        );
      }
    }

    Logs().i('Need to set new pusher for ${client.clientName}');
    try {
      await client.postPusher(
        Pusher(
          pushkey: token,
          appId: thisAppId,
          appDisplayName: appDisplayName,
          deviceDisplayName: PlatformInfos.deviceDisplayName,
          lang: 'en',
          data: PusherData(
            url: Uri.parse(gatewayUrl),
            format: AppSettings.pushNotificationsPusherFormat.value,
            additionalProperties: {
              'client_name': client.clientName,
              'data_message': pusherDataMessageFormat,
            },
          ),
          kind: 'http',
        ),
        append: true,
      );
    } catch (e, s) {
      Logs().e('[Push] Unable to set pushers', e, s);
    }
  }

  final pusherDataMessageFormat = Platform.isAndroid;

  static bool _wentToRoomOnStartup = false;

  Future<void> setupPush(BuildContext context) async {
    if (PlatformInfos.isAndroid &&
        (await UnifiedPush.getDistributors()).isNotEmpty &&
        context.mounted) {
      await UnifiedPushUi(
        context: context,
        instances: ['default'],
        unifiedPushFunctions: UPFunctions(),
        showNoDistribDialog: false,
        onNoDistribDialogDismissed: () {}, // TODO: Implement me
      ).registerAppWithDialog();
    } else {
      for (final client in clients) {
        Logs().d('SetupPush for Client ${client.clientName}');
        if (client.onLoginStateChanged.value != LoginState.loggedIn ||
            !PlatformInfos.isMobile ||
            matrix == null) {
          return;
        }
        // Do not setup unifiedpush if this has been initialized by
        // an unifiedpush action
        if (upAction) {
          return;
        }
        await setupFirebase(client);
      }
    }
    openRoomFromNotification();
  }

  void openRoomFromNotification({bool newActivity = false}) {
    if (newActivity) _wentToRoomOnStartup = false;
    // ignore: unawaited_futures
    _flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails().then((
      details,
    ) {
      if (details == null ||
          !details.didNotificationLaunchApp ||
          _wentToRoomOnStartup) {
        return;
      }
      _wentToRoomOnStartup = true;
      final response = details.notificationResponse;
      if (response != null) {
        notificationTap(
          response,
          clients: clients,
          router: FluffyChatApp.router,
          l10n: l10n,
        );
      }
    });
  }

  Future<void> _noFcmWarning() async {
    if (matrix == null) {
      return;
    }
    if (AppSettings.showNoGoogle.value) {
      return;
    }
    await loadLocale();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (PlatformInfos.isAndroid) {
        onFcmError?.call(
          l10n!.noGoogleServicesWarning,
          link: Uri.parse(AppConfig.enablePushTutorial),
        );
        return;
      }
      onFcmError?.call(l10n!.oopsPushError);
    });
  }

  Future<void> setupFirebase(Client client) async {
    Logs().v('Setup firebase');
    if (!firebaseEnabled) {
      await _noFcmWarning();
      return;
    }
    if (_fcmToken?.isEmpty ?? true) {
      if (PlatformInfos.isIOS) {
        //<GOOGLE_SERVICES>await firebase.requestPermission();
      }
      const max = 5;
      for (var i = 0; i < max; i++) {
        try {
          await Future.delayed(const Duration(seconds: 1));
          //<GOOGLE_SERVICES>_fcmToken = await firebase.getToken();
          if (_fcmToken != null) break;
        } catch (e, s) {
          Logs().w(
            '[Push] cannot get token - try ($i/$max)',
            e,
            e is String ? null : s,
          );
        }
      }
      if (_fcmToken == null) {
        await _noFcmWarning();
        return;
      }
    }
    await setupPusher(
      client: client,
      gatewayUrl: AppSettings.pushNotificationsGatewayUrl.value,
      token: _fcmToken,
    );
  }

  Future<void> _newUpEndpoint(PushEndpoint newPushEndpoint, String i) async {
    final newEndpoint = newPushEndpoint.url;
    upAction = true;
    if (newEndpoint.isEmpty) {
      await _upUnregistered(i);
      return;
    }
    final probe = await probeMatrixGateway(newEndpoint);
    final endpoint = probe.gatewayUrl;
    if (!probe.isSelfHosted) {
      Logs().i(
        '[Push] No self-hosted unified push gateway present: $newEndpoint',
      );
    }
    Logs().i('[Push] UnifiedPush using endpoint $endpoint');

    for (final client in clients) {
      await setupPusher(
        client: client,
        gatewayUrl: endpoint,
        token: newEndpoint,
      );
    }
    await AppSettings.unifiedPushEndpoint.setItem(newEndpoint);
    await AppSettings.unifiedPushRegistered.setItem(true);
    _endpointUpdatedController.add(newEndpoint);
  }

  static String expectedDeviceAppId(String? deviceId) {
    var deviceAppId = '${AppConfig.pushNotificationsAppId}.$deviceId';
    if (deviceAppId.length > 64) {
      deviceAppId = deviceAppId.substring(0, 64);
    }
    return deviceAppId;
  }

  /// Extracts the diagnostic loopback nonce from a UnifiedPush message payload,
  /// returning `null` for ordinary Matrix push notifications.
  static String? extractUnifiedPushTestNonce(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    if (text.isEmpty) return null;
    if (text.startsWith(unifiedPushTestPrefix)) {
      final nonce = text.substring(unifiedPushTestPrefix.length).trim();
      return nonce.isEmpty ? null : nonce;
    }
    if (text.startsWith('{')) {
      try {
        final decoded = json.decode(text);
        if (decoded is Map) {
          final raw = decoded['fluffychat_up_test'];
          if (raw is String && raw.trim().isNotEmpty) {
            return raw.trim();
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Resolves and probes the Matrix Push Gateway corresponding to a
  /// UnifiedPush [endpointUrl] (self-hosted `/_matrix/push/v1/notify` first,
  /// falling back to the public UnifiedPush Matrix gateway).
  static Future<UnifiedPushGatewayProbeResult> probeMatrixGateway(
    String endpointUrl, {
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      String? selfHostedCandidate;
      try {
        final parsed = Uri.parse(endpointUrl);
        if (parsed.hasScheme && parsed.host.isNotEmpty) {
          selfHostedCandidate = parsed
              .replace(path: '/_matrix/push/v1/notify', query: '')
              .toString()
              .split('?')
              .first;
        }
      } catch (_) {}

      if (selfHostedCandidate != null) {
        final sw = Stopwatch()..start();
        try {
          final response = await client
              .get(Uri.parse(selfHostedCandidate))
              .timeout(timeout);
          sw.stop();
          if (response.statusCode >= 200 &&
              response.statusCode < 300 &&
              _isMatrixGatewayResponse(response.bodyBytes)) {
            return UnifiedPushGatewayProbeResult(
              gatewayUrl: selfHostedCandidate,
              isSelfHosted: true,
              reachable: true,
              statusCode: response.statusCode,
              latencyMs: sw.elapsedMilliseconds,
            );
          }
        } catch (_) {
          // Fall back to the public UnifiedPush Matrix gateway.
        }
      }

      final sw = Stopwatch()..start();
      try {
        final response = await client
            .get(Uri.parse(defaultUnifiedPushGatewayUrl))
            .timeout(timeout);
        sw.stop();
        final ok =
            response.statusCode >= 200 &&
            response.statusCode < 300 &&
            _isMatrixGatewayResponse(response.bodyBytes);
        return UnifiedPushGatewayProbeResult(
          gatewayUrl: defaultUnifiedPushGatewayUrl,
          isSelfHosted: false,
          reachable: ok,
          statusCode: response.statusCode,
          latencyMs: sw.elapsedMilliseconds,
          error: ok ? null : 'HTTP ${response.statusCode}',
        );
      } catch (e) {
        sw.stop();
        return UnifiedPushGatewayProbeResult(
          gatewayUrl: defaultUnifiedPushGatewayUrl,
          isSelfHosted: false,
          reachable: false,
          latencyMs: sw.elapsedMilliseconds,
          error: e.toString(),
        );
      }
    } finally {
      if (ownsClient) client.close();
    }
  }

  static bool _isMatrixGatewayResponse(Uint8List bodyBytes) {
    try {
      final decoded = json.decode(utf8.decode(bodyBytes));
      if (decoded is! Map) return false;
      return decoded['gateway'] == 'matrix' ||
          (decoded['unifiedpush'] is Map &&
              decoded['unifiedpush']['gateway'] == 'matrix');
    } catch (_) {
      return false;
    }
  }

  Future<bool?> areAndroidNotificationsEnabled() async {
    if (!PlatformInfos.isAndroid) return null;
    return _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.areNotificationsEnabled();
  }

  Future<bool?> requestAndroidNotificationsPermission() async {
    if (!PlatformInfos.isAndroid) return null;
    return _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  Future<void> showDiagnosticTestNotification({
    required String title,
    required String body,
    required String channelName,
  }) async {
    await _flutterLocalNotificationsPlugin.show(
      id: _diagnosticNotificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          AppConfig.pushNotificationsChannelId,
          channelName,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  /// Sends a real test push directly to [endpoint] and waits for the Android
  /// UnifiedPush distributor to deliver it back into [_onUpMessage].
  Future<UnifiedPushLoopbackResult> runUnifiedPushLoopbackTest({
    required String endpoint,
    Duration requestTimeout = const Duration(seconds: 10),
    Duration receiveTimeout = const Duration(seconds: 12),
    http.Client? httpClient,
    void Function(int httpStatusCode)? onServerAccepted,
  }) async {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return const UnifiedPushLoopbackResult(
        status: UnifiedPushLoopbackStatus.invalidEndpoint,
      );
    }

    final nonce =
        '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 30).toRadixString(36)}';
    final completer = Completer<void>();
    pendingTests[nonce] = completer;

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    final sw = Stopwatch()..start();
    var serverAccepted = false;
    int? acceptedStatusCode;
    try {
      final response = await client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/octet-stream',
              'TTL': '60',
            },
            body: utf8.encode('$unifiedPushTestPrefix$nonce'),
          )
          .timeout(requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        pendingTests.remove(nonce);
        sw.stop();
        return UnifiedPushLoopbackResult(
          status: UnifiedPushLoopbackStatus.httpError,
          httpStatusCode: response.statusCode,
          roundTripMs: sw.elapsedMilliseconds,
          error: 'HTTP ${response.statusCode}',
        );
      }

      serverAccepted = true;
      acceptedStatusCode = response.statusCode;
      onServerAccepted?.call(response.statusCode);
      await completer.future.timeout(receiveTimeout);
      sw.stop();
      return UnifiedPushLoopbackResult(
        status: UnifiedPushLoopbackStatus.delivered,
        httpStatusCode: response.statusCode,
        roundTripMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      pendingTests.remove(nonce);
      sw.stop();
      if (!serverAccepted) {
        return UnifiedPushLoopbackResult(
          status: UnifiedPushLoopbackStatus.networkError,
          roundTripMs: sw.elapsedMilliseconds,
          error: 'Request timed out',
        );
      }
      return UnifiedPushLoopbackResult(
        status: UnifiedPushLoopbackStatus.receiveTimeout,
        httpStatusCode: acceptedStatusCode,
        roundTripMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      pendingTests.remove(nonce);
      sw.stop();
      return UnifiedPushLoopbackResult(
        status: UnifiedPushLoopbackStatus.networkError,
        roundTripMs: sw.elapsedMilliseconds,
        error: e.toString(),
      );
    } finally {
      pendingTests.remove(nonce);
      if (ownsClient) client.close();
    }
  }

  /// Resolves a pending diagnostic loopback test if [bytes] carries a test
  /// nonce. Returns `true` when the payload was a diagnostic test message.
  bool handleTestUnifiedPushPayload(Uint8List bytes) {
    final nonce = extractUnifiedPushTestNonce(bytes);
    if (nonce == null) return false;
    final completer = pendingTests.remove(nonce);
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    return true;
  }

  Future<void> _upUnregistered(String i) async {
    upAction = true;
    Logs().i('[Push] Removing UnifiedPush endpoint...');
    await AppSettings.unifiedPushEndpoint.setItem(
      AppSettings.unifiedPushEndpoint.defaultValue,
    );
    await AppSettings.unifiedPushRegistered.setItem(false);
  }

  Future<void> _onUpMessage(PushMessage pushMessage, String i) async {
    final message = pushMessage.content;
    upAction = true;
    if (handleTestUnifiedPushPayload(message)) {
      Logs().i('[Push] Received UnifiedPush diagnostic loopback payload');
      return;
    }
    final Map<String, dynamic> data;
    try {
      final decoded = json.decode(utf8.decode(message));
      if (decoded is! Map || decoded['notification'] is! Map) {
        Logs().w('[Push] Ignoring non-Matrix UnifiedPush message');
        return;
      }
      data = Map<String, dynamic>.from(decoded['notification'] as Map);
    } catch (e, s) {
      Logs().w('[Push] Failed to decode UnifiedPush payload', e, s);
      return;
    }
    // UP may strip the devices list
    data['devices'] ??= [];
    await pushHelper(
      PushNotification.fromJson(data),
      clients: clients,
      l10n: l10n,
      activeRoomId: matrix?.activeRoomId,
      flutterLocalNotificationsPlugin: _flutterLocalNotificationsPlugin,
    );
  }
}

class UnifiedPushGatewayProbeResult {
  final String gatewayUrl;
  final bool isSelfHosted;
  final bool reachable;
  final int? statusCode;
  final int latencyMs;
  final String? error;

  const UnifiedPushGatewayProbeResult({
    required this.gatewayUrl,
    required this.isSelfHosted,
    required this.reachable,
    required this.latencyMs,
    this.statusCode,
    this.error,
  });
}

enum UnifiedPushLoopbackStatus {
  delivered,
  invalidEndpoint,
  httpError,
  networkError,
  receiveTimeout,
}

class UnifiedPushLoopbackResult {
  final UnifiedPushLoopbackStatus status;
  final int? httpStatusCode;
  final int? roundTripMs;
  final String? error;

  const UnifiedPushLoopbackResult({
    required this.status,
    this.httpStatusCode,
    this.roundTripMs,
    this.error,
  });
}

class UPFunctions extends UnifiedPushFunctions {
  final List<String> features = [
    /*list of features*/
  ];

  @override
  Future<String?> getDistributor() async {
    return await UnifiedPush.getDistributor();
  }

  @override
  Future<List<String>> getDistributors() async {
    return await UnifiedPush.getDistributors(features);
  }

  @override
  Future<void> registerApp(String instance) async {
    await UnifiedPush.register(instance: instance, features: features);
  }

  @override
  Future<void> saveDistributor(String distributor) async {
    await UnifiedPush.saveDistributor(distributor);
  }
}
