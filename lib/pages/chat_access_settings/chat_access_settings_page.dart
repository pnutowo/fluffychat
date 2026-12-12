// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_access_settings/chat_access_settings_controller.dart';
import 'package:fluffychat/utils/fluffy_share.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart' hide Visibility;
import 'package:matrix/matrix.dart';

class ChatAccessSettingsPageView extends StatelessWidget {
  final ChatAccessSettingsController controller;
  const ChatAccessSettingsPageView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final room = controller.room;
    return GrokPage(
      title: L10n.of(context).accessAndVisibility,
      scrollBehindHeader: true,
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        child: StreamBuilder<Object>(
          stream: room.client.onRoomState.stream.where(
            (update) => update.roomId == controller.room.id,
          ),
          builder: (context, snapshot) {
            final canonicalAlias = room.canonicalAlias;
            final altAliases =
                room
                    .getState(EventTypes.RoomCanonicalAlias)
                    ?.content
                    .tryGetList<String>('alt_aliases') ??
                [];
            final roomVersion = room
                .getState(EventTypes.RoomCreate)
                ?.content
                .tryGet<String>('room_version');
            return GrokColumn(
              children: [
                GrokSection(title: L10n.of(context).visibilityOfTheChatHistory),
                if (GrokStyle.isActive)
                  for (final value in HistoryVisibility.values)
                    _AccessChoice(
                      title: value.getLocalizedString(
                        MatrixLocals(L10n.of(context)),
                      ),
                      selected: value == room.historyVisibility,
                      onTap:
                          controller.historyVisibilityLoading ||
                              !room.canChangeHistoryVisibility
                          ? null
                          : () => controller.setHistoryVisibility(value),
                    )
                else
                  RadioGroup<HistoryVisibility>(
                    groupValue: room.historyVisibility,
                    onChanged:
                        controller.historyVisibilityLoading ||
                            !room.canChangeHistoryVisibility
                        ? (_) {}
                        : controller.setHistoryVisibility,
                    child: Column(
                      mainAxisSize: .min,
                      children: [
                        for (final historyVisibility
                            in HistoryVisibility.values)
                          RadioListTile<HistoryVisibility>.adaptive(
                            title: Text(
                              historyVisibility.getLocalizedString(
                                MatrixLocals(L10n.of(context)),
                              ),
                            ),
                            value: historyVisibility,
                          ),
                      ],
                    ),
                  ),
                Divider(color: theme.dividerColor),
                GrokSection(
                  title: L10n.of(context).whoIsAllowedToJoinThisGroup,
                ),
                if (GrokStyle.isActive)
                  for (final value in controller.availableJoinRules.where(
                    (value) => value != JoinRules.private,
                  ))
                    _AccessChoice(
                      title: value.localizedString(
                        L10n.of(context),
                        controller.knownSpaceParents,
                      ),
                      selected: value == room.joinRules,
                      onTap:
                          controller.joinRulesLoading ||
                              !room.canChangeJoinRules
                          ? null
                          : () => controller.setJoinRule(value),
                    )
                else
                  RadioGroup(
                    groupValue: room.joinRules,
                    onChanged: controller.setJoinRule,
                    child: Column(
                      mainAxisSize: .min,
                      children: [
                        for (final joinRule in controller.availableJoinRules)
                          if (joinRule != JoinRules.private)
                            RadioListTile<JoinRules>.adaptive(
                              enabled:
                                  !controller.joinRulesLoading &&
                                  room.canChangeJoinRules,
                              title: Text(
                                joinRule.localizedString(
                                  L10n.of(context),
                                  controller.knownSpaceParents,
                                ),
                              ),
                              value: joinRule,
                            ),
                      ],
                    ),
                  ),
                Divider(color: theme.dividerColor),
                if ({
                  JoinRules.public,
                  JoinRules.knock,
                }.contains(room.joinRules)) ...[
                  GrokSection(title: L10n.of(context).areGuestsAllowedToJoin),
                  if (GrokStyle.isActive)
                    for (final value in GuestAccess.values)
                      _AccessChoice(
                        title: value.getLocalizedString(
                          MatrixLocals(L10n.of(context)),
                        ),
                        selected: value == room.guestAccess,
                        onTap:
                            controller.guestAccessLoading ||
                                !room.canChangeGuestAccess
                            ? null
                            : () => controller.setGuestAccess(value),
                      )
                  else
                    RadioGroup(
                      groupValue: room.guestAccess,
                      onChanged: controller.setGuestAccess,
                      child: Column(
                        mainAxisSize: .min,
                        children: [
                          for (final guestAccess in GuestAccess.values)
                            RadioListTile<GuestAccess>.adaptive(
                              enabled:
                                  !controller.guestAccessLoading &&
                                  room.canChangeGuestAccess,
                              title: Text(
                                guestAccess.getLocalizedString(
                                  MatrixLocals(L10n.of(context)),
                                ),
                              ),
                              value: guestAccess,
                            ),
                        ],
                      ),
                    ),
                  Divider(color: theme.dividerColor),
                  if (GrokStyle.isActive)
                    GrokSection(title: L10n.of(context).publicChatAddresses)
                  else
                    ListTile(
                      title: Text(
                        L10n.of(context).publicChatAddresses,
                        style: TextStyle(
                          color: theme.colorScheme.secondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.add_outlined),
                        tooltip: L10n.of(context).createNewAddress,
                        onPressed: controller.addAlias,
                      ),
                    ),
                  if (canonicalAlias.isNotEmpty)
                    GrokStyle.isActive
                        ? _AliasRow(
                            alias: canonicalAlias,
                            isCanonicalAlias: true,
                            onDelete:
                                room.canChangeStateEvent(
                                  EventTypes.RoomCanonicalAlias,
                                )
                                ? () => controller.deleteAlias(canonicalAlias)
                                : null,
                          )
                        : _AliasListTile(
                            alias: canonicalAlias,
                            isCanonicalAlias: true,
                            onDelete:
                                room.canChangeStateEvent(
                                  EventTypes.RoomCanonicalAlias,
                                )
                                ? () => controller.deleteAlias(canonicalAlias)
                                : null,
                          ),
                  for (final alias in altAliases)
                    GrokStyle.isActive
                        ? _AliasRow(
                            alias: alias,
                            onDelete:
                                room.canChangeStateEvent(
                                  EventTypes.RoomCanonicalAlias,
                                )
                                ? () => controller.deleteAlias(alias)
                                : null,
                          )
                        : _AliasListTile(
                            alias: alias,
                            onDelete:
                                room.canChangeStateEvent(
                                  EventTypes.RoomCanonicalAlias,
                                )
                                ? () => controller.deleteAlias(alias)
                                : null,
                          ),
                  FutureBuilder(
                    future: room.client.getLocalAliases(room.id),
                    builder: (context, snapshot) {
                      final localAddresses = snapshot.data;
                      if (localAddresses == null) {
                        return const SizedBox.shrink();
                      }
                      localAddresses.remove(room.canonicalAlias);
                      localAddresses.removeWhere(altAliases.contains);
                      return Column(
                        mainAxisSize: .min,
                        children: [
                          for (final alias in localAddresses)
                            GrokStyle.isActive
                                ? _AliasRow(
                                    alias: alias,
                                    published: false,
                                    onDelete: () =>
                                        controller.deleteAlias(alias),
                                  )
                                : _AliasListTile(
                                    alias: alias,
                                    published: false,
                                    onDelete: () =>
                                        controller.deleteAlias(alias),
                                  ),
                        ],
                      );
                    },
                  ),
                  if (GrokStyle.isActive)
                    GrokRow(
                      icon: Icons.add_outlined,
                      title: L10n.of(context).createNewAddress,
                      onTap: controller.addAlias,
                    ),
                  Divider(color: theme.dividerColor),
                  FutureBuilder(
                    future: room.client.getRoomVisibilityOnDirectory(room.id),
                    builder: (context, snapshot) => GrokStyle.isActive
                        ? GrokRow(
                            icon: Icons.travel_explore_outlined,
                            title: L10n.of(context)
                                .chatCanBeDiscoveredViaSearchOnServer(
                                  room.client.userID!.domain!,
                                ),
                            titleMaxLines: 3,
                            chevron: false,
                            verticalPadding: GrokStyle.switchRowVerticalPadding,
                            trailing: Switch.adaptive(
                              value: snapshot.data == Visibility.public,
                              onChanged:
                                  controller.setChatVisibilityOnDirectory,
                            ),
                          )
                        : SwitchListTile.adaptive(
                            value: snapshot.data == Visibility.public,
                            title: Text(
                              L10n.of(
                                context,
                              ).chatCanBeDiscoveredViaSearchOnServer(
                                room.client.userID!.domain!,
                              ),
                            ),
                            onChanged: controller.setChatVisibilityOnDirectory,
                          ),
                  ),
                ],
                if (GrokStyle.isActive) ...[
                  Divider(color: theme.dividerColor),
                  GrokSection(title: L10n.of(context).advancedConfigs),
                ],
                GrokStyle.isActive
                    ? GrokRow(
                        icon: Icons.tag,
                        title: L10n.of(context).globalChatId,
                        subtitle: room.id,
                        trailing: IconButton(
                          icon: const Icon(Icons.copy_outlined),
                          onPressed: () => FluffyShare.share(room.id, context),
                        ),
                      )
                    : ListTile(
                        title: Text(L10n.of(context).globalChatId),
                        subtitle: SelectableText(room.id),
                        trailing: IconButton(
                          icon: const Icon(Icons.copy_outlined),
                          onPressed: () => FluffyShare.share(room.id, context),
                        ),
                      ),
                GrokStyle.isActive
                    ? GrokRow(
                        icon: Icons.info_outline,
                        title: L10n.of(context).roomVersion,
                        subtitle: roomVersion ?? 'Unknown',
                        trailing: room.canSendEvent(EventTypes.RoomTombstone)
                            ? IconButton(
                                icon: const Icon(Icons.upgrade_outlined),
                                onPressed: controller.updateRoomAction,
                              )
                            : null,
                      )
                    : ListTile(
                        title: Text(L10n.of(context).roomVersion),
                        subtitle: SelectableText(roomVersion ?? 'Unknown'),
                        trailing: room.canSendEvent(EventTypes.RoomTombstone)
                            ? IconButton(
                                icon: const Icon(Icons.upgrade_outlined),
                                onPressed: controller.updateRoomAction,
                              )
                            : null,
                      ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AccessChoice extends StatelessWidget {
  final String title;
  final bool selected;
  final VoidCallback? onTap;

  const _AccessChoice({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: selected,
    enabled: onTap != null,
    child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: GrokRow(
        title: title,
        titleMaxLines: 3,
        chevron: false,
        onTap: onTap,
        trailing: selected ? const Icon(Icons.check) : null,
      ),
    ),
  );
}

/// One address of the room: the alias itself, linked, and the control that
/// publishes or removes it.
class _AliasRow extends StatelessWidget {
  final String alias;
  final void Function()? onDelete;
  final bool isCanonicalAlias;
  final bool published;

  const _AliasRow({
    required this.alias,
    required this.onDelete,
    this.isCanonicalAlias = false,
    this.published = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return GrokRow(
      icon: isCanonicalAlias ? Icons.star_outline : Icons.link_outlined,
      title: alias,
      titleMaxLines: 1,
      chevron: false,
      trailing: onDelete != null
          ? IconButton(
              icon: const Icon(Icons.delete_outlined),
              color: theme.colorScheme.error,
              onPressed: onDelete,
            )
          : null,
    );
  }
}

/// The classic list row of an address of the room: the stock Material tile
/// with the alias linked in the theme accent and the canonical one starred.
class _AliasListTile extends StatelessWidget {
  const _AliasListTile({
    required this.alias,
    required this.onDelete,
    this.isCanonicalAlias = false,
    this.published = true,
  });

  final String alias;
  final void Function()? onDelete;
  final bool isCanonicalAlias;
  final bool published;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListTile(
      leading: isCanonicalAlias
          ? const Icon(Icons.star)
          : const Icon(Icons.link_outlined),
      title: InkWell(
        onTap: () => FluffyShare.share('https://matrix.to/#/$alias', context),
        child: SelectableText(
          alias,
          style: TextStyle(
            decoration: TextDecoration.underline,
            decorationColor: theme.colorScheme.primary,
            color: theme.colorScheme.primary,
            fontSize: 14,
          ),
        ),
      ),
      trailing: onDelete != null
          ? IconButton(
              color: theme.colorScheme.error,
              icon: const Icon(Icons.delete_outlined),
              onPressed: onDelete,
            )
          : null,
    );
  }
}

extension JoinRulesDisplayString on JoinRules {
  String localizedString(L10n l10n, Set<Room> spaceParents) {
    switch (this) {
      case JoinRules.public:
        return l10n.anyoneCanJoin;
      case JoinRules.invite:
        return l10n.invitedUsersOnly;
      case JoinRules.knock:
        return l10n.usersMustKnock;
      case JoinRules.private:
        return l10n.noOneCanJoin;
      case JoinRules.restricted:
        return l10n.spaceMemberOf(
          spaceParents
              .map((space) => space.getLocalizedDisplayname(MatrixLocals(l10n)))
              .join(', '),
        );
      case JoinRules.knockRestricted:
        return l10n.spaceMemberOfCanKnock(
          spaceParents
              .map((space) => space.getLocalizedDisplayname(MatrixLocals(l10n)))
              .join(', '),
        );
    }
  }
}
