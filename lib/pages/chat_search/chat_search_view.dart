// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_search/chat_search_files_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_images_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_message_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_page.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';

class ChatSearchView extends StatelessWidget {
  final ChatSearchController controller;

  const ChatSearchView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final room = controller.room;
    if (room == null) {
      if (!GrokStyle.isActive) {
        return Scaffold(
          appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                L10n.of(context).youAreNoLongerParticipatingInThisChat,
              ),
            ),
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

    final tabBar = TabBar(
      controller: controller.tabController,
      dividerColor: GrokStyle.isActive ? Colors.transparent : null,
      tabs: [
        Tab(child: Text(L10n.of(context).messages)),
        Tab(child: Text(L10n.of(context).gallery)),
        Tab(child: Text(L10n.of(context).files)),
      ],
    );

    final title = L10n.of(
      context,
    ).searchIn(room.getLocalizedDisplayname(MatrixLocals(L10n.of(context))));

    if (!GrokStyle.isActive) {
      final theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(
          leading: const Center(child: BackButton()),
          titleSpacing: 0,
          title: Text(
            L10n.of(context).searchIn(
              room.getLocalizedDisplayname(MatrixLocals(L10n.of(context))),
            ),
          ),
        ),
        body: MaxWidthBody(
          withScrolling: false,
          child: Column(
            children: [
              if (FluffyThemes.isThreeColumnMode(context))
                const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: controller.searchController,
                  onSubmitted: (_) => controller.restartSearch(),
                  autofocus: true,
                  enabled: controller.tabController.index == 0,
                  decoration: InputDecoration(
                    hintText: L10n.of(context).search,
                    prefixIcon: const Icon(Icons.search_outlined),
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
                  ),
                ),
              ),
              TabBar(
                controller: controller.tabController,
                tabs: [
                  Tab(child: Text(L10n.of(context).messages)),
                  Tab(child: Text(L10n.of(context).gallery)),
                  Tab(child: Text(L10n.of(context).files)),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: controller.tabController,
                  children: [
                    ChatSearchMessageTab(
                      searchQuery: controller.searchController.text,
                      room: room,
                      onStartSearch: controller.startSearch,
                      events: controller.messages,
                      endReached: controller.messagesEndReached,
                      isLoading: controller.isLoading,
                      searchedUntil: controller.searchedUntil,
                    ),
                    ChatSearchImagesTab(
                      room: room,
                      onStartSearch: controller.startSearch,
                      events: controller.images,
                      endReached: controller.imagesEndReached,
                      isLoading: controller.isLoading,
                      searchedUntil: controller.searchedUntil,
                    ),
                    ChatSearchFilesTab(
                      room: room,
                      onStartSearch: controller.startSearch,
                      events: controller.files,
                      endReached: controller.filesEndReached,
                      isLoading: controller.isLoading,
                      searchedUntil: controller.searchedUntil,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GrokPage(
      title: title,
      scrollBehindHeader: true,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  const SizedBox(height: GrokStyle.floatingHeaderExtent),
                  if (FluffyThemes.isThreeColumnMode(context))
                    const SizedBox(height: 16),
                  GrokSearchField(
                    controller: controller.searchController,
                    onSubmitted: (_) => controller.restartSearch(),
                    autofocus: true,
                    enabled: controller.tabController.index == 0,
                    hintText: L10n.of(context).search,
                  ),
                  tabBar,
                ],
              ),
            ),
          ],
          body: TabBarView(
            controller: controller.tabController,
            children: [
              Builder(
                key: const PageStorageKey('chat-search-messages'),
                builder: (context) {
                  final tab = ChatSearchMessageTab(
                    searchQuery: controller.searchController.text,
                    room: room,
                    onStartSearch: controller.startSearch,
                    events: controller.messages,
                    endReached: controller.messagesEndReached,
                    isLoading: controller.isLoading,
                    searchedUntil: controller.searchedUntil,
                  );
                  // The initial message placeholder is not itself scrollable.
                  // Give it an inner scroll position so the header can still
                  // move out of the way, even with the keyboard visible.
                  if (controller.messages.isEmpty &&
                      controller.searchController.text.isEmpty) {
                    return CustomScrollView(
                      slivers: [
                        SliverFillRemaining(hasScrollBody: false, child: tab),
                      ],
                    );
                  }
                  return tab;
                },
              ),
              KeyedSubtree(
                key: const PageStorageKey('chat-search-images'),
                child: ChatSearchImagesTab(
                  room: room,
                  onStartSearch: controller.startSearch,
                  events: controller.images,
                  endReached: controller.imagesEndReached,
                  isLoading: controller.isLoading,
                  searchedUntil: controller.searchedUntil,
                ),
              ),
              KeyedSubtree(
                key: const PageStorageKey('chat-search-files'),
                child: ChatSearchFilesTab(
                  room: room,
                  onStartSearch: controller.startSearch,
                  events: controller.files,
                  endReached: controller.filesEndReached,
                  isLoading: controller.isLoading,
                  searchedUntil: controller.searchedUntil,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);
  }
}
