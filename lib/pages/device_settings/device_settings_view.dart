// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/device_settings/device_settings.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';

import 'user_device_list_item.dart';

class DevicesSettingsView extends StatelessWidget {
  final DevicesSettingsController controller;

  const DevicesSettingsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    return GrokPage(
      title: L10n.of(context).devices,
      scrollBehindHeader: true,
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        child: FutureBuilder<bool>(
          future: controller.loadUserDevices(context),
          builder: (BuildContext context, snapshot) {
            final theme = Theme.of(context);
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: .min,
                  children: <Widget>[
                    const Icon(Icons.error_outlined),
                    Text(snapshot.error.toString()),
                  ],
                ),
              );
            }
            if (!snapshot.hasData || controller.devices == null) {
              return const Center(
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              );
            }
            return GrokColumn(
              children: [
                if (controller.chatBackupEnabled == false)
                  GrokStyle.isActive
                      ? ListTile(
                          leading: Icon(
                            Icons.info_outlined,
                            color: theme.colorScheme.error,
                          ),
                          title: Text(
                            L10n.of(context).noticeChatBackupDeviceVerification,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          child: ListTile(
                            leading: const CircleAvatar(
                              child: Icon(Icons.info_outlined),
                            ),
                            subtitle: Text(
                              L10n.of(
                                context,
                              ).noticeChatBackupDeviceVerification,
                            ),
                          ),
                        ),
                if (GrokStyle.isActive)
                  GrokSection(title: L10n.of(context).thisDevice),
                if (controller.thisDevice != null) ...[
                  if (!GrokStyle.isActive)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 8.0,
                      ),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        L10n.of(context).thisDevice,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                        textAlign: TextAlign.left,
                      ),
                    ),
                  UserDeviceListItem(
                    controller.thisDevice!,
                    rename: controller.renameDeviceAction,
                    remove: (d) => controller.removeDevicesAction([d]),
                    verify: controller.verifyDeviceAction,
                    block: controller.blockDeviceAction,
                    unblock: controller.unblockDeviceAction,
                  ),
                ],
                if (!GrokStyle.isActive && controller.notThisDevice.isNotEmpty)
                  _buildRemoveAllButton(context, theme),
                if (GrokStyle.isActive &&
                    controller.notThisDevice.isNotEmpty) ...[
                  Divider(color: theme.dividerColor),
                  GrokSection(title: L10n.of(context).otherDevices),
                ],
                for (final device in controller.notThisDevice)
                  UserDeviceListItem(
                    device,
                    rename: controller.renameDeviceAction,
                    remove: (d) => controller.removeDevicesAction([d]),
                    verify: controller.verifyDeviceAction,
                    block: controller.blockDeviceAction,
                    unblock: controller.unblockDeviceAction,
                  ),
                if (GrokStyle.isActive && controller.notThisDevice.isNotEmpty)
                  _buildRemoveAllButton(context, theme),
                if (controller.notThisDevice.isEmpty)
                  GrokStyle.isActive
                      ? ListTile(
                          title: Text(L10n.of(context).noOtherDevicesFound),
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(L10n.of(context).noOtherDevicesFound),
                          ),
                        ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildRemoveAllButton(BuildContext context, ThemeData theme) {
    return Padding(
      padding: GrokStyle.isActive
          ? const EdgeInsetsDirectional.symmetric(
              horizontal: GrokStyle.rowPadding,
              vertical: 12,
            )
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          label: Text(L10n.of(context).removeAllOtherDevices),
          style: TextButton.styleFrom(
            iconColor: theme.colorScheme.onErrorContainer,
            foregroundColor: theme.colorScheme.onErrorContainer,
            backgroundColor: theme.colorScheme.errorContainer,
          ),
          icon: const Icon(Icons.delete_outline),
          onPressed: () =>
              controller.removeDevicesAction(controller.notThisDevice),
        ),
      ),
    );
  }
}
