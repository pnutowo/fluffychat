// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:ui';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:matrix/matrix.dart';

class SessionBackup {
  final String? olmAccount;
  final String accessToken;
  final UserId userId;
  final String homeserver;
  final DeviceId? deviceId;
  final String? deviceName;
  final String? refreshToken;
  final int? tokenExpiresAt;
  final String? oidcClientId;

  const SessionBackup({
    required this.olmAccount,
    required this.accessToken,
    required this.userId,
    required this.homeserver,
    required this.deviceId,
    this.deviceName,
    this.refreshToken,
    this.tokenExpiresAt,
    this.oidcClientId,
  });

  factory SessionBackup.fromJsonString(String json) =>
      SessionBackup.fromJson(jsonDecode(json));

  factory SessionBackup.fromJson(Map<String, dynamic> json) => SessionBackup(
    olmAccount: json['olm_account'],
    accessToken: json['access_token'],
    userId: json['user_id'],
    homeserver: json['homeserver'],
    deviceId: json['device_id'],
    deviceName: json['device_name'],
    refreshToken: json['refresh_token'],
    tokenExpiresAt: json['token_expires_at'],
    oidcClientId: json['oidc_client_id'],
  );

  Map<String, dynamic> toJson() => {
    'olm_account': olmAccount,
    'access_token': accessToken,
    'user_id': userId,
    'homeserver': homeserver,
    'device_id': deviceId,
    if (deviceName != null) 'device_name': deviceName,
    if (refreshToken != null) 'refresh_token': refreshToken,
    if (tokenExpiresAt != null) 'token_expires_at': tokenExpiresAt,
    if (oidcClientId != null) 'oidc_client_id': oidcClientId,
  };

  @override
  String toString() => jsonEncode(toJson());
}

extension InitWithRestoreExtension on Client {
  static Future<void> deleteSessionBackup(String clientName) async {
    final storage =
        PlatformInfos.isMobile ||
            (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage)
        ? secureStorage
        : null;
    await storage?.delete(
      key: '${AppSettings.applicationName.value}_session_backup_$clientName',
    );
    await (await AppSettings.init()).remove(
      SessionRecoveryRequired.storageKey(clientName),
    );
    await (await AppSettings.init()).remove(
      SessionRecoveryRequired.reasonKey(clientName),
    );
  }

  Future<void> initWithRestore({
    Uri? preferredHomeserver,
    void Function()? onMigration,
    bool retryRecovery = false,
  }) async {
    final client = this;
    final store = await AppSettings.init();
    final recoveryKey = SessionRecoveryRequired.storageKey(clientName);
    if (!retryRecovery && store.getBool(recoveryKey) == true) {
      if (client is SessionPreservingClient) client.startupFailed = true;
      throw SessionRecoveryRequired(
        store.getString(SessionRecoveryRequired.reasonKey(clientName)) ??
            'unknown',
      );
    }
    try {
      if (client is SessionPreservingClient) {
        await client.preserveSessionDuringStartup(
          () => _initWithRestore(
            preferredHomeserver: preferredHomeserver,
            onMigration: onMigration,
          ),
        );
      } else {
        await _initWithRestore(
          preferredHomeserver: preferredHomeserver,
          onMigration: onMigration,
        );
      }
      if (isLogged()) {
        await store.remove(recoveryKey);
        await store.remove(SessionRecoveryRequired.reasonKey(clientName));
      }
    } on SessionRecoveryRequired catch (error) {
      if (client is SessionPreservingClient) client.startupFailed = true;
      Logs().w('[$clientName] Recovery unavailable: ${error.reason}');
      await store.setString(
        SessionRecoveryRequired.reasonKey(clientName),
        error.reason,
      );
      await store.setBool(recoveryKey, true);
      rethrow;
    }
  }

