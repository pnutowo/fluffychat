// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_encryption_settings/chat_encryption_settings.dart';
import 'package:fluffychat/utils/beautify_string_extension.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

class ChatEncryptionSettingsView extends StatelessWidget {
  final ChatEncryptionSettingsController controller;

  const ChatEncryptionSettingsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;

    final room = controller.room;
    return StreamBuilder<Object>(
      stream: room.client.onSync.stream.where(
        (s) => s.rooms?.join?[room.id] != null || s.deviceLists != null,
      ),
      builder: (context, _) => GrokPage(
        title: L10n.of(context).encryption,
        classicBareAppBar: true,
        scrollBehindHeader: true,
        leading: isGrok
            ? null
            : IconButton(
                icon: const Icon(Icons.close_outlined),
                onPressed: () => context.go('/rooms/${controller.roomId!}'),
              ),
        actions: [
          GrokHeaderAction(
            label: L10n.of(context).help,
            onTap: () => launchUrlString(AppConfig.encryptionTutorial),
          ),
        ],
        body: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: isGrok
              ? _buildGrokBody(context, theme, room)
              : _buildClassicBody(context, theme, room),
        ),
      ),
    );
  }

  Widget _buildGrokBody(BuildContext context, ThemeData theme, Room room) =>
      GrokColumn(
        children: [
          GrokRow(
            leading: Icon(
              Icons.lock_outlined,
              size: GrokStyle.iconSize,
              color: theme.headerIconColor,
            ),
            title: L10n.of(context).encryptThisChat,
            chevron: false,
            verticalPadding: GrokStyle.switchRowVerticalPadding,
            trailing: Switch.adaptive(
              value: room.encrypted,
              onChanged: controller.enableEncryption,
            ),
          ),
          Divider(color: theme.dividerColor),
          if (room.isDirectChat && room.encrypted) ...[
            GrokRow(
              icon: Icons.verified_outlined,
              title: L10n.of(context).interactiveVerification,
              subtitle: L10n.of(context).interactiveVerificationDescription,
              subtitleMaxLines: 3,
              chevron: false,
              verticalPadding: GrokStyle.switchRowVerticalPadding,
              trailing: FilledButton.tonal(
                onPressed: controller.startVerification,
                child: Text(L10n.of(context).verifyStart),
              ),
            ),
            Divider(color: theme.dividerColor),
          ],
          if (room.encrypted) ...[
            GrokSection(title: L10n.of(context).participant),
            FutureBuilder(
              future: room.requestParticipants(),
              builder: (context, snapshot) {
                final users = snapshot.data;
                if (users == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator.adaptive()),
                  );
                }
                return SelectionArea(
                  child: Column(
                    children: [
                      for (final (index, user) in users.indexed) ...[
                        if (index > 0)
                          Container(
                            height: GrokStyle.dividerThickness,
                            margin: const EdgeInsetsDirectional.only(
                              start: GrokStyle.avatarRowDividerInset,
                            ),
                            color: theme.grokDividerColor,
                          ),
                        _UserEncryptionRow(
                          controller: controller,
                          room: room,
                          user: user,
                          theme: theme,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ] else
            GrokEmptyState(
              icon: Icons.lock_open_outlined,
              title: L10n.of(context).encryptionNotEnabled,
            ),
        ],
      );

  Widget _buildClassicBody(BuildContext context, ThemeData theme, Room room) =>
      Column(
        mainAxisSize: .min,
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text(L10n.of(context).encryptThisChat),
            value: room.encrypted,
            onChanged: controller.enableEncryption,
          ),
          Divider(color: theme.dividerColor, height: 1),
          if (room.isDirectChat && room.encrypted) ...[
            const SizedBox(height: 16),
            ListTile(
              title: Text(L10n.of(context).interactiveVerification),
              subtitle: Text(
                L10n.of(context).interactiveVerificationDescription,
                style: const TextStyle(fontSize: 11),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                bottom: 16.0,
                left: 16,
                right: 16,
              ),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    foregroundColor: theme.colorScheme.onPrimaryContainer,
                    side: BorderSide(
                      color: theme.colorScheme.onPrimaryContainer,
                      width: 1,
                    ),
                  ),
                  onPressed: controller.startVerification,
                  icon: const Icon(Icons.verified_outlined),
                  label: Text(L10n.of(context).verifyStart),
                ),
              ),
            ),
            Divider(color: theme.dividerColor, height: 1),
          ],
          if (room.encrypted)
            SelectionArea(
              child: FutureBuilder(
                future: room.requestParticipants(),
                builder: (context, snapshot) {
                  final users = snapshot.data;
                  if (users == null) {
                    return const Center(
                      child: CircularProgressIndicator.adaptive(),
                    );
                  }
                  return Column(
                    children: users.map((user) {
                      final userDeviceKeys = room.client.userDeviceKeys[user.id];
                      final masterKey = userDeviceKeys?.masterKey;
                      final tofuSince = masterKey?.trustOnFirstUseSince;
                      return Column(
                        mainAxisSize: .min,
                        children: [
                          ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                (userDeviceKeys?.deviceKeys.length ?? 0)
                                    .toString(),
                              ),
                            ),
                            title: Text(user.calcDisplayname()),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: .min,
                              children: [
                                Text(user.id),
                                Text(
                                  masterKey == null
                                      ? L10n.of(context).noUserKeyFound
                                      : masterKey.verified
                                      ? L10n.of(context).verified
                                      : tofuSince != null
                                      ? L10n.of(context).knownSince(
                                          tofuSince.localizedTime(context),
                                        )
                                      : L10n.of(context).unverified,
                                  style: TextStyle(
                                    color: masterKey == null
                                        ? theme.colorScheme.onErrorContainer
                                        : masterKey.verified
                                        ? Colors.green
                                        : tofuSince != null
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                            trailing: IconButton(
                              onPressed: () => controller.uncollapse(user.id),
                              icon: Icon(
                                controller.uncollapsedUserId == user.id
                                    ? Icons.keyboard_arrow_up_outlined
                                    : Icons.keyboard_arrow_down_outlined,
                              ),
                            ),
                          ),
                          if (controller.uncollapsedUserId == user.id &&
                              userDeviceKeys != null)
                            for (final device
                                in userDeviceKeys.deviceKeys.values)
                              Builder(
                                builder: (context) {
                                  final signedDevice = device
                                      .hasValidSignatureChain(
                                        verifiedOnly: false,
                                        verifiedByTheirMasterKey: true,
                                      );
                                  return ListTile(
                                    title: Text(
                                      device.verified
                                          ? L10n.of(context).verified
                                          : device.blocked
                                          ? L10n.of(context).blocked
                                          : !signedDevice
                                          ? L10n.of(context).unsignedDevice
                                          : L10n.of(context).signedDevice,
                                      style: TextStyle(
                                        color: device.verified
                                            ? Colors.green
                                            : device.blocked
                                            ? theme.colorScheme.error
                                            : !signedDevice
                                            ? theme.colorScheme.onErrorContainer
                                            : theme.colorScheme.primary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      device.curve25519Key?.beautified ??
                                          L10n.of(context).noCurve25519KeyFound,
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.block_outlined),
                                      style: IconButton.styleFrom(
                                        foregroundColor: device.blocked
                                            ? theme.colorScheme.error
                                            : null,
                                      ),
                                      tooltip: device.blocked
                                          ? L10n.of(context).unblockDevice
                                          : L10n.of(context).blockDevice,
                                      onPressed: () =>
                                          controller.toggleBlocked(device),
                                    ),
                                  );
                                },
                              ),
                          Divider(color: theme.dividerColor, height: 1),
                        ],
                      );
                    }).toList(),
                  );
                },
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Center(
                child: Text(
                  L10n.of(context).encryptionNotEnabled,
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              ),
            ),
        ],
      );
}

/// One participant of an encrypted room: their avatar, their device count and,
/// expanded below, every device key the client knows about.
class _UserEncryptionRow extends StatelessWidget {
  final ChatEncryptionSettingsController controller;
  final Room room;
  final User user;
  final ThemeData theme;

  const _UserEncryptionRow({
    required this.controller,
    required this.room,
    required this.user,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final userDeviceKeys = room.client.userDeviceKeys[user.id];
    final masterKey = userDeviceKeys?.masterKey;
    final tofuSince = masterKey?.trustOnFirstUseSince;
    final expanded = controller.uncollapsedUserId == user.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GrokRow(
          title: user.calcDisplayname(),
          titleMaxLines: 1,
          chevron: false,
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: theme.grokDividerColor,
            foregroundColor: theme.colorScheme.onSurface,
            child: Text(
              (userDeviceKeys?.deviceKeys.length ?? 0).toString(),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          subtitle:
              '${user.id} · '
              '${masterKey == null
                  ? L10n.of(context).noUserKeyFound
                  : masterKey.verified == true
                  ? L10n.of(context).verified
                  : tofuSince != null
                  ? L10n.of(context).knownSince(tofuSince.localizedTime(context))
                  : L10n.of(context).unverified}',
          trailing: IconButton(
            onPressed: () => controller.uncollapse(user.id),
            icon: Icon(
              expanded
                  ? Icons.keyboard_arrow_up_outlined
                  : Icons.keyboard_arrow_down_outlined,
            ),
          ),
        ),
        if (expanded && userDeviceKeys != null)
          for (final device in userDeviceKeys.deviceKeys.values)
            _DeviceKeyRow(device: device, controller: controller, theme: theme),
      ],
    );
  }
}

