// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_view.dart';
import 'package:fluffychat/pages/chat/event_info_dialog.dart';
import 'package:fluffychat/pages/chat/hermes_model_picker.dart';
import 'package:fluffychat/pages/chat/start_poll_bottom_sheet.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/pages/chat/utils/web_file_to_x_file.dart';
import 'package:fluffychat/pages/chat_details/chat_details.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/utils/hermes_model_history.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/native_commands.dart';
import 'package:fluffychat/utils/ogg_opus_remuxer.dart';
import 'package:fluffychat/utils/other_party_can_receive.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:universal_html/universal_html.dart' as web;

import '../../utils/account_bundles.dart';
import '../../utils/localized_exception_extension.dart';
import 'send_file_dialog.dart';
import 'send_location_dialog.dart';

class ChatPage extends StatelessWidget {
  final String roomId;
  final List<ShareItem>? shareItems;
  final String? eventId;
  final Timeline? timeline;
  final String? action;

  const ChatPage({
    super.key,
    required this.roomId,
    this.eventId,
    this.shareItems,
    this.timeline,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final room =
        timeline?.room ?? Matrix.of(context).client.getRoomById(RoomId(roomId));
    if (room == null) {
      return Scaffold(
        appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
          ),
        ),
      );
    }

    return ChatPageWithRoom(
      key: Key('chat_page_${roomId}_${eventId}_$action'),
      room: room,
      shareItems: shareItems,
      eventId: eventId,
      timeline: timeline,
      action: action,
    );
  }
}

class ChatPageWithRoom extends StatefulWidget {
  final Room room;
  final List<ShareItem>? shareItems;
  final String? eventId;
  final Timeline? timeline;
  final String? action;

  const ChatPageWithRoom({
    super.key,
    required this.room,
    this.shareItems,
    this.eventId,
    this.timeline,
    this.action,
  });

  @override
  ChatController createState() => ChatController();
}

