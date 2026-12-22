// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/invitation_selection/invitation_selection.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/grok_search_results.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/adaptive_dialogs/user_dialog.dart';

class InvitationSelectionView extends StatelessWidget {
  final InvitationSelectionController controller;

  const InvitationSelectionView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final room = Matrix.of(
      context,
    ).client.getRoomById(RoomId(controller.widget.roomId));
    if (room == null) {
      // The classic style keeps the stock error page it always had.
      if (!GrokStyle.isActive) {
        return Scaffold(
          appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
          body: Center(
            child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
          ),
        );
      }
      return GrokPage(
        title: L10n.of(context).oopsSomethingWentWrong,
        body: GrokEmptyState(
          icon: Icons.error_outline,
          title: L10n.of(context).youAreNoLongerParticipatingInThisChat,
        ),
      );
    }

    final groupName = room.name.isEmpty ? L10n.of(context).group : room.name;
    final theme = Theme.of(context);

    final results = StreamBuilder<Object>(
      stream: room.client.onRoomState.stream.where(
        (update) => update.roomId == room.id,
      ),
      builder: (context, snapshot) {
        final participants = {
          for (final user in room.getParticipants()) user.id: user.membership,
        };
        if (controller.foundProfiles.isNotEmpty) {
          // The classic style keeps the stock list of invite tiles.
          if (!GrokStyle.isActive) {
            return ListView.builder(
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              itemCount: controller.foundProfiles.length,
              itemBuilder: (BuildContext context, int i) => _InviteContactRow(
                profile: controller.foundProfiles[i],
                membership: participants[controller.foundProfiles[i].userId],
                onTap: () => controller.inviteAction(
                  context,
                  controller.foundProfiles[i].userId,
                  controller.foundProfiles[i].displayName ??
                      controller.foundProfiles[i].userId.localpart,
                ),
              ),
            );
          }
          return ListView(
            shrinkWrap: GrokStyle.isActive,
            physics: GrokStyle.isActive
                ? const NeverScrollableScrollPhysics()
                : null,
            children: [
              GrokColumn(
                children: [
                  for (final profile in controller.foundProfiles)
                    _InviteContactRow(
                      profile: profile,
                      membership: participants[profile.userId],
                      onTap: () => controller.inviteAction(
                        context,
                        profile.userId,
                        profile.displayName ?? profile.userId.localpart,
                      ),
                    ),
                ],
              ),
            ],
          );
        }
        return FutureBuilder<List<User>>(
          future: controller.getContacts(context),
          builder: (BuildContext context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              );
            }
            final contacts = snapshot.data!;
            // The classic style lists the contacts as stock tiles and shows
            // nothing extra when the list is empty.
            if (!GrokStyle.isActive) {
              return ListView.builder(
                physics: const NeverScrollableScrollPhysics(),
                shrinkWrap: true,
                itemCount: contacts.length,
                itemBuilder: (BuildContext context, int i) => _InviteContactRow(
                  user: contacts[i],
                  profile: Profile(
                    avatarUrl: contacts[i].avatarUrl,
                    displayName:
                        contacts[i].displayName ?? contacts[i].id.localpart,
                    userId: contacts[i].id,
                  ),
                  membership: participants[contacts[i].id],
                  onTap: () => controller.inviteAction(
                    context,
                    contacts[i].id,
                    contacts[i].displayName ?? contacts[i].id.localpart,
                  ),
                ),
              );
            }
            if (contacts.isEmpty) {
              return GrokEmptyState(
                icon: Icons.person_search_outlined,
                title: L10n.of(context).nothingFound,
              );
            }
            return ListView(
              shrinkWrap: GrokStyle.isActive,
              physics: GrokStyle.isActive
                  ? const NeverScrollableScrollPhysics()
                  : null,
              children: [
                GrokColumn(
                  children: [
                    for (final contact in contacts)
                      _InviteContactRow(
                        user: contact,
                        profile: Profile(
                          avatarUrl: contact.avatarUrl,
                          displayName:
                              contact.displayName ?? contact.id.localpart,
                          userId: contact.id,
                        ),
                        membership: participants[contact.id],
                        onTap: () => controller.inviteAction(
                          context,
                          contact.id,
                          contact.displayName ?? contact.id.localpart,
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    // The classic style keeps the search field inside the scrolling body.
    if (!GrokStyle.isActive) {
      return Scaffold(
        appBar: AppBar(
          leading: const Center(child: BackButton()),
          titleSpacing: 0,
          title: Text(L10n.of(context).inviteContact),
        ),
        body: MaxWidthBody(
          innerPadding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: TextField(
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: theme.colorScheme.secondaryContainer,
                    border: OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    hintStyle: TextStyle(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.normal,
                    ),
                    hintText: L10n.of(context).inviteContactToGroup(groupName),
                    prefixIcon: controller.loading
                        ? const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: 10.0,
                              horizontal: 12,
                            ),
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                              ),
                            ),
                          )
                        : const Icon(Icons.search_outlined),
                  ),
                  onChanged: controller.searchUserWithCoolDown,
                ),
              ),
              results,
            ],
          ),
        ),
      );
    }

