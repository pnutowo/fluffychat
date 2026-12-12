// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showModalActionPopup<T>({
  required BuildContext context,
  required List<AdaptiveModalAction<T>> actions,
  String? title,
  String? message,
  String? cancelLabel,
  bool useRootNavigator = true,
}) {
  final theme = Theme.of(context);

  switch (theme.platform) {
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
    case TargetPlatform.windows:
    case TargetPlatform.linux:
      // The Grok style answers an action list with the sheet it uses for the
      // quick actions of a long press: a light sheet with a grab handle over
      // groups of grey cards. The classic style keeps the stock sheet list.
      if (GrokStyle.isActive) {
        HapticFeedback.selectionClick();
        final header = title ?? message;
        return showModalBottomSheet<T>(
          isScrollControlled: true,
          useRootNavigator: useRootNavigator,
          context: context,
          backgroundColor: Colors.transparent,
          elevation: 0,
          constraints: const BoxConstraints(maxWidth: 512),
          builder: (context) => GrokActionSheet(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.only(
                bottom: GrokStyle.actionSheetCardGap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (header != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        GrokStyle.cardMargin + GrokStyle.rowPadding,
                        0,
                        GrokStyle.cardMargin,
                        8,
                      ),
                      child: Text(
                        header,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.grokSubtitleColor,
                        ),
                      ),
                    ),
                  // One card per semantic group, the way Grok splits a long
                  // press into the actions that read the message and the ones
                  // that change it. The caller hands us one flat list, so it
                  // becomes one group and the cancel stays on its own.
                  GrokCard(
                    muted: true,
                    children: [
                      for (final action in actions)
                        GrokRow(
                          icon: action.icon?.icon,
                          title: action.label,
                          destructive: action.isDestructive,
                          chevron: false,
                          dividerInset: GrokStyle.textDividerInset,
                          onTap: () =>
                              Navigator.of(context).pop<T>(action.value),
                        ),
                    ],
                  ),
                  if (cancelLabel != null) ...[
                    const SizedBox(height: GrokStyle.actionSheetCardGap),
                    GrokCard(
                      muted: true,
                      children: [
                        GrokRow(
                          icon: Icons.close,
                          title: cancelLabel,
                          chevron: false,
                          dividerInset: GrokStyle.textDividerInset,
                          onTap: () => Navigator.of(context).pop(null),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }
      return showModalBottomSheet(
        isScrollControlled: true,
        useRootNavigator: useRootNavigator,
        context: context,
        clipBehavior: Clip.hardEdge,
        constraints: BoxConstraints(
          maxWidth: 512,
          maxHeight: MediaQuery.sizeOf(context).height - 32,
        ),
        builder: (context) => ListView(
          shrinkWrap: true,
          children: [
            if (title != null || message != null) ...[
              ListTile(
                title: title == null
                    ? null
                    : Text(title, style: theme.textTheme.labelSmall),
                subtitle: message == null ? null : Text(message),
              ),
              const Divider(height: 1),
            ],
            ...actions.map(
              (action) => ListTile(
                leading: action.icon,
                title: Text(
                  action.label,
                  maxLines: 1,
                  style: action.isDestructive
                      ? TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: action.isDefaultAction
                              ? FontWeight.bold
                              : null,
                        )
                      : null,
                ),
                onTap: () => Navigator.of(context).pop<T>(action.value),
              ),
            ),
            if (cancelLabel != null) ...[
              const Divider(height: 1),
              ListTile(
                title: Text(cancelLabel),
                onTap: () => Navigator.of(context).pop(null),
              ),
            ],
          ],
        ),
      );
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return showCupertinoModalPopup<T>(
        context: context,
        useRootNavigator: useRootNavigator,
        builder: (context) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 512),
          child: CupertinoActionSheet(
            title: title == null ? null : Text(title),
            message: message == null ? null : Text(message),
            cancelButton: cancelLabel == null
                ? null
                : CupertinoActionSheetAction(
                    onPressed: () => Navigator.of(context).pop(null),
                    child: Text(cancelLabel),
                  ),
            actions: actions
                .map(
                  (action) => CupertinoActionSheetAction(
                    isDestructiveAction: action.isDestructive,
                    isDefaultAction: action.isDefaultAction,
                    onPressed: () => Navigator.of(context).pop<T>(action.value),
                    child: Text(action.label, maxLines: 1),
                  ),
                )
                .toList(),
          ),
        ),
      );
  }
}

class AdaptiveModalAction<T> {
  final String label;
  final T value;
  Icon? icon;
  final bool isDefaultAction;
  final bool isDestructive;

  AdaptiveModalAction({
    required this.label,
    required this.value,
    this.icon,
    this.isDefaultAction = false,
    this.isDestructive = false,
  });
}
