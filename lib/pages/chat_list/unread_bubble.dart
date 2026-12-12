// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class UnreadBubble extends StatelessWidget {
  final Room room;
  const UnreadBubble({required this.room, super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = room.isUnreadOrInvited;
    final hasNotifications = room.notificationCount > 0;
    final unreadBubbleSize = unread || room.hasNewMessages
        ? room.notificationCount > 0
              ? 20.0
              : 14.0
        : 0.0;
    // The Grok list marks unread rooms with a dark counter, keeping the error
    // red only for the highlights that need an answer.
    final isGrok = GrokStyle.isActive;
    final isHighlight = room.highlightCount > 0;
    return AnimatedContainer(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      height: unreadBubbleSize,
      width: !hasNotifications && !unread && !room.hasNewMessages
          ? 0
          : (unreadBubbleSize - 9) * room.notificationCount.toString().length +
                9,
      decoration: BoxDecoration(
        color: isHighlight
            ? theme.colorScheme.error
            : hasNotifications ||
                  room.markedUnread ||
                  room.membership == .invite
            ? isGrok
                  ? theme.grokSolidColor
                  : theme.colorScheme.primary
            : theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(unreadBubbleSize),
      ),
      child: hasNotifications || room.markedUnread
          ? Text(
              room.notificationCount.toString(),
              style: TextStyle(
                color: isHighlight
                    ? theme.colorScheme.onError
                    : hasNotifications
                    ? isGrok
                          ? theme.onGrokSolidColor
                          : theme.colorScheme.onPrimary
                    : theme.colorScheme.onPrimaryContainer,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              textAlign: .center,
            )
          : const SizedBox.shrink(),
    );
  }
}
