// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_chat_commands.dart';

class SettingsChatCommandsView extends StatelessWidget {
  final SettingsChatCommandsController controller;
  const SettingsChatCommandsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GrokPage(
      title: L10n.of(context).chatCommandsSettings,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              GrokSection(
                title: L10n.of(context).nativeCommands,
                subtitle: L10n.of(context).nativeCommandsDescription,
              ),
              for (final command in controller.nativeCommands)
                Builder(
                  builder: (context) {
                    final enabled = controller.nativeCommandEnabled(
                      command.name,
                    );
                    final visible = controller.nativeCommandVisible(
                      command.name,
                    );
                    final description = controller.nativeCommandDescription(
                      command.name,
                    );
                    final subtitle = [
                      if (description.isNotEmpty) description,
                      if (command.name == 'send')
                        L10n.of(context).nativeCommandRequired,
                      if (!enabled) L10n.of(context).nativeCommandDisabledLabel,
                      if (!visible) L10n.of(context).nativeCommandHiddenLabel,
                      if (command.dangerous)
                        L10n.of(context).nativeCommandDangerous,
                    ].join(' · ');
                    return ListTile(
                      leading: Icon(
                        command.dangerous
                            ? Icons.warning_amber_outlined
                            : Icons.terminal_outlined,
                      ),
                      title: Text(
                        '/${command.name}',
                        style: const TextStyle(fontFamily: 'RobotoMono'),
                      ),
                      subtitle: Text(subtitle),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: visible
                                ? L10n.of(context).hideNativeCommand
                                : L10n.of(context).showNativeCommand,
                            icon: Icon(
                              visible
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: command.name == 'send'
                                ? null
                                : () => controller.setNativeCommandVisible(
                                    command.name,
                                    !visible,
                                  ),
                          ),
                          Switch.adaptive(
                            value: enabled,
                            onChanged: command.name == 'send'
                                ? null
                                : (value) => controller.setNativeCommandEnabled(
                                    command.name,
                                    value,
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              GrokSection(
                title: L10n.of(context).nativeCommandAliases,
                subtitle: L10n.of(context).nativeCommandAliasesDescription,
              ),
              if (controller.nativeCommandAliases.isEmpty)
                ListTile(title: Text(L10n.of(context).nativeCommandAliasEmpty)),
              for (final alias in controller.nativeCommandAliases)
                ListTile(
                  leading: const Icon(Icons.alt_route_outlined),
                  title: Text(
                    L10n.of(
                      context,
                    ).nativeCommandAliasMapping(alias.key, alias.value),
                    style: const TextStyle(fontFamily: 'RobotoMono'),
                  ),
                  subtitle: Text(
                    controller.nativeCommandDescription(alias.value),
                  ),
                  onTap: () => controller.editNativeCommandAliasAction(alias),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: L10n.of(context).editNativeCommandAlias,
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () =>
                            controller.editNativeCommandAliasAction(alias),
                      ),
                      IconButton(
                        tooltip: L10n.of(context).deleteNativeCommandAlias,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => controller
                            .removeNativeCommandAliasAction(alias.key),
                      ),
                    ],
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(L10n.of(context).addNativeCommandAlias),
                onTap: controller.editNativeCommandAliasAction,
              ),
              Divider(color: theme.dividerColor),
              GrokSection(
                title: L10n.of(context).hermesCommands,
                subtitle: L10n.of(context).hermesCommandsDescription,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hermesPassThroughUnknownCommands,
                subtitle: L10n.of(
                  context,
                ).hermesPassThroughUnknownCommandsDescription,
                setting: AppSettings.hermesPassThroughUnknownCommands,
                defaultValue:
                    AppSettings.hermesPassThroughUnknownCommands.defaultValue,
              ),
              if (controller.hermesCommands.isEmpty)
                ListTile(title: Text(L10n.of(context).hermesCommandEmpty)),
              for (final command in controller.hermesCommands)
                ListTile(
                  leading: const Icon(Icons.terminal_outlined),
                  title: Text(
                    '/${command.name}',
                    style: const TextStyle(fontFamily: 'RobotoMono'),
                  ),
                  subtitle: Text(controller.hermesCommandDescription(command)),
                  onTap: () => controller.editHermesCommandAction(command),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: L10n.of(context).editHermesCommand,
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () =>
                            controller.editHermesCommandAction(command),
                      ),
                      IconButton(
                        tooltip: L10n.of(context).deleteHermesCommand,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            controller.removeHermesCommandAction(command),
                      ),
                    ],
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(L10n.of(context).addHermesCommand),
                onTap: controller.editHermesCommandAction,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
