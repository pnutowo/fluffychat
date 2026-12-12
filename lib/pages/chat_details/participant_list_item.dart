// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/member_actions_popup_menu_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ParticipantListItem extends StatelessWidget implements GrokRowInset {
  final User user;

  const ParticipantListItem(this.user, {super.key});

  /// The hairline above a member starts under the name, not under the avatar.
  @override
  double? get grokDividerInset => GrokStyle.avatarRowDividerInset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final membershipBatch = switch (user.membership) {
      Membership.ban => L10n.of(context).banned,
      Membership.invite => L10n.of(context).invited,
      Membership.join => null,
      Membership.knock => L10n.of(context).knocking,
      Membership.leave => L10n.of(context).leftTheChat,
    };

    final permissionBatch = switch (user.powerLevel.role) {
      PowerLevelRole.user => null,
      PowerLevelRole.moderator => L10n.of(context).moderator,
      PowerLevelRole.admin => L10n.of(context).admin,
      PowerLevelRole.owner => L10n.of(context).owner,
    };

    final isAdminOrOwner =
        user.powerLevel.role == PowerLevelRole.admin ||
        user.powerLevel.role == PowerLevelRole.owner;
    final isVerified =
        user.room.client.userDeviceKeys[user.id]?.masterKey?.verified == true;
    void onTap() => showMemberActionsPopupMenu(context: context, user: user);
    final avatar = Opacity(
      opacity: user.membership == Membership.join ? 1 : 0.5,
      child: Avatar(
        mxContent: user.avatarUrl,
        name: user.calcDisplayname(),
        presenceUserId: user.stateKey,
      ),
    );
    if (!GrokStyle.isActive) {
      return ListTile(
        onTap: onTap,
        title: Row(
          children: <Widget>[
            if (isVerified)
              Padding(
                padding: const EdgeInsets.only(right: 2.0),
                child: Icon(
                  Icons.verified,
                  color: theme.colorScheme.primary,
                  size: 16,
                ),
              ),
            Expanded(
              child: Text(
                user.calcDisplayname(),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (permissionBatch != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isAdminOrOwner
                      ? theme.colorScheme.tertiary
                      : theme.colorScheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                ),
                child: Text(
                  permissionBatch,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isAdminOrOwner
                        ? theme.colorScheme.onTertiary
                        : theme.colorScheme.onTertiaryContainer,
                  ),
                ),
              ),
            membershipBatch == null
                ? const SizedBox.shrink()
                : Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 8,
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        membershipBatch,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
          ],
        ),
        subtitle: Text(user.id, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: avatar,
      );
    }

    final badges = <Widget>[
      if (permissionBatch != null)
        _Badge(
          label: permissionBatch,
          background: isAdminOrOwner
              ? theme.colorScheme.tertiary
              : theme.colorScheme.tertiaryContainer,
          foreground: isAdminOrOwner
              ? theme.colorScheme.onTertiary
              : theme.colorScheme.onTertiaryContainer,
        ),
      if (membershipBatch != null)
        _Badge(
          label: membershipBatch,
          background: theme.colorScheme.secondaryContainer,
          foreground: theme.colorScheme.onSecondaryContainer,
        ),
    ];

    return GrokRow(
      leading: avatar,
      title: user.calcDisplayname(),
      subtitle: user.id,
      chevron: false,
      verticalPadding: GrokStyle.avatarRowVerticalPadding,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (isVerified)
            Icon(Icons.verified, color: theme.colorScheme.primary, size: 16),
          ...badges,
        ],
      ),
    );
  }
}

/// The Grok pill marking a member's role or membership state. Classic mode uses
/// the pill sizes of the upstream page instead.
class _Badge extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _Badge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
      ),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: foreground),
      ),
    );
  }
}
