// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import 'chat.dart';
import 'events/reply_content.dart';

class ReplyDisplay extends StatelessWidget {
  final ChatController controller;
  const ReplyDisplay(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reply = controller.replyEvent;
    final edit = controller.editEvent;
    final event = reply ?? edit;

    if (FluffyThemes.isGrokComposer) {
      final displayEvent = event != null && controller.timeline != null
          ? event.getDisplayEvent(controller.timeline!)
          : event;
      return AnimatedSize(
        duration: FluffyThemes.animationDuration,
        curve: FluffyThemes.animationCurve,
        clipBehavior: Clip.hardEdge,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.04, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: displayEvent == null
              ? const SizedBox.shrink(key: ValueKey('empty'))
              : Padding(
                  key: ValueKey(
                    '${reply != null ? 'reply' : 'edit'}:${displayEvent.eventId}',
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: theme.composerBorderColor),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (reply == null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 12,
                            ),
                            child: Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        Expanded(
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap:
                                  reply != null && controller.timeline != null
                                  ? () => controller.scrollToEventId(
                                      reply.eventId,
                                    )
                                  : null,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 12,
                                  top: 12,
                                  bottom: 12,
                                ),
                                child: FutureBuilder<User?>(
                                  initialData:
                                      displayEvent.senderFromMemoryOrFallback,
                                  future: reply == null
                                      ? null
                                      : displayEvent.fetchSenderUser(),
                                  builder: (context, snapshot) {
                                    final sender =
                                        snapshot.data ??
                                        displayEvent.senderFromMemoryOrFallback;
                                    final body = displayEvent
                                        .calcLocalizedBody(
                                          MatrixLocals(L10n.of(context)),
                                          hideReply: true,
                                          plaintextBody: true,
                                        )
                                        .trim()
                                        .replaceAll(RegExp(r'[\r\n]+'), ' ');
                                    return Text.rich(
                                      TextSpan(
                                        children: [
                                          if (reply != null)
                                            TextSpan(
                                              text:
                                                  '${sender.calcDisplayname()}: ',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          TextSpan(text: body),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: L10n.of(context).close,
                          icon: const Icon(Icons.close, size: 18),
                          color: theme.colorScheme.onSurfaceVariant,
                          onPressed: controller.cancelReplyEventAction,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      );
    }

    return AnimatedSize(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      clipBehavior: Clip.hardEdge,
      child: controller.editEvent != null || controller.replyEvent != null
          ? Material(
              color: theme.colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: IconButton(
                        tooltip: L10n.of(context).close,
                        icon: const Icon(Icons.close),
                        onPressed: controller.cancelReplyEventAction,
                      ),
                    ),
                    Expanded(
                      child: controller.replyEvent != null
                          ? ReplyContent(
                              controller.replyEvent!,
                              timeline: controller.timeline,
                            )
                          : _EditContent(
                              controller.editEvent?.getDisplayEvent(
                                controller.timeline!,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            )
          : SizedBox.shrink(),
    );
  }
}

class _EditContent extends StatelessWidget {
  final Event? event;

  const _EditContent(this.event);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final event = this.event;
    if (event == null) {
      return const SizedBox.shrink();
    }
    return Row(
      children: <Widget>[
        Icon(Icons.edit, color: theme.colorScheme.primary),
        Container(width: 15.0),
        // Upstream laid this text out unbounded, which overflowed the row for a
        // long edit; the fork keeps it inside the row.
        Expanded(
          child: Text(
            event
                .calcLocalizedBody(
                  MatrixLocals(L10n.of(context)),
                  hideReply: true,
                )
                .trim()
                .replaceAll('\n', ' '),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: TextStyle(color: theme.textTheme.bodyMedium!.color),
          ),
        ),
      ],
    );
  }
}
