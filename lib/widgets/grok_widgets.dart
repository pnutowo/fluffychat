// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'grok_menu.dart';

/// The Grok Bot surface vocabulary: a light page, white cards with a large
/// corner radius, bare outline icons and hairlines that stop short of the card
/// edge.
///
/// Measured from the Grok Bot settings sheet on a 411.4dp wide screen: a
/// `#F7F7F7` page carrying `#FFFFFF` cards inset by 17.1dp, a 14dp corner
/// radius, a 52dp one line row pitch and a `#F3F3F3` hairline that starts 18dp
/// inside the card and runs full bleed to its right edge. The same geometry is
/// reused by every secondary page so the app reads as one surface family; the
/// classic message style keeps the stock Material lists untouched.
class GrokStyle {
  const GrokStyle._();

  /// Whether the Grok styling is active. The classic style keeps the stock
  /// Material lists so nothing changes for users who picked it.
  static bool get isActive => MessageStyle.current.isGrok;

  static const double cardMargin = FluffyThemes.grokCardMargin;
  static const double cardRadius = FluffyThemes.grokCardRadius;
  static const double cardGap = FluffyThemes.grokCardGap;
  static const double rowMinHeight = FluffyThemes.grokRowMinHeight;
  static const double rowPadding = FluffyThemes.grokRowPadding;
  static const double gap = FluffyThemes.grokRowGap;
  static const double iconSize = FluffyThemes.grokIconSize;
  static const double dividerInset = FluffyThemes.grokDividerInset;
  static const double dividerThickness = FluffyThemes.grokDividerThickness;

  /// Vertical padding inside a row. Tuned so a one line row lands on the 52dp
  /// pitch and a row with a subtitle lands on the 72dp one.
  static const double rowVerticalPadding = 13.5;

  /// Vertical padding of the profile row, which carries a 44dp avatar and
  /// therefore needs no shrinking.
  static const double profileRowVerticalPadding = 14.0;

  /// Vertical padding of a row whose trailing widget is a 48dp switch. The tap
  /// target is taller than a line of text, so the padding gives way to keep the
  /// 52dp pitch.
  static const double switchRowVerticalPadding = 2.0;

  /// Vertical padding of a row that leads with a 40dp avatar. The avatar sets
  /// the height, so the text does not need to breathe on its own.
  static const double avatarRowVerticalPadding = 6.0;

  /// Side of the avatar a row leads with, matching [Avatar.defaultSize].
  ///
  /// The settings rows lead with a 22dp icon, so the hairline between them stops
  /// on the icon's left edge. An avatar is wider, so a row that uses one asks
  /// for a deeper inset to keep the hairline under the text instead.
  static const double avatarSize = 48.0;

  /// Inset of the hairline under an avatar row: the row padding, the avatar and
  /// the gap that follows it.
  static const double avatarRowDividerInset = rowPadding + avatarSize + gap;

  /// Inset of the hairline under an icon row that starts on the title instead
  /// of on the icon. Measured 51.4dp from the left edge of the Grok Bot action
  /// sheet, where the line lines up with the labels rather than the glyphs.
  static const double textDividerInset = rowPadding + iconSize + gap;

  /// Side of the avatar of a conversation list row. Measured from the Grok Bot
  /// chat list, whose avatars are 142px wide on a 3.5x screen.
  static const double listAvatarSize = 41.0;

  /// Space between a row title and its subtitle.
  static const double subtitleGap = 3.5;

  /// Breathing room above the floating close button.
  static const double headerTopInset = 14.0;

  /// Gap between the floating header row and the first card.
  static const double headerBottomInset = 20.0;

  /// Initial scrollable space below the status bar for the floating header.
  static const double floatingHeaderExtent =
      headerTopInset + FluffyThemes.headerChipHeight + headerBottomInset;

  /// Diameter of the ✕ glyph. Grok draws it 14.3dp wide inside a 44dp circle.
  static const double closeIconSize = 24.5;

  /// Run out space under the last card.
  static const double listBottomInset = 24.0;

  /// Space above the first card of a sub page, below its floating back button.
  static const double listTopInset = 0.0;

  /// Space above a section label.
  static const double sectionTopPadding = 20.0;

  /// Space between a section label and the card it introduces.
  static const double sectionBottomPadding = 8.0;

  /// Size of the icon a placeholder list is centred on.
  static const double emptyIconSize = 64.0;

  /// Corner radius of the top of a modal sheet.
  static const double sheetRadius = 20.0;

  /// Corner radius of the top of an action sheet. Measured from the Grok Bot
  /// message action sheet, whose 94px corner works out to 26.9dp.
  static const double actionSheetRadius = 27.0;

  /// The grab handle of an action sheet: 32dp wide, 4dp tall, 22dp below its
  /// top edge.
  static const double actionSheetHandleWidth = 32.0;
  static const double actionSheetHandleHeight = 4.0;
  static const double actionSheetHandleTopInset = 22.0;

