// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// Only missing encryption material is terminal for automatic startup recovery.
class SessionRecoveryRequired implements Exception {
  const SessionRecoveryRequired([this.reason = 'unknown']);

  final String reason;

  static String storageKey(String clientName) =>
      'session_recovery_required_$clientName';

  static String reasonKey(String clientName) =>
      'session_recovery_reason_$clientName';

  @override
  String toString() =>
      'Encryption account unavailable ($reason); session preserved for manual recovery';
}

class StoredSessionMissing implements Exception {
  const StoredSessionMissing();
}

class SessionDatabaseUnavailable {
  static String storageKey(String clientName) =>
      'session_database_unavailable_$clientName';
}

/// Keep persistent session data when startup fails before the first sync.
/// Explicit logout and normal SDK session invalidation still clear the client.
class SessionPreservingClient extends Client {
  SessionPreservingClient(
    super.clientName, {
    required super.database,
    super.httpClient,
    super.verificationMethods,
    super.importantStateEvents,
    super.customImageResizer,
    super.logLevel,
    super.supportedLoginTypes,
    super.nativeImplementations,
    super.defaultNetworkRequestTimeout,
    super.enableDehydratedDevices,
    super.shareKeysWith,
    super.onSoftLogout,
    super.sendTimelineEventTimeout,
  });

  bool _preserveStartupSession = false;
  bool _sdkInitializationFailed = false;
  bool startupFailed = false;

  void onStartupInitState(InitState state) {
    if (state == InitState.initializing) startupFailed = false;
    _sdkInitializationFailed = state == InitState.error;
  }

  @override
  bool isLogged() => !startupFailed && super.isLogged();

  @override
  set backgroundSync(bool enabled) {
    super.backgroundSync = enabled && !startupFailed;
  }

  @override
  Future<void> refreshAccessToken({
    Duration? customRefreshTokenLifetime,
  }) async {
    // SDK refresh persists encryption?.pickledOlmAccount. Calling it before
    // encryption is ready would overwrite the stored account with null.
    if (encryption?.pickledOlmAccount == null) {
      throw StateError(
        'Cannot refresh before encryption is initialized; session preserved',
      );
    }
    await super.refreshAccessToken(
      customRefreshTokenLifetime: customRefreshTokenLifetime,
    );
  }

  Future<void> preserveSessionDuringStartup(
    Future<void> Function() initialize,
  ) async {
    if (_preserveStartupSession) {
      throw StateError('Client startup is already in progress');
    }
    _preserveStartupSession = true;
    try {
      await initialize();
    } catch (_) {
      startupFailed = true;
      backgroundSync = false;
      await abortSync();
      rethrow;
    } finally {
      _preserveStartupSession = false;
      _sdkInitializationFailed = false;
    }
  }

  @override
  Future<void> clear({
    SessionClearReason reason = SessionClearReason.unspecified,
  }) async {
    if (_preserveStartupSession &&
        _sdkInitializationFailed &&
        reason == SessionClearReason.initFailed) {
      _sdkInitializationFailed = false;
      startupFailed = true;
      Logs().w('Startup failed; preserving stored Matrix session for recovery');
      return;
    }
    await super.clear(reason: reason);
  }
}
