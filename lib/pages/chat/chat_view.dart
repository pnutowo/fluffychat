// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_list_tile.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_title.dart';
import 'package:fluffychat/pages/chat/chat_event_list.dart';
import 'package:fluffychat/pages/chat/pinned_events.dart';
import 'package:fluffychat/pages/chat/reply_display.dart';
import 'package:fluffychat/utils/account_config.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/chat_settings_popup_menu.dart';
import 'package:fluffychat/widgets/grok_menu.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/pulsating_widget.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../utils/stream_extension.dart';
import 'chat_emoji_picker.dart';
import 'chat_input_row.dart';
import 'hermes_quick_bar.dart';

enum _EventContextAction { info, report }

class ChatView extends StatelessWidget {
  final ChatController controller;

  const ChatView(this.controller, {super.key});

  Widget _selectionMenu(BuildContext context) {
    final l10n = L10n.of(context);
    final event = controller.selectedEvents.single;
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback action, {
      bool destructive = false,
    }) => PopupMenuItem(
      value: action,
      padding: EdgeInsets.zero,
      height: GrokMenuStyle.itemPitch,
      child: GrokMenuItem(icon: icon, label: label, destructive: destructive),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        end: FluffyThemes.headerChipMargin,
      ),
      child: ChatAppBarChip.icon(
        icon: PopupMenuButton<VoidCallback>(
          useRootNavigator: true,
          position: PopupMenuPosition.under,
          offset: const Offset(0, 6),
          shape: GrokMenuStyle.shapeFor(context),
          color: Theme.of(context).grokCardColor,
          constraints: const BoxConstraints(
            minWidth: GrokMenuStyle.minWidth,
            maxWidth: GrokMenuStyle.maxWidth,
          ),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            if (controller.canEditSelectedEvents)
              item(
                Icons.edit_outlined,
                l10n.edit,
                controller.editSelectedEventAction,
              ),
            if (event.status.isSent &&
                controller.activeThreadId == null &&
                controller.room.canSendDefaultMessages)
              item(
                Icons.forum_outlined,
                l10n.replyInThread,
                () => controller.enterThread(event.eventId),
              ),
            if (controller.canPinSelectedEvents)
              item(
                Icons.push_pin_outlined,
                l10n.pinMessage,
                controller.pinEvent,
              ),
            if (controller.canSaveSelectedEvent)
              item(
                Icons.download_outlined,
                l10n.downloadFile,
                () => controller.saveSelectedEvent(context),
              ),
            item(Icons.info_outlined, l10n.messageInfo, () {
              controller.showEventInfo();
              controller.clearSelectedEvents();
            }),
            if (event.status.isSent)
              item(
                Icons.shield_outlined,
                l10n.reportMessage,
                controller.reportEventAction,
                destructive: true,
              ),
          ],
          child: const SizedBox.square(
            dimension: FluffyThemes.headerChipHeight,
            child: Icon(Icons.more_horiz),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasActiveGroupCall = controller.room.hasActiveMatrixRtcCall;

    final bottomSheetPadding = FluffyThemes.isColumnMode(context) ? 16.0 : 8.0;
    final scrollUpBannerEventId = controller.scrollUpBannerEventId;

    final accountConfig = Matrix.of(context).client.applicationAccountConfig;

    return PopScope(
      canPop:
          controller.selectedEvents.isEmpty &&
          !controller.showEmojiPicker &&
          controller.activeThreadId == null,
      onPopInvokedWithResult: (pop, _) async {
        if (pop) return;
        if (controller.selectedEvents.isNotEmpty) {
          controller.clearSelectedEvents();
        } else if (controller.showEmojiPicker) {
          controller.emojiPickerAction();
        } else if (controller.activeThreadId != null) {
          controller.closeThread();
        }
      },
      child: StreamBuilder(
        stream: controller.room.client.onRoomState.stream
            .where((update) => update.roomId == controller.room.id)
            .rateLimit(const Duration(seconds: 1)),
        builder: (context, snapshot) => FutureBuilder(
          future: controller.loadTimelineFuture,
          builder: (BuildContext context, snapshot) {
            var appbarBottomHeight = 0.0;
            final activeThreadId = controller.activeThreadId;
            if (activeThreadId != null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            if (controller.room.pinnedEventIds.isNotEmpty &&
                activeThreadId == null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            if (scrollUpBannerEventId != null && activeThreadId == null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            final isGrok = GrokStyle.isActive;
            final useFloatingHeader = FluffyThemes.isGrokHeader(context);
            final specialHeader =
                isGrok && (controller.selectMode || activeThreadId != null);
            final timeline = controller.timeline;
            final root = isGrok && activeThreadId != null && timeline != null
                ? timeline.events
                      .where((event) => event.eventId == activeThreadId)
                      .firstOrNull
                : null;
            final l10n = L10n.of(context);
            final replies = root != null && timeline != null
                ? root
                      .aggregatedEvents(timeline, RelationshipTypes.thread)
                      .length
                : 0;
            return Scaffold(
              key: Key('chat_page'),
              extendBodyBehindAppBar: true,
              appBar: AppBar(
                shape: FluffyThemes.isColumnMode(context)
                    ? Border(
                        bottom: BorderSide(
                          color: isGrok
                              ? theme.grokGroupDividerColor
                              : theme.dividerColor,
                          width: 1,
                        ),
                      )
                    : null,
                // The floating chips have no bar to tint, so the Grok header
                // drops the scrolled-under overlay the classic bar keeps.
                elevation: useFloatingHeader ? 0 : null,
                scrolledUnderElevation: useFloatingHeader || isGrok ? 0 : null,
                surfaceTintColor: useFloatingHeader || isGrok
                    ? Colors.transparent
                    : null,
                actionsIconTheme: IconThemeData(
                  color: isGrok || controller.selectedEvents.isEmpty
                      ? null
                      : theme.colorScheme.onTertiaryContainer,
                ),
                backgroundColor: useFloatingHeader
                    ? Colors.transparent
                    : isGrok
                    ? theme.chatRootColor.withAlpha(245)
                    : controller.selectedEvents.isEmpty
                    ? controller.activeThreadId != null
                          ? theme.colorScheme.secondaryContainer
                          : theme.colorScheme.surface.withAlpha(240)
                    : theme.colorScheme.tertiaryContainer,
                automaticallyImplyLeading: false,
                leading: specialHeader
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: FluffyThemes.headerChipMargin,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: controller.selectMode
                              ? GrokNavChip.close(
                                  tooltip: l10n.close,
                                  onTap: controller.clearSelectedEvents,
                                )
                              : GrokNavChip.back(
                                  tooltip: l10n.backToMainChat,
                                  onTap: controller.closeThread,
                                ),
                        ),
                      )
                    : controller.selectMode
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: controller.clearSelectedEvents,
                        tooltip: L10n.of(context).close,
                        color: theme.colorScheme.onTertiaryContainer,
                      )
                    : activeThreadId != null
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: controller.closeThread,
                        tooltip: L10n.of(context).backToMainChat,
                        color: theme.colorScheme.onSecondaryContainer,
                      )
                    : FluffyThemes.isColumnMode(context)
                    ? null
                    : useFloatingHeader
                    ? Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: FluffyThemes.headerChipMargin,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ChatAppBarChip.icon(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).backButtonTooltip,
                            onTap: () => Navigator.of(context).maybePop(),
                            icon: Icon(
                              Icons.chevron_left,
                              color: theme.headerIconColor,
                              size: 26,
                            ),
                          ),
                        ),
                      )
                    : const Center(child: BackButton()),
                titleSpacing: FluffyThemes.isColumnMode(context) ? 24 : 0,
                // The floating back chip sits inside the 19dp header margin
                // and the 10dp chip gap, so the title chip lines up with Grok.
                leadingWidth: useFloatingHeader || specialHeader
                    ? FluffyThemes.headerChipMargin +
                          FluffyThemes.headerChipHeight +
                          FluffyThemes.headerChipGap
                    : null,
                title: specialHeader
                    ? ChatAppBarChip(
                        child: Text(
                          controller.selectMode
                              ? l10n.chatSelectionCount(
                                  controller.selectedEvents.length,
                                )
                              : replies == 0
                              ? l10n.thread
                              : '${l10n.thread} · ${l10n.countReplies(replies)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.headerIconColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : ChatAppBarTitle(controller),
                actions: [
                  if (isGrok && controller.selectMode) ...[
                    if (controller.selectedEvents.length == 1)
                      _selectionMenu(context),
                  ] else if (controller.selectMode) ...[
                    if (controller.canEditSelectedEvents)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: L10n.of(context).edit,
                        onPressed: controller.editSelectedEventAction,
                      ),
                    if (controller.selectedEvents.length == 1 &&
                        controller.activeThreadId == null &&
                        controller.room.canSendDefaultMessages)
                      IconButton(
                        icon: const Icon(Icons.message_outlined),
                        tooltip: L10n.of(context).replyInThread,
                        onPressed: () => controller.enterThread(
                          controller.selectedEvents.single.eventId,
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.copy_outlined),
                      tooltip: L10n.of(context).copyToClipboard,
                      onPressed: controller.copyEventsAction,
                    ),
                    if (controller.canRedactSelectedEvents)
                      IconButton(
                        icon: const Icon(Icons.delete_outlined),
                        tooltip: L10n.of(context).redactMessage,
                        onPressed: controller.redactEventsAction,
                      ),
                    if (controller.selectedEvents.length == 1)
                      PopupMenuButton<_EventContextAction>(
                        useRootNavigator: true,
                        onSelected: (action) {
                          switch (action) {
                            case _EventContextAction.info:
                              controller.showEventInfo();
                              controller.clearSelectedEvents();
                              break;
                            case _EventContextAction.report:
                              controller.reportEventAction();
                              break;
                          }
                        },
                        itemBuilder: (context) => [
                          if (controller.canPinSelectedEvents)
                            PopupMenuItem(
                              onTap: controller.pinEvent,
                              value: null,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(Icons.push_pin_outlined),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).pinMessage),
                                ],
                              ),
                            ),
                          if (controller.canSaveSelectedEvent)
                            PopupMenuItem(
                              onTap: () =>
                                  controller.saveSelectedEvent(context),
                              value: null,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(Icons.download_outlined),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).downloadFile),
                                ],
                              ),
                            ),
                          PopupMenuItem(
                            value: _EventContextAction.info,
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                const Icon(Icons.info_outlined),
                                const SizedBox(width: 12),
                                Text(L10n.of(context).messageInfo),
                              ],
                            ),
                          ),
                          if (controller.selectedEvents.single.status.isSent)
                            PopupMenuItem(
                              value: _EventContextAction.report,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(
                                    Icons.shield_outlined,
                                    color: Colors.red,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).reportMessage),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ] else if (!controller.room.isArchived) ...[
                    if (hasActiveGroupCall)
                      PulsatingWidget(
                        color: theme.colorScheme.error,
                        child: Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: TextButton.icon(
                            icon: Icon(switch (controller
                                .room
                                .activeMatrixRtcCallIntent) {
                              .voice => Icons.video_call_outlined,
                              _ => Icons.mic_outlined,
                            }),
                            label: Text(
                              controller.room
                                  .getActiveMatrixRtcMembers()
                                  .length
                                  .toString(),
                            ),
                            onPressed:
                                controller.room.hasPermissionForMatrixRtcCall
                                ? controller.startOrJoinVideoCall
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colorScheme.error,
                              foregroundColor: theme.colorScheme.onError,
                            ),
                          ),
                        ),
                      )
                    else if (controller.room.hasPermissionForMatrixRtcCall &&
                        controller.supportLiveKitCalls)
                      if (useFloatingHeader)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            end: FluffyThemes.headerChipGap,
                          ),
                          child: ChatAppBarChip.icon(
                            onTap: controller.startOrJoinVideoCall,
                            icon: Icon(
                              Icons.call_outlined,
                              color: theme.headerIconColor,
                              size: 22,
                            ),
                          ),
                        )
                      else
                        IconButton(
                          icon: Icon(Icons.call_outlined),
                          onPressed: controller.startOrJoinVideoCall,
                        ),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: useFloatingHeader
                            ? FluffyThemes.headerChipMargin
                            : 0,
                      ),
                      child: useFloatingHeader
                          ? ChatAppBarChip.icon(
                              icon: ChatSettingsPopupMenu(
                                controller.room,
                                true,
                                // The popup owns the tap handling, so it fills
                                // the whole chip to keep the 44dp touch target.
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
                          : ChatSettingsPopupMenu(controller.room, true),
                    ),
                  ],
                ],
                bottom: PreferredSize(
                  preferredSize: Size.fromHeight(appbarBottomHeight),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      PinnedEvents(controller),
                      if (isGrok && activeThreadId != null)
                        ChatAppBarListTile(
                          linkify: false,
                          leading: const Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: 14,
                              end: 4,
                            ),
                            child: Icon(Icons.forum_outlined, size: 18),
                          ),
                          title: root == null || timeline == null
                              ? l10n.replyInThread
                              : l10n.senderMessage(
                                  root.senderId == root.room.client.userID
                                      ? l10n.you
                                      : root.senderFromMemoryOrFallback
                                            .calcDisplayname(),
                                  root
                                      .getDisplayEvent(timeline)
                                      .calcLocalizedBody(
                                        MatrixLocals(l10n),
                                        hideReply: true,
                                      )
                                      .replaceAll('\n', ' '),
                                ),
                          trailing: const Padding(
                            padding: EdgeInsetsDirectional.only(end: 12),
                            child: Icon(Icons.arrow_upward_rounded, size: 18),
                          ),
                          onTap: () =>
                              controller.scrollToEventId(activeThreadId),
                        )
                      else if (activeThreadId != null)
                        SizedBox(
                          height: ChatAppBarListTile.fixedHeight,
                          child: Center(
                            child: TextButton.icon(
                              onPressed: () =>
                                  controller.scrollToEventId(activeThreadId),
                              icon: const Icon(Icons.message),
                              label: Text(L10n.of(context).replyInThread),
                              style: TextButton.styleFrom(
                                foregroundColor:
                                    theme.colorScheme.onSecondaryContainer,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (scrollUpBannerEventId != null &&
                          activeThreadId == null)
                        ChatAppBarListTile(
                          leading: IconButton(
                            color: theme.colorScheme.onSurfaceVariant,
                            icon: const Icon(Icons.close),
                            tooltip: L10n.of(context).close,
                            onPressed: () {
                              controller.discardScrollUpBannerEventId();
                              controller.setReadMarker();
                            },
                          ),
                          title: L10n.of(context).jumpToLastReadMessage,
                          trailing: TextButton(
                            onPressed: () {
                              controller.scrollToEventId(scrollUpBannerEventId);
                              controller.discardScrollUpBannerEventId();
                            },
                            child: Text(L10n.of(context).jump),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              floatingActionButton: Builder(
                builder: (context) {
                  final showScrollDown =
                      controller.showScrollDownButton &&
                      controller.selectedEvents.isEmpty;
                  return IgnorePointer(
                    ignoring: !showScrollDown,
                    child: AnimatedSlide(
                      offset: showScrollDown
                          ? Offset.zero
                          : const Offset(0, 0.4),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: AnimatedScale(
                        scale: showScrollDown ? 1.0 : 0.78,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: AnimatedOpacity(
                          opacity: showScrollDown ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: theme.appBarTheme.toolbarHeight ?? 56,
                            ),
                            child: Badge(
                              isLabelVisible:
                                  controller.newMessagesWhileScrolledUp > 0,
                              offset: const Offset(-2, -2),
                              backgroundColor: theme.colorScheme.primary,
                              textColor: theme.colorScheme.onPrimary,
                              label: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: ScaleTransition(
                                        scale: animation,
                                        child: child,
                                      ),
                                    ),
                                child: Text(
                                  controller.newMessagesWhileScrolledUp > 99
                                      ? '99+'
                                      : '${controller.newMessagesWhileScrolledUp}',
                                  key: ValueKey(
                                    controller.newMessagesWhileScrolledUp,
                                  ),
                                ),
                              ),
                              child: GrokStyle.isActive
                                  ? ChatAppBarChip.icon(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        controller.scrollDown();
                                      },
                                      icon: Icon(
                                        Icons.arrow_downward_rounded,
                                        color: theme.headerIconColor,
                                        size: 22,
                                      ),
                                    )
                                  : FloatingActionButton(
                                      onPressed: controller.scrollDown,
                                      heroTag: null,
                                      mini: true,
                                      backgroundColor:
                                          theme.colorScheme.surface,
                                      foregroundColor:
                                          theme.colorScheme.onSurface,
                                      child: const Icon(
                                        Icons.arrow_downward_outlined,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              backgroundColor: theme.chatRootColor,
              body: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (SizeChangedLayoutNotification notification) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => controller.updateInputBarHeight(),
                  );
                  return true;
                },
                child: DropTarget(
                  onDragDone: controller.onDragDone,
                  onDragEntered: controller.onDragEntered,
                  onDragExited: controller.onDragExited,
                  child: SafeArea(
                    top: false,
                    child: Stack(
                      children: <Widget>[
                        if (accountConfig.wallpaperUrl != null)
                          Opacity(
                            opacity: accountConfig.wallpaperOpacity ?? 0.5,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: accountConfig.wallpaperBlur ?? 0.0,
                                sigmaY: accountConfig.wallpaperBlur ?? 0.0,
                              ),
                              child: MxcImage(
                                cacheKey: accountConfig.wallpaperUrl.toString(),
                                uri: accountConfig.wallpaperUrl,
                                fit: BoxFit.cover,
                                height: MediaQuery.sizeOf(context).height,
                                width: MediaQuery.sizeOf(context).width,
                                isThumbnail: false,
                                placeholder: (_) => Container(),
                              ),
                            ),
                          ),
                        GestureDetector(
                          onTap: controller.clearSingleSelectedEvent,
                          child: ColoredBox(
                            color: accountConfig.wallpaperUrl == null
                                ? theme.chatRootColor
                                : Colors.transparent,
                            child: ChatEventList(controller: controller),
                          ),
                        ),
                        // Grok lets the timeline run behind the floating chips,
                        // but its chats are short and sit on a gradient. Ours
                        // scroll much further, so a soft scrim keeps the chips
                        // readable without going back to a solid bar.
                        if (useFloatingHeader)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Container(
                                height:
                                    MediaQuery.paddingOf(context).top +
                                    FluffyThemes.headerChipHeight +
                                    FluffyThemes.headerChipGap * 2,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      theme.chatRootColor,
                                      theme.chatRootColor.withAlpha(230),
                                      theme.chatRootColor.withAlpha(0),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: SizeChangedLayoutNotifier(
                            child: Container(
                              key: controller.inputBarKey,
                              padding: const EdgeInsets.only(top: 12),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    theme.chatRootColor.withAlpha(0),
                                    theme.chatRootColor,
                                    theme.chatRootColor,
                                  ],
                                  stops: const [0.0, 0.18, 1.0],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  HermesQuickBar(controller),
                                  Container(
                                    margin: FluffyThemes.composerMargin(
                                      bottomSheetPadding,
                                    ),
                                    constraints: const BoxConstraints(
                                      maxWidth: FluffyThemes.maxTimelineWidth,
                                    ),
                                    child:
                                        isGrok &&
                                            controller.selectMode &&
                                            (!controller
                                                    .room
                                                    .canSendDefaultMessages ||
                                                controller.room.isExtinct ||
                                                controller.room.membership ==
                                                    Membership.invite ||
                                                controller
                                                        .room
                                                        .isAbandonedDMRoom ==
                                                    true)
                                        ? Material(
                                            shape: const StadiumBorder(),
                                            color: theme.composerColor,
                                            child: GrokSelectionBar(
                                              controller,
                                              readOnly: true,
                                            ),
                                          )
                                        : controller.room.isExtinct
                                        ? ElevatedButton.icon(
                                            icon: const Icon(
                                              Icons.chevron_right,
                                            ),
                                            label: Text(
                                              L10n.of(context).enterNewChat,
                                            ),
                                            onPressed:
                                                controller.goToNewRoomAction,
                                          )
                                        : !controller
                                                  .room
                                                  .canSendDefaultMessages &&
                                              controller.room.membership !=
                                                  Membership.invite
                                        ? const SizedBox.shrink()
                                        : AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            clipBehavior: Clip.hardEdge,
                                            decoration: ShapeDecoration(
                                              color:
                                                  !isGrok &&
                                                      controller.selectMode
                                                  ? theme
                                                        .colorScheme
                                                        .tertiaryContainer
                                                  : theme.composerColor,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      FluffyThemes
                                                          .composerRadius,
                                                    ),
                                                side: BorderSide(
                                                  color:
                                                      theme.composerBorderColor,
                                                ),
                                              ),
                                            ),
                                            child: Material(
                                              type: MaterialType.transparency,
                                              child:
                                                  controller.room.membership ==
                                                      .invite
                                                  ? Row(
                                                      children: [
                                                        Expanded(
                                                          child: TextButton.icon(
                                                            style: TextButton.styleFrom(
                                                              padding:
                                                                  const EdgeInsets.all(
                                                                    16,
                                                                  ),
                                                              foregroundColor:
                                                                  theme
                                                                      .colorScheme
                                                                      .error,
                                                            ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .cancel_outlined,
                                                            ),
                                                            onPressed:
                                                                controller
                                                                    .leaveChat,
                                                            label: Text(
                                                              L10n.of(
                                                                context,
                                                              ).decline,
                                                            ),
                                                          ),
                                                        ),
                                                        Expanded(
                                                          child: TextButton.icon(
                                                            style: TextButton.styleFrom(
                                                              padding:
                                                                  const EdgeInsets.all(
                                                                    16,
                                                                  ),
                                                            ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .check_outlined,
                                                            ),
                                                            onPressed:
                                                                controller
                                                                    .joinChat,
                                                            label: Text(
                                                              L10n.of(
                                                                context,
                                                              ).accept,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    )
                                                  : controller
                                                            .room
                                                            .isAbandonedDMRoom ==
                                                        true
                                                  ? Row(
                                                      children: [
                                                        Expanded(
                                                          child: TextButton.icon(
                                                            style: TextButton.styleFrom(
                                                              padding:
                                                                  const EdgeInsets.all(
                                                                    16,
                                                                  ),
                                                              foregroundColor:
                                                                  theme
                                                                      .colorScheme
                                                                      .error,
                                                            ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .archive_outlined,
                                                            ),
                                                            onPressed:
                                                                controller
                                                                    .leaveChat,
                                                            label: Text(
                                                              L10n.of(
                                                                context,
                                                              ).leave,
                                                            ),
                                                          ),
                                                        ),
                                                        Expanded(
                                                          child: TextButton.icon(
                                                            style: TextButton.styleFrom(
                                                              padding:
                                                                  const EdgeInsets.all(
                                                                    16,
                                                                  ),
                                                            ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .forum_outlined,
                                                            ),
                                                            onPressed: controller
                                                                .recreateChat,
                                                            label: Text(
                                                              L10n.of(
                                                                context,
                                                              ).reopenChat,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    )
                                                  : Column(
                                                      mainAxisSize: .min,
                                                      children: [
                                                        ReplyDisplay(
                                                          controller,
                                                        ),
                                                        AnimatedSize(
                                                          duration:
                                                              const Duration(
                                                                milliseconds:
                                                                    150,
                                                              ),
                                                          curve: Curves
                                                              .easeOutCubic,
                                                          alignment: Alignment
                                                              .bottomCenter,
                                                          child: ChatInputRow(
                                                            controller,
                                                          ),
                                                        ),
                                                        ChatEmojiPicker(
                                                          controller,
                                                        ),
                                                      ],
                                                    ),
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (controller.dragging)
                          Container(
                            color: theme.scaffoldBackgroundColor.withAlpha(230),
                            alignment: Alignment.center,
                            child: const Icon(Icons.upload_outlined, size: 100),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
