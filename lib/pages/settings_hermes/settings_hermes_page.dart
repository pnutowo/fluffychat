// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/hermes_quick_bar.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:material_ui/material_ui.dart';

class SettingsHermesPage extends StatefulWidget {
  const SettingsHermesPage({super.key});

  @override
  State<SettingsHermesPage> createState() => _SettingsHermesPageState();
}

class _SettingsHermesPageState extends State<SettingsHermesPage> {
  String _gatewaySummary(L10n l10n) {
    final profiles = HermesGatewayProfileStore.loadProfiles();
    if (profiles.isEmpty) {
      return '${l10n.hermesApiNotConfigured} · ${l10n.hermesApiSettingsSubtitle}';
    }
    if (profiles.length > 1) {
      final def =
          profiles.where((p) => p.isDefault).firstOrNull ?? profiles.first;
      return '${l10n.hermesProfileCount(profiles.length)} · ${def.displayName}';
    }
    final only = profiles.first;
    final modeLabel = switch (only.endpointMode) {
      HermesGatewayEndpointPool.modeLocal => l10n.hermesApiModeLocal,
      HermesGatewayEndpointPool.modeRemote => l10n.hermesApiModeRemote,
      _ => l10n.hermesApiModeAuto,
    };
    return '$modeLabel · ${only.effectiveBaseUrl}';
  }

  Future<void> _openGateways() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const HermesGatewayProfilesPage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _manageQuickActions() async {
    await showHermesQuickActionsSheet(context);
    if (mounted) setState(() {});
  }

  Future<void> _editBotIds() async {
    final l10n = L10n.of(context);
    final input = await showTextInputDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.hermesBotIds,
      hintText: l10n.hermesBotIdsHint,
      initialText: AppSettings.hermesBotIds.value,
      maxLines: 2,
    );
    if (input == null) return;
    await AppSettings.hermesBotIds.setItem(input.trim());
    if (mounted) setState(() {});
  }

  Future<void> _clearModelCache() async {
    hermesGatewayModelCatalogs.clear();
    hermesGatewayModelCatalog.value = null;
    hermesCpaModels.value = const [];
    await AppSettings.hermesRoomModelHistory.setItem('{}');
    hermesConfigRevision.value++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L10n.of(context).hermesClearModelCacheDone)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final quickActions = HermesQuickAction.decode(
      AppSettings.hermesQuickActions.value,
    );
    final botIds = AppSettings.hermesBotIds.value.trim();

    return GrokPage(
      title: l10n.hermesSettingsTitle,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              GrokSection(title: l10n.hermesSectionGateway),
              GrokRow(
                icon: Icons.insights_rounded,
                title: l10n.hermesProfilesTitle,
                subtitle: _gatewaySummary(l10n),
                subtitleMaxLines: 2,
                chevron: true,
                onTap: _openGateways,
              ),
              GrokRow(
                icon: Icons.smart_toy_outlined,
                title: l10n.hermesBotIds,
                subtitle: botIds.isEmpty
                    ? '${l10n.hermesBotIdsAuto} · ${l10n.hermesBotIdsDescription}'
                    : botIds,
                subtitleMaxLines: 2,
                chevron: true,
                onTap: _editBotIds,
              ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.hermesSectionRealtime),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesRealtimeStatus,
                subtitle: l10n.hermesRealtimeStatusDescription,
                setting: AppSettings.hermesRealtimeStatusEnabled,
                defaultValue:
                    AppSettings.hermesRealtimeStatusEnabled.defaultValue,
                onSaved: (_) => hermesGatewayRevision.value++,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesLiveThinkingIndicator,
                subtitle: l10n.hermesLiveThinkingIndicatorDescription,
                setting: AppSettings.hermesLiveThinkingIndicatorEnabled,
                defaultValue:
                    AppSettings.hermesLiveThinkingIndicatorEnabled.defaultValue,
                onSaved: (_) => hermesGatewayRevision.value++,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesQuickBar,
                subtitle: l10n.hermesQuickBarDescription,
                setting: AppSettings.hermesQuickBarEnabled,
                defaultValue: AppSettings.hermesQuickBarEnabled.defaultValue,
              ),
              GrokRow(
                icon: Icons.tune_rounded,
                title: l10n.hermesQuickActionsManage,
                subtitle: quickActions.isEmpty
                    ? l10n.hermesQuickActionsEmpty
                    : '${l10n.hermesQuickActionsCount(quickActions.length)} · ${quickActions.take(4).map((a) => '/${a.command}').join('  ')}',
                subtitleMaxLines: 2,
                chevron: true,
                onTap: _manageQuickActions,
              ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.hermesSectionModels),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesModelSwitchConfirmSetting,
                subtitle: l10n.hermesModelSwitchConfirmSettingDescription,
                setting: AppSettings.hermesModelSwitchConfirmEnabled,
                defaultValue:
                    AppSettings.hermesModelSwitchConfirmEnabled.defaultValue,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesGatewayModelCatalogSetting,
                subtitle: l10n.hermesGatewayModelCatalogSettingDescription,
                setting: AppSettings.hermesGatewayModelCatalogEnabled,
                defaultValue:
                    AppSettings.hermesGatewayModelCatalogEnabled.defaultValue,
                onSaved: (_) => hermesConfigRevision.value++,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hermesCpaModelCatalogSetting,
                subtitle: l10n.hermesCpaModelCatalogSettingDescription,
                setting: AppSettings.hermesCpaModelCatalogEnabled,
                defaultValue:
                    AppSettings.hermesCpaModelCatalogEnabled.defaultValue,
                onSaved: (_) => hermesConfigRevision.value++,
              ),
              GrokRow(
                icon: Icons.cleaning_services_outlined,
                title: l10n.hermesClearModelCache,
                subtitle: l10n.hermesClearModelCacheDescription,
                subtitleMaxLines: 2,
                chevron: false,
                onTap: _clearModelCache,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
