// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A tall preview tile with a caption, used for the appearance choices.
///
/// The whole tile answers a tap, so the caption below the preview box is part
/// of the target while the box itself keeps the material ripple.
class AppearanceSelectionTile extends StatefulWidget {
  const AppearanceSelectionTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.height = 76,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  /// The height of the preview box. Style previews ask for more room than
  /// the icon tiles of the theme modes.
  final double height;

  @override
  State<AppearanceSelectionTile> createState() =>
      _AppearanceSelectionTileState();
}

class _AppearanceSelectionTileState extends State<AppearanceSelectionTile> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    HapticFeedback.selectionClick();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      onTap: _handleTap,
      child: ExcludeSemantics(
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _setPressed(true),
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: GestureDetector(
            onTap: _handleTap,
            child: Column(
              children: [
                AnimatedScale(
                  scale: _pressed ? 0.96 : 1.0,
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    height: widget.height,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.surfaceContainerHighest
                          : scheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected
                            ? scheme.primary
                            : scheme.outlineVariant.withValues(alpha: 0.7),
                        width: selected ? 1.8 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: _handleTap,
                        borderRadius: BorderRadius.circular(14),
                        child: Center(child: widget.child),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  style: (theme.textTheme.bodyMedium ?? const TextStyle())
                      .copyWith(
                        fontSize: 13.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: selected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                  child: Text(widget.label, textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
