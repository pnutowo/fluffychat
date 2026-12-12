// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:material_ui/material_ui.dart';

/// Geometry and colours shared by every Grok style popup menu.
///
/// Values are measured from the Grok Bot app: a 247dp wide white card with a
/// 20.6dp corner radius, no dividers, a 44dp row pitch and bare outline icons.
/// The card is cut from the same material as the composer pill, so the menus,
/// the composer and the floating header all read as one surface vocabulary.
class GrokMenuStyle {
  const GrokMenuStyle._();

  /// Grok's overflow menu measures 247.1dp wide.
  static const double minWidth = 246.0;

  /// At most this wide, so long localised labels stay readable.
  static const double maxWidth = 320.0;

  /// Measured from the corner profile of the Grok menu card.
  static const double radius = 20.0;

  /// Gap between the trigger and the top edge of the card. Grok leaves 10.9dp
  /// below the header chip and 11.7dp above the composer.
  static const double topGap = 11.0;

  /// Distance from the composer pill edge to the inset plus button. The add
  /// menu hangs off the pill edge, so its offset is shifted back by this much.
  static const double composerEdgeInset = 7.0;

  /// Nominal clearance between the add menu card and the top of the composer
  /// pill. The rendered card carries a 1dp border, so the measured gap comes
  /// out at 12.9dp against Grok's 12.6dp.
  static const double composerGap = 11.2;

  /// Distance from the top of the add button to the top edge of the composer
  /// pill, measured on device at 8dp.
  static const double composerButtonTopInset = 8.0;

  /// Offset that hangs a card of [itemCount] rows above the add button.
  ///
  /// Popup menus only ever grow downwards, so the card is positioned with
  /// [PopupMenuPosition.over] and pushed up by its own height. Without this the
  /// eight row add menu is too tall to fit below the button, gets clamped to
  /// the bottom of the screen and ends up covering the composer.
  static Offset addMenuOffset(int itemCount) => Offset(
    -composerEdgeInset,
    -(cardHeightFor(itemCount) + composerButtonTopInset + composerGap),
  );

  /// Distance between two consecutive menu item labels.
  static const double itemPitch = 44.0;

  static const double iconSize = 22.0;

  static const double gap = 12.0;

  static const EdgeInsetsDirectional itemPadding = EdgeInsetsDirectional.only(
    start: 20,
    end: 20,
  );

  static const EdgeInsetsDirectional contentPadding =
      EdgeInsetsDirectional.only(start: 4, end: 4, top: 8, bottom: 8);

  /// Vertical padding the popup route wraps around its rows. This is the
  /// Material 3 default `menuPadding` of 8dp top and bottom, which the Grok
  /// theme does not override.
  static const double popupVerticalPadding = 16.0;

  /// Height of a card holding [itemCount] rows, border included.
  ///
  /// Popup menus always grow downwards from their anchor, so the add menu has
  /// to know its own height up front to hang *above* the composer the way
  /// Grok's does.
  static double cardHeightFor(int itemCount) =>
      itemCount * itemPitch + popupVerticalPadding;

  static const Color destructiveColor = Color(0xFFD93B3B);

  /// Elevation and shadow colour of the card, re-exported so callers of
  /// [GrokMenu] get the same surface as the platform popup menus. Both are
  /// documented where they are defined.
  static const double elevation = FluffyThemes.grokMenuElevation;
  static const Color shadowColor = FluffyThemes.grokMenuShadowColor;

  /// Whether the Grok menu styling is active. The classic style keeps the
  /// stock Material popup so nothing changes for users who picked it.
  static bool get isActive => MessageStyle.current.isGrok;

  static ShapeBorder shapeFor(BuildContext context) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: BorderSide(color: Theme.of(context).composerBorderColor),
  );
}

/// One row of a Grok style menu: a bare outline icon, a label, and an optional
/// destructive tone for the delete style actions at the bottom.
///
/// Wrap it in a `PopupMenuItem` to keep the stock popup plumbing, or place it
/// inside [GrokMenu] to render a standalone card.
class GrokMenuItem extends StatelessWidget {
  final IconData? icon;

  /// Replaces the [icon] slot, for rows that lead with a widget of their own
  /// such as the icon of an existing action sheet entry.
  final Widget? leading;
  final String label;
  final bool destructive;
  final VoidCallback? onTap;
  final Widget? trailing;

  const GrokMenuItem({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.destructive = false,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive
        ? GrokMenuStyle.destructiveColor
        : theme.headerIconColor;
    return SizedBox(
      height: GrokMenuStyle.itemPitch,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GrokMenuStyle.radius),
        child: Padding(
          padding: GrokMenuStyle.itemPadding,
          child: Row(
            spacing: GrokMenuStyle.gap,
            children: [
              if (leading != null)
                leading!
              else if (icon != null)
                Icon(icon, size: GrokMenuStyle.iconSize, color: color),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: color),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A floating card that groups [GrokMenuItem]s, matching the Grok Bot popup:
/// white surface, large corner radius, hairline border, no dividers.
class GrokMenu extends StatelessWidget {
  final List<Widget> children;
  final double? width;

  const GrokMenu({super.key, required this.children, this.width});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: width ?? GrokMenuStyle.minWidth,
        maxWidth: width ?? GrokMenuStyle.maxWidth,
      ),
      child: Material(
        elevation: GrokMenuStyle.elevation,
        shadowColor: GrokMenuStyle.shadowColor,
        color: theme.composerColor,
        shape: GrokMenuStyle.shapeFor(context),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: GrokMenuStyle.contentPadding,
          child: Column(mainAxisSize: .min, children: children),
        ),
      ),
    );
  }
}