  /// Gap between two action cards of the same sheet.
  static const double actionSheetCardGap = 12.0;
}

/// A settings row that this account or platform does not provide.
///
/// Cards drop these entirely, so hiding a row never leaves a stray hairline
/// behind.
class GrokHidden extends StatelessWidget {
  const GrokHidden({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The chrome of a settings sub page in the Grok style: the `#F7F7F7` page, a
/// floating circular back button where the app bar used to be, and the cards
/// below it.
///
/// The classic style keeps the stock app bar so nothing changes for users who
/// picked it.
class GrokPage extends StatelessWidget {
  final String title;
  final Widget body;

  /// Trailing controls of the header, shown beside the back button in the
  /// Grok style and passed to the app bar in the classic style.
  final List<Widget> actions;

  /// Replaces the back button, for pages that leave through their own action
  /// such as the emote editor's cancel.
  final Widget? leading;

  /// A strip under the header, such as the emote editor's pack chips.
  final PreferredSizeWidget? bottom;

  /// Opt in when [body] is a scrollable that reserves [GrokStyle.floatingHeaderExtent]
  /// inside its scroll content, allowing it to move behind the fixed controls.
  final bool scrollBehindHeader;

  /// Set when the upstream page used a bare app bar. The classic branch then
  /// leaves Flutter's own back button and title alignment in place instead of
  /// applying the wide layout rules the other converted pages share.
  final bool classicBareAppBar;

  /// Leading widget of the classic app bar, for pages whose upstream bar drew
  /// its own back button instead of the implied one.
  final Widget? classicLeading;

  const GrokPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.leading,
    this.bottom,
    this.scrollBehindHeader = false,
    this.classicBareAppBar = false,
    this.classicLeading,
  });

  bool _hasImperativeMatch(Iterable<RouteMatchBase> matches) {
    for (final match in matches) {
      if (match is ImperativeRouteMatch) return true;
      if (match is ShellRouteMatch && _hasImperativeMatch(match.matches)) {
        return true;
      }
    }
    return false;
  }

  Iterable<RouteMatch> _flattenRouteMatches(
    Iterable<RouteMatchBase> matches,
  ) sync* {
    for (final match in matches) {
      if (match is ShellRouteMatch) {
        yield* _flattenRouteMatches(match.matches);
      } else if (match is ImperativeRouteMatch) {
        yield* _flattenRouteMatches(match.matches.matches);
      } else if (match is RouteMatch) {
        yield match;
      }
    }
  }

  bool _shouldHideDefaultLeading(BuildContext context) {
    if (classicBareAppBar || !FluffyThemes.isColumnMode(context)) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && route.settings is! Page) {
      return false;
    }
    final router = GoRouter.maybeOf(context);
    final path = router?.routeInformationProvider.value.uri.path;
    if (path == null) return false;
    final topMatches = router?.routerDelegate.currentConfiguration.matches;
    if (topMatches != null && _hasImperativeMatch(topMatches)) {
      return false;
    }
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.length == 2 && segments[0] == 'rooms') {
      return const {
        'archive',
        'newprivatechat',
        'newgroup',
        'newspace',
      }.contains(segments[1]);
    }
    if (segments.length == 3 &&
        segments[0] == 'rooms' &&
        segments[1] == 'settings') {
      final flattened = topMatches == null
          ? const <RouteMatch>[]
          : _flattenRouteMatches(topMatches).toList();
      final settingsSubpageDepth = flattened
          .where((m) => m.matchedLocation.startsWith('/rooms/settings/'))
          .length;
      if (settingsSubpageDepth > 1) {
        return false;
      }
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final leading = this.leading;
    final bottom = this.bottom;
    if (!GrokStyle.isActive) {
      final classicLeading = this.classicLeading ?? leading;
      return Scaffold(
        appBar: classicBareAppBar
            ? AppBar(
                title: Text(title),
                leading: classicLeading,
                actions: actions,
                bottom: bottom,
              )
            : AppBar(
                title: Text(title),
                automaticallyImplyLeading: !FluffyThemes.isColumnMode(context),
                centerTitle: FluffyThemes.isColumnMode(context),
                leading: classicLeading,
                actions: actions,
                bottom: bottom,
              ),
        body: body,
      );
    }
    final theme = Theme.of(context);
    final showDefaultLeading =
        leading == null && !_shouldHideDefaultLeading(context);
    final effectiveLeading =
        leading ??
        (showDefaultLeading
            ? ChatAppBarChip.icon(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onTap: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.arrow_back,
                  size: GrokStyle.closeIconSize,
                  color: theme.headerIconColor,
                ),
              )
            : null);
    if (scrollBehindHeader && bottom == null) {
      return Scaffold(
        backgroundColor: theme.grokBackgroundColor,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Positioned.fill(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: body,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GrokFloatingHeaderScrim(
                  color: theme.grokBackgroundColor,
                ),
              ),
              PositionedDirectional(
                top: GrokStyle.headerTopInset,
                start: FluffyThemes.headerChipMargin,
                end: FluffyThemes.headerChipMargin,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: FluffyThemes.headerChipHeight,
                  ),
                  child: Row(
                    children: [
                      ?effectiveLeading,
                      if (title.trim().isNotEmpty) ...[
                        if (effectiveLeading != null)
                          const SizedBox(width: 12),
                        Expanded(
                          child: IgnorePointer(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  (theme.textTheme.titleMedium ??
                                          const TextStyle())
                                      .copyWith(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                        color: theme.headerIconColor,
                                      ),
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      if (actions.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: FluffyThemes.headerChipGap,
                          children: actions,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: theme.grokBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: FluffyThemes.headerChipMargin,
                end: FluffyThemes.headerChipMargin,
                top: GrokStyle.headerTopInset,
                bottom: bottom == null
                    ? GrokStyle.headerBottomInset
                    : GrokStyle.listTopInset,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: FluffyThemes.headerChipHeight,
                ),
                child: Row(
                  children: [
                    ?effectiveLeading,
                    if (title.trim().isNotEmpty) ...[
                      if (effectiveLeading != null) const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (theme.textTheme.titleMedium ?? const TextStyle())
                                  .copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: theme.headerIconColor,
                                  ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: FluffyThemes.headerChipGap,
                        children: actions,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (bottom != null)
              SizedBox(height: bottom.preferredSize.height, child: bottom),
            // The pages below still wrap their content in a MaxWidthBody, whose
            // SafeArea would pad the top a second time, so the top inset of
            // this column is handed over instead.
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A section label above a card, drawn as plain grey text the way Grok labels
/// the groups of its settings sheet.
///
/// The classic style keeps the bold, tinted list header FluffyChat has always
/// used for the same spot.
class GrokSection extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Gap above the label. It separates the label from the card before it, so
  /// [GrokColumn] drops it for a label that opens the page.
  final double topPadding;

  const GrokSection({
    super.key,
    required this.title,
    this.subtitle,
    this.topPadding = GrokStyle.sectionTopPadding,
  });

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return ListTile(
        title: Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.secondary,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: subtitle == null ? null : Text(subtitle!),
      );
    }
    final theme = Theme.of(context);
    final sectionSubtitle = subtitle;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: GrokStyle.cardMargin + GrokStyle.dividerInset,
        end: GrokStyle.cardMargin,
        top: topPadding,
        bottom: GrokStyle.sectionBottomPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
              fontSize: sectionSubtitle == null ? 12.5 : 14.5,
              fontWeight: FontWeight.w600,
              letterSpacing: sectionSubtitle == null ? 0.3 : -0.1,
              height: 1.3,
              color: sectionSubtitle == null
                  ? theme.grokSubtitleColor
                  : theme.colorScheme.onSurface.withValues(alpha: 0.9),
            ),
          ),
          if (sectionSubtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              sectionSubtitle,
              style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontSize: 12.5,
                height: 1.45,
                color: theme.grokSubtitleColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A vertical list of settings content that the Grok style regroups into
/// cards.
///
/// Pass the rows in the order the classic list shows them, using a [Divider] to
/// mark the boundary between two cards and a [GrokSection] to label a
/// group. The classic style renders the list untouched.
class GrokColumn extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  /// Cross axis alignment of the classic column, so a page that stretched its
  /// rows upstream keeps doing so. The Grok cards always fill the width.
  final CrossAxisAlignment crossAxisAlignment;

  const GrokColumn({
    super.key,
    required this.children,
    this.padding,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return Column(crossAxisAlignment: crossAxisAlignment, children: children);
    }
    final blocks = <Widget>[];
    // Which blocks are section labels: a label owns the spacing above it, so
    // the card gap around it is dropped.
    final isLabel = <bool>[];
    // Which blocks are neither a card nor a label, such as a placeholder.
    final isPlain = <bool>[];
    var rows = <Widget>[];
    void add(Widget block, {required bool label, bool plain = false}) {
      blocks.add(block);
      isLabel.add(label);
      isPlain.add(plain);
    }

    void flush() {
      if (rows.isEmpty) return;
      add(GrokCard(children: rows), label: false);
      rows = [];
    }

    for (final child in children) {
      if (child is Divider) {
        flush();
        continue;
      }
      if (child is GrokSection) {
        flush();
        add(child, label: true);
        continue;
      }
      // A placeholder fills the page rather than sitting in a card of its own.
      if (child is GrokEmptyState) {
        flush();
        add(child, label: false, plain: true);
        continue;
      }
      if (child is GrokHidden) continue;
      rows.add(child);
    }
    flush();

    return ListTileTheme(
      data: ListTileThemeData(
        contentPadding: const EdgeInsetsDirectional.symmetric(
          horizontal: GrokStyle.rowPadding,
          vertical: 2,
        ),
        minTileHeight: GrokStyle.rowMinHeight,
        horizontalTitleGap: GrokStyle.gap,
        minLeadingWidth: GrokStyle.iconSize,
        iconColor: Theme.of(
          context,
        ).colorScheme.onSurface.withValues(alpha: 0.84),
        titleTextStyle:
            (Theme.of(context).textTheme.bodyLarge ?? const TextStyle())
                .copyWith(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  height: 1.32,
                  letterSpacing: -0.1,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
        subtitleTextStyle:
            (Theme.of(context).textTheme.bodySmall ?? const TextStyle())
                .copyWith(
                  fontSize: 12.5,
                  height: 1.42,
                  color: Theme.of(context).grokSubtitleColor,
                ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: GrokStyle.listTopInset),
          for (var i = 0; i < blocks.length; i++) ...[
            // A section label brings its own spacing, so stacking the card gap
            // on top of it would push the label far off the card it belongs to.
            // A label that opens the page has no card above it to separate from
            // either, so its own top gap is dropped as well.
            if (i > 0 && !isLabel[i] && !isLabel[i - 1] && !isPlain[i])
              const SizedBox(height: GrokStyle.cardGap),
            if (i == 0 && blocks[i] is GrokSection)
              GrokSection(
                title: (blocks[i] as GrokSection).title,
                subtitle: (blocks[i] as GrokSection).subtitle,
                topPadding: 0,
              )
            else if (isPlain[i])
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 32),
                child: blocks[i],
              )
            else
              blocks[i],
          ],
          const SizedBox(height: GrokStyle.listBottomInset),
        ],
      ),
    );
  }
}

/// What a card needs to know about a row to draw the hairline above it.
///
/// Widgets that wrap a [GrokRow] in their own build method, such as a member
/// list item, implement this so their leading avatar still moves the hairline
/// under the text.
abstract interface class GrokRowInset {
  /// Where the hairline above this row starts, or null for the default.
  double? get grokDividerInset;
}

/// A white card grouping several settings rows, cut from the same surface as
/// the Grok composer and popup menus.
///
/// Rows are separated by a hairline that is inset from the left edge and runs
/// full bleed to the right, the way Grok's grouped list is drawn.
class GrokCard extends StatelessWidget {
  final List<Widget> children;

  /// Whether the card is cut from the grey action surface instead of the white
  /// settings surface. Grok darkens the group cards of its action sheets, since
  /// they sit on a sheet that is lighter than the page behind it.
  final bool muted;

  const GrokCard({super.key, required this.children, this.muted = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = children.where((child) => child is! GrokHidden).toList();
    // The classic style keeps a bare column, so a standalone card still reads
    // the way the stock list around it does.
    if (!GrokStyle.isActive) return Column(children: rows);
    // A row that leads with an avatar keeps the hairlines of the whole card
    // under the text instead of under the pictures, so a card that mixes an
    // avatar row with a plain one still reads as one grid.
    var inset = GrokStyle.dividerInset;
    for (final child in rows) {
      final rowInset = switch (child) {
        GrokRow(:final dividerInset) => dividerInset,
        GrokRowInset(:final grokDividerInset) => grokDividerInset,
        _ => null,
      };
      if (rowInset != null && rowInset > inset) inset = rowInset;
    }
    Widget divider() => Container(
      height: GrokStyle.dividerThickness,
      margin: EdgeInsetsDirectional.only(start: inset),
      color: muted ? theme.grokGroupDividerColor : theme.grokDividerColor,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: GrokStyle.cardMargin,
      ),
      child: Material(
        color: muted ? theme.incomingCardColor : theme.grokCardColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GrokStyle.cardRadius),
          side: BorderSide(
            color: theme.brightness == Brightness.dark
                ? const Color(0xFF28282C)
                : const Color(0xFFEAEAEF),
            width: 0.8,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in rows.indexed) ...[
              if (index > 0) divider(),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

/// One row of a Grok card: a bare outline icon or a custom leading widget, a
/// title, an optional subtitle and trailing widgets.
///
/// A chevron is added automatically when the row is navigable, matching the
/// chevron Grok draws on every row that opens another screen.
class GrokRow extends StatelessWidget {
  final IconData? icon;

  /// Replaces the [icon] slot, for rows that lead with an avatar or a badge.
  final Widget? leading;

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool destructive;

  /// How many lines the title may wrap to before it is ellipsised.
  final int titleMaxLines;

  /// How many lines the subtitle may wrap to before it is ellipsised.
  final int subtitleMaxLines;

  /// Whether to draw a trailing chevron. Grok marks every row that opens
  /// another screen with one, so the default draws it whenever the row has a
  /// tap handler and nothing else at its trailing edge.
  final bool? chevron;

  /// Vertical padding of this row. Rows whose trailing widget is taller than a
  /// line of text, such as a switch, shrink it so they keep the 52dp pitch.
  final double verticalPadding;

  /// Where the hairline above this row starts. Defaults to the icon inset; a
  /// row that leads with an avatar asks for [GrokStyle.avatarRowDividerInset].
  final double? dividerInset;

  const GrokRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.destructive = false,
    this.titleMaxLines = 1,
    this.subtitleMaxLines = 1,
    this.chevron,
    this.verticalPadding = GrokStyle.rowVerticalPadding,
    this.dividerInset,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    final trailing = this.trailing;
    final leading = this.leading;

    // The classic style keeps the stock Material row, so a page that switched
    // to this widget still looks the way it always did.
    if (!GrokStyle.isActive) {
      return ListTile(
        leading: leading ?? (icon == null ? null : Icon(icon, size: 24)),
        title: Text(
          title,
          maxLines: titleMaxLines,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                maxLines: subtitleMaxLines,
                overflow: TextOverflow.ellipsis,
              ),
        trailing:
            trailing ??
            (chevron == true ? const Icon(Icons.chevron_right) : null),
        onTap: onTap,
        selected: selected,
        enabled: !destructive,
        textColor: destructive ? GrokMenuStyle.destructiveColor : null,
      );
    }

    final accentColor = destructive
        ? GrokMenuStyle.destructiveColor
        : theme.colorScheme.onSurface.withValues(alpha: 0.84);
    final titleColor = destructive
        ? GrokMenuStyle.destructiveColor
        : theme.colorScheme.onSurface;
    final showChevron = (chevron ?? (onTap != null)) && trailing == null;

    Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: GrokStyle.rowMinHeight),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: GrokStyle.rowPadding,
            vertical: verticalPadding,
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: GrokStyle.gap),
              ] else if (icon != null) ...[
                Icon(icon, size: GrokStyle.iconSize, color: accentColor),
                const SizedBox(width: GrokStyle.gap),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: titleMaxLines,
                      overflow: TextOverflow.ellipsis,
                      style: (theme.textTheme.bodyLarge ?? const TextStyle())
                          .copyWith(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                            height: 1.32,
                            letterSpacing: -0.1,
                            color: titleColor,
                          ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: GrokStyle.subtitleGap),
                      Text(
                        subtitle,
                        maxLines: subtitleMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: (theme.textTheme.bodySmall ?? const TextStyle())
                            .copyWith(
                              fontSize: 12.5,
                              height: 1.42,
                              color: theme.grokSubtitleColor,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: GrokStyle.gap),
                trailing,
              ],
              if (showChevron) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: theme.grokTrailingColor,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (selected) {
      row = ColoredBox(color: theme.grokSelectedRowColor, child: row);
    }
    return row;
  }
}

/// A trailing control of the floating Grok header: the same circular chip as
/// the back button, wrapping one icon or a short text label.
///
/// The classic style falls back to the app bar's `IconButton` so pages keep the
/// stock header they had before.
class GrokHeaderAction extends StatelessWidget {
  final IconData? icon;

  /// Short text label, for actions such as the encryption page's help link.
  final String? label;

  final String? tooltip;
  final VoidCallback? onTap;

  const GrokHeaderAction({
    super.key,
    this.icon,
    this.label,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    if (!GrokStyle.isActive) {
      if (label != null) {
        return TextButton(onPressed: onTap, child: Text(label));
      }
      return IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onTap);
    }
    final theme = Theme.of(context);
    final actionIcon = icon;
    if (label != null) {
      return ChatAppBarChip(
        tooltip: tooltip,
        onTap: onTap,
        child: Text(
          label,
          style: TextStyle(fontSize: 15, color: theme.headerIconColor),
        ),
      );
    }
    return ChatAppBarChip.icon(
      tooltip: tooltip,
      onTap: onTap,
      icon: Icon(
        actionIcon,
        size: GrokStyle.closeIconSize,
        color: theme.headerIconColor,
      ),
    );
  }
}

/// The pill search field of the Grok surfaces: a white capsule with a hairline,
/// a grey hint and a bare outline glass.
///
/// Five pages grew the same `secondaryContainer` pill before this widget
/// existed, so it now takes the surface tokens of the card family instead and
/// falls back to the stock pill for the classic style.
class GrokSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final bool autofocus;
  final bool enabled;

  /// Replaces the magnifying glass, for a field that shows its own progress.
  final Widget? leading;

  /// Trailing control, usually a clear button.
  final Widget? trailing;

  /// Outer padding. Grok aligns the field with the cards, so the default keeps
  /// [GrokStyle.cardMargin] to the page edges.
  final EdgeInsetsGeometry padding;

  const GrokSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.autofocus = false,
    this.enabled = true,
    this.leading,
    this.trailing,
    this.padding = const EdgeInsetsDirectional.symmetric(
      horizontal: GrokStyle.cardMargin,
      vertical: 8,
    ),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final leading = this.leading;
    final trailing = this.trailing;
    return Padding(
      padding: padding,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: textInputAction,
        autofocus: autofocus,
        enabled: enabled,
        style: GrokStyle.isActive
            ? TextStyle(fontSize: 15, color: theme.colorScheme.onSurface)
            : null,
        decoration: InputDecoration(
          filled: true,
          fillColor: GrokStyle.isActive
              ? theme.composerColor
              : theme.colorScheme.secondaryContainer,
          border: OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.circular(99),
          ),
          enabledBorder: GrokStyle.isActive
              ? OutlineInputBorder(
                  borderSide: BorderSide(color: theme.composerBorderColor),
                  borderRadius: BorderRadius.circular(99),
                )
              : null,
          focusedBorder: GrokStyle.isActive
              ? OutlineInputBorder(
                  borderSide: BorderSide(color: theme.composerBorderColor),
                  borderRadius: BorderRadius.circular(99),
                )
              : null,
          hintStyle: GrokStyle.isActive
              ? TextStyle(
                  color: theme.composerHintColor,
                  fontWeight: FontWeight.normal,
                )
              : TextStyle(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.normal,
                ),
          hintText: hintText,
          prefixIcon:
              leading ??
              Icon(
                Icons.search_outlined,
                size: GrokStyle.iconSize,
                color: GrokStyle.isActive
                    ? theme.composerIconColor
                    : theme.colorScheme.onPrimaryContainer,
              ),
          suffixIcon: trailing,
          contentPadding: GrokStyle.isActive
              ? const EdgeInsetsDirectional.symmetric(vertical: 14)
              : null,
        ),
      ),
    );
  }
}

/// Soft vertical gradient placed behind floating Grok header chips so
/// scrolled content fades smoothly before passing behind the circular controls.
class GrokFloatingHeaderScrim extends StatelessWidget {
  final Color color;

  const GrokFloatingHeaderScrim({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        height: GrokStyle.headerTopInset + FluffyThemes.headerChipHeight + 22,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color,
              color.withValues(alpha: 0.98),
              color.withValues(alpha: 0.82),
              color.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.72, 0.86, 1.0],
          ),
        ),
      ),
    );
  }
}