class ChatController extends State<ChatPageWithRoom>
    with WidgetsBindingObserver {
  Room get room => sendingClient.getRoomById(roomId) ?? widget.room;

  late Client sendingClient;

  Timeline? timeline;

  EventId? activeThreadId;

  late final Set<String> bigEmojis;

  late final String readMarkerEventId;

  RoomId get roomId => widget.room.id;

  final AutoScrollController scrollController = AutoScrollController();

  /// Key of the footer sliver below the event list.
  final GlobalKey footerSliverKey = GlobalKey();

  /// Once events get loaded via [requestFuture], the event list is split at
  /// this event: newer events are laid out below the center of the scroll view
  /// so that adding them does not move the visible messages.
  String? futureSplitEventId;

  late final FocusNode inputFocus;

  Timer? typingCoolDown;
  Timer? typingTimeout;
  bool currentlyTyping = false;
  bool dragging = false;

  final GlobalKey inputBarKey = GlobalKey();

  void onDragEntered(_) => setState(() => dragging = true);

  void onDragExited(_) => setState(() => dragging = false);

  Future<void> onDragDone(DropDoneDetails details) async {
    setState(() => dragging = false);
    if (details.files.isEmpty) return;

    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: details.files,
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  bool get canSaveSelectedEvent =>
      selectedEvents.length == 1 &&
      {
        MessageTypes.Video,
        MessageTypes.Image,
        MessageTypes.Sticker,
        MessageTypes.Audio,
        MessageTypes.File,
      }.contains(selectedEvents.single.messageType);

  void saveSelectedEvent(BuildContext context) =>
      selectedEvents.single.saveFile(context);

  List<Event> selectedEvents = [];

  final Set<String> unfolded = {};

  Event? replyEvent;

  Event? editEvent;

  bool _scrolledUp = false;

  bool get showScrollDownButton =>
      _scrolledUp || timeline?.allowNewEvent == false;

  bool get selectMode => selectedEvents.isNotEmpty;

  final int _loadHistoryCount = 100;

  String pendingText = '';

  bool showEmojiPicker = false;

  EventId? get threadLastEventId {
    final threadId = activeThreadId;
    if (threadId == null) return null;
    return timeline?.events
        .filterByVisibleInGui(threadId: threadId)
        .firstOrNull
        ?.eventId;
  }

  void enterThread(EventId eventId) => _changeThread(eventId);

  void closeThread() => _changeThread(null);

  double? _mainTimelineOffset;

  void _changeThread(EventId? eventId) {
    if (FluffyThemes.isGrokComposer && scrollController.hasClients) {
      if (activeThreadId == null && eventId != null) {
        _mainTimelineOffset = scrollController.offset;
      }
      final target = eventId == null ? _mainTimelineOffset : 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            activeThreadId != eventId ||
            !scrollController.hasClients ||
            target == null) {
          return;
        }
        final position = scrollController.position;
        scrollController.jumpTo(
          target.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      });
    }
    setState(() {
      activeThreadId = eventId;
      selectedEvents.clear();
    });
    unawaited(refreshHermesStatus());
  }

  Future<void> recreateChat() async {
    final room = this.room;
    final userId = room.directChatMatrixID;
    if (userId == null) {
      throw Exception(
        'Try to recreate a room with is not a DM room. This should not be possible from the UI!',
      );
    }
    await showFutureLoadingDialog(
      context: context,
      future: () => room.invite(userId),
    );
  }

  Future<void> joinChat() async {
    final success = await showFutureLoadingDialog(
      context: context,
      future: () async {
        await room.join(waitForSync: true);
      },
    );
    if (!mounted) return;
    if (success.error != null) return;
    if (room.isSpace) {
      context.go('/rooms?spaceId=${room.id}');
      return;
    }
    await _tryLoadTimeline();
  }

  Future<void> leaveChat() async {
    if (room.membership == .invite) {
      final blockConsent = await showOkCancelAlertDialog(
        context: context,
        title: L10n.of(context).declineInvitation,
        message: L10n.of(context).doYouAlsoWantToBlock,
        cancelLabel: L10n.of(context).decline,
        okLabel: L10n.of(context).declineAndBlock,
        isDestructive: true,
      );
      if (blockConsent == null) return;
      if (!mounted) return;
      if (blockConsent == .ok) {
        final inviteEvent = room.getState(
          EventTypes.RoomMember,
          room.client.userID!,
        );
        context.go(
          '/rooms/settings/security/ignorelist',
          extra: inviteEvent?.senderId,
        );
        return;
      }
    }
    final success = await showFutureLoadingDialog(
      context: context,
      future: room.leave,
    );
    if (!mounted) return;
    if (success.error != null) return;
    context.go('/rooms');
  }

  Future<void> requestHistory([_]) async {
    if (timeline == null || timeline!.isRequestingHistory) return;
    Logs().v('Requesting history...');
    await timeline?.requestHistory(historyCount: _loadHistoryCount);
  }

  Future<void> requestFuture() async {
    final timeline = this.timeline;
    if (timeline == null || timeline.isRequestingFuture) return;
    Logs().v('Requesting future...');

    final mostRecentEvent = timeline.events.filterByVisibleInGui().firstOrNull;

    if (futureSplitEventId == null &&
        mostRecentEvent != null &&
        scrollController.hasClients) {
      // The center of the scroll view moves from the bottom of the footer to
      // the bottom of the current events, so correct the offset by the
      // footer's extent to keep the visible messages in place.
      final footer =
          footerSliverKey.currentContext?.findRenderObject() as RenderSliver?;
      setState(() => futureSplitEventId = mostRecentEvent.eventId);
      scrollController.position.correctBy(
        -(footer?.geometry?.scrollExtent ?? 0),
      );
    }

    await timeline.requestFuture(historyCount: _loadHistoryCount);

    if (mostRecentEvent != null) {
      setReadMarker(eventId: mostRecentEvent.eventId);
    }
  }

  void _updateScrollController() {
    if (!mounted) {
      return;
    }
    if (!scrollController.hasClients) return;
    if (timeline?.allowNewEvent == false ||
        scrollController.position.pixels >
                scrollController.position.minScrollExtent &&
            _scrolledUp == false) {
      setState(() => _scrolledUp = true);
    } else if (scrollController.position.pixels <=
            scrollController.position.minScrollExtent &&
        _scrolledUp == true) {
      setState(() {
        _scrolledUp = false;
        newMessagesWhileScrolledUp = 0;
      });
      setReadMarker();
    }
  }

  void _loadDraft() {
    final prefs = Matrix.of(context).store;
    final draft = prefs.getString('draft_$roomId');
    if (draft != null && draft.isNotEmpty) {
      sendController.text = draft;
    }
  }

  Future<void> _shareItems() async {
    final shareItems = widget.shareItems;
    if (shareItems == null || shareItems.isEmpty) return;
    if (!room.otherPartyCanReceiveMessages) {
      final theme = Theme.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            L10n.of(context).otherPartyNotLoggedIn,
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          showCloseIcon: true,
        ),
      );
      return;
    }
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    for (final item in shareItems) {
      if (item is FileShareItem) continue;
      if (item is TextShareItem) room.sendTextEvent(item.value);
      if (item is ContentShareItem) room.sendEvent(item.value.copy());
    }
    final files = shareItems
        .whereType<FileShareItem>()
        .map((item) => item.value)
        .toList();
    if (files.isEmpty) return;
    showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  KeyEventResult _customEnterKeyHandling(FocusNode node, KeyEvent evt) {
    if (evt is KeyDownEvent &&
        evt.logicalKey == LogicalKeyboardKey.arrowUp &&
        !PlatformInfos.isMobile &&
        editEvent == null &&
        replyEvent == null &&
        sendController.text.isEmpty) {
      _editLastSentMessage();
      return KeyEventResult.handled;
    }

    if (evt is KeyDownEvent &&
        evt.logicalKey == LogicalKeyboardKey.escape &&
        editEvent != null) {
      _cancelEditWithConfirmation();
      return KeyEventResult.handled;
    }

    if (!HardwareKeyboard.instance.isShiftPressed &&
        evt.logicalKey.keyLabel == 'Enter' &&
        AppSettings.sendOnEnter.value) {
      if (evt is KeyDownEvent) {
        send();
      }
      return KeyEventResult.handled;
    } else if (evt.logicalKey.keyLabel == 'Enter' && evt is KeyDownEvent) {
      final currentLineNum =
          sendController.text
              .substring(0, sendController.selection.baseOffset)
              .split('\n')
              .length -
          1;
      final currentLine = sendController.text.split('\n')[currentLineNum];

      for (final pattern in [
        '- [ ] ',
        '- [x] ',
        '* [ ] ',
        '* [x] ',
        '- ',
        '* ',
        '+ ',
      ]) {
        if (currentLine.startsWith(pattern)) {
          if (currentLine == pattern) {
            return KeyEventResult.ignored;
          }
          sendController.text += '\n$pattern';
          return KeyEventResult.handled;
        }
      }

      return KeyEventResult.ignored;
    } else {
      return KeyEventResult.ignored;
    }
  }

  @override
  void initState() {
    inputFocus = FocusNode(onKeyEvent: _customEnterKeyHandling);

    scrollController.addListener(_updateScrollController);
    inputFocus.addListener(_inputFocusListener);

    _loadDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      updateInputBarHeight();
      _shareItems();
      _checkMatrixRtcCallSupport();
      if (widget.action == 'call') {
        Matrix.of(context).activeCallRoomId.value = room.id;
      }
    });
    web.window.addEventListener('paste', _handleClipboardFilePasteWeb);

    super.initState();
    _displayChatDetailsColumn = ValueNotifier(
      AppSettings.displayChatDetailsColumn.value,
    );

    bigEmojis = defaultEmojiSet.fold(
      <String>{},
      (emojis, category) => {
        ...emojis,
        ...(category.emoji.map((emoji) => emoji.emoji)),
      },
    );

    sendingClient = Matrix.of(context).client;
    final lastEventThreadId =
        room.lastEvent?.relationshipType == RelationshipTypes.thread
        ? room.lastEvent?.relationshipEventId
        : null;
    readMarkerEventId = room.hasNewMessages
        ? lastEventThreadId ?? room.fullyRead
        : '';
    WidgetsBinding.instance.addObserver(this);
    _hermesTypingSub = sendingClient.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.rooms?.join?[roomId]?.ephemeral?.any(
                (ephemeral) => ephemeral.type == 'm.typing',
              ) ??
              false,
        )
        .listen((_) => _handleHermesTypingSync());
    hermesGatewayRevision.addListener(_onHermesGatewayRevisionChanged);
    _syncHermesMatrixStatusSubscription();
    _tryLoadTimeline();
  }

  Future<void> _checkMatrixRtcCallSupport() async {
    try {
      final urls = await room.client.getLiveKitServiceUrls();
      if (urls.isEmpty) return;
      setState(() {
        supportLiveKitCalls = true;
      });
    } catch (e) {
      Logs().d('Unable to check MatrixRTC call support', e);
    }
  }

  final Set<String> expandedEventIds = {};

  void expandEventsFrom(Event event, bool expand) {
    final events = timeline!.events.filterByVisibleInGui(
      threadId: activeThreadId,
    );
    final start = events.indexOf(event);
    setState(() {
      for (var i = start; i < events.length; i++) {
        final event = events[i];
        if (!event.isCollapsedState) return;
        if (expand) {
          expandedEventIds.add(event.eventId);
        } else {
          expandedEventIds.remove(event.eventId);
        }
      }
    });
  }

  Future<void> _tryLoadTimeline() async {
    if (room.membership == .invite) return;

    final initialEventId = widget.eventId;
    loadTimelineFuture = _getTimeline();
    try {
      await loadTimelineFuture;
      if (!mounted || timeline == null) return;
      // We launched the chat with a given initial event ID:
      if (initialEventId != null) {
        scrollToEventId(initialEventId);
        return;
      }

      var readMarkerEventIndex = readMarkerEventId.isEmpty
          ? -1
          : timeline!.events
                .filterByVisibleInGui(
                  exceptionEventId: readMarkerEventId,
                  threadId: activeThreadId,
                )
                .indexWhere((e) => e.eventId == readMarkerEventId);

      // Read marker is existing but not found in first events. Try a single
      // requestHistory call before opening timeline on event context:
      if (readMarkerEventId.isNotEmpty && readMarkerEventIndex == -1) {
        try {
          await timeline?.requestHistory(historyCount: _loadHistoryCount);
        } catch (e, s) {
          // Best effort only. We show the scroll up banner instead.
          Logs().w('Unable to request history to find read marker', e, s);
        }
        readMarkerEventIndex = timeline!.events
            .filterByVisibleInGui(
              exceptionEventId: readMarkerEventId,
              threadId: activeThreadId,
            )
            .indexWhere((e) => e.eventId == readMarkerEventId);
      }

      if (readMarkerEventIndex > 1) {
        Logs().v('Scroll up to visible event', readMarkerEventId);
        scrollToEventId(readMarkerEventId, highlightEvent: false);
      } else if (readMarkerEventId.isNotEmpty && readMarkerEventIndex == -1) {
        _showScrollUpMaterialBanner(readMarkerEventId);
      }

      // Mark room as read on first visit if requirements are fulfilled
      setReadMarker();

      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        updateInputBarHeight();
        if (hasHermesBot && HermesApiClient.isConfigured) {
          refreshHermesStatus();
        }
      });
    } catch (e, s) {
      ErrorReporter(context, 'Unable to load timeline').onErrorCallback(e, s);
      rethrow;
    }
  }

  String? scrollUpBannerEventId;

  void discardScrollUpBannerEventId() => setState(() {
    scrollUpBannerEventId = null;
  });

  void _showScrollUpMaterialBanner(String eventId) => setState(() {
    scrollUpBannerEventId = eventId;
  });

  final Set<String> animateInEventIds = {};

  int newMessagesWhileScrolledUp = 0;

  bool autoMentionHermes = false;

  DateTime? _lastHermesActivityAt;
  Timer? _hermesActivityTimer;
  Timer? _hermesStatusRefreshTimer;
  Timer? _hermesTypingGraceTimer;
  StreamSubscription<SyncUpdate>? _hermesTypingSub;
  String? _lastHermesBodySignature;
  DateTime? _lastPromptToHermesAt;
  DateTime? _hermesActiveRunStartedAt;
  bool _wasHermesTyping = false;
  Duration? lastHermesElapsed;
  DateTime? _lastHermesStatusFetchAt;
  Future<void>? _hermesStatusFetch;
  (String, int, HermesConversation)? _hermesStatusFetchConfig;
  (String, int, HermesConversation)? _hermesStatusConfig;
  final hermesStatusRevision = ValueNotifier<int>(0);

  HermesGatewayProfile? get hermesGatewayProfile =>
      HermesGatewayProfileStore.resolveForRoom(
        roomId: roomId,
        botUserId: hermesUser?.id,
      );

  bool get isHermesGatewayConfigured =>
      hermesGatewayProfile?.isConfigured ?? HermesApiClient.isConfigured;

  (String, int, HermesConversation) get _gatewayConfig => (
    hermesGatewayProfile?.effectiveBaseUrl ??
        HermesGatewayEndpointPool.effectiveBaseUrl,
    hermesGatewayRevision.value,
    hermesConversation,
  );

  HermesHealthInfo? _hermesHealth;
  HermesSessionStats? _hermesSessionStats;
  List<HermesModelOption> _hermesSessionModels = const [];
  String? _hermesApiError;
  String? _lastReportedHermesSessionId;
  HermesLaneKey? _watchedHermesLaneKey;
  ValueListenable<HermesLaneStatusState>? _watchedHermesLaneListenable;

  HermesLaneStatusState? get hermesMatrixStatusState =>
      _watchedHermesLaneListenable?.value;
  HermesMatrixStatusSnapshot? get hermesMatrixStatus =>
      hermesMatrixStatusState?.snapshot;

  void _onHermesGatewayRevisionChanged() {
    if (!mounted) return;
    HermesMatrixStatusService.instance.clearGatewayCache();
    _syncHermesMatrixStatusSubscription(forceRestart: true);
    unawaited(refreshHermesStatus(force: true));
  }

  void _detachHermesMatrixStatusSubscription() {
    _watchedHermesLaneListenable?.removeListener(_onHermesMatrixStatusChanged);
    _watchedHermesLaneListenable = null;
    final key = _watchedHermesLaneKey;
    _watchedHermesLaneKey = null;
    if (key != null) {
      HermesMatrixStatusService.instance.unwatchLane(key);
    }
  }

  void _syncHermesMatrixStatusSubscription({bool forceRestart = false}) {
    final profile = hermesGatewayProfile;
    final baseUrl =
        profile?.effectiveBaseUrl ?? HermesGatewayEndpointPool.effectiveBaseUrl;
    if (!mounted ||
        !hasHermesBot ||
        HermesApiClient.parseBaseUrl(baseUrl) == null ||
        !AppSettings.hermesRealtimeStatusEnabled.value) {
      _detachHermesMatrixStatusSubscription();
      return;
    }
    final key = (
      baseUrl: baseUrl,
      roomId: roomId,
      threadId: activeThreadId,
      userId: room.client.userID,
    );
    if (!forceRestart && _watchedHermesLaneKey == key) return;
    _detachHermesMatrixStatusSubscription();
    _watchedHermesLaneKey = key;
    final listenable = HermesMatrixStatusService.instance.watchLane(
      key,
      profileId: profile?.id,
      fallbackKeyUrls: profile?.fallbackKeyUrls ?? const [],
    );
    _watchedHermesLaneListenable = listenable;
    listenable.addListener(_onHermesMatrixStatusChanged);
    hermesStatusRevision.value++;
  }

  void _onHermesMatrixStatusChanged() {
    if (!mounted) return;
    final state = hermesMatrixStatusState;
    final snap = state?.snapshot;
    if (snap != null &&
        snap.runtime.elapsedMs != null &&
        !snap.runtime.isRunning) {
      lastHermesElapsed = Duration(milliseconds: snap.runtime.elapsedMs!);
    }
    if (state?.isUnsupported == true) {
      unawaited(_fetchHermesStatus(_gatewayConfig));
    }
    hermesStatusRevision.value++;
  }

  HermesHealthInfo? get hermesHealth {
    final matrixState = hermesMatrixStatusState;
    if (matrixState != null &&
        !matrixState.isUnsupported &&
        (matrixState.connectionState == HermesMatrixConnectionState.connected ||
            matrixState.connectionState ==
                HermesMatrixConnectionState.fallbackPolling)) {
      return const HermesHealthInfo(ok: true, status: 'ok');
    }
    return _hermesStatusConfig == _gatewayConfig ? _hermesHealth : null;
  }

  HermesSessionStats? get hermesSessionStats =>
      hermesMatrixStatus?.toLegacySessionStats() ??
      (_hermesStatusConfig == _gatewayConfig ? _hermesSessionStats : null);
  List<HermesModelOption> get hermesSessionModels =>
      _hermesStatusConfig == _gatewayConfig ? _hermesSessionModels : const [];
  String? get hermesApiError {
    final matrixState = hermesMatrixStatusState;
    if (matrixState != null && !matrixState.isUnsupported) {
      if (matrixState.lastError != null && !matrixState.isLiveConnected) {
        return matrixState.lastError;
      }
      if (matrixState.isLiveConnected) return null;
    }
    return _hermesStatusConfig == _gatewayConfig ? _hermesApiError : null;
  }

  static const Duration _hermesStreamingWindow = Duration(seconds: 6);

  DateTime? get hermesThinkingStartedAt => _hermesActiveRunStartedAt;

  void _handleHermesTypingSync() {
    if (!mounted) return;
    final typingNow = isHermesTyping;
    if (typingNow && !_wasHermesTyping) {
      _hermesTypingGraceTimer?.cancel();
      final now = DateTime.now();
      final recentPrompt = _lastPromptToHermesAt;
      _hermesActiveRunStartedAt =
          recentPrompt != null &&
              now.difference(recentPrompt) < const Duration(seconds: 15)
          ? recentPrompt
          : now;
      _wasHermesTyping = true;
    } else if (!typingNow && _wasHermesTyping) {
      _wasHermesTyping = false;
      _hermesTypingGraceTimer?.cancel();
      _hermesTypingGraceTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted || isHermesTyping || isHermesStreaming) return;
        _hermesActiveRunStartedAt = null;
      });
    }
  }

  bool _isAddressingHermes(String message, User bot) {
    if (!isGroupRoomForHermes) return true;
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('/')) return true;
    if (_startsWithHermesMention(trimmed, bot)) return true;
    final lower = trimmed.toLowerCase();
    if (lower.contains(bot.id.toLowerCase())) return true;
    final localpart = bot.id.localpart.toLowerCase();
    if (localpart.isNotEmpty && lower.contains('@$localpart')) {
      return true;
    }
    return false;
  }

  Future<void> refreshHermesStatus({bool force = false}) async {
    if (!mounted || !hasHermesBot || !HermesApiClient.isConfigured) return;
    _syncHermesMatrixStatusSubscription();
    final laneKey = _watchedHermesLaneKey;
    final matrixState = hermesMatrixStatusState;
    if (laneKey != null && !(matrixState?.isUnsupported ?? false)) {
      if (force) {
        await HermesMatrixStatusService.instance.refreshNow(laneKey);
      }
      if (!(hermesMatrixStatusState?.isUnsupported ?? false)) {
        return;
      }
    }
    final config = _gatewayConfig;
    final pending = _hermesStatusFetch;
    if (pending != null && _hermesStatusFetchConfig == config) return pending;
    final lastFetch = _lastHermesStatusFetchAt;
    if (!force &&
        _hermesStatusConfig == config &&
        lastFetch != null &&
        DateTime.now().difference(lastFetch) < const Duration(seconds: 5)) {
      return;
    }
    final load = _fetchHermesStatus(config);
    _hermesStatusFetchConfig = config;
    _hermesStatusFetch = load;
    try {
      await load;
    } finally {
      if (identical(_hermesStatusFetch, load)) _hermesStatusFetch = null;
    }
  }

  Future<void> _fetchHermesStatus(
    (String, int, HermesConversation) config,
  ) async {
    final conversation = config.$3;
    final reportedSessionId =
        hermesStatusReportFromTimeline()?.report.sessionId;
    HermesApiClient? client;
    HermesHealthInfo? health;
    HermesRoomSession? session;
    String? sessionError;
    try {
      client = await HermesGatewayProfileStore.createClient(
        hermesGatewayProfile,
      );
      if (client == null || !mounted || _gatewayConfig != config) return;
      // A working session endpoint can exist without a health endpoint.
      final healthFuture = client.fetchHealth().then<HermesHealthInfo?>(
        (value) => value,
        onError: (Object _) => null,
      );
      final sessionFuture = client.fetchRoomSession(
        conversation.roomId,
        userId: conversation.userId,
        threadId: conversation.threadId,
        reportedSessionId: reportedSessionId,
      );
      try {
        session = await sessionFuture;
      } catch (e) {
        sessionError = e.toString().replaceFirst('Exception: ', '');
      }
      health = await healthFuture;
    } catch (e) {
      sessionError = e.toString().replaceFirst('Exception: ', '');
    } finally {
      client?.close();
    }
    if (!mounted || _gatewayConfig != config) return;
    if (reportedSessionId !=
        hermesStatusReportFromTimeline()?.report.sessionId) {
      _scheduleHermesStatusRefresh();
      return;
    }
    _lastHermesStatusFetchAt = DateTime.now();
    setState(() {
      _hermesStatusConfig = config;
      _hermesHealth = health;
      _hermesSessionStats = session?.stats;
      _hermesSessionModels = session?.models ?? const [];
      _hermesApiError = sessionError;
    });
    hermesStatusRevision.value++;
  }

  void _scheduleHermesStatusRefresh() {
    if (!hasHermesBot || !HermesApiClient.isConfigured) return;
    _hermesStatusRefreshTimer?.cancel();
    _hermesStatusRefreshTimer = Timer(const Duration(milliseconds: 1600), () {
      refreshHermesStatus(force: true);
    });
  }

  HermesConversation get hermesConversation =>
      (userId: room.client.userID, roomId: roomId, threadId: activeThreadId);

  List<HermesModelRequest> hermesModelCommandsFromTimeline() {
    final events = timeline?.events;
    if (events == null || events.isEmpty) return const [];
    final conversation = hermesConversation;
    return [
      for (final event in events)
        if (event.senderId == conversation.userId &&
            (event.relationshipType == RelationshipTypes.thread
                    ? event.relationshipEventId
                    : null) ==
                conversation.threadId &&
            event.type == EventTypes.Message &&
            event.messageType == MessageTypes.Text &&
            event.relationshipType != RelationshipTypes.edit &&
            event.status.isSent &&
            !event.redacted)
          if (parseHermesModelCommand(event.body) case final modelId?)
            HermesModelRequest(modelId, event.originServerTs),
    ];
  }

  /// A snapshot linked to this Matrix conversation, never a live-run claim.
  ({String modelId, bool reportedByBot})? hermesModelSnapshot(
    HermesModelRequest? lastRequest,
  ) {
    final liveRoute =
        hermesMatrixStatus?.selectedModel ?? hermesMatrixStatus?.executingModel;
    if (liveRoute != null) {
      return (modelId: liveRoute.model, reportedByBot: false);
    }
    final report = hermesModelReportFromTimeline();
    final stats = hermesSessionStats;
    if (report != null &&
        (lastRequest == null || !report.sentAt.isBefore(lastRequest.sentAt)) &&
        !(stats?.updatedAt?.isAfter(report.sentAt) ?? false)) {
      return (modelId: report.modelId, reportedByBot: true);
    }
    final recorded = stats?.model;
    if (recorded == null) return null;
    return (modelId: recorded, reportedByBot: false);
  }

  Iterable<({Event request, Event response})> _hermesCommandReplies() sync* {
    final bot = hermesUser;
    final events = timeline?.events;
    if (bot == null || events == null) return;
    final conversation = hermesConversation;
    bool inConversation(Event event) =>
        event.eventId == conversation.threadId ||
        (event.relationshipType == RelationshipTypes.thread
                ? event.relationshipEventId
                : null) ==
            conversation.threadId;
    bool isText(Event event) =>
        event.type == EventTypes.Message &&
        event.messageType == MessageTypes.Text &&
        event.status.isSent &&
        !event.redacted &&
        event.relationshipType != RelationshipTypes.edit;
    final byId = {for (final event in events) event.eventId: event};
    for (final event in events) {
      if (event.senderId != bot.id ||
          !inConversation(event) ||
          !isText(event)) {
        continue;
      }
      Event? preceding;
      for (final candidate in events) {
        if (inConversation(candidate) &&
            isText(candidate) &&
            candidate.originServerTs.isBefore(event.originServerTs) &&
            (preceding == null ||
                candidate.originServerTs.isAfter(preceding.originServerTs))) {
          preceding = candidate;
        }
      }
      final replyId = event.inReplyToEventId();
      var anchor = byId[replyId];
      final isFallback =
          event.inReplyToEventId(includingFallback: false) == null;
      if (isFallback &&
          replyId == conversation.threadId &&
          preceding?.eventId != anchor?.eventId) {
        anchor = null;
      }
      if (replyId == null &&
          room.summary.mJoinedMemberCount == 2 &&
          bot.membership == Membership.join) {
        anchor = preceding;
      }
      if (anchor == null ||
          anchor.senderId != conversation.userId ||
          !inConversation(anchor) ||
          !isText(anchor) ||
          event.originServerTs.isBefore(anchor.originServerTs)) {
        continue;
      }
      yield (request: anchor, response: event);
    }
  }

  ({HermesStatusReport report, DateTime sentAt})?
  hermesStatusReportFromTimeline() {
    ({HermesStatusReport report, DateTime sentAt})? latest;
    for (final pair in _hermesCommandReplies()) {
      if (!isHermesStatusQuery(pair.request.body)) continue;
      final report = parseHermesStatusReport(pair.response.body);
      if (report == null ||
          (report.roomId != null &&
              report.roomId != hermesConversation.roomId) ||
          (report.hasThread && report.threadId != activeThreadId)) {
        continue;
      }
      if (latest == null ||
          pair.response.originServerTs.isAfter(latest.sentAt)) {
        latest = (report: report, sentAt: pair.response.originServerTs);
      }
    }
    if (latest != null) {
      for (final event in timeline?.events ?? <Event>[]) {
        final thread = event.relationshipType == RelationshipTypes.thread
            ? event.relationshipEventId
            : null;
        if ((thread == activeThreadId || event.eventId == activeThreadId) &&
            event.status.isSent &&
            !event.redacted &&
            event.originServerTs.isAfter(latest.sentAt) &&
            isHermesSessionBoundary(event.body)) {
          return null;
        }
      }
    }
    return latest;
  }

  HermesModelRequest? hermesModelReportFromTimeline() {
    final status = hermesStatusReportFromTimeline();
    final model = status?.report.model;
    var latest = model == null
        ? null
        : HermesModelRequest(model, status!.sentAt);
    for (final pair in _hermesCommandReplies()) {
      final report = parseHermesModelReport(pair.response.body);
      if (report == null ||
          !(report.switched
              ? parseHermesModelCommand(pair.request.body) != null
              : isHermesModelQuery(pair.request.body))) {
        continue;
      }
      // Standalone cards can answer a query, never confirm an unlinked switch.
      if (report.switched && pair.response.inReplyToEventId() == null) continue;
      if (latest == null ||
          pair.response.originServerTs.isAfter(latest.sentAt)) {
        latest = HermesModelRequest(
          report.modelId,
          pair.response.originServerTs,
        );
      }
    }
    return latest;
  }

  void _recordModelCommandIfNeeded(String message, Future<String?> sent) {
    final modelId = parseHermesModelCommand(message);
    if (modelId == null) return;
    final conversation = hermesConversation;
    final sentAt = DateTime.now();
    unawaited(() async {
      try {
        if (await sent == null) return;
        await HermesModelHistory.record(conversation, modelId, sentAt);
        if (mounted) _scheduleHermesStatusRefresh();
      } catch (e, s) {
        Logs().w('Unable to record Hermes model command', e, s);
      }
    }());
  }

  Future<void> openHermesModelPicker() {
    final conversation = hermesConversation;
    return showHermesModelPickerPage(
      context,
      controller: this,
      onSelected: (modelId) {
        if (mounted && hermesConversation == conversation) {
          sendHermesQuickCommand('/model $modelId', immediate: true);
        }
      },
    );
  }

  User? get hermesUser => HermesBotHelper.findHermesUser(
    room,
    configuredRaw: AppSettings.hermesBotIds.value,
  );

  bool get hasHermesBot => hermesUser != null;

  bool get isGroupRoomForHermes =>
      !room.isDirectChat &&
      (room.summary.mJoinedMemberCount ?? room.getParticipants().length) > 2;

  bool get isHermesTyping {
    final bot = hermesUser;
    if (bot == null) return false;
    return room.typingUsers.any(
      (user) => user.stateKey == bot.id || user.id == bot.id,
    );
  }

  bool get isHermesStreaming =>
      _lastHermesActivityAt != null &&
      DateTime.now().difference(_lastHermesActivityAt!) <
          _hermesStreamingWindow;

  void toggleAutoMentionHermes() =>
      setState(() => autoMentionHermes = !autoMentionHermes);

  void _markHermesActivity() {
    final now = DateTime.now();
    _lastHermesActivityAt = now;
    _hermesTypingGraceTimer?.cancel();
    final recentPrompt = _lastPromptToHermesAt;
    final origin =
        _hermesActiveRunStartedAt ??
        (recentPrompt != null &&
                now.difference(recentPrompt) < const Duration(minutes: 2)
            ? recentPrompt
            : null);
    if (origin != null) {
      final elapsed = now.difference(origin);
      if (elapsed > Duration.zero && elapsed < const Duration(hours: 2)) {
        lastHermesElapsed = elapsed;
      }
      _hermesActiveRunStartedAt = origin;
    }
    _lastPromptToHermesAt = null;
    _hermesActivityTimer?.cancel();
    _hermesActivityTimer = Timer(_hermesStreamingWindow, () {
      if (!mounted) return;
      setState(() {
        _lastHermesActivityAt = null;
        if (!isHermesTyping) {
          _hermesActiveRunStartedAt = null;
        }
      });
      _scheduleHermesStatusRefresh();
    });
    _scheduleHermesStatusRefresh();
  }

  void _followStreamingBottomIfNeeded() {
    if (_scrolledUp || !scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scrolledUp || !scrollController.hasClients) return;
      final pos = scrollController.position;
      if (pos.isScrollingNotifier.value) return;
      if (pos.pixels > 0 && pos.pixels < 80) {
        pos.animateTo(
          0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  bool _startsWithHermesMention(String message, User bot) {
    final trimmed = message.trimLeft();
    if (trimmed.startsWith(bot.mention) || trimmed.startsWith(bot.id)) {
      return true;
    }
    final localpart = bot.id.localpart;
    if (localpart.isNotEmpty &&
        RegExp(
          '^@${RegExp.escape(localpart)}(?:\\s|:|,|\$)',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return true;
    }
    final display = bot.displayName?.trim();
    if (display != null &&
        display.isNotEmpty &&
        RegExp(
          '^@?${RegExp.escape(display)}(?:\\s|:|,|\$)',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  Future<void> sendHermesQuickCommand(
    String command, {
    bool immediate = true,
  }) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return;
    final base = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    final bot = hermesUser;
    final shouldMention =
        autoMentionHermes && isGroupRoomForHermes && bot != null;

    if (!immediate) {
      final suffix = base == '/new' ? base : '$base ';
      final fillText = shouldMention ? '${bot.mention} $suffix' : suffix;
      sendController.value = TextEditingValue(
        text: fillText,
        selection: TextSelection.collapsed(offset: fillText.length),
      );
      setState(() {
        _inputTextIsEmpty = fillText.isEmpty;
      });
      inputFocus.requestFocus();
      return;
    }

    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;

    final messageToSend = shouldMention ? '${bot.mention} $base' : base;
    if (base == '/stop') {
      _hermesActivityTimer?.cancel();
      _hermesTypingGraceTimer?.cancel();
      _lastPromptToHermesAt = null;
      _hermesActiveRunStartedAt = null;
      if (_lastHermesActivityAt != null) {
        setState(() => _lastHermesActivityAt = null);
      }
    } else if (hasHermesBot) {
      _lastPromptToHermesAt = DateTime.now();
    }
    final sent = room.sendTextEvent(
      messageToSend,
      inReplyTo: replyEvent,
      parseCommands: false,
      threadRootEventId: activeThreadId,
    );
    if (bot != null) _recordModelCommandIfNeeded(messageToSend, sent);
    if (replyEvent != null) {
      setState(() => replyEvent = null);
    }
  }

  Future<void> _insert(int index) async {
    if (index > 0) return;
    final firstEvent = timeline?.events.firstOrNull;
    final eventId = firstEvent?.transactionId ?? firstEvent?.eventId;
    if (eventId != null) {
      animateInEventIds.add(eventId);
    }
    final bot = hermesUser;
    if (bot != null &&
        firstEvent != null &&
        firstEvent.senderId == bot.id &&
        firstEvent.senderId != room.client.userID &&
        firstEvent.isVisibleInGui) {
      _markHermesActivity();
      _followStreamingBottomIfNeeded();
    }
    if (_scrolledUp &&
        firstEvent != null &&
        firstEvent.isVisibleInGui &&
        firstEvent.senderId != room.client.userID &&
        mounted) {
      setState(() => newMessagesWhileScrolledUp++);
    }
    if (eventId != null) {
      await Future.delayed(const Duration(milliseconds: 400));
      animateInEventIds.remove(eventId);
    }
  }

  void updateView() {
    if (!mounted) return;
    final bot = hermesUser;
    final currentTimeline = timeline;
    if (bot != null && currentTimeline != null) {
      final latestHermes = currentTimeline.events
          .where((e) => e.senderId == bot.id && e.isVisibleInGui)
          .firstOrNull;
      if (latestHermes != null) {
        final sig =
            '${latestHermes.eventId}:${latestHermes.body.length}:${latestHermes.hasAggregatedEvents(currentTimeline, RelationshipTypes.edit)}';
        if (_lastHermesBodySignature != null &&
            _lastHermesBodySignature != sig) {
          _markHermesActivity();
          _followStreamingBottomIfNeeded();
        }
        _lastHermesBodySignature = sig;
      }
    }
    setReadMarker();
    // Once the timeline is live again and the user is at the bottom, remove
    // the split so that new events show up at the bottom of the screen:
    if (futureSplitEventId != null &&
        timeline?.allowNewEvent == true &&
        !_scrolledUp &&
        scrollController.hasClients) {
      futureSplitEventId = null;
      scrollController.jumpTo(0);
    }
    setState(() {});
    if (bot != null) {
      hermesStatusRevision.value++;
      final reportedId = hermesStatusReportFromTimeline()?.report.sessionId;
      if (reportedId != _lastReportedHermesSessionId) {
        _lastReportedHermesSessionId = reportedId;
        _scheduleHermesStatusRefresh();
      }
    }
  }

  Future<void>? loadTimelineFuture;

  Future<void> _getTimeline({EventId? eventContextId}) async {
    futureSplitEventId = null;
    final matrix = Matrix.of(context);
    await matrix.client.roomsLoading;
    await matrix.client.accountDataLoading;
    if (eventContextId != null &&
        (!eventContextId.isValidMatrixIdStrict() ||
            eventContextId.sigil != '\$')) {
      eventContextId = null;
    }
    try {
      timeline?.cancelSubscriptions();
      timeline =
          widget.timeline ??
          await room.getTimeline(
            onUpdate: updateView,
            onInsert: _insert,
            eventContextId: eventContextId,
          );
    } catch (e, s) {
      Logs().w('Unable to load timeline on event ID $eventContextId', e, s);
      if (!mounted) return;
      timeline = await room.getTimeline(onUpdate: updateView);
      if (!mounted) return;
      if (e is TimeoutException || e is IOException) {
        _showScrollUpMaterialBanner(eventContextId!);
      }
    }
    timeline!.requestKeys(onlineKeyBackupOnly: false);
    if (room.markedUnread) room.markUnread(false);

    return;
  }

  String? scrollToEventIdMarker;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!mounted) return;
    setReadMarker();
  }

  EventId? _setReadMarkerEventId;

  void setReadMarker({EventId? eventId}) {
    // Do not send read markers when app is not in foreground
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }

    final setOnLatestEvent = eventId == null;

    // We only set read marker if we are at the bottom
    if (_scrolledUp && setOnLatestEvent) return;

    // We do not set read marker if we offer user the scroll up banner
    if (scrollUpBannerEventId != null) return;

    // We do not set read marker if timeline is empty
    final timeline = this.timeline;
    if (timeline == null || timeline.events.isEmpty) return;

    // Do not set read marker on rtc notification while call is active. This
    // mutes callkit.
    if (room.hasActiveMatrixRtcCall &&
        timeline.events.first.type == RtcNotificationContent.eventType) {
      return;
    }

    eventId ??= timeline.events.firstWhereOrNull((event) {
      if (event.eventId == room.lastEvent?.eventId) return true;
      if (room.client.pushruleEvaluator.match(event).notify) {
        return true;
      }
      final original = event.originalSource;
      if (original != null &&
          room.client.pushruleEvaluator
              .match(Event.fromMatrixEvent(original, room))
              .notify) {
        return true;
      }
      return false;
    })?.eventId;

    if (setOnLatestEvent && (room.hasNewMessages || room.isUnread)) {
      eventId ??=
          room.lastEvent?.eventId ?? timeline.events.firstOrNull?.eventId;
    }

    // There is no event we could place a read marker
    if (eventId == null) return;

    // This is a sending event, we do not set a readmarker yet
    if (eventId.isValidMatrixIdStrict() == false) return;

    // We are already setting a read marker on this event
    if (_setReadMarkerEventId == eventId) return;

    // Already set a read marker on this event
    if (room.fullyRead == eventId && !setOnLatestEvent) return;

    // Set a readmarker on a specific event, not latest, but room is not unread
    // at all.
    if (setOnLatestEvent &&
        !room.hasNewMessages &&
        room.notificationCount == 0) {
      return;
    }

    Logs().d('Set read marker...', eventId);
    _setReadMarkerEventId = eventId;
    // ignore: unawaited_futures
    timeline
        .setReadMarker(
          eventId: eventId,
          public: AppSettings.sendPublicReadReceipts.value,
        )
        .whenComplete(() {
          if (_setReadMarkerEventId == eventId) _setReadMarkerEventId = null;
        });
  }

  @override
  void dispose() {
    timeline?.cancelSubscriptions();
    timeline = null;
    _storeInputTimeoutTimer?.cancel();
    _hermesActivityTimer?.cancel();
    _hermesStatusRefreshTimer?.cancel();
    _hermesTypingGraceTimer?.cancel();
    _hermesTypingSub?.cancel();
    hermesGatewayRevision.removeListener(_onHermesGatewayRevisionChanged);
    _detachHermesMatrixStatusSubscription();
    hermesStatusRevision.dispose();
    typingCoolDown?.cancel();
    typingTimeout?.cancel();
    sendController.dispose();
    scrollController.dispose();
    inputFocus.removeListener(_inputFocusListener);
    inputFocus.dispose();
    _displayChatDetailsColumn.dispose();
    web.window.removeEventListener('paste', _handleClipboardFilePasteWeb);
    if (currentlyTyping) room.setTyping(false);
    MxcImage.clearCache(widget.room.id);
    super.dispose();
  }

  TextEditingController sendController = TextEditingController();

  void setSendingClient(Client c) {
    // first cancel typing with the old sending client
    if (currentlyTyping) {
      // no need to have the setting typing to false be blocking
      typingCoolDown?.cancel();
      typingCoolDown = null;
      room.setTyping(false);
      currentlyTyping = false;
    }
    // then cancel the old timeline
    // fixes bug with read reciepts and quick switching
    loadTimelineFuture = _getTimeline(eventContextId: room.fullyRead).onError(
      ErrorReporter(
        context,
        'Unable to load timeline after changing sending Client',
      ).onErrorCallback,
    );

    // then set the new sending client
    setState(() => sendingClient = c);
    unawaited(refreshHermesStatus());
  }

  void setActiveClient(Client c) => setState(() {
    Matrix.of(context).setActiveClient(c);
  });

  Future<void> send() async {
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    if (sendController.text.trim().isEmpty) return;
    _storeInputTimeoutTimer?.cancel();
    final prefs = Matrix.of(context).store;
    prefs.remove('draft_$roomId');
    var parseCommands = true;
    var messageToSend = sendController.text;

    final commandMatch = RegExp(r'^/(\S+)').firstMatch(messageToSend);
    final commandName = extractSlashCommandName(messageToSend);
    final nativeConfiguration = NativeCommandConfiguration.current;
    final nativeCommand = commandName == null
        ? null
        : nativeConfiguration.resolveNativeCommand(
            commandName,
            sendingClient.commands.keys,
          );
    final isHermesCommand =
        commandName != null &&
        nativeCommand == null &&
        HermesCommand.decode(
          AppSettings.hermesCommands.value,
        ).any((command) => command.name == commandName);
    if (nativeCommand != null &&
        !nativeConfiguration.isEnabled(nativeCommand)) {
      final l10n = L10n.of(context);
      final dialogResult = await showOkCancelAlertDialog(
        context: context,
        title: l10n.nativeCommandDisabledTitle,
        message: l10n.nativeCommandDisabledDescription(commandName!),
        okLabel: l10n.sendAsText,
        cancelLabel: l10n.cancel,
      );
      if (!mounted || dialogResult == OkCancelResult.cancel) return;
      parseCommands = false;
    } else if (nativeCommand != null) {
      messageToSend = replaceSlashCommandName(messageToSend, nativeCommand);
    } else if (isHermesCommand) {
      parseCommands = false;
    } else if (commandName != null && commandMatch != null) {
      if (AppSettings.hermesPassThroughUnknownCommands.value) {
        parseCommands = false;
      } else {
        final l10n = L10n.of(context);
        final dialogResult = await showOkCancelAlertDialog(
          context: context,
          title: l10n.commandInvalid,
          message: l10n.commandMissing(commandMatch[0]!),
          okLabel: l10n.sendAsText,
          cancelLabel: l10n.cancel,
        );
        if (!mounted || dialogResult == OkCancelResult.cancel) return;
        parseCommands = false;
      }
    }

    if (nativeCommand == null &&
        autoMentionHermes &&
        isGroupRoomForHermes &&
        editEvent == null) {
      final bot = hermesUser;
      if (bot != null && !_startsWithHermesMention(messageToSend, bot)) {
        messageToSend = '${bot.mention} $messageToSend';
        parseCommands = false;
      }
    }

    if (currentlyTyping) {
      typingCoolDown?.cancel();
      currentlyTyping = false;
      room.setTyping(false);
    }

    final targetBot = hermesUser;
    final addressedToHermes =
        targetBot != null &&
        editEvent == null &&
        _isAddressingHermes(messageToSend, targetBot);
    if (addressedToHermes) _lastPromptToHermesAt = DateTime.now();

    final sent = room.sendTextEvent(
      messageToSend,
      inReplyTo: replyEvent,
      editEventId: editEvent?.eventId,
      parseCommands: parseCommands,
      threadRootEventId: activeThreadId,
    );
    if (addressedToHermes && !parseCommands) {
      _recordModelCommandIfNeeded(messageToSend, sent);
    }
    sendController.value = TextEditingValue(
      text: pendingText,
      selection: const TextSelection.collapsed(offset: 0),
    );

    setState(() {
      sendController.text = pendingText;
      _inputTextIsEmpty = pendingText.isEmpty;
      replyEvent = null;
      editEvent = null;
      pendingText = '';
    });
  }

  Future<void> sendFileAction({FileType type = FileType.any}) async {
    final files = await selectFiles(context, allowMultiple: true, type: type);
    if (files.isEmpty) return;
    if (!mounted) return;
    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> sendImageFromClipBoard(Uint8List? image) async {
    if (image == null) return;
    final mimeType = lookupMimeType('', headerBytes: image) ?? 'image/png';
    final ext = extensionFromMime(mimeType) ?? 'png';
    final fileName = 'image_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: [
          XFile.fromData(
            image,
            mimeType: mimeType,
            name: fileName,
            path: fileName,
          ),
        ],
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> openGalleryAction() async {
    inputFocus.unfocus();
    final files = await ImagePicker().pickMultipleMedia(
      requestFullMetadata: false,
    );
    if (files.isEmpty) return;
    if (!mounted) return;

    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> openCameraAction() async {
    inputFocus.unfocus();
    final file = await ImagePicker().pickImage(source: ImageSource.camera);
    if (file == null) return;
    if (!mounted) return;

    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: [file],
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> _handleClipboardFilePasteWeb(web.Event event) async {
    if (event is! web.ClipboardEvent) return;

    final clipboardFiles = event.clipboardData?.files;
    final length = clipboardFiles?.length ?? 0;
    if (clipboardFiles == null || length < 1) return;

    // Browser will clear clipboardData when we await!
    // We MUST extract the files synchronously first.
    final localFiles = clipboardFiles.toList();

    if (localFiles.isEmpty) return;

    event.preventDefault();
    event.stopPropagation();

    final xFilesResult = await showFutureLoadingDialog(
      context: context,
      future: () async {
        // Convert one after another seems to be more stable
        final xFiles = <XFile>[];
        for (final file in localFiles) {
          xFiles.add(await webToXFile(file));
        }
        return xFiles;
      },
    );
    final xFiles = xFilesResult.result;
    if (xFiles == null || xFiles.isEmpty) return;

    if (!mounted) return;
    showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: xFiles,
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> _handleClipboardImagePaste() async {
    final files = await Pasteboard.files();
    if (files.isNotEmpty) {
      if (!mounted) return;
      await showAdaptiveDialog(
        context: context,
        builder: (c) => SendFileDialog(
          files: files.map(XFile.new).toList(),
          room: room,
          outerContext: context,
          threadRootEventId: activeThreadId,
          threadLastEventId: threadLastEventId,
        ),
      );
      return;
    }
    final image = await Pasteboard.image;
    if (image != null) {
      await sendImageFromClipBoard(image);
      return;
    }
    // No image in clipboard — fall back to pasting text
    final textData = await Clipboard.getData('text/plain');
    if (textData?.text != null) {
      final selection = sendController.selection;
      final text = sendController.text;
      final newText = text.replaceRange(
        selection.start,
        selection.end,
        textData!.text!,
      );
      sendController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(
          offset: selection.start + textData.text!.length,
        ),
      );
      onInputBarChanged(sendController.text);
    }
  }

  Future<void> openVideoCameraAction() async {
    inputFocus.unfocus();
    final file = await ImagePicker().pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(minutes: 1),
    );
    if (file == null) return;
    if (!mounted) return;

    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendFileDialog(
        files: [file],
        room: room,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      ),
    );
  }

  Future<void> onVoiceMessageSend(
    String path,
    int duration,
    List<int> waveform,
    String fileName,
  ) async {
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final bytesResult = await showFutureLoadingDialog(
      context: context,
      future: () => XFile(path).readAsBytes(),
    );
    var bytes = bytesResult.result;
    if (bytes == null) return;

    // Android's MediaMuxer writes broken Ogg containers:
    if (PlatformInfos.isAndroid && fileName.endsWith('.ogg')) {
      bytes = remuxOggOpus(bytes);
    }

    final mimeType = lookupMimeType(fileName, headerBytes: bytes);
    final extension = mimeType == null ? null : extensionFromMime(mimeType);
    if (extension != null) {
      fileName =
          'voice_message_${DateTime.now().millisecondsSinceEpoch}.$extension';
    }

    final file = MatrixAudioFile(
      bytes: bytes,
      name: fileName,
      mimeType: mimeType,
    );

    try {
      await room.sendFileEvent(
        file,
        inReplyTo: replyEvent,
        threadRootEventId: activeThreadId,
        extraContent: {
          'info': {...file.info, 'duration': duration},
          'org.matrix.msc3245.voice': {},
          'org.matrix.msc1767.audio': {
            'duration': duration,
            'waveform': waveform,
          },
        },
      );
    } catch (e) {
      if (!mounted) return;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(e.toLocalizedString(context))),
      );
      return;
    }
    setState(() {
      replyEvent = null;
    });
    return;
  }

  void hideEmojiPicker() {
    setState(() => showEmojiPicker = false);
  }

  void emojiPickerAction() {
    if (showEmojiPicker) {
      inputFocus.requestFocus();
    } else {
      inputFocus.unfocus();
    }
    setState(() => showEmojiPicker = !showEmojiPicker);
  }

  void _inputFocusListener() {
    if (showEmojiPicker && inputFocus.hasFocus) {
      setState(() => showEmojiPicker = false);
    }
  }

  Future<void> sendLocationAction() async {
    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendLocationDialog(room: room),
    );
  }

  String _getSelectedEventString() {
    var copyString = '';
    if (selectedEvents.length == 1) {
      return selectedEvents.first.getDisplayEvent(timeline!).body;
    }
    for (final event in selectedEvents) {
      if (copyString.isNotEmpty) copyString += '\n\n';
      copyString += event.getDisplayEvent(timeline!).body;
    }
    return copyString;
  }

  void copyEventsAction() {
    final text = _getSelectedEventString();
    final messenger = ScaffoldMessenger.of(context);
    final copiedText = L10n.of(context).copiedToClipboard;
    copyTextToClipboard(text).then((ok) {
      if (!ok) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 1400),
            content: Text(copiedText),
          ),
        );
    });
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
  }

  Future<void> reportEventAction() async {
    final event = selectedEvents.single;
    final l10n = L10n.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (!mounted) return;
    final reason = await showTextInputDialog(
      context: context,
      title: l10n.whyDoYouWantToReportThis,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
      hintText: l10n.reason,
    );
    if (reason == null || reason.isEmpty) return;
    if (!mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => Matrix.of(
        context,
      ).client.reportEvent(event.roomId!, event.eventId, reason: reason),
    );
    if (result.error != null) return;
    if (!mounted) return;
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
    scaffoldMessenger.showSnackBar(
      SnackBar(content: Text(l10n.contentHasBeenReported)),
    );
  }

  Future<void> deleteErrorEventsAction() async {
    try {
      if (selectedEvents.any((event) => event.status != EventStatus.error)) {
        throw Exception(
          'Tried to delete failed to send events but one event is not failed to sent',
        );
      }
      for (final event in selectedEvents) {
        await event.cancelSend();
      }
      setState(selectedEvents.clear);
    } catch (e, s) {
      if (!mounted) return;
      ErrorReporter(
        context,
        'Error while delete error events action',
      ).onErrorCallback(e, s);
    }
  }

  Future<void> redactEventsAction() async {
    final reasonInput = selectedEvents.any((event) => event.status.isSent)
        ? await showTextInputDialog(
            context: context,
            title: L10n.of(context).redactMessage,
            message: L10n.of(context).redactMessageDescription,
            isDestructive: true,
            hintText: L10n.of(context).optionalRedactReason,
            maxLength: 255,
            maxLines: 3,
            minLines: 1,
            okLabel: L10n.of(context).remove,
            cancelLabel: L10n.of(context).cancel,
          )
        : null;
    if (reasonInput == null) return;
    final reason = reasonInput.isEmpty ? null : reasonInput;
    if (!mounted) return;
    await showFutureLoadingDialog(
      context: context,
      futureWithProgress: (onProgress) async {
        final count = selectedEvents.length;
        for (final (i, event) in selectedEvents.indexed) {
          onProgress(i / count);
          if (event.status.isSent) {
            if (event.canRedact) {
              await event.redactEvent(reason: reason);
            } else {
              final client = currentRoomBundle.firstWhere(
                (cl) => selectedEvents.first.senderId == cl!.userID,
                orElse: () => null,
              );
              if (client == null) {
                return;
              }
              final room = client.getRoomById(roomId)!;
              await Event.fromJson(
                event.toJson(),
                room,
              ).redactEvent(reason: reason);
            }
          } else {
            await event.cancelSend();
          }
        }
      },
    );
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
  }

  List<Client?> get currentRoomBundle {
    final clients = Matrix.of(context).currentBundle!;
    clients.removeWhere((c) => c!.getRoomById(roomId) == null);
    return clients;
  }

  bool get canRedactSelectedEvents {
    if (isArchived) return false;
    final clients = Matrix.of(context).currentBundle;
    for (final event in selectedEvents) {
      if (!event.status.isSent) return false;
      if (event.canRedact == false &&
          !(clients!.any((cl) => event.senderId == cl!.userID))) {
        return false;
      }
    }
    return true;
  }

  bool get canPinSelectedEvents {
    if (isArchived ||
        !room.canChangeStateEvent(EventTypes.RoomPinnedEvents) ||
        selectedEvents.length != 1 ||
        !selectedEvents.single.status.isSent ||
        activeThreadId != null) {
      return false;
    }
    return true;
  }

  bool get canEditSelectedEvents {
    if (isArchived ||
        selectedEvents.length != 1 ||
        !selectedEvents.first.status.isSent) {
      return false;
    }
    return currentRoomBundle.any(
      (cl) => selectedEvents.first.senderId == cl!.userID,
    );
  }

  Future<void> forwardEventsAction() async {
    if (selectedEvents.isEmpty) return;
    final timeline = this.timeline;
    if (timeline == null) return;

    final forwardEvents = List<Event>.from(
      selectedEvents,
    ).map((event) => event.getDisplayEvent(timeline)).toList();

    await showScaffoldDialog(
      context: context,
      builder: (context) => ShareScaffoldDialog(
        items: forwardEvents
            .map(
              (event) => ContentShareItem(
                event.content.copy()..remove('m.relates_to'),
              ),
            )
            .toList(),
      ),
    );
    if (!mounted) return;
    setState(() => selectedEvents.clear());
  }

  void sendAgainAction() {
    final event = selectedEvents.first;
    if (event.status.isError) {
      event.sendAgain();
    }
    final allEditEvents = event
        .aggregatedEvents(timeline!, RelationshipTypes.edit)
        .where((e) => e.status.isError);
    for (final e in allEditEvents) {
      e.sendAgain();
    }
    setState(() => selectedEvents.clear());
  }

  void replyAction({Event? replyTo}) {
    setState(() {
      replyEvent = replyTo ?? selectedEvents.first;
      selectedEvents.clear();
    });
    inputFocus.requestFocus();
  }

  Future<void> scrollToEventId(
    String eventId, {
    bool highlightEvent = true,
    bool timelineReloaded = false,
  }) async {
    if (!mounted) return;
    final foundEvent = timeline!.events.firstWhereOrNull(
      (event) => event.eventId == eventId,
    );

    final threadRootId =
        foundEvent?.relationshipType == RelationshipTypes.thread
        ? foundEvent?.relationshipEventId
        : null;
    if (activeThreadId == null && threadRootId != null) {
      return scrollToEventId(threadRootId, highlightEvent: highlightEvent);
    }

    final eventIndex = foundEvent == null
        ? -1
        : timeline!.events
              .filterByVisibleInGui(
                exceptionEventId: eventId,
                threadId: activeThreadId,
              )
              .indexOf(foundEvent);

    if (eventIndex == -1) {
      if (foundEvent != null || timelineReloaded) return;
      setState(() {
        timeline = null;
        _scrolledUp = false;
        loadTimelineFuture = _getTimeline(eventContextId: EventId(eventId))
            .onError(
              ErrorReporter(
                context,
                'Unable to load timeline after scroll to ID',
              ).onErrorCallback,
            );
      });
      await loadTimelineFuture;
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        scrollToEventId(
          eventId,
          highlightEvent: highlightEvent,
          timelineReloaded: true,
        );
      });
      return;
    }
    if (highlightEvent) {
      setState(() {
        scrollToEventIdMarker = eventId;
      });
    }
    await scrollController.scrollToIndex(
      eventIndex + 1,
      duration: FluffyThemes.animationDuration,
      preferPosition: AutoScrollPosition.middle,
    );
    _updateScrollController();
  }

  Future<void> scrollDown() async {
    if (newMessagesWhileScrolledUp > 0 && mounted) {
      setState(() => newMessagesWhileScrolledUp = 0);
    }
    if (!timeline!.allowNewEvent) {
      setState(() {
        timeline = null;
        _scrolledUp = false;
        newMessagesWhileScrolledUp = 0;
        loadTimelineFuture = _getTimeline().onError(
          ErrorReporter(
            context,
            'Unable to load timeline after scroll down',
          ).onErrorCallback,
        );
      });
      await loadTimelineFuture;
    }
    // Without split, offset 0 is the bottom of the list again:
    final hadSplit = futureSplitEventId != null;
    if (hadSplit) {
      setState(() => futureSplitEventId = null);
    }
    if (!scrollController.hasClients) return;
    if (!hadSplit &&
        scrollController.position.pixels > 0 &&
        scrollController.position.pixels < 4000) {
      await scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      scrollController.jumpTo(0);
    }
  }

  void onEmojiSelected(_, Emoji? emoji) {
    typeEmoji(emoji);
    onInputBarChanged(sendController.text);
  }

  void typeEmoji(Emoji? emoji) {
    if (emoji == null) return;
    final text = sendController.text;
    final selection = sendController.selection;
    final start = selection.baseOffset == -1 ? 0 : selection.baseOffset;
    final newText = sendController.text.isEmpty
        ? emoji.emoji
        : text.replaceRange(selection.start, selection.end, emoji.emoji);
    sendController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        // don't forget an UTF-8 combined emoji might have a length > 1
        offset: start + emoji.emoji.length,
      ),
    );
  }

  void emojiPickerBackspace() {
    sendController
      ..text = sendController.text.characters.skipLast(1).toString()
      ..selection = TextSelection.fromPosition(
        TextPosition(offset: sendController.text.length),
      );
  }

  void clearSelectedEvents() => setState(() {
    selectedEvents.clear();
    showEmojiPicker = false;
  });

  void clearSingleSelectedEvent() {
    if (selectedEvents.length <= 1) {
      clearSelectedEvents();
    }
  }

  void _startEditingEvent(Event event, {bool clearSelection = false}) {
    final timeline = this.timeline;
    if (timeline == null) return;

    final client = currentRoomBundle.firstWhere(
      (c) => c?.userID == event.senderId,
      orElse: () => null,
    );
    if (client == null) return;

    setSendingClient(client);
    setState(() {
      pendingText = sendController.text;
      editEvent = event;
      sendController.text = event
          .getDisplayEvent(timeline)
          .calcLocalizedBody(MatrixLocals(L10n.of(context)), hideReply: true);
      if (clearSelection) selectedEvents.clear();
    });
    inputFocus.requestFocus();
  }

  void editSelectedEventAction() {
    _startEditingEvent(selectedEvents.first, clearSelection: true);
  }

  void _editLastSentMessage() {
    final timeline = this.timeline;
    if (timeline == null) return;

    final events = timeline.events.filterByVisibleInGui(
      threadId: activeThreadId,
    );

    final lastOwnMessage = events.firstWhereOrNull(
      (e) =>
          e.type == EventTypes.Message &&
          e.messageType == MessageTypes.Text &&
          e.status.isSent &&
          !e.redacted &&
          currentRoomBundle.any((c) => c?.userID == e.senderId),
    );

    if (lastOwnMessage == null) return;

    _startEditingEvent(lastOwnMessage);
  }

  Future<void> goToNewRoomAction() async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        final users = await room.requestParticipants(
          [Membership.join, Membership.leave],
          true,
          false,
        );
        users.sort((a, b) => a.powerLevel.level.compareTo(b.powerLevel.level));
        final via = users
            .map((user) => user.id.domain)
            .whereType<String>()
            .toSet()
            .take(10)
            .toList();
        return room.client.joinRoom(
          room
              .getState(EventTypes.RoomTombstone)!
              .parsedTombstoneContent
              .replacementRoom,
          via: via,
        );
      },
    );
    if (result.error != null) return;
    if (!mounted) return;
    context.go('/rooms/${result.result!}');

    await showFutureLoadingDialog(context: context, future: room.leave);
  }

  void onSelectMessage(Event event) {
    if (!event.redacted) {
      if (selectedEvents.contains(event)) {
        setState(() => selectedEvents.remove(event));
      } else {
        setState(() => selectedEvents.add(event));
      }
      selectedEvents.sort(
        (a, b) => a.originServerTs.compareTo(b.originServerTs),
      );
    }
  }

  int? findChildIndexCallback(Key key, Map<String, int> thisEventsKeyMap) {
    // this method is called very often. As such, it has to be optimized for speed.
    if (key is! ValueKey) {
      return null;
    }
    final eventId = key.value;
    if (eventId is! String) {
      return null;
    }
    return thisEventsKeyMap[eventId];
  }

  void onInputBarSubmitted(String _) {
    send();
    FocusScope.of(context).requestFocus(inputFocus);
  }

  void onAddPopupMenuButtonSelected(AddPopupMenuActions choice) {
    room.client.getConfig();

    switch (choice) {
      case AddPopupMenuActions.file:
        sendFileAction();
        return;
      case AddPopupMenuActions.image:
        sendFileAction(type: FileType.image);
        return;
      case AddPopupMenuActions.video:
        sendFileAction(type: FileType.video);
        return;
      case AddPopupMenuActions.poll:
        showAdaptiveBottomSheet(
          context: context,
          builder: (context) => StartPollBottomSheet(room: room),
        );
        return;
      case AddPopupMenuActions.photoCamera:
        openCameraAction();
        return;
      case AddPopupMenuActions.videoCamera:
        openVideoCameraAction();
        return;
      case AddPopupMenuActions.location:
        sendLocationAction();
        return;
      case AddPopupMenuActions.emoji:
        emojiPickerAction();
        return;
    }
  }

  Future<void> unpinEvent(String eventId) async {
    final response = await showOkCancelAlertDialog(
      context: context,
      title: L10n.of(context).unpin,
      message: L10n.of(context).confirmEventUnpin,
      okLabel: L10n.of(context).unpin,
      cancelLabel: L10n.of(context).cancel,
    );
    if (!mounted) return;
    if (response == OkCancelResult.ok) {
      final events = room.pinnedEventIds
        ..removeWhere((oldEvent) => oldEvent == eventId);
      showFutureLoadingDialog(
        context: context,
        future: () => room.setPinnedEvents(events),
      );
    }
  }

  void pinEvent() {
    final pinnedEventIds = room.pinnedEventIds;
    final selectedEventIds = selectedEvents.map((e) => e.eventId).toSet();
    final unpin =
        selectedEventIds.length == 1 &&
        pinnedEventIds.contains(selectedEventIds.single);
    if (unpin) {
      pinnedEventIds.removeWhere(selectedEventIds.contains);
    } else {
      pinnedEventIds.addAll(selectedEventIds);
    }
    showFutureLoadingDialog(
      context: context,
      future: () => room.setPinnedEvents(pinnedEventIds),
    );
  }

  Timer? _storeInputTimeoutTimer;
  static const Duration _storeInputTimeout = Duration(milliseconds: 500);

  double? inputBarHeight;

  void updateInputBarHeight() {
    RenderBox? renderBox;
    if (inputBarKey.currentContext?.findRenderObject() != null) {
      renderBox = inputBarKey.currentContext!.findRenderObject() as RenderBox;
    }

    final height = renderBox?.size.height ?? 72.0;
    if (height != inputBarHeight) {
      setState(() {
        inputBarHeight = height;
      });
    }
  }

  void onInputBarChanged(String text) {
    if (_inputTextIsEmpty != text.isEmpty) {
      setState(() {
        _inputTextIsEmpty = text.isEmpty;
      });
    }

    _storeInputTimeoutTimer?.cancel();
    _storeInputTimeoutTimer = Timer(_storeInputTimeout, () async {
      final prefs = Matrix.of(context).store;
      await prefs.setString('draft_$roomId', text);
    });
    if (text.endsWith(' ') && Matrix.of(context).hasComplexBundles) {
      final clients = currentRoomBundle;
      for (final client in clients) {
        final prefix = client!.sendPrefix;
        if ((prefix.isNotEmpty) &&
            text.toLowerCase() == '${prefix.toLowerCase()} ') {
          setSendingClient(client);
          setState(() {
            sendController.clear();
          });
          return;
        }
      }
    }
    if (AppSettings.sendTypingNotifications.value) {
      typingCoolDown?.cancel();
      typingCoolDown = Timer(const Duration(seconds: 2), () {
        if (!mounted) return;
        typingCoolDown = null;
        currentlyTyping = false;
        room.setTyping(false);
      });
      typingTimeout ??= Timer(const Duration(seconds: 30), () {
        typingTimeout = null;
        currentlyTyping = false;
      });
      if (!currentlyTyping) {
        currentlyTyping = true;
        room.setTyping(
          true,
          timeout: const Duration(seconds: 30).inMilliseconds,
        );
      }
    }
  }

  bool _inputTextIsEmpty = true;

  bool get isArchived =>
      {Membership.leave, Membership.ban}.contains(room.membership);

  void showEventInfo([Event? event]) =>
      (event ?? selectedEvents.single).showInfoDialog(context);

  void cancelReplyEventAction() => setState(() {
    if (editEvent != null) {
      sendController.text = pendingText;
      pendingText = '';
    }
    replyEvent = null;
    editEvent = null;
  });

  void startOrJoinVideoCall() {
    Matrix.of(context).activeCallRoomId.value = room.id;
  }

  bool supportLiveKitCalls = false;

  Future<void> _cancelEditWithConfirmation() async {
    final originalText = editEvent!
        .getDisplayEvent(timeline!)
        .calcLocalizedBody(MatrixLocals(L10n.of(context)), hideReply: true);

    if (sendController.text != originalText) {
      final result = await showOkCancelAlertDialog(
        context: context,
        title: L10n.of(context).areYouSure,
        message: L10n.of(context).discardEdits,
        okLabel: L10n.of(context).ok,
        cancelLabel: L10n.of(context).cancel,
      );
      if (result == OkCancelResult.cancel) return;
    }

    cancelReplyEventAction();
  }

  late final ValueNotifier<bool> _displayChatDetailsColumn;

  Future<void> toggleDisplayChatDetailsColumn() async {
    await AppSettings.displayChatDetailsColumn.setItem(
      !_displayChatDetailsColumn.value,
    );
    _displayChatDetailsColumn.value = !_displayChatDetailsColumn.value;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Actions(
      actions: kIsWeb
          ? {}
          : <Type, Action<Intent>>{
              PasteTextIntent: CallbackAction<PasteTextIntent>(
                onInvoke: (PasteTextIntent intent) =>
                    _handleClipboardImagePaste(),
              ),
            },
      child: Row(
        children: [
          Expanded(child: ChatView(this)),
          ValueListenableBuilder(
            valueListenable: _displayChatDetailsColumn,
            builder: (context, displayChatDetailsColumn, _) =>
                !FluffyThemes.isThreeColumnMode(context) ||
                    room.membership != Membership.join ||
                    !displayChatDetailsColumn
                ? const SizedBox(height: double.infinity, width: 0)
                : Container(
                    width: FluffyThemes.columnWidth,
                    clipBehavior: Clip.hardEdge,
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(width: 1, color: theme.dividerColor),
                      ),
                    ),
                    child: ChatDetails(
                      roomId: roomId,
                      embeddedCloseButton: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: toggleDisplayChatDetailsColumn,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

enum AddPopupMenuActions {
  image,
  video,
  file,
  poll,
  photoCamera,
  videoCamera,
  location,
  emoji,
}
