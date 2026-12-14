// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/feature_switches.dart';
import 'package:fluffychat/utils/persistent_error_log.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SettingsFeaturesView extends StatelessWidget {
  const SettingsFeaturesView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);

    return GrokPage(
      title: l10n.featuresSettings,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              GrokSection(title: l10n.featuresSectionConfiguration),
              GrokRow(
                icon: Icons.auto_awesome_outlined,
                title: l10n.hermesSettingsTitle,
                subtitle: l10n.hermesSettingsDescription,
                subtitleMaxLines: 2,
                chevron: true,
                onTap: () => context.go('/rooms/settings/features/hermes'),
              ),
              GrokRow(
                icon: Icons.terminal_outlined,
                title: l10n.chatCommandsSettings,
                subtitle: l10n.chatCommandsSettingsDescription,
                subtitleMaxLines: 2,
                chevron: true,
                onTap: () => context.go('/rooms/settings/features/commands'),
              ),
              GrokRow(
                icon: Icons.route_outlined,
                title: l10n.homeserverEndpointPool,
                subtitle: l10n.homeserverEndpointPoolDescription,
                subtitleMaxLines: 2,
                chevron: true,
                onTap: () => context.go('/rooms/settings/features/endpoints'),
              ),
              if (!kIsWeb)
                ValueListenableBuilder<int>(
                  valueListenable: voiceDictationConfigRevision,
                builder: (context, _, _) {
                  final sttUrl = AppSettings.voiceDictationSttBaseUrl.value
                      .trim();
                  final sttModel = AppSettings.voiceDictationSttModel.value
                      .trim();
                  final preset = VoiceDictationSttPreset.match(
                    sttUrl,
                    sttModel,
                  );
                  final resolved = WhisperSttClient.resolveEndpoint(sttUrl);
                  final usesStt =
                      !PlatformInfos.isAndroid ||
                      AppSettings.voiceDictationBackend.value == 'stt';
                  final voiceSubtitle = usesStt
                      ? (preset != null
                            ? '${preset.localizedName(l10n)} · ${preset.model}'
                            : resolved != null
                            ? '${resolved.uri.host} · ${sttModel.isEmpty ? 'whisper-1' : sttModel}'
                            : l10n.voiceDictationSettingsDescription)
                      : '${l10n.voiceDictationBackendAndroid} · ${AppSettings.voiceDictationAndroidService.value.trim().isEmpty ? l10n.voiceDictationEngineAuto : AppSettings.voiceDictationAndroidService.value.trim()}';
                  return GrokRow(
                    icon: Icons.mic_none_outlined,
                    title: l10n.voiceDictation,
                    subtitle: voiceSubtitle,
                    subtitleMaxLines: 2,
                    chevron: true,
                    onTap: () => context.go('/rooms/settings/features/voice'),
                  );
                },
              ),
              if (PlatformInfos.isAndroid) ...[
                Divider(color: theme.dividerColor),
                GrokSection(title: l10n.featuresSectionNavigation),
                SettingsSwitchListTile.adaptive(
                  title: l10n.predictiveBackAnimation,
                  subtitle: l10n.predictiveBackAnimationDescription,
                  setting: AppSettings.predictiveBackAnimation,
                  defaultValue:
                      AppSettings.predictiveBackAnimation.defaultValue,
                  onSaved: (_) => ThemeController.of(
                    context,
                  ).refreshNavigationTransitions(),
                ),
              ],
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.featuresSectionEntries),
              SettingsSwitchListTile.adaptive(
                title: l10n.cpaQuotaDashboard,
                subtitle: l10n.cpaQuotaDashboardDescription,
                setting: AppSettings.cpaQuotaDashboard,
                defaultValue: AppSettings.cpaQuotaDashboard.defaultValue,
                onSaved: (_) => notifyFeatureSwitchesChanged(),
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.pendingSessions,
                subtitle: l10n.pendingSessionsRowDescription,
                setting: AppSettings.pendingSessionsRow,
                defaultValue: AppSettings.pendingSessionsRow.defaultValue,
                onSaved: (_) => notifyFeatureSwitchesChanged(),
              ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.featuresSectionDiagnostics),
              if (!kIsWeb)
                SettingsSwitchListTile.adaptive(
                  title: l10n.errorLogTools,
                  subtitle: l10n.errorLogToolsDescription,
                  setting: AppSettings.errorLogTools,
                  defaultValue: AppSettings.errorLogTools.defaultValue,
                  onSaved: (enabled) {
                    // Stop background file recording immediately when the tools
                    // are hidden so it does not keep writing silently.
                    if (!enabled) {
                      unawaited(PersistentErrorLog.setEnabled(false));
                    }
                    notifyFeatureSwitchesChanged();
                  },
                ),
              SettingsSwitchListTile.adaptive(
                title: l10n.chatPreviewCache,
                subtitle: l10n.chatPreviewCacheDescription,
                setting: AppSettings.chatPreviewCache,
                defaultValue: AppSettings.chatPreviewCache.defaultValue,
                onSaved: (_) => notifyFeatureSwitchesChanged(),
              ),
              if (PlatformInfos.supportsAppLock)
                SettingsSwitchListTile.adaptive(
                  title: l10n.secureStorageFallback,
                  subtitle: l10n.secureStorageFallbackDescription,
                  setting: AppSettings.secureStorageFallback,
                  defaultValue: AppSettings.secureStorageFallback.defaultValue,
                  onSaved: (_) => notifyFeatureSwitchesChanged(),
                ),
              if (PlatformInfos.isAndroid)
                GrokRow(
                  icon: Icons.notifications_active_outlined,
                  title: l10n.unifiedPushTroubleshootTitle,
                  subtitle: l10n.unifiedPushTroubleshootDescription,
                  subtitleMaxLines: 2,
                  chevron: true,
                  onTap: () =>
                      context.go('/rooms/settings/features/push-diagnostics'),
                ),
              GrokRow(
                icon: Icons.article_outlined,
                title: l10n.logs,
                chevron: true,
                onTap: () => context.go('/logs'),
              ),
              GrokRow(
                icon: Icons.copy_outlined,
                title: l10n.copyRecentLogs,
                chevron: false,
                onTap: () => PlatformInfos.copyRecentLogs(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