/// A filter pill of a Grok list header: a white capsule with a hairline when it
/// is off, and the inverse surface with inverted text when it is on.
///
/// The classic style keeps the stock [FilterChip] so the filter row it belongs
/// to looks the way it always did.
class GrokFilterChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const GrokFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<GrokFilterChip> createState() => _GrokFilterChipState();
}

class _GrokFilterChipState extends State<GrokFilterChip> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return FilterChip(
        selected: widget.selected,
        onSelected: (_) => widget.onTap(),
        label: Text(widget.label),
      );
    }
    final theme = Theme.of(context);
    final selected = widget.selected;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: ShapeDecoration(
            color: selected ? theme.grokSelectedPillColor : theme.composerColor,
            shape: StadiumBorder(
              side: BorderSide(
                color: selected
                    ? Colors.transparent
                    : theme.composerBorderColor,
              ),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTap();
              },
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  style: (theme.textTheme.bodyMedium ?? const TextStyle())
                      .copyWith(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w500
                            : FontWeight.normal,
                        color: selected
                            ? theme.onGrokSelectedPillColor
                            : theme.colorScheme.onSurface,
                      ),
                  child: Text(widget.label, maxLines: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A centred placeholder for a list that has nothing to show: a large outline
/// icon, an optional line of text and an optional action below it.
class GrokEmptyState extends StatelessWidget {
  final IconData icon;
  final String? title;
  final String? subtitle;
  final Widget? action;

  /// Size of the icon. Pages that only fill space use the larger default.
  final double iconSize;

  const GrokEmptyState({
    super.key,
    required this.icon,
    this.title,
    this.subtitle,
    this.action,
    this.iconSize = GrokStyle.emptyIconSize,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = this.title;
    final subtitle = this.subtitle;
    final action = this.action;
    // The classic pages showed their own, much plainer placeholder; keep the
    // icon and the Grok typography out of their empty states.
    if (!GrokStyle.isActive) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null) Text(title, textAlign: TextAlign.center),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (action != null) ...[const SizedBox(height: 12), action],
            ],
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: iconSize,
              color: GrokStyle.isActive
                  ? theme.grokTrailingColor
                  : theme.colorScheme.onSurfaceVariant,
            ),
            if (title != null) ...[
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: (theme.textTheme.bodyMedium ?? const TextStyle())
                    .copyWith(fontSize: 15, color: theme.grokSubtitleColor),
              ),
            ],
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: (theme.textTheme.bodySmall ?? const TextStyle())
                    .copyWith(fontSize: 13, color: theme.grokSubtitleColor),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );
  }
}

