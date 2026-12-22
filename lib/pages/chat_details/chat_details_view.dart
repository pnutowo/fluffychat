// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:fluffychat/pages/chat_details/chat_details.dart';
import 'package:fluffychat/pages/chat_details/participant_list_item.dart';
import 'package:fluffychat/pages/settings/settings.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/verified_room_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/chat_settings_popup_menu.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../utils/url_launcher.dart';
import '../../widgets/mxc_image_viewer.dart';
import '../../widgets/qr_code_viewer.dart';

class ChatDetailsView extends StatelessWidget {
  final ChatDetailsController controller;

  const ChatDetailsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return _buildClassic(context);
    }

    final theme = Theme.of(context);

    final room = Matrix.of(
      context,
    ).client.getRoomById(RoomId(controller.roomId!));
    if (room == null) {
      return GrokPage(
        title: L10n.of(context).oopsSomethingWentWrong,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
          ),
        ),
      );
    }

    final directChatMatrixID = room.directChatMatrixID;

    return StreamBuilder(
      stream: room.client.onRoomState.stream.where(
        (update) => update.roomId == room.id,
      ),
      builder: (context, snapshot) {
        var members = room.getParticipants().toList()
          ..sort((b, a) => a.powerLevel.level.compareTo(b.powerLevel.level));
        members = members.take(10).toList();
        final actualMembersCount =
            (room.summary.mInvitedMemberCount ?? 0) +
            (room.summary.mJoinedMemberCount ?? 0);
        final canRequestMoreMembers = members.length < actualMembersCount;
        final displayname = room.getLocalizedDisplayname(
          MatrixLocals(L10n.of(context)),
        );

        return GrokPage(
          title: L10n.of(context).chatDetails,
          scrollBehindHeader: true,
          leading: controller.widget.embeddedCloseButton,
          actions: [
            if (room.canonicalAlias.isNotEmpty)
              GrokHeaderAction(
                icon: Icons.qr_code_rounded,
                tooltip: L10n.of(context).share,
                onTap: () => showQrCodeViewer(context, room.canonicalAlias),
              )
            else if (directChatMatrixID != null)
              GrokHeaderAction(
                icon: Icons.qr_code_rounded,
                tooltip: L10n.of(context).share,
                onTap: () => showQrCodeViewer(context, directChatMatrixID),
              ),
            if (controller.widget.embeddedCloseButton == null)
              GrokStyle.isActive
                  ? ChatAppBarChip.icon(
                      icon: ChatSettingsPopupMenu(
                        room,
                        false,
                        // The popup owns the tap handling, so it fills the
                        // whole chip to keep the 44dp touch target.
                        child: SizedBox.square(
                          dimension: FluffyThemes.headerChipHeight,
                          child: Icon(
                            Icons.more_horiz,
                            color: theme.headerIconColor,
                            size: 24,
                          ),
                        ),
                      ),
                    )
                  : ChatSettingsPopupMenu(room, false),
          ],
          body: MaxWidthBody(
            scrollBehindGrokHeader: true,
            child: GrokColumn(
              children: <Widget>[
                _ChatDetailsProfile(
                  room: room,
                  displayname: displayname,
                  embedded: controller.widget.embeddedCloseButton != null,
                  canEditName:
                      !room.isDirectChat &&
                      room.canChangeStateEvent(EventTypes.RoomName),
                  onEditName: controller.setDisplaynameAction,
                  onAvatarAction: controller.setAvatarAction,
                  actions: [
                    _DetailsAction(
                      icon: Icons.search,
                      label: L10n.of(context).search,
                      onTap: () => context.go('/rooms/${room.id}/search'),
                    ),
                    _DetailsAction(
                      icon: Icons.emoji_emotions_outlined,
                      label: L10n.of(context).stickers,
                      onTap: () =>
                          context.push('/rooms/${room.id}/details/emotes'),
                    ),
                    StreamBuilder(
                      stream: room.client.onSync.stream.where(
                        (s) =>
                            s.accountData?.any(
                              (data) => data.type == 'm.push_rules',
                            ) ??
                            false,
                      ),
                      builder: (context, _) {
                        final notify =
                            room.pushRuleState == PushRuleState.notify;
                        return _DetailsAction(
                          icon: notify
                              ? Icons.notifications_on_outlined
                              : Icons.notifications_off_outlined,
                          label: notify
                              ? L10n.of(context).mute
                              : L10n.of(context).unmuteChat,
                          onTap: () => showFutureLoadingDialog(
                            context: context,
                            future: () => room.setPushRuleState(
                              notify
                                  ? PushRuleState.mentionsOnly
                                  : PushRuleState.notify,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Divider(color: theme.dividerColor),
                if (room.canChangeStateEvent(EventTypes.RoomTopic) ||
                    room.topic.isNotEmpty)
                  _ChatDetailsTopic(
                    room: room,
                    canEdit: room.canChangeStateEvent(EventTypes.RoomTopic),
                    onEdit: controller.setTopicAction,
                  ),
                if (!room.isDirectChat) ...[
                  Divider(color: theme.dividerColor),
                  GrokRow(
                    icon: Icons.admin_panel_settings_outlined,
                    title: L10n.of(context).accessAndVisibility,
                    subtitle: L10n.of(context).accessAndVisibilityDescription,
                    onTap: () =>
                        context.push('/rooms/${room.id}/details/access'),
                  ),
                  GrokRow(
                    icon: Icons.tune_outlined,
                    title: L10n.of(context).chatPermissions,
                    subtitle: L10n.of(context).whoCanPerformWhichAction,
                    onTap: () =>
                        context.push('/rooms/${room.id}/details/permissions'),
                  ),
                ],
                Divider(color: theme.dividerColor),
                GrokSection(
                  title: L10n.of(context).countParticipants(actualMembersCount),
                ),
                for (final member in members) ParticipantListItem(member),
                if (canRequestMoreMembers)
                  GrokRow(
                    icon: Icons.people_outline,
                    title: L10n.of(context).loadCountMoreParticipants(
                      actualMembersCount - members.length,
                    ),
                    onTap: () => context.push(
                      '/rooms/${controller.roomId!}/details/members',
                    ),
                  ),
                if (!room.isDirectChat && room.canInvite)
                  GrokRow(
                    icon: Icons.person_add_outlined,
                    title: L10n.of(context).invite,
                    onTap: () => context.go('/rooms/${room.id}/invite'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The classic (upstream) details page, restored verbatim from the commit
  /// before the Grok restyling so that classic mode keeps its layout.
  Widget _buildClassic(BuildContext context) {
    final theme = Theme.of(context);

    final room = Matrix.of(
      context,
    ).client.getRoomById(RoomId(controller.roomId!));
    if (room == null) {
      return Scaffold(
        appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
        body: Center(
          child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
        ),
      );
    }

    final directChatMatrixID = room.directChatMatrixID;
    final roomAvatar = room.avatar;

    return StreamBuilder(
      stream: room.client.onRoomState.stream.where(
        (update) => update.roomId == room.id,
      ),
      builder: (context, snapshot) {
        var members = room.getParticipants().toList()
          ..sort((b, a) => a.powerLevel.level.compareTo(b.powerLevel.level));
        members = members.take(10).toList();
        final avatarActions = [
          if (PlatformInfos.isMobile) AvatarAction.camera,
          AvatarAction.file,
          if (room.avatar != null || room.toString().isEmpty)
            AvatarAction.remove,
        ];

        final avatarButtonStyle = IconButton.styleFrom(
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          shadowColor: theme.colorScheme.shadow,
          elevation: 2,
        );
        final actualMembersCount =
            (room.summary.mInvitedMemberCount ?? 0) +
            (room.summary.mJoinedMemberCount ?? 0);
        final canRequestMoreMembers = members.length < actualMembersCount;
        final iconColor = theme.textTheme.bodyLarge!.color;
        final displayname = room.getLocalizedDisplayname(
          MatrixLocals(L10n.of(context)),
        );
        return Scaffold(
          appBar: AppBar(
            leading:
                controller.widget.embeddedCloseButton ??
                const Center(child: BackButton()),
            elevation: theme.appBarTheme.elevation,
            actions: <Widget>[
              if (room.canonicalAlias.isNotEmpty)
                IconButton(
                  tooltip: L10n.of(context).share,
                  icon: const Icon(Icons.qr_code_rounded),
                  onPressed: () =>
                      showQrCodeViewer(context, room.canonicalAlias),
                )
              else if (directChatMatrixID != null)
                IconButton(
                  tooltip: L10n.of(context).share,
                  icon: const Icon(Icons.qr_code_rounded),
                  onPressed: () =>
                      showQrCodeViewer(context, directChatMatrixID),
                ),
              if (controller.widget.embeddedCloseButton == null)
                ChatSettingsPopupMenu(room, false),
            ],
            title: Text(L10n.of(context).chatDetails),
            backgroundColor: theme.appBarTheme.backgroundColor,
          ),
          body: MaxWidthBody(
            child: ListView.builder(
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              itemCount: members.length + 1 + (canRequestMoreMembers ? 1 : 0),
              itemBuilder: (BuildContext context, int i) => i == 0
                  ? Column(
                      crossAxisAlignment: .stretch,
                      children: <Widget>[
                        Center(
                          child: Stack(
                            children: [
                              Hero(
                                tag:
                                    controller.widget.embeddedCloseButton !=
                                        null
                                    ? 'embedded_content_banner'
                                    : 'content_banner',
                                child: Avatar(
                                  mxContent: room.avatar,
                                  name: displayname,
                                  size: Avatar.defaultSize * 2.5,
                                  animated: true,
                                  onTap: roomAvatar != null
                                      ? () => showDialog(
                                          context: context,
                                          builder: (_) =>
                                              MxcImageViewer(roomAvatar),
                                        )
                                      : null,
                                ),
                              ),
                              if (!room.isDirectChat &&
                                  room.canChangeStateEvent(
                                    EventTypes.RoomAvatar,
                                  ))
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: avatarActions.length == 1
                                      ? IconButton(
                                          style: avatarButtonStyle,
                                          tooltip: L10n.of(
                                            context,
                                          ).editRoomAvatar,
                                          onPressed: () =>
                                              controller.setAvatarAction(
                                                avatarActions.single,
                                              ),
                                          icon: const Icon(
                                            Icons.camera_alt_outlined,
                                          ),
                                        )
                                      : PopupMenuButton<AvatarAction>(
                                          style: avatarButtonStyle,
                                          tooltip: L10n.of(
                                            context,
                                          ).editRoomAvatar,
                                          onSelected:
                                              controller.setAvatarAction,
                                          icon: const Icon(
                                            Icons.camera_alt_outlined,
                                          ),
                                          itemBuilder: (context) => [
                                            for (final action in avatarActions)
                                              PopupMenuItem(
                                                value: action,
                                                child: Row(
                                                  mainAxisSize: .min,
                                                  spacing: 12,
                                                  children: [
                                                    Icon(switch (action) {
                                                      AvatarAction.camera =>
                                                        Icons
                                                            .camera_alt_outlined,
                                                      AvatarAction.file =>
                                                        Icons.photo_outlined,
                                                      AvatarAction.remove =>
                                                        Icons.delete_outlined,
                                                    }),
                                                    Text(switch (action) {
                                                      AvatarAction.camera =>
                                                        L10n.of(
                                                          context,
                                                        ).openCamera,
                                                      AvatarAction.file =>
                                                        L10n.of(
                                                          context,
                                                        ).openGallery,
                                                      AvatarAction.remove =>
                                                        L10n.of(context).delete,
                                                    }),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Center(
                            child: TextButton.icon(
                              onPressed:
                                  room.isDirectChat ||
                                      !room.canChangeStateEvent(
                                        EventTypes.RoomName,
                                      )
                                  ? null
                                  : controller.setDisplaynameAction,
                              icon:
                                  room.isDirectChat ||
                                      !room.canChangeStateEvent(
                                        EventTypes.RoomName,
                                      )
                                  ? null
                                  : Icon(Icons.edit_outlined, size: 16),

                              style: TextButton.styleFrom(
                                foregroundColor: theme.colorScheme.onSurface,
                                iconColor: theme.colorScheme.onSurface,
                                disabledForegroundColor:
                                    theme.colorScheme.onSurface,
                              ),
                              label: Row(
                                mainAxisSize: .min,
                                spacing: 4,
                                children: [
                                  if (room.allUsersVerified)
                                    Icon(
                                      Icons.verified,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      size: 18,
                                    ),
                                  Text(
                                    displayname,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.normal,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        StreamBuilder(
                          stream: room.client.onSync.stream.where(
                            (s) =>
                                s.accountData?.any(
                                  (data) => data.type == 'm.push_rules',
                                ) ??
                                false,
                          ),
                          builder: (context, _) => Wrap(
                            alignment: .center,
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              _MainChatDetailsButton(
                                onPressed: () =>
                                    context.go('/rooms/${room.id}/search'),
                                label: L10n.of(context).search,
                                icon: Icons.search,
                              ),
                              _MainChatDetailsButton(
                                onPressed: () => context.push(
                                  '/rooms/${room.id}/details/emotes',
                                ),
                                label: L10n.of(context).stickers,
                                icon: Icons.emoji_emotions_outlined,
                              ),
                              if (room.pushRuleState == PushRuleState.notify)
                                _MainChatDetailsButton(
                                  onPressed: () => showFutureLoadingDialog(
                                    context: context,
                                    future: () => room.setPushRuleState(
                                      PushRuleState.mentionsOnly,
                                    ),
                                  ),
                                  label: L10n.of(context).mute,
                                  icon: Icons.notifications_on_outlined,
                                )
                              else
                                _MainChatDetailsButton(
                                  onPressed: () => showFutureLoadingDialog(
                                    context: context,
                                    future: () => room.setPushRuleState(
                                      PushRuleState.notify,
                                    ),
                                  ),
                                  label: L10n.of(context).unmuteChat,
                                  icon: Icons.notifications_off_outlined,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (room.canChangeStateEvent(EventTypes.RoomTopic) ||
                            room.topic.isNotEmpty) ...[
                          ListTile(
                            title: Text(
                              L10n.of(context).chatDescription,
                              style: TextStyle(
                                color: theme.colorScheme.secondary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            trailing:
                                room.canChangeStateEvent(EventTypes.RoomTopic)
                                ? IconButton(
                                    onPressed: controller.setTopicAction,
                                    tooltip: L10n.of(
                                      context,
                                    ).setChatDescription,
                                    icon: const Icon(Icons.edit_outlined),
                                  )
                                : null,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16.0,
                            ),
                            child: SelectableLinkify(
                              text: room.topic.isEmpty
                                  ? L10n.of(context).noChatDescriptionYet
                                  : room.topic,
                              textScaleFactor: MediaQuery.textScalerOf(
                                context,
                              ).scale(1),
                              options: const LinkifyOptions(humanize: false),
                              linkStyle: const TextStyle(
                                color: Colors.blueAccent,
                                decorationColor: Colors.blueAccent,
                              ),
                              style: TextStyle(
                                fontSize: 14,
                                fontStyle: room.topic.isEmpty
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                color: theme.textTheme.bodyMedium!.color,
                                decorationColor:
                                    theme.textTheme.bodyMedium!.color,
                              ),
                              onOpen: (url) =>
                                  UrlLauncher(context, url.url).launchUrl(),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (!room.isDirectChat) ...[
                          Divider(color: theme.dividerColor),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.surfaceContainer,
                              foregroundColor: iconColor,
                              child: const Icon(
                                Icons.admin_panel_settings_outlined,
                              ),
                            ),
                            title: Text(L10n.of(context).accessAndVisibility),
                            subtitle: Text(
                              L10n.of(context).accessAndVisibilityDescription,
                            ),
                            onTap: () => context.push(
                              '/rooms/${room.id}/details/access',
                            ),
                            trailing: const Icon(Icons.chevron_right_outlined),
                          ),
                          ListTile(
                            title: Text(L10n.of(context).chatPermissions),
                            subtitle: Text(
                              L10n.of(context).whoCanPerformWhichAction,
                            ),
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.surfaceContainer,
                              foregroundColor: iconColor,
                              child: const Icon(Icons.tune_outlined),
                            ),
                            trailing: const Icon(Icons.chevron_right_outlined),
                            onTap: () => context.push(
                              '/rooms/${room.id}/details/permissions',
                            ),
                          ),
                        ],
                        Divider(color: theme.dividerColor),
                        ListTile(
                          title: Text(
                            L10n.of(
                              context,
                            ).countParticipants(actualMembersCount),
                            style: TextStyle(
                              color: theme.colorScheme.secondary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          trailing: !room.isDirectChat && room.canInvite
                              ? TextButton.icon(
                                  icon: Icon(Icons.add),
                                  label: Text(L10n.of(context).invite),
                                  onPressed: () =>
                                      context.go('/rooms/${room.id}/invite'),
                                )
                              : null,
                        ),
                      ],
                    )
                  : i < members.length + 1
                  ? ParticipantListItem(members[i - 1])
                  : ListTile(
                      title: Text(
                        L10n.of(context).loadCountMoreParticipants(
                          (actualMembersCount - members.length),
                        ),
                      ),
                      onTap: () => context.push(
                        '/rooms/${controller.roomId!}/details/members',
                      ),
                      trailing: const Icon(Icons.chevron_right_outlined),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// The header card of the Grok chat details page: the room avatar, its name and
/// the three quick actions, separated from each other by the same hairline that
/// splits the rows of a card.
class _ChatDetailsProfile extends StatelessWidget {
  final Room room;
  final String displayname;

  /// Whether the details are shown beside the conversation instead of on their
  /// own route, which changes the hero tag of the avatar.
  final bool embedded;

  final bool canEditName;
  final VoidCallback onEditName;
  final Future<void> Function(AvatarAction) onAvatarAction;
  final List<Widget> actions;

  const _ChatDetailsProfile({
    required this.room,
    required this.displayname,
    required this.embedded,
    required this.canEditName,
    required this.onEditName,
    required this.onAvatarAction,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roomAvatar = room.avatar;
    final avatarActions = [
      if (PlatformInfos.isMobile) AvatarAction.camera,
      AvatarAction.file,
      if (room.avatar != null || room.toString().isEmpty) AvatarAction.remove,
    ];
    final avatarButtonStyle = IconButton.styleFrom(
      backgroundColor: theme.colorScheme.primaryContainer,
      foregroundColor: theme.colorScheme.onPrimaryContainer,
      shadowColor: theme.colorScheme.shadow,
      elevation: 2,
    );

    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8, bottom: 4),
      child: Column(
        children: [
          Stack(
            children: [
              Hero(
                tag: embedded ? 'embedded_content_banner' : 'content_banner',
                child: Avatar(
                  mxContent: room.avatar,
                  name: displayname,
                  size: Avatar.defaultSize * 2.5,
                  animated: true,
                  onTap: roomAvatar != null
                      ? () => showDialog(
                          context: context,
                          builder: (_) => MxcImageViewer(roomAvatar),
                        )
                      : null,
                ),
              ),
              if (!room.isDirectChat &&
                  room.canChangeStateEvent(EventTypes.RoomAvatar))
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: avatarActions.length == 1
                      ? IconButton(
                          style: avatarButtonStyle,
                          tooltip: L10n.of(context).editRoomAvatar,
                          onPressed: () => onAvatarAction(avatarActions.single),
                          icon: const Icon(Icons.camera_alt_outlined),
                        )
                      : PopupMenuButton<AvatarAction>(
                          style: avatarButtonStyle,
                          tooltip: L10n.of(context).editRoomAvatar,
                          onSelected: onAvatarAction,
                          icon: const Icon(Icons.camera_alt_outlined),
                          itemBuilder: (context) => [
                            for (final action in avatarActions)
                              PopupMenuItem(
                                value: action,
                                child: Row(
                                  mainAxisSize: .min,
                                  spacing: 12,
                                  children: [
                                    Icon(switch (action) {
                                      AvatarAction.camera =>
                                        Icons.camera_alt_outlined,
                                      AvatarAction.file => Icons.photo_outlined,
                                      AvatarAction.remove =>
                                        Icons.delete_outlined,
                                    }),
                                    Text(switch (action) {
                                      AvatarAction.camera => L10n.of(
                                        context,
                                      ).openCamera,
                                      AvatarAction.file => L10n.of(
                                        context,
                                      ).openGallery,
                                      AvatarAction.remove => L10n.of(
                                        context,
                                      ).delete,
                                    }),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (room.allUsersVerified)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Icon(
                      Icons.verified,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                  ),
                Flexible(
                  child: Text(
                    displayname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: (theme.textTheme.headlineSmall ?? const TextStyle())
                        .copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                  ),
                ),
                if (canEditName)
                  IconButton(
                    tooltip: L10n.of(context).changeTheNameOfTheGroup,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    color: theme.grokSubtitleColor,
                    onPressed: onEditName,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8, bottom: 12),
            child: Row(
              children: [
                for (final (index, action) in actions.indexed) ...[
                  if (index > 0)
                    Container(
                      width: GrokStyle.dividerThickness,
                      height: 28,
                      color: theme.grokDividerColor,
                    ),
                  Expanded(child: action),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the quick actions under the room name: an outline icon above a short
/// label, sized so three of them share the card width.
class _DetailsAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _DetailsAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24, color: theme.headerIconColor),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontSize: 13,
                color: theme.grokSubtitleColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The room topic, shown as a row of the card family so it reads like the other
/// details instead of a heading followed by loose text.
class _ChatDetailsTopic extends StatelessWidget {
  final Room room;
  final bool canEdit;
  final VoidCallback onEdit;

  const _ChatDetailsTopic({
    required this.room,
    required this.canEdit,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final topic = room.topic;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: GrokStyle.rowPadding,
        vertical: 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.subject_outlined,
                size: GrokStyle.iconSize,
                color: theme.headerIconColor,
              ),
              const SizedBox(width: GrokStyle.gap),
              Expanded(
                child: Text(
                  L10n.of(context).chatDescription,
                  style: (theme.textTheme.bodyLarge ?? const TextStyle())
                      .copyWith(
                        fontSize: 16,
                        color: theme.colorScheme.onSurface,
                      ),
                ),
              ),
              if (canEdit)
                IconButton(
                  tooltip: L10n.of(context).setChatDescription,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  color: theme.grokSubtitleColor,
                  onPressed: onEdit,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: GrokStyle.iconSize + GrokStyle.gap,
            ),
            child: SelectableLinkify(
              text: topic.isEmpty
                  ? L10n.of(context).noChatDescriptionYet
                  : topic,
              textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
              options: const LinkifyOptions(humanize: false),
              linkStyle: TextStyle(
                color: theme.colorScheme.primary,
                decorationColor: theme.colorScheme.primary,
              ),
              style: TextStyle(
                fontSize: 14,
                fontStyle: topic.isEmpty ? FontStyle.italic : FontStyle.normal,
                color: topic.isEmpty
                    ? theme.grokSubtitleColor
                    : theme.colorScheme.onSurface,
              ),
              onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A quick action of the classic details page: a surface card with an icon and
/// a label, laid out by the [Wrap] above the topic.
class _MainChatDetailsButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String label;
  final IconData icon;

  const _MainChatDetailsButton({
    required this.onPressed,
    required this.label,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppConfig.borderRadius),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Column(
            crossAxisAlignment: .center,
            mainAxisSize: .min,
            children: [
              Icon(icon, color: theme.colorScheme.secondary),
              SizedBox(
                width: 64,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: .ellipsis,
                  textAlign: .center,
                  style: TextStyle(color: theme.colorScheme.secondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
