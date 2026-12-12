// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/appearance_selection_tile.dart';
import 'package:material_ui/material_ui.dart';

/// The two interface styles as the shapes each one draws.
///
/// This is the app's largest visual decision: it repaints the chats, the
/// settings and every menu, so it is offered as two picture tiles instead of a
/// switch that only names the option.
class InterfaceStyleSelector extends StatelessWidget {
  final ValueChanged<MessageStyle> onChanged;

  const InterfaceStyleSelector({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final current = MessageStyle.current;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AppearanceSelectionTile(
              label: l10n.grokMessageStyle,
              selected: current == MessageStyle.grok,
              onTap: () => onChanged(MessageStyle.grok),
              height: 116,
              child: _StylePreview(
                style: MessageStyle.grok,
                selected: current == MessageStyle.grok,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AppearanceSelectionTile(
              label: l10n.classicMessageStyle,
              selected: current == MessageStyle.classic,
              onTap: () => onChanged(MessageStyle.classic),
              height: 116,
              child: _StylePreview(
                style: MessageStyle.classic,
                selected: current == MessageStyle.classic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A miniature chat in the shapes each style draws, with text lines instead of
/// plain blocks so the silhouette reads as messages: Grok turns the incoming
/// side into a full-width card of grouped lines, classic keeps both sides as
/// compact bubbles with the hard corner on the grouping side.
class _StylePreview extends StatelessWidget {
  const _StylePreview({required this.style, required this.selected});

  final MessageStyle style;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tileBackground = selected
        ? scheme.surfaceContainerHighest
        : scheme.surface;
    final lineOnOutgoing = theme.onBubbleColor.withValues(alpha: 0.55);
    final grok = style.isGrok;
    return ExcludeSemantics(
      child: Padding(
        // The mini chat keeps its own side margins so neither the Grok card
        // nor the classic bubbles touch the tile's rounded border.
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              // Classic shows the sender beside the message; Grok drops the
              // avatars and lets the card run the full width instead.
              child: grok
                  ? _IncomingBubble(grok: true, tileBackground: tileBackground)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      // The avatar sits at the top of the bubble, the way the
                      // classic timeline places it.
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: Color.alphaBlend(
                              scheme.onSurface.withValues(alpha: 0.14),
                              tileBackground,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.person_outline,
                            size: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 5),
                        _IncomingBubble(
                          grok: false,
                          tileBackground: tileBackground,
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: grok ? 72 : 62,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.bubbleColor,
                  borderRadius: grok
                      ? BorderRadius.circular(10)
                      : const BorderRadius.only(
                          topLeft: Radius.circular(10),
                          topRight: Radius.circular(10),
                          bottomLeft: Radius.circular(10),
                          bottomRight: Radius.circular(3),
                        ),
                ),
                child: _PreviewTextLine(
                  widthFactor: 0.78,
                  color: lineOnOutgoing,
                ),
              ),
            ),
            const SizedBox(height: 10),
            _MiniComposer(grok: grok, tileBackground: tileBackground),
          ],
        ),
      ),
    );
  }
}

/// The incoming side of the mini chat: a full-width card in the Grok style and
/// a compact bubble with one hard corner in the classic style.
class _IncomingBubble extends StatelessWidget {
  const _IncomingBubble({required this.grok, required this.tileBackground});

  final bool grok;
  final Color tileBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final surface = Color.alphaBlend(
      theme.colorScheme.onSurface.withValues(alpha: isLight ? 0.08 : 0.11),
      tileBackground,
    );
    final line = theme.colorScheme.onSurface.withValues(alpha: 0.34);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: grok ? double.infinity : 84,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: grok
            ? BorderRadius.circular(12)
            : const BorderRadius.only(
                topLeft: Radius.circular(3),
                topRight: Radius.circular(10),
                bottomLeft: Radius.circular(3),
                bottomRight: Radius.circular(10),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PreviewTextLine(widthFactor: grok ? 1 : 0.92, color: line),
          const SizedBox(height: 4),
          _PreviewTextLine(widthFactor: grok ? 0.68 : 0.55, color: line),
        ],
      ),
    );
  }
}

/// One line of text inside a preview bubble, drawn as a light rounded bar.
class _PreviewTextLine extends StatelessWidget {
  const _PreviewTextLine({required this.widthFactor, required this.color});

  final double widthFactor;
  final Color color;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: widthFactor,
    child: Container(
      height: 3,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

/// The composer of the mini chat.
///
/// Grok draws a pale capsule with a hairline, a round add button, a separate
/// mic and the accent circle inset from the edge; classic keeps the grey bar
/// with the add and emoji buttons and the accent circle flush on the right.
class _MiniComposer extends StatelessWidget {
  const _MiniComposer({required this.grok, required this.tileBackground});

  final bool grok;
  final Color tileBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    // Use each style's own composer tokens instead of reading the active global
    // style from ThemeData, so switching to Classic never strips the border or
    // colors from the Grok preview tile.
    final iconColor = grok
        ? (isLight ? const Color(0xFF5A5A5F) : const Color(0xFFC7C7D0))
        : theme.colorScheme.onPrimaryContainer;
    final hintColor = iconColor.withValues(alpha: 0.35);
    final grokBorderColor = isLight
        ? const Color(0xFFDADADE)
        : const Color(0xFF525256);
    return Container(
      height: 16,
      padding: EdgeInsetsDirectional.only(start: 3, end: grok ? 2 : 0),
      decoration: BoxDecoration(
        // The classic composer is a surface step; tint it from the tile
        // background so the bar stays legible whether the tile is selected or
        // not.
        color: grok
            ? (isLight ? const Color(0xFFFFFFFF) : const Color(0xFF2C2C2E))
            : Color.alphaBlend(
                theme.colorScheme.onSurface.withValues(alpha: 0.12),
                tileBackground,
              ),
        borderRadius: BorderRadius.circular(grok ? 8 : 6),
        border: grok ? Border.all(color: grokBorderColor) : null,
      ),
      child: Row(
        children: [
          _Dot(color: iconColor, size: 5),
          const SizedBox(width: 3),
          if (!grok) ...[
            _Dot(color: iconColor, size: 5),
            const SizedBox(width: 3),
          ],
          Expanded(
            child: Container(
              height: 2.5,
              decoration: BoxDecoration(
                color: hintColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (grok) ...[
            const SizedBox(width: 3),
            _Dot(color: iconColor, size: 5),
          ],
          const SizedBox(width: 2),
          // The accent circle is inset in the Grok pill and fills the whole
          // height of the classic bar, where the send button is as tall as the
          // bar itself.
          Container(
            width: grok ? 12 : 16,
            height: grok ? 12 : 16,
            decoration: BoxDecoration(
              color: theme.composerAccentColor,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}

/// A solid dot of the mini composer, standing in for a button glyph.
class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
