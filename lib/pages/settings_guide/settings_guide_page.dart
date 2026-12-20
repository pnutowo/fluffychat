// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/cpa_management.dart';
import 'package:fluffychat/utils/feature_switches.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/interface_style_selector.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Always-accessible, non-intrusive quick start guide & live setup checklist.
///
/// Reflects the real configuration state of optional fork features and adapts
/// its checklist automatically to the current platform (Android / Web / Desktop).
class SettingsGuidePage extends StatelessWidget {
  const SettingsGuidePage({super.key});

  static const _hermesDocUrlEn =
      'https://github.com/pnutowo/fluffychat/blob/grok/docs/HERMES_GATEWAY_API.md';
  static const _hermesDocUrlZh =
      'https://github.com/pnutowo/fluffychat/blob/grok/docs/HERMES_GATEWAY_API.zh-CN.md';

  Client? _tryReadClient(BuildContext context) {
    try {
      return Matrix.of(context).client;
    } catch (_) {
      return null;
    }
  }

  String _hermesDocUrlForLocale(Locale locale) {
    if (locale.languageCode.toLowerCase() == 'zh') {
      return _hermesDocUrlZh;
    }
    return _hermesDocUrlEn;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        hermesGatewayRevision,
        voiceDictationConfigRevision,
        featureSwitchesRevision,
      ]),
      builder: (context, _) {
        final items = _buildChecklistItems(context);
        final configuredCount = items.where((item) => item.configured).length;
        final locale = Localizations.localeOf(context);
        final themeModeLabel = switch (ThemeController.of(context).themeMode) {
          ThemeMode.light => l10n.lightTheme,
          ThemeMode.dark => l10n.darkTheme,
          ThemeMode.system => l10n.systemTheme,
        };

        return GrokPage(
          title: l10n.quickStartGuideTitle,
          scrollBehindHeader: true,
          body: ListTileTheme(
            iconColor: theme.textTheme.bodyLarge?.color,
            child: MaxWidthBody(
              scrollBehindGrokHeader: true,
              child: GrokColumn(
                children: [
                  _GuideHeroCard(
                    title: l10n.quickStartGuideHeroTitle,
                    body: l10n.quickStartGuideHeroBody,
                    progressLabel: l10n.quickStartGuideProgress(
                      configuredCount,
                      items.length,
                    ),
                  ),
                  Divider(color: theme.dividerColor),
                  GrokSection(title: l10n.quickStartGuideSectionAppearance),
                  InterfaceStyleSelector(
                    onChanged: (style) =>
                        ThemeController.of(context).setMessageStyle(style),
                  ),
                  GrokRow(
                    icon: Icons.format_paint_outlined,
                    title: l10n.changeTheme,
                    subtitle:
                        '${MessageStyle.current.isGrok ? l10n.grokMessageStyle : l10n.classicMessageStyle} · $themeModeLabel',
                    chevron: true,
                    onTap: () => context.push('/rooms/settings/style'),
                  ),
                  Divider(color: theme.dividerColor),
                  GrokSection(title: l10n.quickStartGuideSectionChecklist),
                  for (final item in items)
                    GrokRow(
                      icon: item.icon,
                      title: item.title,
                      subtitle: item.subtitle,
                      subtitleMaxLines: 2,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _StatusBadge(
                            label: item.badgeLabel,
                            configured: item.configured,
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: theme.grokTrailingColor,
                          ),
                        ],
                      ),
                      chevron: false,
                      onTap: item.onTap,
                    ),
                  Divider(color: theme.dividerColor),
                  GrokSection(title: l10n.quickStartGuideSectionTips),
                  GrokRow(
                    icon: Icons.menu_book_outlined,
                    title: l10n.quickStartGuideHermesDocTitle,
                    subtitle: l10n.quickStartGuideHermesDocSubtitle,
                    subtitleMaxLines: 2,
                    chevron: false,
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: theme.grokSubtitleColor,
                    ),
                    onTap: () =>
                        launchUrlString(_hermesDocUrlForLocale(locale)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<_GuideChecklistItem> _buildChecklistItems(BuildContext context) {
    final l10n = L10n.of(context);
    final items = <_GuideChecklistItem>[];

    // 1. Hermes Agent gateway
    final profiles = HermesGatewayProfileStore.loadProfiles();
    final configuredProfiles = profiles.where((p) => p.isConfigured).length;
    final legacyHermesCount = HermesGatewayEndpointPool.configuredUrls().length;
    final hermesCount = configuredProfiles > 0
        ? configuredProfiles
        : (legacyHermesCount > 0 ? 1 : 0);
    items.add(
      _GuideChecklistItem(
        icon: Icons.auto_awesome_outlined,
        title: l10n.hermesSettingsTitle,
        subtitle: hermesCount > 0
            ? l10n.quickStartGuideHermesConfigured(hermesCount)
            : l10n.quickStartGuideHermesUnconfigured,
        badgeLabel: hermesCount > 0
            ? l10n.quickStartGuideStatusConfigured
            : l10n.quickStartGuideStatusOptional,
        configured: hermesCount > 0,
        onTap: () => context.push('/rooms/settings/features/hermes'),
      ),
    );

    // 2. CPA Quota Dashboard
    final cpaEnabled = AppSettings.cpaQuotaDashboard.value;
    final rawCpaUrl = AppSettings.cpaManagementBaseUrl.value.trim();
    final cpaUri = CpaManagementApi.isAllowedBaseUrl(rawCpaUrl)
        ? Uri.tryParse(rawCpaUrl)
        : null;
    final cpaConfigured = cpaEnabled && cpaUri != null;
    items.add(
      _GuideChecklistItem(
        icon: Icons.account_balance_wallet_outlined,
        title: l10n.cpaQuotaDashboard,
        subtitle: cpaConfigured
            ? l10n.quickStartGuideCpaConfigured(cpaUri.host)
            : (!cpaEnabled
                  ? l10n.quickStartGuideCpaHidden
                  : l10n.quickStartGuideCpaUnconfigured),
        badgeLabel: cpaConfigured
            ? l10n.quickStartGuideStatusConfigured
            : l10n.quickStartGuideStatusOptional,
        configured: cpaConfigured,
        onTap: () => context.push(
          cpaEnabled ? '/rooms/settings/cpa' : '/rooms/settings/features',
        ),
      ),
    );

    // 3. Homeserver Endpoint Pool
    final client = _tryReadClient(context);
    var endpointCount = 0;
    if (client != null) {
      final pool = HomeserverEndpointPoolStore.read(
        AppSettings.store,
        client.clientName,
        fallbackEndpoint: client.homeserver,
      );
      endpointCount = pool.endpoints.length;
    }
    final multiEndpoint = endpointCount >= 2;
    items.add(
      _GuideChecklistItem(
        icon: Icons.route_outlined,
        title: l10n.homeserverEndpointPool,
        subtitle: multiEndpoint
            ? l10n.quickStartGuideEndpointsConfigured(endpointCount)
            : l10n.quickStartGuideEndpointsSingle,
        badgeLabel: multiEndpoint
            ? l10n.quickStartGuideStatusConfigured
            : l10n.quickStartGuideStatusOptional,
        configured: multiEndpoint,
        onTap: () => context.push('/rooms/settings/features/endpoints'),
      ),
    );

    // 4. Chat slash commands
    items.add(
      _GuideChecklistItem(
        icon: Icons.terminal_outlined,
        title: l10n.chatCommandsSettings,
        subtitle: l10n.quickStartGuideCommandsSummary,
        badgeLabel: l10n.quickStartGuideStatusReady,
        configured: true,
        onTap: () => context.push('/rooms/settings/features/commands'),
      ),
    );

    // 5. Voice-to-Text Dictation (native platforms only)
    if (!kIsWeb) {
      final sttUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
      final sttModel = AppSettings.voiceDictationSttModel.value.trim();
      final preset = VoiceDictationSttPreset.match(sttUrl, sttModel);
      final resolved = WhisperSttClient.resolveEndpoint(sttUrl);
      final usesStt =
          !PlatformInfos.isAndroid ||
          AppSettings.voiceDictationBackend.value == 'stt';
      final voiceConfigured = PlatformInfos.isAndroid || resolved != null;
      final voiceSubtitle = usesStt
          ? (preset != null
                ? '${preset.localizedName(l10n)} · ${preset.model}'
                : resolved != null
                ? '${resolved.uri.host} · ${sttModel.isEmpty ? 'whisper-1' : sttModel}'
                : l10n.voiceDictationSettingsDescription)
          : '${l10n.voiceDictationBackendAndroid} · ${AppSettings.voiceDictationAndroidService.value.trim().isEmpty ? l10n.voiceDictationEngineAuto : AppSettings.voiceDictationAndroidService.value.trim()}';
      items.add(
        _GuideChecklistItem(
          icon: Icons.mic_none_outlined,
          title: l10n.voiceDictation,
          subtitle: voiceSubtitle,
          badgeLabel: voiceConfigured
              ? l10n.quickStartGuideStatusReady
              : l10n.quickStartGuideStatusOptional,
          configured: voiceConfigured,
          onTap: () => context.push('/rooms/settings/features/voice'),
        ),
      );
    }

    // 6. UnifiedPush Diagnostics (Android only)
    if (PlatformInfos.isAndroid) {
      items.add(
        _GuideChecklistItem(
          icon: Icons.notifications_active_outlined,
          title: l10n.unifiedPushTroubleshootTitle,
          subtitle: l10n.quickStartGuidePushSummary,
          badgeLabel: l10n.quickStartGuideStatusReady,
          configured: true,
          onTap: () => context.push('/rooms/settings/features/push-diagnostics'),
        ),
      );
    }

    return items;
  }
}

class _GuideChecklistItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final bool configured;
  final VoidCallback onTap;

  const _GuideChecklistItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.configured,
    required this.onTap,
  });
}

class _GuideHeroCard extends StatelessWidget {
  final String title;
  final String body;
  final String progressLabel;

  const _GuideHeroCard({
    required this.title,
    required this.body,
    required this.progressLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;

    return Container(
      margin: isGrok
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(16),
      decoration: isGrok
          ? null
          : BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.explore_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  progressLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            body,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.grokSubtitleColor,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final bool configured;

  const _StatusBadge({required this.label, required this.configured});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = configured
        ? (isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))
        : theme.grokSubtitleColor;
    final bg = configured
        ? fg.withValues(alpha: isDark ? 0.14 : 0.10)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (configured) ...[
            Icon(Icons.check_circle_rounded, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
