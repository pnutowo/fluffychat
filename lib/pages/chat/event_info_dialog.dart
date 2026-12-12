// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

extension EventInfoDialogExtension on Event {
  void showInfoDialog(BuildContext context) => showAdaptiveBottomSheet(
    context: context,
    builder: (context) => EventInfoDialog(l10n: L10n.of(context), event: this),
  );
}

class EventInfoDialog extends StatelessWidget {
  final Event event;
  final L10n l10n;

  const EventInfoDialog({required this.event, required this.l10n, super.key});

  String prettyJson(MatrixEvent event) {
    const decoder = JsonDecoder();
    const encoder = JsonEncoder.withIndent('    ');
    final object = decoder.convert(jsonEncode(event.toJson()));
    return encoder.convert(object);
  }

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return _buildClassic(context);
    }

    final originalSource = event.originalSource;
    final sender = event.senderFromMemoryOrFallback;
    return GrokSheet(
      title: l10n.messageInfo,
      scrollBehindHeader: true,
      body: ListView(
        padding: GrokStyle.isActive
            ? EdgeInsets.only(
                top: GrokStyle.floatingHeaderExtent,
                bottom: MediaQuery.paddingOf(context).bottom,
              )
            : null,
        children: [
          GrokColumn(
            children: [
              GrokRow(
                leading: Avatar(
                  mxContent: sender.avatarUrl,
                  name: sender.calcDisplayname(),
                  client: event.room.client,
                  presenceUserId: event.senderId,
                ),
                title: sender.calcDisplayname(),
                subtitle: event.senderId,
                chevron: false,
                verticalPadding: GrokStyle.avatarRowVerticalPadding,
                dividerInset: GrokStyle.avatarRowDividerInset,
              ),
              GrokRow(
                icon: Icons.schedule_outlined,
                title: l10n.time,
                subtitle: event.originServerTs.localizedTime(context),
                chevron: false,
              ),
              GrokRow(
                icon: Icons.info_outline,
                title: l10n.status,
                subtitle: event.status.name,
                chevron: false,
              ),
            ],
          ),
          _JsonBlock(
            title: '${l10n.sourceCode}:',
            json: prettyJson(MatrixEvent.fromJson(event.toJson())),
          ),
          if (event.messageType != MessageTypes.BadEncrypted &&
              originalSource != null)
            _JsonBlock(
              title: '${l10n.encrypted}:',
              json: jsonEncode(originalSource),
            ),
          const SizedBox(height: GrokStyle.listBottomInset),
        ],
      ),
    );
  }

  /// Classic-mode widget tree, a line-for-line copy of the upstream dialog at
  /// 6a0fda583. Grok cards must not leak into this path.
  Widget _buildClassic(BuildContext context) {
    final theme = Theme.of(context);
    final originalSource = event.originalSource;
    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).messageInfo),
        leading: CloseButton(
          onPressed: Navigator.of(context, rootNavigator: false).pop,
        ),
      ),
      body: ListView(
        children: [
          ListTile(
            leading: Avatar(
              mxContent: event.senderFromMemoryOrFallback.avatarUrl,
              name: event.senderFromMemoryOrFallback.calcDisplayname(),
              client: event.room.client,
              presenceUserId: event.senderId,
            ),
            title: Text(L10n.of(context).sender),
            subtitle: Text(
              '${event.senderFromMemoryOrFallback.calcDisplayname()} [${event.senderId}]',
            ),
          ),
          ListTile(
            title: Text('${L10n.of(context).time}:'),
            subtitle: Text(event.originServerTs.localizedTime(context)),
          ),
          ListTile(
            title: Text('${L10n.of(context).status}:'),
            subtitle: Text(event.status.name),
          ),
          ListTile(title: Text('${L10n.of(context).sourceCode}:')),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Material(
              borderRadius: BorderRadius.circular(AppConfig.borderRadius),
              color: theme.colorScheme.surfaceContainer,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  prettyJson(MatrixEvent.fromJson(event.toJson())),
                  style: TextStyle(color: theme.colorScheme.onSurface),
                ),
              ),
            ),
          ),
          if (event.messageType != MessageTypes.BadEncrypted &&
              originalSource != null) ...[
            ListTile(title: Text('${L10n.of(context).encrypted}:')),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Material(
                borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                color: theme.colorScheme.surfaceContainer,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    prettyJson(originalSource),
                    style: TextStyle(color: theme.colorScheme.onSurface),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A titled block of selectable JSON, cut from the same card surface as the
/// rows above it so the sheet reads as one material.
class _JsonBlock extends StatelessWidget {
  final String title;
  final String json;

  const _JsonBlock({required this.title, required this.json});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GrokStyle.cardMargin,
        end: GrokStyle.cardMargin,
        top: GrokStyle.cardGap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: GrokStyle.dividerInset,
              bottom: GrokStyle.sectionBottomPadding,
            ),
            child: Text(
              title,
              style: TextStyle(fontSize: 13, color: theme.grokSubtitleColor),
            ),
          ),
          Material(
            color: theme.grokCardColor,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GrokStyle.cardRadius),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                json,
                style: TextStyle(
                  fontFamily: 'RobotoMono',
                  fontSize: 12,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
