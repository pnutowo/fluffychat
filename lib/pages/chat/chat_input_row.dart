// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/recording_input_row.dart';
import 'package:fluffychat/pages/chat/recording_view_model.dart';
import 'package:fluffychat/pages/chat/voice_dictation_view_model.dart';
import 'package:fluffychat/utils/other_party_can_receive.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_menu.dart';
import 'package:fluffychat/widgets/hover_builder.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import 'chat.dart';
import 'input_bar.dart';

class GrokSelectionBar extends StatelessWidget {
  final ChatController controller;
  final bool readOnly;

  const GrokSelectionBar(this.controller, {super.key, this.readOnly = false});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final selected = controller.selectedEvents;
    if (selected.isEmpty) return const SizedBox.shrink();
    final single = selected.singleOrNull;
    final failed = selected.every((event) => event.status == EventStatus.error);
    Widget action(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      bool destructive = false,
    }) {
      return Expanded(
        child: IconButton(
          tooltip: label,
          icon: Icon(icon, size: 22),
          color: destructive ? theme.colorScheme.error : theme.headerIconColor,
          onPressed: onPressed,
        ),
      );
    }

    return SizedBox(
      height: ChatInputRow.height,
      child: Row(
        children: [
          action(
            Icons.copy_outlined,
            l10n.copyToClipboard,
            controller.copyEventsAction,
          ),
          if (!readOnly && !failed)
            action(
              Icons.forward_outlined,
              l10n.forward,
              controller.forwardEventsAction,
            ),
          if (!readOnly && single != null)
            if (single.getDisplayEvent(controller.timeline!).status.isSent)
              action(Icons.reply_rounded, l10n.reply, controller.replyAction)
            else
              action(
                Icons.refresh_rounded,
                l10n.tryToSendAgain,
                controller.sendAgainAction,
              ),
          if (failed && !readOnly)
            action(
              Icons.delete_forever_outlined,
              l10n.delete,
              controller.deleteErrorEventsAction,
              destructive: true,
            )
          else if (controller.canRedactSelectedEvents)
            action(
              Icons.delete_outline_rounded,
              l10n.redactMessage,
              controller.redactEventsAction,
              destructive: true,
            ),
        ],
      ),
    );
  }
}

class ChatInputRow extends StatelessWidget {
  final ChatController controller;

  /// Height of the composer row. Grok keeps a slimmer 48dp pill, the classic
  /// look the original 56dp bar.
  static double get height => FluffyThemes.composerHeight;

