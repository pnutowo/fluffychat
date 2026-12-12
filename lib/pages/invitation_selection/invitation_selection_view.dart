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
    ).client.getRoomById(controller.widget.roomId);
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
        final participants = room
            .getParticipants()
            .map((user) => user.id)
            .toSet();
        if (controller.foundProfiles.isNotEmpty) {
          // The classic style keeps the stock list of invite tiles.
          if (!GrokStyle.isActive) {
            return ListView.builder(
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              itemCount: controller.foundProfiles.length,
              itemBuilder: (BuildContext context, int i) => _InviteContactRow(
                profile: controller.foundProfiles[i],
                isMember: participants.contains(
                  controller.foundProfiles[i].userId,
                ),
                onTap: () => controller.inviteAction(
                  context,
                  controller.foundProfiles[i].userId,
                  controller.foundProfiles[i].displayName ??
                      controller.foundProfiles[i].userId.localpart ??
                      L10n.of(context).user,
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
                      isMember: participants.contains(profile.userId),
                      onTap: () => controller.inviteAction(
                        context,
                        profile.userId,
                        profile.displayName ??
                            profile.userId.localpart ??
                            L10n.of(context).user,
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
                  profile: Profile(
                    avatarUrl: contacts[i].avatarUrl,
                    displayName:
                        contacts[i].displayName ??
                        contacts[i].id.localpart ??
                        L10n.of(context).user,
                    userId: contacts[i].id,
                  ),
                  isMember: participants.contains(contacts[i].id),
                  onTap: () => controller.inviteAction(
                    context,
                    contacts[i].id,
                    contacts[i].displayName ??
                        contacts[i].id.localpart ??
                        L10n.of(context).user,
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
                        profile: Profile(
                          avatarUrl: contact.avatarUrl,
                          displayName:
                              contact.displayName ??
                              contact.id.localpart ??
                              L10n.of(context).user,
                          userId: contact.id,
                        ),
                        isMember: participants.contains(contact.id),
                        onTap: () => controller.inviteAction(
                          context,
                          contact.id,
                          contact.displayName ??
                              contact.id.localpart ??
                              L10n.of(context).user,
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
  final bool isMember;
  final void Function() onTap;

  const _InviteContactRow({
    required this.profile,
    required this.isMember,
    required this.onTap,
  });

  /// The hairline above a contact starts under the name, not the avatar.
  @override
  double? get grokDividerInset => GrokStyle.avatarRowDividerInset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final name = profile.displayName ?? profile.userId.localpart ?? l10n.user;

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
          onPressed: isMember ? null : onTap,
          child: Text(isMember ? l10n.participant : l10n.invite),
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
      onTap: isMember ? null : onTap,
      trailing: isMember
          ? Text(
              l10n.participant,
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
