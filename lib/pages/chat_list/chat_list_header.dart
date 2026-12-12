// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/client_chooser_button.dart';
import 'package:fluffychat/utils/sync_status_localization.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/matrix.dart';

class ChatListHeader extends StatelessWidget implements PreferredSizeWidget {
  final ChatListController controller;
  final bool globalSearch;

  const ChatListHeader({
    super.key,
    required this.controller,
    this.globalSearch = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    final isColumnMode = FluffyThemes.isColumnMode(context);
    final isGrok = GrokStyle.isActive;

    return SliverAppBar(
      floating: true,
      toolbarHeight: 72,
      pinned: isColumnMode,
      scrolledUnderElevation: 0,
      shape: isColumnMode
          ? Border(
              bottom: BorderSide(
                color: isGrok
                    ? theme.grokGroupDividerColor
                    : theme.dividerColor,
                width: 1,
              ),
            )
          : null,
      surfaceTintColor: isGrok ? Colors.transparent : null,
      backgroundColor: isColumnMode
          ? (isGrok
                ? theme.chatRootColor.withAlpha(245)
                : theme.colorScheme.surface.withAlpha(240))
          : isGrok
          ? theme.chatRootColor
          : Colors.transparent,
      automaticallyImplyLeading: false,
      title: StreamBuilder(
        stream: client.onSyncStatus.stream,
        builder: (context, snapshot) {
          final status =
              client.onSyncStatus.value ??
              const SyncStatusUpdate(SyncStatus.waitingForResponse);
          final hide =
              client.onSync.value != null &&
              status.status != SyncStatus.error &&
              client.prevBatch != null;
          // The Grok style uses the same white capsule as every other search
          // field of the app; the sync status and the account chooser keep
          // their slots at either end of it.
          if (isGrok) {
            final leadingWidget = hide
                ? controller.isSearchMode
                      ? IconButton(
                          key: const ValueKey('search-close'),
                          tooltip: L10n.of(context).cancel,
                          icon: const Icon(Icons.close_outlined),
                          onPressed: controller.cancelSearch,
                          color: theme.composerIconColor,
                        )
                      : isColumnMode ||
                            (controller.spaces.isEmpty &&
                                !AppSettings.displayNavigationRail.value)
                      ? IconButton(
                          key: const ValueKey('search-open'),
                          tooltip: L10n.of(context).search,
                          onPressed: controller.startSearch,
                          icon: Icon(
                            Icons.search_outlined,
                            color: theme.composerIconColor,
                          ),
                        )
                      : IconButton(
                          key: const ValueKey('nav-menu'),
                          tooltip: L10n.of(context).displayNavigationRail,
                          onPressed: controller.openNavrail,
                          icon: Icon(
                            Icons.menu,
                            color: theme.composerIconColor,
                          ),
                        )
                : SizedBox(
                    key: const ValueKey('sync-progress'),
                    width: 8,
                    height: 8,
                    child: Center(
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        value: status.progress,
                      ),
                    ),
                  );
            final trailingWidget = controller.isSearchMode && globalSearch
                ? controller.isSearching
                      ? const Padding(
                          key: ValueKey('search-loading'),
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
                      : TextButton.icon(
                          key: const ValueKey('search-server'),
                          onPressed: controller.setServer,
                          style: TextButton.styleFrom(
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: Text(
                            controller.searchServer ??
                                Matrix.of(context).client.homeserver!.host,
                            maxLines: 2,
                          ),
                        )
                : KeyedSubtree(
                    key: const ValueKey('client-chooser'),
                    child: ClientChooserButton(controller),
                  );
            return GrokSearchField(
              controller: controller.searchController,
              focusNode: controller.searchFocusNode,
              textInputAction: TextInputAction.search,
              onChanged: (text) =>
                  controller.onSearchEnter(text, globalSearch: globalSearch),
              hintText: hide
                  ? L10n.of(context).searchChatsRooms
                  : status.calcLocalizedString(context),
              padding: const EdgeInsetsDirectional.only(bottom: 12, top: 4),
              leading: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.8,
                      end: 1.0,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: leadingWidget,
              ),
              trailing: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.85,
                      end: 1.0,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: trailingWidget,
              ),
            );
          }
          return TextField(
            controller: controller.searchController,
            focusNode: controller.searchFocusNode,
            textInputAction: TextInputAction.search,
            onChanged: (text) =>
                controller.onSearchEnter(text, globalSearch: globalSearch),
            decoration: InputDecoration(
              filled: true,
              fillColor: theme.colorScheme.secondaryContainer,
              border: OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.circular(99),
              ),
              hintText: hide
                  ? L10n.of(context).searchChatsRooms
                  : status.calcLocalizedString(context),
              hintStyle: TextStyle(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.normal,
              ),

              prefixIcon: hide
                  ? controller.isSearchMode
                        ? IconButton(
                            tooltip: L10n.of(context).cancel,
                            icon: const Icon(Icons.close_outlined),
                            onPressed: controller.cancelSearch,
                            color: theme.colorScheme.onPrimaryContainer,
                          )
                        : isColumnMode ||
                              (controller.spaces.isEmpty &&
                                  !AppSettings.displayNavigationRail.value)
                        ? IconButton(
                            tooltip: L10n.of(context).search,
                            onPressed: controller.startSearch,
                            icon: Icon(
                              Icons.search_outlined,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          )
                        : IconButton(
                            tooltip: L10n.of(context).displayNavigationRail,
                            onPressed: controller.openNavrail,
                            icon: Icon(
                              Icons.menu,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          )
                  : SizedBox(
                      width: 8,
                      height: 8,
                      child: Center(
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          value: status.progress,
                        ),
                      ),
                    ),
              suffixIcon: controller.isSearchMode && globalSearch
                  ? controller.isSearching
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
                        : TextButton.icon(
                            onPressed: controller.setServer,
                            style: TextButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(99),
                              ),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: Text(
                              controller.searchServer ??
                                  Matrix.of(context).client.homeserver!.host,
                              maxLines: 2,
                            ),
                          )
                  : SizedBox(width: 0, child: ClientChooserButton(controller)),
            ),
          );
        },
      ),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(56);
}
