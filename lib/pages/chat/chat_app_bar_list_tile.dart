// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';

class ChatAppBarListTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final bool linkify;
  final Widget? trailing;
  final void Function()? onTap;

  static const double fixedHeight = 40.0;

  const ChatAppBarListTile({
    super.key,
    this.leading,
    required this.title,
    this.linkify = true,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final leading = this.leading;
    final trailing = this.trailing;
    final tile = SizedBox(
      height: fixedHeight,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            ?leading,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: !linkify
                    ? Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      )
                    : Linkify(
                        text: title,
                        textScaleFactor: MediaQuery.textScalerOf(
                          context,
                        ).scale(1),
                        options: const LinkifyOptions(humanize: false),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                          overflow: TextOverflow.ellipsis,
                          fontSize: 14,
                        ),
                        linkStyle: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 14,
                          decoration: TextDecoration.underline,
                          decorationColor: theme.colorScheme.onSurfaceVariant,
                        ),
                        onOpen: (url) =>
                            UrlLauncher(context, url.url).launchUrl(),
                      ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    if (!FluffyThemes.isGrokComposer) return tile;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: theme.headerChipColor,
        shape: StadiumBorder(
          side: BorderSide(color: theme.headerChipBorderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: tile,
      ),
    );
  }
}