  const ChatInputRow(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textMessageOnly =
        controller.sendController.text.isNotEmpty ||
        controller.replyEvent != null ||
        controller.editEvent != null;

    if (FluffyThemes.isGrokComposer &&
        controller.selectMode &&
        !controller.room.otherPartyCanReceiveMessages) {
      return GrokSelectionBar(controller, readOnly: true);
    }
    if (!controller.room.otherPartyCanReceiveMessages) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Text(
            L10n.of(context).otherPartyNotLoggedIn,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final selectedTextButtonStyle = TextButton.styleFrom(
      foregroundColor: theme.colorScheme.onTertiaryContainer,
    );

    return VoiceDictationViewModel(
      builder: (context, dictation) => RecordingViewModel(
        builder: (context, recordingViewModel) {
          final content = recordingViewModel.isRecording
              ? RecordingInputRow(
                  key: const ValueKey('recording'),
                  state: recordingViewModel,
                  onSend: controller.onVoiceMessageSend,
                )
              : controller.selectMode && FluffyThemes.isGrokComposer
              ? GrokSelectionBar(controller)
              : Column(
                  key: ValueKey(controller.selectMode ? 'select' : 'composer'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dictation.isActive && !controller.selectMode)
                      _VoiceDictationBanner(
                        state: dictation,
                        onCancel: dictation.cancel,
                        onStop: dictation.stop,
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: controller.selectMode
                    ? <Widget>[
                        if (controller.selectedEvents.every(
                          (event) => event.status == EventStatus.error,
                        ))
                          SizedBox(
                            height: height,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: theme.colorScheme.error,
                              ),
                              onPressed: controller.deleteErrorEventsAction,
                              child: Row(
                                children: <Widget>[
                                  const Icon(Icons.delete_forever_outlined),
                                  Text(L10n.of(context).delete),
                                ],
                              ),
                            ),
                          )
                        else
                          SizedBox(
                            height: height,
                            child: TextButton(
                              style: selectedTextButtonStyle,
                              onPressed: controller.forwardEventsAction,
                              child: Row(
                                children: <Widget>[
                                  const Icon(
                                    Icons.keyboard_arrow_left_outlined,
                                  ),
                                  Text(L10n.of(context).forward),
                                ],
                              ),
                            ),
                          ),
                        controller.selectedEvents.length == 1
                            ? controller.selectedEvents.first
                                      .getDisplayEvent(controller.timeline!)
                                      .status
                                      .isSent
                                  ? SizedBox(
                                      height: height,
                                      child: TextButton(
                                        style: selectedTextButtonStyle,
                                        onPressed: controller.replyAction,
                                        child: Row(
                                          children: <Widget>[
                                            Text(L10n.of(context).reply),
                                            const Icon(
                                              Icons.keyboard_arrow_right,
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : SizedBox(
                                      height: height,
                                      child: TextButton(
                                        style: selectedTextButtonStyle,
                                        onPressed: controller.sendAgainAction,
                                        child: Row(
                                          children: <Widget>[
                                            Text(
                                              L10n.of(context).tryToSendAgain,
                                            ),
                                            const SizedBox(width: 4),
                                            const Icon(
                                              Icons.send_outlined,
                                              size: 16,
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                            : const SizedBox.shrink(),
                      ]
                    : <Widget>[
                        SizedBox(width: FluffyThemes.isGrokComposer ? 7 : 8),
                        Padding(
                          padding: FluffyThemes.isGrokComposer
                              ? const EdgeInsets.symmetric(vertical: 6.5)
                              : EdgeInsets.zero,
                          child: AnimatedContainer(
                            duration: FluffyThemes.animationDuration,
                            curve: FluffyThemes.animationCurve,
                            // Grok keeps the add-button visible while typing; the
                            // classic composer collapses it to give the text room.
                            width:
                                textMessageOnly && !FluffyThemes.isGrokComposer
                                ? 0
                                : (FluffyThemes.isGrokComposer
                                      ? FluffyThemes.composerLeadingButtonSize
                                      : 48),
                            height: FluffyThemes.isGrokComposer
                                ? FluffyThemes.composerLeadingButtonSize
                                : height,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: theme.composerButtonColor,
                              shape: BoxShape.circle,
                            ),
                            clipBehavior: Clip.hardEdge,
                            child:
                                FluffyThemes.isGrokComposer &&
                                    GrokMenuStyle.isActive
                                ? _GrokAddPopoverButton(
                                    iconColor: theme.composerIconColor,
                                    onBeforeOpen: () =>
                                        controller.inputFocus.unfocus(),
                                    entriesBuilder: _grokAddMenuEntries,
                                    onSelected:
                                        controller.onAddPopupMenuButtonSelected,
                                  )
                                : PopupMenuButton<AddPopupMenuActions>(
                                    useRootNavigator: true,
                                    padding: FluffyThemes.isGrokComposer
                                        ? EdgeInsets.zero
                                        : const EdgeInsets.all(8.0),
                                    iconSize: FluffyThemes.isGrokComposer
                                        ? 22
                                        : null,
                                    icon: FluffyThemes.isGrokComposer
                                        ? const Icon(Icons.add)
                                        : const Icon(Icons.add_circle_outline),
                                    iconColor: FluffyThemes.isGrokComposer
                                        ? theme.composerIconColor
                                        : theme.colorScheme.onPrimaryContainer,
                                    constraints: GrokMenuStyle.isActive
                                        ? const BoxConstraints(
                                            minWidth: GrokMenuStyle.minWidth,
                                            maxWidth: GrokMenuStyle.maxWidth,
                                          )
                                        : null,
                                    offset: GrokMenuStyle.isActive
                                        ? GrokMenuStyle.addMenuOffset(
                                            _addMenuItems(context).length,
                                          )
                                        : Offset.zero,
                                    position: GrokMenuStyle.isActive
                                        ? PopupMenuPosition.over
                                        : null,
                                    onSelected:
                                        controller.onAddPopupMenuButtonSelected,
                                    itemBuilder: _addMenuItems,
                                  ),
                          ),
                        ),
                        // Grok folds the emoji picker into the add menu, so the pill
                        // only shows the add circle before the text field.
                        if (!FluffyThemes.isGrokComposer)
                          Container(
                            height: height,
                            width: 48,
                            alignment: Alignment.center,
                            child: IconButton(
                              tooltip: L10n.of(context).emojis,
                              color: theme.colorScheme.onPrimaryContainer,
                              icon: Icon(
                                controller.showEmojiPicker
                                    ? Icons.keyboard
                                    : Icons.add_reaction_outlined,
                                key: ValueKey(controller.showEmojiPicker),
                              ),
                              onPressed: controller.emojiPickerAction,
                            ),
                          ),
                        if (Matrix.of(context).isMultiAccount &&
                            Matrix.of(context).hasComplexBundles &&
                            Matrix.of(context).currentBundle!.length > 1)
                          Container(
                            height: height,
                            width: 48,
                            alignment: Alignment.center,
                            child: _ChatAccountPicker(controller),
                          ),
                        Expanded(
                          child: Container(
                            constraints: FluffyThemes.isGrokComposer
                                ? BoxConstraints(minHeight: height)
                                : null,
                            alignment: FluffyThemes.isGrokComposer
                                ? AlignmentDirectional.centerStart
                                : null,
                            padding: EdgeInsets.symmetric(
                              vertical: FluffyThemes.isGrokComposer ? 0.0 : 2.0,
                            ),
                            child: InputBar(
                              room: controller.room,
                              hermesThreadId: controller.activeThreadId,
                              hermesTimelineModels:
                                  controller.hermesModelCommandsFromTimeline,
                              hermesSessionModels: () =>
                                  controller.hermesSessionModels,
                              minLines: 1,
                              maxLines: 8,
                              autofocus: !PlatformInfos.isMobile,
                              keyboardType: TextInputType.multiline,
                              textInputAction:
                                  AppSettings.sendOnEnter.value == true &&
                                      PlatformInfos.isMobile
                                  ? TextInputAction.send
                                  : null,
                              onSubmitted: controller.onInputBarSubmitted,
                              onSubmitImage: controller.sendImageFromClipBoard,
                              focusNode: controller.inputFocus,
                              controller: controller.sendController,
                              decoration: InputDecoration(
                                isDense: FluffyThemes.isGrokComposer,
                                contentPadding: FluffyThemes.isGrokComposer
                                    ? const EdgeInsets.symmetric(
                                        horizontal: 6.0,
                                        vertical: 9.5,
                                      )
                                    : const EdgeInsets.only(
                                        left: 6.0,
                                        right: 6.0,
                                        bottom: 6.0,
                                        top: 3.0,
                                      ),
                                counterText: '',
                                hintText: FluffyThemes.isGrokComposer &&
                                        controller.activeThreadId != null
                                    ? L10n.of(context).replyInThread
                                    : controller.room.encrypted
                                    ? L10n.of(context).encryptedMessage
                                    : L10n.of(context).unencryptedMessage,
                                hintMaxLines: 1,
                                hintStyle: FluffyThemes.isGrokComposer
                                    ? TextStyle(
                                        color: theme.composerHintColor,
                                        fontSize: 16,
                                      )
                                    : null,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                filled: false,
                              ),
                              onChanged: controller.onInputBarChanged,
                              suggestionEmojis:
                                  getDefaultEmojiLocale(
                                    AppSettings
                                            .emojiSuggestionLocale
                                            .value
                                            .isNotEmpty
                                        ? Locale(
                                            AppSettings
                                                .emojiSuggestionLocale
                                                .value,
                                          )
                                        : Localizations.localeOf(context),
                                  ).fold(
                                    [],
                                    (emojis, category) =>
                                        emojis..addAll(category.emoji),
                                  ),
                            ),
                          ),
                        ),
                        // Grok keeps a separate mic button next to the accent circle.
                        if (FluffyThemes.isGrokComposer &&
                            (PlatformInfos.platformCanRecord ||
                                VoiceDictationConfig.isAvailableOnThisPlatform))
                          AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: controller.editEvent != null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 8,
                                      top: 6.5,
                                      bottom: 6.5,
                                    ),
                                    child: SizedBox.square(
                                      dimension: FluffyThemes
                                          .composerLeadingButtonSize,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        iconSize: 20,
                                        tooltip: dictation.isActive
                                            ? L10n.of(context).voiceDictationStop
                                            : VoiceDictationConfig
                                                  .isAvailableOnThisPlatform
                                            ? L10n.of(context).voiceDictation
                                            : L10n.of(context).voiceMessage,
                                        onPressed: () {
                                          if (VoiceDictationConfig
                                              .isAvailableOnThisPlatform) {
                                            HapticFeedback.lightImpact();
                                            dictation.toggle(controller);
                                            return;
                                          }
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              margin: EdgeInsets.only(
                                                bottom: height + 16,
                                                left: 16,
                                                right: 16,
                                                top: 16,
                                              ),
                                              showCloseIcon: true,
                                              content: Text(
                                                L10n.of(
                                                  context,
                                                ).longPressToRecordVoiceMessage,
                                              ),
                                            ),
                                          );
                                        },
                                        onLongPress: () async {
                                          if (dictation.isActive) {
                                            await dictation.cancel();
                                          }
                                          await recordingViewModel
                                              .startRecording(controller.room);
                                        },
                                        style: IconButton.styleFrom(
                                          backgroundColor: dictation.isActive
                                              ? theme.colorScheme.errorContainer
                                              : theme.composerButtonColor,
                                          foregroundColor: dictation.isActive
                                              ? theme
                                                    .colorScheme
                                                    .onErrorContainer
                                              : theme.composerIconColor,
                                        ),
                                        icon: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 160,
                                          ),
                                          child: dictation.isActive
                                              ? const Icon(
                                                  Icons.stop_rounded,
                                                  key: ValueKey('stop_dict'),
                                                )
                                              : const Icon(
                                                  Icons.mic,
                                                  key: ValueKey('start_dict'),
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: FluffyThemes.composerAccentInset,
                            top: FluffyThemes.isGrokComposer ? 6.5 : 0,
                            bottom: FluffyThemes.isGrokComposer ? 6.5 : 0,
                          ),
                          child: SizedBox.square(
                            dimension: FluffyThemes.composerAccentSize,
                            child: FluffyThemes.isGrokComposer
                                ? GrokComposerAccentButton(
                                    platformCanRecord:
                                        PlatformInfos.platformCanRecord,
                                    isEditing: controller.editEvent != null,
                                    hasText: controller
                                        .sendController
                                        .text
                                        .isNotEmpty,
                                    onSend: controller.send,
                                    onRecord: () => recordingViewModel
                                        .startRecording(controller.room),
                                    sendTooltip: L10n.of(context).send,
                                    voiceTooltip: L10n.of(context).voiceMessage,
                                    backgroundColor: theme.composerAccentColor,
                                    foregroundColor:
                                        theme.onComposerAccentColor,
                                  )
                                : PlatformInfos.platformCanRecord &&
                                      !controller
                                          .sendController
                                          .text
                                          .isNotEmpty &&
                                      controller.editEvent == null
                                ? HoverBuilder(
                                    builder: (context, hovered) => IconButton(
                                      padding: EdgeInsets.zero,
                                      tooltip: dictation.isActive
                                          ? L10n.of(context).voiceDictationStop
                                          : VoiceDictationConfig
                                                .isAvailableOnThisPlatform
                                          ? L10n.of(context).voiceDictation
                                          : L10n.of(context).voiceMessage,
                                      onPressed: hovered
                                          ? () => recordingViewModel
                                                .startRecording(controller.room)
                                          : () {
                                              if (VoiceDictationConfig
                                                  .isAvailableOnThisPlatform) {
                                                HapticFeedback.lightImpact();
                                                dictation.toggle(controller);
                                                return;
                                              }
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  margin: EdgeInsets.only(
                                                    bottom: height + 16,
                                                    left: 16,
                                                    right: 16,
                                                    top: 16,
                                                  ),
                                                  showCloseIcon: true,
                                                  content: Text(
                                                    L10n.of(
                                                      context,
                                                    ).longPressToRecordVoiceMessage,
                                                  ),
                                                ),
                                              );
                                            },
                                      onLongPress: () async {
                                        if (dictation.isActive) {
                                          await dictation.cancel();
                                        }
                                        await recordingViewModel
                                            .startRecording(controller.room);
                                      },
                                      style: IconButton.styleFrom(
                                        backgroundColor: dictation.isActive
                                            ? theme.colorScheme.errorContainer
                                            : theme.composerAccentColor,
                                        foregroundColor: dictation.isActive
                                            ? theme.colorScheme.onErrorContainer
                                            : theme.onComposerAccentColor,
                                      ),
                                      icon: Icon(
                                        dictation.isActive
                                            ? Icons.stop_rounded
                                            : hovered
                                            ? Icons.mic
                                            : Icons.mic_none_outlined,
                                      ),
                                    ),
                                  )
                                : IconButton(
                                    key: Key('send_button'),
                                    padding: EdgeInsets.zero,
                                    tooltip: L10n.of(context).send,
                                    onPressed: controller.send,
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          theme.composerAccentColor,
                                      foregroundColor:
                                          theme.onComposerAccentColor,
                                    ),
                                    icon: const Icon(Icons.send_outlined),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: content,
          );
        },
      ),
    );
  }

  /// The rows of the add menu.
  ///
  /// Extracted so the button can count them before opening: the popup is
  /// anchored by its own height, which has to be known up front.
  List<PopupMenuEntry<AddPopupMenuActions>> _addMenuItems(
    BuildContext context,
  ) => [
    // The Grok composer has no dedicated emoji button, so the picker lives
    // in the add menu instead.
    if (FluffyThemes.isGrokComposer)
      _addMenuItem(
        context,
        value: AddPopupMenuActions.emoji,
        icon: Icons.emoji_emotions_outlined,
        label: L10n.of(context).emojis,
      ),
    if (PlatformInfos.isMobile)
      _addMenuItem(
        context,
        value: AddPopupMenuActions.location,
        icon: Icons.gps_fixed_outlined,
        label: L10n.of(context).shareLocation,
      ),
    _addMenuItem(
      context,
      value: AddPopupMenuActions.poll,
      icon: Icons.poll_outlined,
      label: L10n.of(context).startPoll,
    ),
    // The classic menu separates the poll and the camera actions from the
    // file pickers with dividers; the Grok card relies on its pitch instead.
    if (!GrokMenuStyle.isActive) const PopupMenuDivider(),
    if (PlatformInfos.isMobile) ...[
      _addMenuItem(
        context,
        value: AddPopupMenuActions.videoCamera,
        icon: Icons.videocam_outlined,
        label: L10n.of(context).recordAVideo,
      ),
      _addMenuItem(
        context,
        value: AddPopupMenuActions.photoCamera,
        icon: Icons.camera_alt_outlined,
        label: L10n.of(context).takeAPhoto,
      ),
      if (!GrokMenuStyle.isActive) const PopupMenuDivider(),
    ],
    _addMenuItem(
      context,
      value: AddPopupMenuActions.video,
      icon: Icons.movie_outlined,
      label: L10n.of(context).sendVideo,
    ),
    _addMenuItem(
      context,
      value: AddPopupMenuActions.image,
      icon: Icons.image_outlined,
      label: L10n.of(context).sendImage,
    ),
    _addMenuItem(
      context,
      value: AddPopupMenuActions.file,
      icon: Icons.attachment_outlined,
      label: L10n.of(context).sendFile,
    ),
  ];

  /// One row of the add menu. The Grok style uses a bare outline icon and a
  /// fixed 44dp pitch with no dividers; the classic style keeps the stock
  /// Material row with its filled circle avatar.
  PopupMenuItem<AddPopupMenuActions> _addMenuItem(
    BuildContext context, {
    required AddPopupMenuActions value,
    required IconData icon,
    required String label,
  }) {
    final theme = Theme.of(context);
    if (!GrokMenuStyle.isActive) {
      return PopupMenuItem<AddPopupMenuActions>(
        value: value,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.onPrimaryContainer,
            foregroundColor: theme.colorScheme.primaryContainer,
            child: Icon(icon),
          ),
          title: Text(label),
          contentPadding: const EdgeInsets.all(0),
        ),
      );
    }
    return PopupMenuItem<AddPopupMenuActions>(
      value: value,
      height: GrokMenuStyle.itemPitch,
      padding: EdgeInsets.zero,
      child: GrokMenuItem(icon: icon, label: label),
    );
  }

  List<({AddPopupMenuActions value, IconData icon, String label})>
  _grokAddMenuEntries(BuildContext context) {
    final l10n = L10n.of(context);
    return [
      if (FluffyThemes.isGrokComposer)
        (
          value: AddPopupMenuActions.emoji,
          icon: Icons.emoji_emotions_outlined,
          label: l10n.emojis,
        ),
      if (PlatformInfos.isMobile)
        (
          value: AddPopupMenuActions.location,
          icon: Icons.gps_fixed_outlined,
          label: l10n.shareLocation,
        ),
      (
        value: AddPopupMenuActions.poll,
        icon: Icons.poll_outlined,
        label: l10n.startPoll,
      ),
      if (PlatformInfos.isMobile) ...[
        (
          value: AddPopupMenuActions.videoCamera,
          icon: Icons.videocam_outlined,
          label: l10n.recordAVideo,
        ),
        (
          value: AddPopupMenuActions.photoCamera,
          icon: Icons.camera_alt_outlined,
          label: l10n.takeAPhoto,
        ),
      ],
      (
        value: AddPopupMenuActions.video,
        icon: Icons.movie_outlined,
        label: l10n.sendVideo,
      ),
      (
        value: AddPopupMenuActions.image,
        icon: Icons.image_outlined,
        label: l10n.sendImage,
      ),
      (
        value: AddPopupMenuActions.file,
        icon: Icons.attachment_outlined,
        label: l10n.sendFile,
      ),
    ];
  }
}

/// Grok-style bottom-up anchored popover trigger for the composer `+` button.
/// Expands cleanly upward from the `+` button's exact anchor (`bottomLeft`
/// scale + subtle upward slide + fade) instead of Material's downward popup.
class _GrokAddPopoverButton extends StatefulWidget {
  final Color iconColor;
  final VoidCallback onBeforeOpen;
  final List<({AddPopupMenuActions value, IconData icon, String label})>
  Function(BuildContext)
  entriesBuilder;
  final ValueChanged<AddPopupMenuActions> onSelected;

  const _GrokAddPopoverButton({
    required this.iconColor,
    required this.onBeforeOpen,
    required this.entriesBuilder,
    required this.onSelected,
  });

  @override
  State<_GrokAddPopoverButton> createState() => _GrokAddPopoverButtonState();
}

class _GrokAddPopoverButtonState extends State<_GrokAddPopoverButton> {
  final GlobalKey _btnKey = GlobalKey();

  Future<void> _openPopover() async {
    HapticFeedback.lightImpact();
    widget.onBeforeOpen();
    final box = _btnKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final topLeft = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context);
    final entries = widget.entriesBuilder(context);
    final bottomOffset =
        (screen.height -
                topLeft.dy +
                GrokMenuStyle.composerButtonTopInset +
                GrokMenuStyle.composerGap)
            .clamp(72.0, screen.height - 160.0);
    final leftOffset = (topLeft.dx - GrokMenuStyle.composerEdgeInset).clamp(
      12.0,
      (screen.width - GrokMenuStyle.minWidth - 12.0).clamp(12.0, screen.width),
    );

    final picked = await showGeneralDialog<AddPopupMenuActions>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withAlpha(42),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogCtx, _, _) {
        final maxCardHeight = (screen.height - bottomOffset - 48.0).clamp(
          160.0,
          screen.height * 0.72,
        );
        return Stack(
          children: [
            Positioned(
              left: leftOffset,
              bottom: bottomOffset,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxCardHeight),
                child: SingleChildScrollView(
                  child: GrokMenu(
                    children: [
                      for (final item in entries)
                        GrokMenuItem(
                          icon: item.icon,
                          label: item.label,
                          onTap: () => Navigator.of(dialogCtx).pop(item.value),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              alignment: Alignment.bottomLeft,
              scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );

    if (!mounted || picked == null) return;
    HapticFeedback.selectionClick();
    widget.onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      key: _btnKey,
      child: IconButton(
        padding: EdgeInsets.zero,
        iconSize: 22,
        color: widget.iconColor,
        icon: const Icon(Icons.add),
        onPressed: _openPopover,
      ),
    );
  }
}

/// The Grok accent button records only when recording is available and the
/// composer has neither text nor an edit in progress.
class GrokComposerAccentButton extends StatelessWidget {
  const GrokComposerAccentButton({
    super.key,
    required this.platformCanRecord,
    required this.isEditing,
    required this.hasText,
    required this.onSend,
    required this.onRecord,
    required this.sendTooltip,
    required this.voiceTooltip,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final bool platformCanRecord;
  final bool isEditing;
  final bool hasText;
  final VoidCallback onSend;
  final VoidCallback onRecord;
  final String sendTooltip;
  final String voiceTooltip;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final canRecord = platformCanRecord && !isEditing && !hasText;
    return IconButton(
      padding: EdgeInsets.zero,
      iconSize: 18,
      tooltip: canRecord ? voiceTooltip : sendTooltip,
      onPressed: () {
        HapticFeedback.lightImpact();
        if (canRecord) {
          onRecord();
        } else {
          onSend();
        }
      },
      onLongPress: canRecord
          ? () {
              HapticFeedback.mediumImpact();
              onRecord();
            }
          : null,
      style: IconButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
      ),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.65, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: canRecord
            ? const _VoiceWaveIcon(key: ValueKey('voice'))
            : const Icon(Icons.arrow_upward_rounded, key: ValueKey('send')),
      ),
    );
  }
}

/// Grok's voice button draws five rounded bars with a double-peaked envelope
/// instead of the material waveform glyph, so the silhouette matches.
class _VoiceWaveIcon extends StatelessWidget {
  const _VoiceWaveIcon({super.key});

  /// Bar heights in dp, measured from the Grok accent button.
  static const List<double> _heights = [7.7, 16.3, 10.0, 16.3, 7.7];
  static const double _barWidth = 2.6;
  static const double _gap = 1.1;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < _heights.length; i++) ...[
          if (i > 0) const SizedBox(width: _gap),
          Container(
            width: _barWidth,
            height: _heights[i],
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(_barWidth / 2),
            ),
          ),
        ],
      ],
    );
  }
}

class _ChatAccountPicker extends StatelessWidget {
  final ChatController controller;