  Future<void> _initWithRestore({
    Uri? preferredHomeserver,
    void Function()? onMigration,
  }) async {
    final storageKey =
        '${AppSettings.applicationName.value}_session_backup_$clientName';
    final storage =
        PlatformInfos.isMobile ||
            (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage)
        ? secureStorage
        : null;

    final storedAccount = await database.getClient(clientName);
    final hasStoredSession = storedAccount?.tryGet<String>('token') != null;
    try {
      if (hasStoredSession) {
        await _restoreStoredEncryptionAccount();
      } else if (await storage?.read(key: storageKey) != null) {
        throw const StoredSessionMissing();
      }
      await init(
        newHomeserver: preferredHomeserver,
        onInitStateChanged: (state) {
          if (this case final SessionPreservingClient client) {
            client.onStartupInitState(state);
          }
          if (state == InitState.migratingDatabase) onMigration?.call();
        },
        waitForFirstSync: false,
        waitUntilLoadCompletedLoaded: false,
      );
      if (isLogged()) {
        final accessToken = this.accessToken;
        final homeserver = this.homeserver?.toString();
        final deviceId = deviceID;
        final userId = userID;
        final hasBackup =
            accessToken != null &&
            homeserver != null &&
            deviceId != null &&
            userId != null;
        assert(hasBackup);
        if (hasBackup) await _storeSessionBackupSafely();
      }
    } catch (e, s) {
      if (e is SessionRecoveryRequired) rethrow;
      if (e is StoredSessionMissing) {
        Logs().i('[$clientName] Stored session missing; trying secure backup');
      } else {
        Logs().w('[$clientName] Client startup failed', e, s);
      }
      final l10n = await lookupL10n(PlatformDispatcher.instance.locale);
      if (hasStoredSession && this is SessionPreservingClient) {
        // Do not replace a preserved database with an older backup after a
        // transient failure or after a refresh token has already rotated.
        ClientManager.sendInitNotification(l10n.initAppError, e.toString());
        rethrow;
      }
      final sessionBackupString = await storage?.read(key: storageKey);
      if (sessionBackupString == null) {
        ClientManager.sendInitNotification(
          l10n.initAppError,
          l10n.sessionLostBody(AppConfig.newIssueUrl.toString(), e.toString()),
        );
        rethrow;
      }

      try {
        final sessionBackup = SessionBackup.fromJsonString(sessionBackupString);
        if (sessionBackup.olmAccount?.isNotEmpty != true) {
          throw const SessionRecoveryRequired('backup_missing_keys');
        }
        await init(
          newToken: sessionBackup.accessToken,
          newRefreshToken: sessionBackup.refreshToken,
          newTokenExpiresAt: sessionBackup.tokenExpiresAt == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  sessionBackup.tokenExpiresAt!,
                ),
          newOidcClientId: sessionBackup.oidcClientId,
          newOlmAccount: sessionBackup.olmAccount,
          newDeviceID: sessionBackup.deviceId,
          newDeviceName: sessionBackup.deviceName,
          newHomeserver:
              preferredHomeserver ?? Uri.tryParse(sessionBackup.homeserver),
          newUserID: sessionBackup.userId,
          waitForFirstSync: false,
          waitUntilLoadCompletedLoaded: false,
          onInitStateChanged: (state) {
            if (this case final SessionPreservingClient client) {
              client.onStartupInitState(state);
            }
            if (state == InitState.migratingDatabase) onMigration?.call();
          },
        );
        if (isLogged()) await _storeSessionBackupSafely();
        if (e is! StoredSessionMissing) {
          ClientManager.sendInitNotification(
            l10n.initAppError,
            l10n.restoreSessionBody(
              AppConfig.newIssueUrl.toString(),
              e.toString(),
            ),
          );
        }
      } catch (e, s) {
        if (e is SessionRecoveryRequired) rethrow;
        Logs().w('[$clientName] Restore client failed', e, s);
        ClientManager.sendInitNotification(
          l10n.initAppError,
          l10n.sessionLostBody(AppConfig.newIssueUrl.toString(), e.toString()),
        );
        rethrow;
      }
    }
  }

  Future<void> _restoreStoredEncryptionAccount() async {
    final account = await database.getClient(clientName);
    if (account == null ||
        account.tryGet<String>('olm_account')?.isNotEmpty == true) {
      return;
    }
    final storage =
        PlatformInfos.isMobile ||
            (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage)
        ? secureStorage
        : null;
    final raw = await storage?.read(
      key: '${AppSettings.applicationName.value}_session_backup_$clientName',
    );
    if (raw == null) {
      throw const SessionRecoveryRequired('backup_missing');
    }
    final backup = SessionBackup.fromJsonString(raw);
    if (backup.userId != account['user_id'] ||
        backup.deviceId == null ||
        backup.deviceId != account['device_id']) {
      throw const SessionRecoveryRequired('backup_identity_mismatch');
    }
    final olmAccount = backup.olmAccount;
    if (olmAccount == null || olmAccount.isEmpty) {
      throw const SessionRecoveryRequired('backup_missing_keys');
    }
    // Restore only the pickle, never roll tokens or sync position back.
    await database.updateClientKeys(olmAccount);
  }

  Future<void> _storeSessionBackupSafely() async {
    try {
      await storeSessionBackup();
    } on Object catch (e, s) {
      Logs().w('Unable to store Matrix session backup', e, s);
    }
  }

  Future<void> storeSessionBackup() async {
    final accessToken = this.accessToken;
    final homeserver = this.homeserver?.toString();
    final deviceId = deviceID;
    final userId = userID;
    if (accessToken == null ||
        homeserver == null ||
        deviceId == null ||
        userId == null) {
      return;
    }

    final storage =
        PlatformInfos.isMobile ||
            (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage)
        ? secureStorage
        : null;
    if (storage == null) return;
    final account = await database.getClient(clientName);
    // Never replace a complete backup with an uninitialized/disposed client.
    // Database fallback is valid only for this same Matrix device.
    final storedOlmAccount =
        account?['user_id'] == userId && account?['device_id'] == deviceId
        ? account?.tryGet<String>('olm_account')
        : null;
    final olmAccount = encryption?.pickledOlmAccount ?? storedOlmAccount;
    if (olmAccount == null || olmAccount.isEmpty) {
      Logs().w(
        '[$clientName] Backup skipped: encryption account unavailable; existing backup retained',
      );
      return;
    }
    if (this.accessToken != accessToken ||
        userID != userId ||
        deviceID != deviceId ||
        !isLogged()) {
      return;
    }
    await storage.write(
      key: '${AppSettings.applicationName.value}_session_backup_$clientName',
      value: SessionBackup(
        olmAccount: olmAccount,
        accessToken: accessToken,
        deviceId: deviceId,
        homeserver: homeserver,
        deviceName: deviceName,
        userId: userId,
        refreshToken: account?.tryGet<String>('refresh_token'),
        tokenExpiresAt: accessTokenExpiresAt?.millisecondsSinceEpoch,
        oidcClientId: account?.tryGet<String>('oidc_client_id'),
      ).toString(),
    );
    Logs().i('[$clientName] Session backup stored with encryption account');
  }
}