/// One device key of a participant, with its verification state and the block
/// toggle that flips it.
class _DeviceKeyRow extends StatelessWidget {
  final DeviceKeys device;
  final ChatEncryptionSettingsController controller;
  final ThemeData theme;

  const _DeviceKeyRow({
    required this.device,
    required this.controller,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final signedDevice = device.hasValidSignatureChain(
      verifiedOnly: false,
      verifiedByTheirMasterKey: true,
    );
    final stateColor = device.verified
        ? Colors.green
        : device.blocked
        ? theme.colorScheme.error
        : !signedDevice
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GrokStyle.rowPadding + 48,
        end: GrokStyle.rowPadding,
        top: 4,
        bottom: 8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.verified
                      ? L10n.of(context).verified
                      : device.blocked
                      ? L10n.of(context).blocked
                      : !signedDevice
                      ? L10n.of(context).unsignedDevice
                      : L10n.of(context).signedDevice,
                  style: TextStyle(fontSize: 14, color: stateColor),
                ),
                const SizedBox(height: 2),
                Text(
                  device.curve25519Key?.beautified ??
                      L10n.of(context).noCurve25519KeyFound,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.grokSubtitleColor,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.block_outlined, size: 20),
            style: IconButton.styleFrom(
              foregroundColor: device.blocked
                  ? theme.colorScheme.error
                  : theme.grokSubtitleColor,
            ),
            tooltip: device.blocked
                ? L10n.of(context).unblockDevice
                : L10n.of(context).blockDevice,
            onPressed: () => controller.toggleBlocked(device),
          ),
        ],
      ),
    );
  }
}