  const _ChatAccountPicker(this.controller);

  void _popupMenuButtonSelected(String mxid, BuildContext context) {
    final client = Matrix.of(
      context,
    ).currentBundle!.firstWhere((cl) => cl!.userID == mxid, orElse: () => null);
    if (client == null) {
      Logs().w('Attempted to switch to a non-existing client $mxid');
      return;
    }
    controller.setSendingClient(client);
  }

  @override
  Widget build(BuildContext context) {
    final clients = controller.currentRoomBundle;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: FutureBuilder<Profile>(
        future: controller.sendingClient.fetchOwnProfile(),
        builder: (context, snapshot) => PopupMenuButton<String>(
          useRootNavigator: true,
          onSelected: (mxid) => _popupMenuButtonSelected(mxid, context),
          itemBuilder: (BuildContext context) => clients
              .map(
                (client) => PopupMenuItem(
                  value: client!.userID,
                  child: FutureBuilder<Profile>(
                    future: client.fetchOwnProfile(),
                    builder: (context, snapshot) => ListTile(
                      leading: Avatar(
                        mxContent: snapshot.data?.avatarUrl,
                        name:
                            snapshot.data?.displayName ??
                            client.userID!.localpart,
                        size: 20,
                      ),
                      title: Text(snapshot.data?.displayName ?? client.userID!),
                      contentPadding: const EdgeInsets.all(0),
                    ),
                  ),
                ),
              )
              .toList(),
          child: Avatar(
            mxContent: snapshot.data?.avatarUrl,
            name:
                snapshot.data?.displayName ??
                Matrix.of(context).client.userID!.localpart,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _VoiceDictationBanner extends StatelessWidget {
  final VoiceDictationViewModelState state;
  final VoidCallback onCancel;
  final VoidCallback onStop;

  const _VoiceDictationBanner({
    required this.state,
    required this.onCancel,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final minutes = state.duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (state.duration.inSeconds % 60).toString().padLeft(2, '0');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: state.isFinishing
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            state.isFinishing
                ? l10n.voiceDictationFinishing
                : l10n.voiceDictationListening,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$minutes:$seconds',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 18,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (final level in state.rmsLevels)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 90),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      width: 2.5,
                      height: (4 + 14 * level).clamp(4.0, 18.0),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withAlpha(200),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            padding: EdgeInsets.zero,
            iconSize: 18,
            tooltip: l10n.cancel,
            color: theme.colorScheme.onSurfaceVariant,
            icon: const Icon(Icons.close_rounded),
            onPressed: onCancel,
          ),
          const SizedBox(width: 2),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            padding: EdgeInsets.zero,
            iconSize: 18,
            tooltip: l10n.voiceDictationStop,
            color: theme.colorScheme.primary,
            icon: const Icon(Icons.check_rounded),
            onPressed: onStop,
          ),
        ],
      ),
    );
  }
}