/// The chrome of a modal surface: a rounded white sheet with a floating close
/// button, and the cards of its content below it.
///
/// Several dialogs used to open a whole `Scaffold` with a stock app bar inside
/// a bottom sheet, which painted a second header in the middle of the screen.
/// The Grok style replaces that with the same floating control the sub pages
/// use; the classic style keeps the app bar it always had.
class GrokSheet extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;

  /// What the floating close button does. Defaults to popping this sheet.
  final VoidCallback? onClose;

  /// Opt in when the scrollable body reserves [GrokStyle.floatingHeaderExtent]
  /// at its start. The header stays fixed while the content moves behind it.
  /// The body must also provide its own bottom safe-area padding.
  final bool scrollBehindHeader;

  const GrokSheet({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.onClose,
    this.scrollBehindHeader = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: CloseButton(
            onPressed: onClose ?? () => Navigator.of(context).pop(),
          ),
          actions: actions,
        ),
        body: body,
      );
    }
    final theme = Theme.of(context);
    if (scrollBehindHeader) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          color: theme.grokBackgroundColor,
          clipBehavior: Clip.antiAlias,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(GrokStyle.sheetRadius),
            ),
          ),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Stack(
              children: [
                Positioned.fill(
                  child: MediaQuery(
                    data: MediaQuery.of(context)
                        .removePadding(removeTop: true)
                        .removeViewInsets(removeBottom: true),
                    child: body,
                  ),
                ),
                PositionedDirectional(
                  top: GrokStyle.headerTopInset,
                  start: FluffyThemes.headerChipMargin,
                  end: FluffyThemes.headerChipMargin,
                  child: Row(
                    children: [
                      ChatAppBarChip.icon(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonLabel,
                        onTap: onClose ?? () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close,
                          size: GrokStyle.closeIconSize,
                          color: theme.headerIconColor,
                        ),
                      ),
                      const SizedBox(width: GrokStyle.gap),
                      Expanded(
                        child: IgnorePointer(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                (theme.textTheme.bodyLarge ?? const TextStyle())
                                    .copyWith(
                                      fontSize: 17,
                                      color: theme.headerIconColor,
                                    ),
                          ),
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Material(
      color: theme.grokBackgroundColor,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(GrokStyle.sheetRadius),
        ),
      ),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: FluffyThemes.headerChipMargin,
                end: FluffyThemes.headerChipMargin,
                top: GrokStyle.headerTopInset,
                bottom: GrokStyle.headerBottomInset,
              ),
              child: Row(
                children: [
                  ChatAppBarChip.icon(
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    onTap: onClose ?? () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close,
                      size: GrokStyle.closeIconSize,
                      color: theme.headerIconColor,
                    ),
                  ),
                  const SizedBox(width: GrokStyle.gap),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (theme.textTheme.bodyLarge ?? const TextStyle())
                          .copyWith(fontSize: 17, color: theme.headerIconColor),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
            // The bodies below are plain ListViews, whose SafeArea would pad
            // the top a second time under the floating header.
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chrome of an action sheet: the surface Grok opens at the bottom for the
/// quick actions of a long press.
///
/// Measured from the Grok Bot message action sheet: a `#FCFCFC` sheet with a
/// 26.9dp top corner and a 32x4dp grab handle whose top edge sits 22dp below
/// the sheet, holding groups of grey [GrokCard]s with 52dp rows. The classic
/// style keeps the stock bottom sheet list.
class GrokActionSheet extends StatelessWidget {
  /// The cards of the sheet, usually a [SingleChildScrollView] of muted
  /// [GrokCard]s.
  final Widget child;

  const GrokActionSheet({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.chatRootColor,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(GrokStyle.actionSheetRadius),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: GrokStyle.actionSheetHandleTopInset,
                bottom: 14,
              ),
              child: Container(
                width: GrokStyle.actionSheetHandleWidth,
                height: GrokStyle.actionSheetHandleHeight,
                decoration: BoxDecoration(
                  color: theme.brightness == Brightness.light
                      ? const Color(0xFF3F484B)
                      : const Color(0xFF8E8E93),
                  borderRadius: BorderRadius.circular(
                    GrokStyle.actionSheetHandleHeight / 2,
                  ),
                ),
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// The floating control that leaves a Grok page, standing in for the stock back
/// and close buttons the classic style keeps.
///
/// [GrokPage] and [GrokSheet] draw their own default, so this widget is for the
/// surfaces that build their header by hand, such as the login scaffold.
class GrokNavChip extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  /// The back arrow of a sub page.
  const GrokNavChip.back({super.key, this.onTap, this.tooltip})
    : icon = Icons.arrow_back;

  /// The ✕ of a page that abandons a flow.
  const GrokNavChip.close({super.key, this.onTap, this.tooltip})
    : icon = Icons.close;

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return icon == Icons.close
          ? CloseButton(onPressed: onTap)
          : BackButton(onPressed: onTap);
    }
    return ChatAppBarChip.icon(
      tooltip: tooltip,
      onTap: onTap,
      icon: Icon(
        icon,
        size: GrokStyle.closeIconSize,
        color: Theme.of(context).headerIconColor,
      ),
    );
  }
}

/// The primary action of a Grok form: a monochrome pill that fills the width of
/// the form, the way the composer's send button fills its pill.
///
/// [secondary] draws the second of two equal choices, such as the intro page's
/// create account action, as a white card pill with a hairline instead. The
/// classic style keeps the full width elevated button FluffyChat's forms have
/// always used.
class GrokButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  /// Whether the action is running, which swaps the label for a spinner.
  final bool loading;

  final bool secondary;

  /// Vertical padding of the classic button, so its height matches the pill.
  final double height;

  const GrokButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.secondary = false,
    this.height = 52,
  });

  @override
  Widget build(BuildContext context) {
    if (!GrokStyle.isActive) {
      return SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: onPressed,
          child: loading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(label),
        ),
      );
    }
    final theme = Theme.of(context);
    final background = secondary
        ? theme.grokCardColor
        : theme.colorScheme.inverseSurface;
    final foreground = secondary
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onInverseSurface;
    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background.withAlpha(60),
          disabledForegroundColor: foreground.withAlpha(150),
          elevation: 0,
          shape: const StadiumBorder(),
          side: secondary
              ? BorderSide(color: theme.composerBorderColor)
              : BorderSide.none,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        child: loading
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: foreground,
                ),
              )
            : Text(label),
      ),
    );
  }
}

