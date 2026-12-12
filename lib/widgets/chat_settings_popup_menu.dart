// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/grok_menu.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'matrix.dart';

enum ChatPopupMenuActions { details, encryption, leave, search }

class ChatSettingsPopupMenu extends StatefulWidget {
  final Room room;
  final bool displayChatDetails;

  /// Overrides the default vertical three dot trigger. The Grok style header
  /// shows the overflow menu as a horizontal ellipsis inside a floating chip,
  /// so it needs to own the trigger widget instead of letting the button build
  /// its own icon.
  final Widget? child;

  const ChatSettingsPopupMenu(
    this.room,
    this.displayChatDetails, {
    super.key,
    this.child,
  });

  @override
  ChatSettingsPopupMenuState createState() => ChatSettingsPopupMenuState();
}

class ChatSettingsPopupMenuState extends State<ChatSettingsPopupMenu> {
  StreamSubscription? notificationChangeSub;

  @override
  void dispose() {
    notificationChangeSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    notificationChangeSub ??= Matrix.of(context).client.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.accountData?.any(
                (accountData) => accountData.type == 'm.push_rules',
              ) ??
              false,
        )
        .listen((u) => setState(() {}));
    return Stack(
      alignment: Alignment.center,
      children: [
        const SizedBox.shrink(),
        PopupMenuButton<ChatPopupMenuActions>(
          useRootNavigator: true,
          // Grok's card is a fixed 247dp wide regardless of label length.
          constraints: GrokMenuStyle.isActive
              ? const BoxConstraints(
                  minWidth: GrokMenuStyle.minWidth,
                  maxWidth: GrokMenuStyle.maxWidth,
                )
              : null,
          offset: GrokMenuStyle.isActive
              ? const Offset(0, GrokMenuStyle.topGap)
              : Offset.zero,
          onSelected: (choice) async {
            switch (choice) {
              case ChatPopupMenuActions.leave:
                final l10n = L10n.of(context);
                final router = GoRouter.of(context);
                final confirmed = await showOkCancelAlertDialog(
                  context: context,
                  title: l10n.areYouSure,
                  message: l10n.archiveRoomDescription,
                  okLabel: l10n.leave,
                  cancelLabel: l10n.cancel,
                  isDestructive: true,
                );
                if (confirmed != OkCancelResult.ok) return;
                if (!context.mounted) return;
                final result = await showFutureLoadingDialog(
                  context: context,
                  future: () => widget.room.leave(),
                );
                if (result.error == null) {
                  router.go('/rooms');
                }

                break;
              case ChatPopupMenuActions.details:
                _showChatDetails();
                break;
              case ChatPopupMenuActions.search:
                context.go('/rooms/${widget.room.id}/search');
                break;
              case ChatPopupMenuActions.encryption:
                context.go('/rooms/${widget.room.id}/encryption');
                break;
            }
          },
          itemBuilder: (BuildContext context) => [
            if (widget.displayChatDetails && widget.room.membership == .join)
              _item(
                context,
                value: ChatPopupMenuActions.details,
                icon: Icons.info_outline_rounded,
                label: L10n.of(context).chatDetails,
              ),
            if (widget.room.membership case .join || .leave)
              _item(
                context,
                value: ChatPopupMenuActions.search,
                icon: Icons.search_outlined,
                label: L10n.of(context).search,
              ),
            if (widget.room.membership case .join || .leave)
              _item(
                context,
                value: ChatPopupMenuActions.encryption,
                icon: Icons.lock_outlined,
                label: L10n.of(context).encryption,
              ),
            _item(
              context,
              value: ChatPopupMenuActions.leave,
              icon: Icons.delete_outlined,
              label: L10n.of(context).leave,
              destructive: true,
            ),
          ],
          child: widget.child,
        ),
      ],
    );
  }

  /// One menu row. The Grok style uses a bare outline icon and a fixed 44dp
  /// pitch with no dividers; the classic style keeps the stock Material row.
  PopupMenuItem<ChatPopupMenuActions> _item(
    BuildContext context, {
    required ChatPopupMenuActions value,
    required IconData icon,
    required String label,
    bool destructive = false,
  }) {
    if (!GrokMenuStyle.isActive) {
      return PopupMenuItem<ChatPopupMenuActions>(
        value: value,
        child: Row(
          children: [Icon(icon), const SizedBox(width: 12), Text(label)],
        ),
      );
    }
    return PopupMenuItem<ChatPopupMenuActions>(
      value: value,
      height: GrokMenuStyle.itemPitch,
      padding: EdgeInsets.zero,
      child: GrokMenuItem(icon: icon, label: label, destructive: destructive),
    );
  }

  void _showChatDetails() {
    if (GoRouterState.of(context).uri.path.endsWith('/details')) {
      context.go('/rooms/${widget.room.id}');
    } else {
      context.go('/rooms/${widget.room.id}/details');
    }
  }
}
