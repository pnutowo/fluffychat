// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/new_private_chat/new_private_chat.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/grok_search_results.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../../widgets/qr_code_viewer.dart';

class NewPrivateChatView extends StatelessWidget {
  final NewPrivateChatController controller;

  const NewPrivateChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final searchResponse = controller.searchResponse;
    final userId = Matrix.of(context).client.userID!;

    // The classic style keeps the stock search field, with the magnifying glass
    // as its default leading icon.
    final searchField = GrokStyle.isActive
        ? GrokSearchField(
            controller: controller.controller,
            onChanged: controller.searchUsers,
            hintText: L10n.of(context).searchForUsers,
            leading: searchResponse == null
                ? null
                : FutureBuilder(
                    future: searchResponse,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.all(10.0),
                          child: SizedBox.square(
                            dimension: 24,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 1,
                            ),
                          ),
                        );
                      }
                      return Icon(
                        Icons.search_outlined,
                        size: GrokStyle.iconSize,
                        color: theme.composerIconColor,
                      );
                    },
                  ),
            trailing: controller.controller.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear_outlined),
                    onPressed: () {
                      controller.controller.clear();
                      controller.searchUsers();
                    },
                  ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: TextField(
              controller: controller.controller,
              onChanged: controller.searchUsers,
              decoration: InputDecoration(
                hintText: L10n.of(context).searchForUsers,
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
                prefixIcon: searchResponse == null
                    ? const Icon(Icons.search_outlined)
                    : FutureBuilder(
                        future: searchResponse,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
                            return const Padding(
                              padding: EdgeInsets.all(10.0),
                              child: SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 1,
                                ),
                              ),
                            );
                          }
                          return const Icon(Icons.search_outlined);
                        },
                      ),
                suffixIcon: controller.controller.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_outlined),
                        onPressed: () {
                          controller.controller.clear();
                          controller.searchUsers();
                        },
                      ),
              ),
            ),
          );

    final qrView = PrettyQrView.data(
      data: 'https://matrix.to/#/$userId',
      decoration: PrettyQrDecoration(
        shape: PrettyQrSmoothSymbol(
          roundFactor: 1,
          color: theme.colorScheme.primary,
        ),
      ),
    );

    final results = AnimatedSwitcher(
      duration: FluffyThemes.animationDuration,
      child: searchResponse == null
          ? ListView(
              shrinkWrap: GrokStyle.isActive,
              physics: GrokStyle.isActive
                  ? const NeverScrollableScrollPhysics()
                  : null,
              children: [
                GrokStyle.isActive
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: GrokStyle.cardMargin,
                          end: GrokStyle.cardMargin,
                          bottom: 8,
                        ),
                        child: Text(
                          '${L10n.of(context).yourGlobalUserIdIs} $userId',
                          style: TextStyle(
                            color: theme.grokSubtitleColor,
                            fontSize: 12,
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18.0),
                        child: SelectableText.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: L10n.of(context).yourGlobalUserIdIs,
                              ),
                              TextSpan(
                                text: Matrix.of(context).client.userID,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            color: theme.colorScheme.onSurface,
                            fontSize: 12,
                          ),
                        ),
                      ),
                if (!GrokStyle.isActive) const SizedBox(height: 8),
                GrokColumn(
                  children: [
                    GrokRow(
                      leading: GrokStyle.isActive
                          ? null
                          : CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onSecondaryContainer,
                              child: Icon(Icons.adaptive.share_outlined),
                            ),
                      icon: Icons.adaptive.share_outlined,
                      title: L10n.of(context).shareInviteLink,
                      onTap: controller.inviteAction,
                    ),
                    GrokRow(
                      leading: GrokStyle.isActive
                          ? null
                          : CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.tertiaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onTertiaryContainer,
                              child: const Icon(Icons.group_add_outlined),
                            ),
                      icon: Icons.group_add_outlined,
                      title: L10n.of(context).createGroup,
                      onTap: () => context.push('/rooms/newgroup'),
                    ),
                    GrokRow(
                      leading: GrokStyle.isActive
                          ? null
                          : CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onPrimaryContainer,
                              child: const Icon(Icons.workspaces_outlined),
                            ),
                      icon: Icons.workspaces_outlined,
                      title: L10n.of(context).createNewSpace,
                      onTap: () => context.push('/rooms/newspace'),
                    ),
                    if (PlatformInfos.isMobile)
                      GrokRow(
                        leading: GrokStyle.isActive
                            ? null
                            : CircleAvatar(
                                backgroundColor:
                                    theme.colorScheme.primaryFixedDim,
                                foregroundColor:
                                    theme.colorScheme.onPrimaryFixed,
                                child: const Icon(
                                  Icons.qr_code_scanner_outlined,
                                ),
                              ),
                        icon: Icons.qr_code_scanner_outlined,
                        title: L10n.of(context).scanQrCode,
                        onTap: controller.openScannerAction,
                      ),
                  ],
                ),
                GrokStyle.isActive
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(
                          top: 24,
                          bottom: 8,
                        ),
                        child: GrokCard(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () =>
                                        showQrCodeViewer(context, userId),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 200,
                                      ),
                                      child: qrView,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 64.0,
                            vertical: 24.0,
                          ),
                          child: Material(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppConfig.borderRadius,
                              ),
                              side: BorderSide(
                                width: 3,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            color: Colors.transparent,
                            clipBehavior: Clip.hardEdge,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                AppConfig.borderRadius,
                              ),
                              onTap: () => showQrCodeViewer(context, userId),
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 200,
                                  ),
                                  child: qrView,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ],
            )
          : FutureBuilder(
              future: searchResponse,
              builder: (context, snapshot) {
                final result = snapshot.data;
                final error = snapshot.error;
                if (error != null) {
                  // The classic style keeps its plain centred error message.
                  if (!GrokStyle.isActive) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          error.toLocalizedString(context),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: controller.searchUsers,
                          icon: const Icon(Icons.refresh_outlined),
                          label: Text(L10n.of(context).tryAgain),
                        ),
                      ],
                    );
                  }
                  return GrokEmptyState(
                    icon: Icons.error_outline,
                    title: error.toLocalizedString(context),
                    action: OutlinedButton.icon(
                      onPressed: controller.searchUsers,
                      icon: const Icon(Icons.refresh_outlined),
                      label: Text(L10n.of(context).tryAgain),
                    ),
                  );
                }
                if (result == null) {
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                }
                if (result.isEmpty) {
                  // The classic style keeps its plain search icon and hint.
                  if (!GrokStyle.isActive) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.search_outlined, size: 86),
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Text(
                            L10n.of(
                              context,
                            ).noUsersFoundWithQuery(controller.controller.text),
                            style: TextStyle(color: theme.colorScheme.primary),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    );
                  }
                  return GrokEmptyState(
                    icon: Icons.search_outlined,
                    title: L10n.of(
                      context,
                    ).noUsersFoundWithQuery(controller.controller.text),
                  );
                }
                // The classic style keeps the stock user tiles, without a
                // chevron and without ellipsised lines.
                if (!GrokStyle.isActive) {
                  return ListView.builder(
                    itemCount: result.length,
                    itemBuilder: (context, i) {
                      final contact = result[i];
                      final displayname =
                          contact.displayName ?? contact.userId.localpart;
                      return ListTile(
                        leading: Avatar(
                          name: displayname,
                          mxContent: contact.avatarUrl,
                          presenceUserId: contact.userId,
                        ),
                        title: Text(displayname),
                        subtitle: Text(contact.userId),
                        onTap: () => controller.openUserModal(contact),
                      );
                    },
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
                        for (final contact in result)
                          GrokRow(
                            leading: Avatar(
                              name:
                                  contact.displayName ??
                                  contact.userId.localpart,
                              mxContent: contact.avatarUrl,
                              presenceUserId: contact.userId,
                            ),
                            title:
                                contact.displayName ?? contact.userId.localpart,
                            subtitle: contact.userId,
                            chevron: false,
                            verticalPadding: GrokStyle.avatarRowVerticalPadding,
                            dividerInset: GrokStyle.avatarRowDividerInset,
                            onTap: () => controller.openUserModal(contact),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
    );

    // The classic style keeps its stock app bar and the fixed search field
    // above the independently scrolling results.
    if (!GrokStyle.isActive) {
      return Scaffold(
        appBar: AppBar(
          scrolledUnderElevation: 0,
          leading: const Center(child: BackButton()),
          title: Text(L10n.of(context).newChat),
          backgroundColor: theme.scaffoldBackgroundColor,
        ),
        body: MaxWidthBody(
          withScrolling: false,
          innerPadding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              searchField,
              Expanded(child: results),
            ],
          ),
        ),
      );
    }

    return GrokPage(
      title: L10n.of(context).newChat,
      scrollBehindHeader: GrokStyle.isActive,
      body: MaxWidthBody(
        withScrolling: false,
        child: GrokSearchResults(search: searchField, results: results),
      ),
    );
  }
}