/// A text field of a Grok form: a white card cut from the composer pill, with a
/// hairline and the muted hint of the composer.
///
/// The classic style keeps the stock outlined field with its floating label, so
/// a form that moved to this widget still looks the way it always did.
class GrokField extends StatelessWidget {
  final TextEditingController? controller;
  final String? labelText;
  final String? hintText;
  final IconData? prefixIcon;

  /// Replaces the [prefixIcon] slot, for a control such as the reveal button of
  /// a passphrase field.
  final Widget? prefix;
  final Widget? suffixIcon;
  final String? errorText;
  final String? prefixText;
  final String? suffixText;
  final bool obscureText;
  final bool autofocus;
  final bool readOnly;
  final bool autocorrect;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final bool enabled;

  const GrokField({
    super.key,
    this.controller,
    this.labelText,
    this.hintText,
    this.prefixIcon,
    this.prefix,
    this.suffixIcon,
    this.errorText,
    this.prefixText,
    this.suffixText,
    this.obscureText = false,
    this.autofocus = false,
    this.readOnly = false,
    this.autocorrect = true,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.keyboardType,
    this.autofillHints,
    this.minLines,
    this.maxLines,
    this.maxLength,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final prefixIcon = this.prefixIcon;
    final prefix = this.prefix;
    final suffixIcon = this.suffixIcon;
    final errorText = this.errorText;
    final prefixText = this.prefixText;
    final suffixText = this.suffixText;
    if (!GrokStyle.isActive) {
      return TextField(
        controller: controller,
        obscureText: obscureText,
        autofocus: autofocus,
        readOnly: readOnly,
        autocorrect: autocorrect,
        enabled: enabled,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: textInputAction,
        keyboardType: keyboardType,
        autofillHints: autofillHints,
        minLines: minLines,
        maxLines: maxLines,
        maxLength: maxLength,
        decoration: InputDecoration(
          prefixIcon: prefix ?? (prefixIcon == null ? null : Icon(prefixIcon)),
          suffixIcon: suffixIcon,
          labelText: labelText,
          hintText: hintText,
          errorText: errorText,
          prefixText: prefixText,
          suffixText: suffixText,
          errorMaxLines: 4,
        ),
      );
    }
    final theme = Theme.of(context);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    final hairline = border(theme.composerBorderColor);
    return TextField(
      controller: controller,
      obscureText: obscureText,
      autofocus: autofocus,
      readOnly: readOnly,
      autocorrect: autocorrect,
      enabled: enabled,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: textInputAction,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      style: TextStyle(fontSize: 16, color: theme.colorScheme.onSurface),
      decoration: InputDecoration(
        filled: true,
        fillColor: theme.composerColor,
        hintText: hintText ?? labelText,
        hintStyle: TextStyle(
          color: theme.composerHintColor,
          fontWeight: FontWeight.normal,
        ),
        prefixIcon: prefix != null
            ? Padding(
                padding: const EdgeInsetsDirectional.only(start: 6),
                child: prefix,
              )
            : prefixIcon == null
            ? null
            : Icon(
                prefixIcon,
                size: GrokStyle.iconSize,
                color: theme.composerIconColor,
              ),
        suffixIcon: suffixIcon,
        errorText: errorText,
        errorMaxLines: 4,
        prefixText: prefixText,
        prefixStyle: TextStyle(
          fontSize: 16,
          color: theme.grokSubtitleColor,
          fontWeight: FontWeight.w600,
        ),
        suffixText: suffixText,
        suffixStyle: TextStyle(
          fontSize: 16,
          color: theme.grokSubtitleColor,
          fontWeight: FontWeight.w600,
        ),
        counterText: '',
        contentPadding: const EdgeInsetsDirectional.symmetric(
          horizontal: 18,
          vertical: 15,
        ),
        border: hairline,
        enabledBorder: hairline,
        disabledBorder: hairline,
        focusedBorder: border(theme.colorScheme.onSurface),
        errorBorder: border(theme.colorScheme.error),
        focusedErrorBorder: border(theme.colorScheme.error),
      ),
    );
  }
}