    return GrokPage(
      title: L10n.of(context).inviteContact,
      scrollBehindHeader: GrokStyle.isActive,
      body: MaxWidthBody(
        withScrolling: false,
        child: GrokSearchResults(
          search: GrokSearchField(
            textInputAction: TextInputAction.search,
            hintText: L10n.of(context).inviteContactToGroup(groupName),
            leading: controller.loading
                ? const Padding(
                    padding: EdgeInsets.all(10.0),
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    ),
                  )
                : null,
            onChanged: controller.searchUserWithCoolDown,
          ),
          results: results,
        ),
      ),
    );
  }
}

/// One contact that can be invited to the room, with the invitation rendered as
/// a trailing pill instead of a stock text button.
class _InviteContactRow extends StatelessWidget implements GrokRowInset {
  final Profile profile;
  final User? user;
  final Membership? membership;
  final void Function() onTap;

  const _InviteContactRow({
    required this.profile,
    this.user,
    required this.membership,
    required this.onTap,
  });

  /// The hairline above a contact starts under the name, not the avatar.
  @override
  double? get grokDividerInset => GrokStyle.avatarRowDividerInset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final name = profile.displayName ?? profile.userId.localpart;
    final statusLabel = membership == Membership.invite
        ? l10n.invited
        : l10n.participant;

    // The classic style keeps the stock tile, whose invitation sits in a
    // trailing text button and whose row itself is not tappable.
    if (!GrokStyle.isActive) {
      return ListTile(
        leading: Avatar(
          mxContent: profile.avatarUrl,
          name: profile.displayName,
          presenceUserId: profile.userId,
          onTap: () => UserDialog.show(context: context, profile: profile),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          profile.userId,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: theme.colorScheme.secondary),
        ),
        trailing: TextButton(
          onPressed: membership == null ? onTap : null,
          child: Text(membership == null ? l10n.invite : statusLabel),
        ),
      );
    }

    return GrokRow(
      leading: Avatar(
        mxContent: profile.avatarUrl,
        name: profile.displayName,
        presenceUserId: profile.userId,
        onTap: () => UserDialog.show(context: context, profile: profile),
      ),
      title: name,
      subtitle: profile.userId,
      chevron: false,
      verticalPadding: GrokStyle.avatarRowVerticalPadding,
      dividerInset: GrokStyle.avatarRowDividerInset,
      onTap: membership == null ? onTap : null,
      trailing: membership != null
          ? Text(
              statusLabel,
              style: TextStyle(fontSize: 14, color: theme.grokSubtitleColor),
            )
          : Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(26),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                l10n.invite,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
    );
  }
}
