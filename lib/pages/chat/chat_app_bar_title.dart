// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/sync_status_localization.dart';
import 'package:fluffychat/utils/verified_room_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/presence_builder.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ChatAppBarTitle extends StatelessWidget {
  final ChatController controller;
  const ChatAppBarTitle(this.controller, {super.key});

  /// Grok caps the title pill so a long room name cannot swallow the header.
  static const double _maxChipWidth = 264.0;

  /// A room where the second line is worth keeping: Grok only shows a single
  /// line because its chats always have exactly one Bot, so rooms with more
  /// than two members keep the participant count and the topic.
  bool get _isGroup {
    final room = controller.room;
    final count =
        room.summary.mJoinedMemberCount ?? room.getParticipants().length;
    return count > 2;
  }

  @override
  Widget build(BuildContext context) {
    final room = controller.room;
    if (controller.selectedEvents.isNotEmpty) {
      return Text(
        controller.selectedEvents.length.toString(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.onTertiaryContainer,
        ),
      );
    }

    final theme = Theme.of(context);
    final isGrok = FluffyThemes.isGrokHeader(context);
    final onTap = room.membership != .join
        ? null
        : () => FluffyThemes.isThreeColumnMode(context)
              ? controller.toggleDisplayChatDetailsColumn()
              : context.go('/rooms/${room.id}/details');

    final avatar = Hero(
      tag: 'content_banner',
      child: Avatar(
        mxContent: room.avatar,
        name: room.getLocalizedDisplayname(MatrixLocals(L10n.of(context))),
        size: FluffyThemes.headerAvatarSize,
      ),
    );

    if (isGrok) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxChipWidth),
          child: ChatAppBarChip(
            onTap: onTap,
            child: Row(
              mainAxisSize: .min,
              spacing: 8,
              children: [
                avatar,
                Flexible(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    children: [
                      _buildName(context, theme),
                      if (_isGroup) _buildSubtitle(context),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return InkWell(
      hoverColor: Colors.transparent,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      onTap: onTap,
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [_buildName(context, theme), _buildSubtitle(context)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildName(BuildContext context, ThemeData theme) {
    final room = controller.room;
    final isGrok = FluffyThemes.isGrokHeader(context);
    final name = room.getLocalizedDisplayname(MatrixLocals(L10n.of(context)));
    return Row(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        if (room.allUsersVerified)
          Icon(
            Icons.verified,
            color: isGrok ? theme.headerIconColor : theme.colorScheme.primary,
            size: 16,
          ),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              color: isGrok ? theme.headerIconColor : null,
              fontWeight: isGrok ? FontWeight.w600 : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubtitle(BuildContext context) {
    final room = controller.room;
    final theme = Theme.of(context);
    final isGrok = FluffyThemes.isGrokHeader(context);
    return StreamBuilder(
      stream: room.client.onSyncStatus.stream,
      builder: (context, snapshot) {
        final status =
            room.client.onSyncStatus.value ??
            const SyncStatusUpdate(SyncStatus.waitingForResponse);
        final synced =
            FluffyThemes.isColumnMode(context) ||
            (room.client.onSync.value != null &&
                status.status != SyncStatus.error &&
                room.client.prevBatch != null);
        // A sync problem is the one line worth keeping in a 1:1 chat: it
        // explains why nothing new arrives.
        if (synced && isGrok && !_isGroup) return const SizedBox.shrink();
        final style = TextStyle(
          fontSize: 11,
          color: isGrok ? theme.headerIconColor.withAlpha(150) : null,
        );
        return AnimatedSize(
          duration: FluffyThemes.animationDuration,
          child: synced
              ? room.isDirectChat
                    ? PresenceBuilder(
                        userId: room.directChatMatrixID,
                        builder: (context, presence) {
                          final statusMessage = presence?.statusMsg?.trim();

                          final lastActiveTimestamp =
                              presence?.lastActiveTimestamp;

                          final texts = [
                            if (presence?.currentlyActive == true)
                              L10n.of(context).currentlyActive
                            else if (lastActiveTimestamp != null)
                              L10n.of(context).lastActiveAgo(
                                lastActiveTimestamp.localizedTimeShort(context),
                              ),
                            ?statusMessage,
                          ];
                          final text = texts.join(' ◦ ');
                          if (text.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          return Text(text, style: style);
                        },
                      )
                    : Row(
                        mainAxisSize: isGrok ? .min : .max,
                        children: [
                          if (room.summary.mJoinedMemberCount != null)
                            Text(
                              L10n.of(context).countParticipants(
                                (room.summary.mJoinedMemberCount ?? 1) +
                                    (room.summary.mInvitedMemberCount ?? 0),
                              ),
                              maxLines: 1,
                              style: style,
                            ),
                          if (room.topic.isNotEmpty) ...[
                            Text(' ◦ ', style: style),
                            if (isGrok)
                              Flexible(
                                child: Text(
                                  room.topic,
                                  style: style,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              )
                            else
                              Expanded(
                                child: Text(
                                  room.topic,
                                  style: style,
                                  maxLines: 1,
                                ),
                              ),
                          ],
                        ],
                      )
              : Row(
                  children: [
                    SizedBox.square(
                      dimension: 10,
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 1,
                        value: status.progress,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        status.calcLocalizedString(context),
                        style: TextStyle(
                          fontSize: 12,
                          color: isGrok ? theme.headerIconColor : null,
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
