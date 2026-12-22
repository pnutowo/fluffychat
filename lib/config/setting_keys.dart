// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:async/async.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/native_commands.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:managed_configurations/managed_configurations.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSettings<T> {
  textMessageMaxLength<int>('textMessageMaxLength', 16384),

  /// Max lines for unselected HTML/text bubbles; 0 = unlimited (no fade).
  messagePreviewMaxLines<int>('chat.fluffy.message_preview_max_lines', 50),
  audioRecordingNumChannels<int>('audioRecordingNumChannels', 1),
  audioRecordingAutoGain<bool>('audioRecordingAutoGain', true),
  audioRecordingEchoCancel<bool>('audioRecordingEchoCancel', false),
  audioRecordingNoiseSuppress<bool>('audioRecordingNoiseSuppress', true),
  audioRecordingBitRate<int>('audioRecordingBitRate', 64000),
  audioRecordingSamplingRate<int>('audioRecordingSamplingRate', 48000),
  showNoGoogle<bool>('chat.fluffy.show_no_google', false),
  unifiedPushRegistered<bool>('chat.fluffy.unifiedpush.registered', false),
  unifiedPushEndpoint<String>('chat.fluffy.unifiedpush.endpoint', ''),
  pushNotificationsGatewayUrl<String>(
    'pushNotificationsGatewayUrl',
    'https://push.fluffychat.im/_matrix/push/v1/notify',
  ),
  pushNotificationsPusherFormat<String>(
    'pushNotificationsPusherFormat',
    'event_id_only',
  ),
  renderHtml<bool>('chat.fluffy.renderHtml', true),
  fontSizeFactor<double>('chat.fluffy.font_size_factor', 1.0),
  hideRedactedEvents<bool>('chat.fluffy.hideRedactedEvents', false),
  hideUnknownEvents<bool>('chat.fluffy.hideUnknownEvents', true),
  autoplayImages<bool>('chat.fluffy.autoplay_images', true),
  sendTypingNotifications<bool>('chat.fluffy.send_typing_notifications', true),
  sendPublicReadReceipts<bool>('chat.fluffy.send_public_read_receipts', true),
  swipeRightToLeftToReply<bool>('chat.fluffy.swipeRightToLeftToReply', true),
  predictiveBackAnimation<bool>('chat.fluffy.predictive_back_animation', true),

  /// Fork features that a user may want to switch off again. Every one of them
  /// is off-switchable so the affected screen falls back to what upstream
  /// FluffyChat renders.
  cpaQuotaDashboard<bool>('chat.fluffy.cpa_quota_dashboard', true),
  pendingSessionsRow<bool>('chat.fluffy.pending_sessions_row', true),
  errorLogTools<bool>('chat.fluffy.error_log_tools', true),
  chatPreviewCache<bool>('chat.fluffy.chat_preview_cache', true),
  secureStorageFallback<bool>('chat.fluffy.secure_storage_fallback', true),
  sendOnEnter<bool>('chat.fluffy.send_on_enter', false),
  displayNavigationRail<bool>('chat.fluffy.display_navigation_rail', false),
  shareKeysWith<String>('chat.fluffy.share_keys_with_2', 'all'),
  noEncryptionWarningShown<bool>(
    'chat.fluffy.no_encryption_warning_shown',
    false,
  ),
  displayChatDetailsColumn('chat.fluffy.display_chat_details_column', false),

  /// Message bubble / card style: `grok` (large cards) or `classic`
  /// (the original FluffyChat corners and compact padding).
  messageStyle<String>('chat.fluffy.message_style', 'grok'),
  // AppConfig-mirrored settings
  applicationName<String>('chat.fluffy.application_name', 'FluffyChat'),
  defaultHomeserver<String>('chat.fluffy.default_homeserver', 'matrix.org'),
  // colorSchemeSeed stored as ARGB int
  colorSchemeSeedInt<int>('chat.fluffy.color_scheme_seed', 0xFF5625BA),
  emojiSuggestionLocale<String>('emoji_suggestion_locale', ''),
  enableSoftLogout<bool>('chat.fluffy.enable_soft_logout', true),
  enableMatrixNativeOIDC<bool>('chat.fluffy.enable_matrix_native_oidc', true),
  presetHomeserver<String>('chat.fluffy.preset_homeserver', ''),
  welcomeText<String>('chat.fluffy.welcome_text', ''),
  website<String>('chat.fluffy.website_url', 'https://fluffychat.im'),
  logoUrl<String>(
    'chat.fluffy.logo_url',
    'https://fluffychat.im/assets/favicon.png',
  ),
  privacyPolicy<String>(
    'chat.fluffy.privacy_policy_url',
    'https://fluffychat.im/privacy',
  ),
  tos<String>('chat.fluffy.tos_url', 'https://fluffychat.im/tos'),
  sendTimelineEventTimeout<int>('chat.fluffy.send_timeline_event_timeout', 15),
  webNotificationSound<bool>('chat.fluffy.web_notification_sound', true),
  chatFilter<String>('chat.fluffy.chat_filter', 'allChats'),
  hideRoomsInSpaces<bool>('chat.fluffy.hideRoomsInSpaces', false),
  showThumbnailsInTimeline<bool>('chat.fluffy.showThumbnailsInTimeline', true),
  doubleTapToReact<bool>('chat.fluffy.double_tap_to_react', false),
  doubleTapReaction<String>('chat.fluffy.double_tap_reaction', '❤️'),
  benchmarksInLogs<bool>('chat.fluffy.benchmarks_in_logs', false),
  autoSendErrorReports<bool?>('chat.fluffy.auto_send_eror_reports', null),
  knownErrorHashes<List<String>>('chat.fluffy.known_crash_hashes', []),
  hermesCommands<String>(
    'chat.fluffy.hermes_commands',
    '[{"name":"status"},{"name":"new"},{"name":"reset"},{"name":"restart"},{"name":"model"},{"name":"stop"},{"name":"compress"},{"name":"retry"},{"name":"undo"},{"name":"skills"},{"name":"tasks"},{"name":"bg"},{"name":"steer"},{"name":"btw"},{"name":"usage"},{"name":"cron"},{"name":"yolo"},{"name":"context"},{"name":"help"}]',
  ),
  hermesCommandsMigrationVersion<int>(
    'chat.fluffy.hermes_commands_migration_version',
    0,
  ),
  hermesPassThroughUnknownCommands<bool>(
    'chat.fluffy.hermes_pass_through_unknown_commands',
    true,
  ),
  hermesQuickBarEnabled<bool>('chat.fluffy.hermes_quick_bar_enabled', true),
  hermesQuickActions<String>(
    'chat.fluffy.hermes_quick_actions',
    HermesQuickAction.defaultEncoded,
  ),
  hermesBotIds<String>('chat.fluffy.hermes_bot_ids', ''),
  hermesApiBaseUrl<String>('chat.fluffy.hermes_api_base_url', ''),
  hermesApiLocalUrl<String>('chat.fluffy.hermes_api_local_url', ''),
  hermesApiRemoteUrl<String>('chat.fluffy.hermes_api_remote_url', ''),
  hermesApiEndpointMode<String>('chat.fluffy.hermes_api_endpoint_mode', 'auto'),
  hermesGatewayProfiles<String>('chat.fluffy.hermes_gateway_profiles', '[]'),
  hermesRoomProfileBindings<String>(
    'chat.fluffy.hermes_room_profile_bindings',
    '{}',
  ),
  hermesRealtimeStatusEnabled<bool>(
    'chat.fluffy.hermes_realtime_status_enabled',
    true,
  ),
  hermesLiveThinkingIndicatorEnabled<bool>(
    'chat.fluffy.hermes_live_thinking_indicator_enabled',
    true,
  ),
  hermesModelSwitchConfirmEnabled<bool>(
    'chat.fluffy.hermes_model_switch_confirm_enabled',
    true,
  ),
  hermesGatewayModelCatalogEnabled<bool>(
    'chat.fluffy.hermes_gateway_model_catalog_enabled',
    true,
  ),
  hermesCpaModelCatalogEnabled<bool>(
    'chat.fluffy.hermes_cpa_model_catalog_enabled',
    true,
  ),
  hermesFavoriteModels<String>('chat.fluffy.hermes_favorite_models', '[]'),
  hermesRecentModels<String>('chat.fluffy.hermes_recent_models', '[]'),
  hermesDismissedRecentModels<String>(
    'chat.fluffy.hermes_dismissed_recent_models',
    '[]',
  ), // Legacy unscoped history; kept here for settings reset only.
  hermesRoomModelHistory<String>('chat.fluffy.hermes_room_model_history', '{}'),
  nativeCommandSettings<String>(
    'chat.fluffy.native_command_settings',
    '{"disabled":[],"hidden":[],"aliases":{}}',
  ),
  cpaDashboardUrl<String>('chat.fluffy.cpa_dashboard_url', ''),
  cpaManagementBaseUrl<String>(
    'chat.fluffy.cpa_management_base_url',
    'http://127.0.0.1:8317',
  ),
  voiceDictationBackend<String>('chat.fluffy.voice_dictation.backend', 'android'),
  voiceDictationAndroidService<String>(
    'chat.fluffy.voice_dictation.android_service',
    '',
  ),
  voiceDictationLanguage<String>('chat.fluffy.voice_dictation.language', ''),
  voiceDictationSttBaseUrl<String>(
    'chat.fluffy.voice_dictation.stt_base_url',
    '',
  ),
  voiceDictationSttModel<String>(
    'chat.fluffy.voice_dictation.stt_model',
    'whisper-1',
  ),
  checkForUpdates<bool>('chat.fluffy.check_for_updates', true),
  lastUpdateCheckDate<String>('chat.fluffy.last_update_check_date', ''),
  fallbackLiveKitInstance<String>('chat.fluffy.fallback_live_kit_instance', ''),
  roomCreationMaxInvite<int>('chat.fluffy.room_creation_max_invite', 10);

  final String key;
  final T _defaultValue;

  const AppSettings(this.key, this._defaultValue);

  static SharedPreferences get store => _store!;
  static SharedPreferences? _store;

  static Map<String, Object?>? _platformConfiguration;

  T get defaultValue {
    final platformConfig = _platformConfiguration?[name];
    if (platformConfig is T) return platformConfig;
    return _defaultValue;
  }

  static Future<void> reset({bool loadWebConfigFile = true}) async {
    for (final setting in AppSettings.values) {
      await AppSettings.store.remove(setting.key);
    }
    await init(loadWebConfigFile: loadWebConfigFile);
  }

  static Future<SharedPreferences> init({bool loadWebConfigFile = true}) async {
    if (AppSettings._store != null) return AppSettings.store;

    final store = AppSettings._store = await SharedPreferences.getInstance();

    // Migrate wrong datatype for fontSizeFactor
    final fontSizeFactorString = Result(
      () => store.getString(AppSettings.fontSizeFactor.key),
    ).asValue?.value;
    if (fontSizeFactorString != null) {
      Logs().i('Migrate wrong datatype for fontSizeFactor!');
      await store.remove(AppSettings.fontSizeFactor.key);
      final fontSizeFactor = double.tryParse(fontSizeFactorString);
      if (fontSizeFactor != null) {
        await store.setDouble(AppSettings.fontSizeFactor.key, fontSizeFactor);
      }
    }

    if (store.getBool(AppSettings.sendOnEnter.key) == null) {
      await store.setBool(AppSettings.sendOnEnter.key, !PlatformInfos.isMobile);
    }
    if (store.getBool(AppSettings.doubleTapToReact.key) == null) {
      await store.setBool(
        AppSettings.doubleTapToReact.key,
        PlatformInfos.isMobile,
      );
    }

    // Load configuration from config.json file or MDM:
    if (PlatformInfos.isMobile) {
      _platformConfiguration =
          await ManagedConfigurations().getManagedConfigurations;
    } else if (kIsWeb && loadWebConfigFile) {
      try {
        final configJsonString = utf8.decode(
          (await http.get(Uri.parse('config.json'))).bodyBytes,
        );
        _platformConfiguration =
            json.decode(configJsonString) as Map<String, Object?>;
      } on FormatException catch (_) {
        Logs().v('[ConfigLoader] config.json not found');
      } catch (e) {
        Logs().v('[ConfigLoader] config.json not found', e);
      }
    }

    await migrateHermesCommands(store);
    return store;
  }

  /// Versioned so that a later user deletion is never undone at startup.
  @visibleForTesting
  static Future<void> migrateHermesCommands(SharedPreferences store) async {
    final currentVersion =
        store.getInt(hermesCommandsMigrationVersion.key) ?? 0;
    if (currentVersion >= HermesCommand.currentMigrationVersion) return;
    final storedResult = Result(() => store.getString(hermesCommands.key));
    if (storedResult.isError) return;
    final stored = storedResult.asValue?.value;
    final nativeResult = Result(
      () => store.getString(nativeCommandSettings.key),
    );
    if (nativeResult.isError) return;
    final nativeEncoded =
        nativeResult.asValue?.value ?? nativeCommandSettings.defaultValue;
    try {
      final parsed = jsonDecode(nativeEncoded);
      if (parsed is! Map ||
          (parsed['aliases'] != null && parsed['aliases'] is! Map)) {
        return;
      }
    } catch (_) {
      return;
    }
    final aliases = NativeCommandConfiguration.decode(
      nativeEncoded,
    ).aliases.keys.toSet();
    if (stored != null) {
      final migrated = HermesCommand.migrate(
        stored,
        aliases,
        fromVersion: currentVersion,
      );
      if (migrated == null) return;
      if (migrated != stored) {
        if (!await store.setString(hermesCommands.key, migrated)) return;
      }
    } else if (_platformConfiguration?[hermesCommands.name] == null &&
        aliases.any(
          (alias) => HermesCommand.defaults.any((c) => c.name == alias),
        )) {
      // Avoid shadowing an existing alias even when commands were never saved.
      final configured = hermesCommands.defaultValue;
      final commands = HermesCommand.decode(
        configured,
      ).where((command) => !aliases.contains(command.name));
      if (!await store.setString(
        hermesCommands.key,
        HermesCommand.encode(commands),
      )) {
        return;
      }
    }
    await store.setInt(
      hermesCommandsMigrationVersion.key,
      HermesCommand.currentMigrationVersion,
    );
  }
}

extension AppSettingsBoolNExtension on AppSettings<bool?> {
  bool? get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsBoolExtension on AppSettings<bool> {
  bool get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsStringExtension on AppSettings<String> {
  String get value {
    final value = Result(() => AppSettings.store.getString(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(String value) => AppSettings.store.setString(key, value);
}

extension AppSettingsIntExtension on AppSettings<int> {
  int get value {
    final value = Result(() => AppSettings.store.getInt(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(int value) => AppSettings.store.setInt(key, value);
}

extension AppSettingsDoubleExtension on AppSettings<double> {
  double get value {
    final value = Result(() => AppSettings.store.getDouble(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(double value) => AppSettings.store.setDouble(key, value);
}

extension AppSettingsStringListExtension on AppSettings<List<String>> {
  List<String> get value {
    final value = Result(() => AppSettings.store.getStringList(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(List<String> value) =>
      AppSettings.store.setStringList(key, value);
}
