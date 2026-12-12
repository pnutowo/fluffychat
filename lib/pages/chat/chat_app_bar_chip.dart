// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:material_ui/material_ui.dart';

/// A floating control in the Grok style chat header.
///
/// Grok has no app bar: the back button, the room title and the overflow
/// button each float over the timeline as their own capsule. The fill and the
/// hairline match the composer pill so the header and the composer read as one
/// surface vocabulary.
class ChatAppBarChip extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  /// A circular chip sized for a single icon.
  const ChatAppBarChip.icon({
    super.key,
    required Widget icon,
    this.onTap,
    this.tooltip,
  }) : child = icon,
       padding = EdgeInsets.zero,
       minHeight = FluffyThemes.headerChipHeight;

  /// A capsule that hugs its content, used for the room title.
  const ChatAppBarChip({
    super.key,
    required this.child,
    this.onTap,
    this.tooltip,
    this.padding = const EdgeInsetsDirectional.symmetric(horizontal: 12),
    this.minHeight = FluffyThemes.headerChipHeight,
  });

  @override
  State<ChatAppBarChip> createState() => _ChatAppBarChipState();
}

class _ChatAppBarChipState extends State<ChatAppBarChip> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = StadiumBorder(
      side: BorderSide(color: theme.headerChipBorderColor),
    );
    Widget chip = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Material(
          color: theme.headerChipColor,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: widget.minHeight,
                minWidth: FluffyThemes.headerChipHeight,
              ),
              child: Padding(
                padding: widget.padding,
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    if (tooltip != null) {
      chip = Tooltip(message: tooltip, child: chip);
    }
    return chip;
  }
}
