// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

class MaxWidthBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool withScrolling;
  final EdgeInsets? innerPadding;

  /// Reserve the floating header inside the scroll view rather than above it.
  final bool scrollBehindGrokHeader;

  const MaxWidthBody({
    required this.child,
    this.maxWidth = 600,
    this.withScrolling = true,
    this.innerPadding,
    this.scrollBehindGrokHeader = false,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final theme = Theme.of(context);
          final isGrok = GrokStyle.isActive;

          final desiredWidth = isGrok
              ? 760.0
              : FluffyThemes.columnWidth * 1.5;
          final Widget body;
          if (isGrok) {
            body = constraints.maxWidth <= desiredWidth
                ? child
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: desiredWidth),
                      child: child,
                    ),
                  );
          } else {
            body = constraints.maxWidth <= desiredWidth
                ? child
                : Container(
                    alignment: Alignment.topCenter,
                    padding: const EdgeInsets.all(32),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: desiredWidth),
                      child: Material(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppConfig.borderRadius,
                          ),
                          side: BorderSide(color: theme.dividerColor),
                        ),
                        clipBehavior: Clip.hardEdge,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16.0),
                          child: child,
                        ),
                      ),
                    ),
                  );
          }
          if (!withScrolling) return body;

          return SingleChildScrollView(
            padding: innerPadding,
            physics: const ScrollPhysics(),
            child: scrollBehindGrokHeader && isGrok
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: GrokStyle.floatingHeaderExtent),
                      body,
                    ],
                  )
                : body,
          );
        },
      ),
    );
  }
}
