// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// In Grok, the search field and results share the scrollable header inset.
/// Classic keeps the search field fixed above its independently scrolling list.
class GrokSearchResults extends StatelessWidget {
  final Widget search;
  final Widget results;

  const GrokSearchResults({
    super.key,
    required this.search,
    required this.results,
  });

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return Column(
        children: [
          search,
          Expanded(child: results),
        ],
      );
    }
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(
          child: SizedBox(height: GrokStyle.floatingHeaderExtent),
        ),
        SliverToBoxAdapter(child: search),
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverToBoxAdapter(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    (constraints.viewportMainAxisExtent -
                            constraints.precedingScrollExtent)
                        .clamp(0.0, double.infinity),
              ),
              child: results,
            ),
          ),
        ),
      ],
    );
  }
}
