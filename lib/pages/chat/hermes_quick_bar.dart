// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/hermes_status_sheet.dart';
import 'package:fluffychat/utils/custom_scroll_behaviour.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

IconData hermesQuickActionIcon(String command) => switch (command) {
  'status' => Icons.info_outline,
  'model' => Icons.tune_outlined,
  'tasks' => Icons.checklist_outlined,
  'skills' => Icons.auto_awesome_outlined,
  'compress' => Icons.compress_outlined,
  'retry' => Icons.refresh_outlined,
  'new' || 'reset' => Icons.add_comment_outlined,
  'restart' => Icons.restart_alt_outlined,
  'stop' => Icons.stop_circle_outlined,
  'undo' => Icons.undo_outlined,
  'bg' => Icons.play_circle_outline,
  'steer' => Icons.alt_route_outlined,
  'btw' => Icons.chat_bubble_outline,
  'usage' => Icons.data_usage_outlined,
  'cron' => Icons.schedule_outlined,
  'yolo' => Icons.bolt_outlined,
  'context' => Icons.pie_chart_outline,
  'help' => Icons.help_outline,
  _ => Icons.terminal_outlined,
};

Future<void> saveHermesQuickActions(List<HermesQuickAction> actions) async {
  await AppSettings.hermesQuickActions.setItem(
    HermesQuickAction.encode(actions),
  );
  hermesQuickActionsRevision.value++;
}

Future<void> showHermesQuickActionsSheet(BuildContext context) async {
  HapticFeedback.selectionClick();
  final isGrok = GrokStyle.isActive;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isGrok
        ? Theme.of(context).colorScheme.surfaceContainerLow
        : Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(isGrok ? GrokStyle.actionSheetRadius : 20),
      ),
    ),
    builder: (sheetContext) => const _HermesQuickActionsSheet(),
  );
}

class HermesQuickBar extends StatelessWidget {
  final ChatController controller;

  const HermesQuickBar(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final visible =
        AppSettings.hermesQuickBarEnabled.value &&
        !controller.selectMode &&
        !controller.room.isExtinct &&
        controller.room.canSendDefaultMessages &&
        controller.room.membership == Membership.join &&
        controller.room.isAbandonedDMRoom != true &&
        controller.hasHermesBot;

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: visible
          ? _HermesQuickBarContent(controller: controller)
          : const SizedBox.shrink(),
    );
  }
}

class _HermesQuickBarContent extends StatelessWidget {
  final ChatController controller;

  const _HermesQuickBarContent({required this.controller});

  String? _buildStatusLabel() {
    final liveState = controller.hermesMatrixStatusState;
    final live = liveState?.snapshot;
    if (live != null && !(liveState?.isUnsupported ?? false)) {
      final parts = <String>[];
      final modelName = live.effectiveModel?.shortModelName ?? '';
      if (modelName.isNotEmpty) {
        parts.add(modelName);
      }
      final effectiveCtx = liveState?.effectiveContext;
      final rawCtx = effectiveCtx?.info.quickBarSummary;
      if (rawCtx != null && rawCtx.isNotEmpty) {
        final ctx =
            effectiveCtx!.carriedOver && !rawCtx.startsWith('~')
            ? '~$rawCtx'
            : rawCtx;
        parts.add(ctx);
      } else if (!live.runtime.isRunning && parts.length < 2) {
        final elapsed = live.liveElapsed(stale: liveState?.isStale ?? false);
        if (elapsed != null) {
          parts.add(formatHermesDuration(elapsed));
        }
      }
      return parts.isEmpty ? null : parts.join(' · ');
    }

    final stats = controller.hermesSessionStats;
    final reported = controller.hermesStatusReportFromTimeline();
    final snapshot = controller.hermesModelSnapshot(null);
    final elapsed = controller.lastHermesElapsed;
    final parts = <String>[];

    final modelName = stats != null && stats.shortModelName.isNotEmpty
        ? stats.shortModelName
        : shortHermesModelName(snapshot?.modelId ?? '');
    if (modelName.isNotEmpty) {
      parts.add(modelName);
    }

    final matchingReport =
        reported != null &&
            (stats == null || stats.sessionId == reported.report.sessionId)
        ? reported.report
        : null;
    String? ctx;
    if (stats != null &&
        (stats.contextTokens != null || stats.effectiveContextPercent != null)) {
      ctx = stats.contextSummary;
    } else if (matchingReport != null) {
      if (matchingReport.contextTokens != null &&
          matchingReport.contextLimit != null &&
          matchingReport.contextLimit! > 0) {
        ctx =
            '${formatCompactTokens(matchingReport.contextTokens!)}/${formatCompactTokens(matchingReport.contextLimit!)}';
      } else if (matchingReport.contextPercent != null) {
        ctx = 'ctx ${matchingReport.contextPercent!.round()}%';
      }
    }
    ctx ??= stats?.contextSummary;
    if (ctx != null && ctx.isNotEmpty) {
      parts.add(ctx);
    }

    if (elapsed != null && parts.length < 2) {
      parts.add(formatHermesDuration(elapsed));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final isGrok = MessageStyle.current.isGrok;
    final bot = controller.hermesUser;
    final mentionLabel = bot?.displayName?.trim().isNotEmpty == true
        ? bot!.displayName!.trim()
        : (bot?.id.localpart ?? 'hermes');

    return ListenableBuilder(
      listenable: Listenable.merge([
        hermesQuickActionsRevision,
        hermesConfigRevision,
        controller.hermesStatusRevision,
      ]),
      builder: (context, _) {
        final quickActions = HermesQuickAction.decode(
          AppSettings.hermesQuickActions.value,
        );
        final liveState = controller.hermesMatrixStatusState;
        final statusLabel = _buildStatusLabel();
        final apiOnline = controller.hermesHealth?.ok == true;
        final apiDegraded =
            (controller.hermesHealth != null && !apiOnline) ||
            (liveState != null &&
                !liveState.isUnsupported &&
                liveState.isStale &&
                liveState.connectionState ==
                    HermesMatrixConnectionState.connecting);
        final apiError = controller.hermesApiError != null;
        final apiConfigured = HermesApiClient.isConfigured;

        return ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: FluffyThemes.maxTimelineWidth,
          ),
          child: Padding(
            padding: EdgeInsets.only(top: 2, bottom: isGrok ? 6 : 4),
            child: SizedBox(
              height: 32,
              child: ScrollConfiguration(
                behavior: const HorizontalMouseScrollBehavior(),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.symmetric(horizontal: isGrok ? 18 : 8),
                  child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: _HermesPillChip(
                        icon: Icons.insights_rounded,
                        label: statusLabel,
                        tooltip: l10n.hermesStatusTitle,
                        leadingDotColor: apiConfigured
                            ? (apiOnline
                                  ? Colors.green
                                  : (apiError
                                        ? theme.colorScheme.error
                                        : (apiDegraded
                                              ? Colors.amber
                                              : theme.colorScheme.outline)))
                            : null,
                        monospace: statusLabel != null,
                        onTap: () =>
                            showHermesStatusSheet(context, controller),
                      ),
                    ),
                    if (controller.isGroupRoomForHermes)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: _HermesPillChip(
                          icon: controller.autoMentionHermes
                              ? Icons.alternate_email_rounded
                              : Icons.alternate_email_outlined,
                          label: mentionLabel,
                          selected: controller.autoMentionHermes,
                          onTap: controller.toggleAutoMentionHermes,
                        ),
                      ),
                    for (final action in quickActions)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: _HermesPillChip(
                          icon: hermesQuickActionIcon(action.command),
                          label: '/${action.command}',
                          monospace: true,
                          onTap: () {
                            if (action.command == 'model') {
                              controller.openHermesModelPicker();
                            } else {
                              controller.sendHermesQuickCommand(
                                '/${action.command}',
                                immediate: action.immediate,
                              );
                            }
                          },
                          onLongPress: () =>
                              showHermesQuickActionsSheet(context),
                        ),
                      ),
                    _HermesPillChip(
                      icon: Icons.tune_rounded,
                      tooltip: l10n.hermesQuickActionsManage,
                      onTap: () => showHermesQuickActionsSheet(context),
                    ),
                  ],
                ),
              ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HermesPillChip extends StatefulWidget {
  final IconData icon;
  final String? label;
  final String? tooltip;
  final Color? leadingDotColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool monospace;

  const _HermesPillChip({
    required this.icon,
    this.label,
    this.tooltip,
    this.leadingDotColor,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.monospace = false,
  });

  @override
  State<_HermesPillChip> createState() => _HermesPillChipState();
}

class _HermesPillChipState extends State<_HermesPillChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = MessageStyle.current.isGrok;
    final iconOnly = widget.label == null || widget.label!.isEmpty;

    final Color bgColor;
    final Color fgColor;
    final Color borderColor;

    if (widget.selected) {
      bgColor = isGrok
          ? theme.colorScheme.onSurface
          : theme.colorScheme.primaryContainer;
      fgColor = isGrok
          ? theme.colorScheme.surface
          : theme.colorScheme.onPrimaryContainer;
      borderColor = bgColor;
    } else {
      bgColor = theme.composerColor;
      fgColor = theme.colorScheme.onSurface.withAlpha(iconOnly ? 185 : 220);
      borderColor = theme.composerBorderColor;
    }

    final chip = GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              setState(() => _pressed = false);
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: 30,
          constraints: const BoxConstraints(minWidth: 30),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Center(
            widthFactor: 1.0,
            child: Padding(
              padding: iconOnly
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.leadingDotColor != null && !iconOnly) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.leadingDotColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ] else
                    Icon(widget.icon, size: 14, color: fgColor),
                  if (!iconOnly) ...[
                    if (widget.leadingDotColor == null)
                      const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        widget.label!,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.1,
                          fontWeight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontFamily: widget.monospace ? 'RobotoMono' : null,
                          color: fgColor,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      return Tooltip(message: widget.tooltip, child: chip);
    }
    return chip;
  }
}

/// Two-zone WYSIWYG visual capsule workbench:
/// - Top zone: active quick-bar chips with drag-to-reorder, tap to toggle
///   direct-send vs. fill-input, and tap × to remove.
/// - Bottom zone: full Hermes command pill library for instant one-tap toggle.
class _HermesQuickActionsSheet extends StatefulWidget {
  const _HermesQuickActionsSheet();

  @override
  State<_HermesQuickActionsSheet> createState() =>
      _HermesQuickActionsSheetState();
}

class _HermesQuickActionsSheetState extends State<_HermesQuickActionsSheet> {
  late List<HermesQuickAction> _actions;
  int? _draggingIndex;

  @override
  void initState() {
    super.initState();
    _actions = HermesQuickAction.decode(AppSettings.hermesQuickActions.value);
  }

  Future<void> _persist() => saveHermesQuickActions(_actions);

  bool _defaultImmediateFor(String command) =>
      !const {'model', 'new', 'reset', 'bg', 'steer', 'btw'}.contains(command);

  Future<void> _toggleCommandFromLibrary(String command) async {
    HapticFeedback.selectionClick();
    final idx = _actions.indexWhere((a) => a.command == command);
    setState(() {
      if (idx >= 0) {
        _actions.removeAt(idx);
      } else {
        _actions.add(
          HermesQuickAction(
            command: command,
            immediate: _defaultImmediateFor(command),
          ),
        );
      }
    });
    await _persist();
  }

  Future<void> _toggleImmediateAt(int index) async {
    final item = _actions[index];
    if (item.command == 'model') return;
    HapticFeedback.selectionClick();
    setState(() {
      _actions[index] = HermesQuickAction(
        command: item.command,
        immediate: !item.immediate,
      );
    });
    await _persist();
  }

  Future<void> _removeAt(int index) async {
    HapticFeedback.lightImpact();
    setState(() => _actions.removeAt(index));
    await _persist();
  }

  Future<void> _moveItem(int fromIndex, int toIndex) async {
    if (fromIndex == toIndex ||
        fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= _actions.length ||
        toIndex >= _actions.length) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      final item = _actions.removeAt(fromIndex);
      _actions.insert(toIndex, item);
      _draggingIndex = toIndex;
    });
    await _persist();
  }

  Future<void> _resetDefaults() async {
    HapticFeedback.mediumImpact();
    setState(() => _actions = List.of(HermesQuickAction.defaults));
    await _persist();
  }

  Future<void> _addCustomCommand() async {
    final result = await _showAddCustomQuickActionDialog(
      context,
      existingCommands: _actions.map((a) => a.command).toSet(),
    );
    if (result == null || !mounted) return;
    setState(() => _actions.add(result));
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    final availableHeight =
        media.size.height - bottomInset - media.padding.top - 24;
    final maxHeight = (availableHeight * 0.92).clamp(
      240.0,
      media.size.height * 0.84,
    );

    final activeNames = _actions.map((a) => a.command).toSet();
    final allCommands = HermesCommand.decode(AppSettings.hermesCommands.value);
    final libraryNames = <String>[
      for (final cmd in allCommands) cmd.name,
      for (final action in _actions)
        if (!allCommands.any((c) => c.name == action.command)) action.command,
    ];

    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: GrokStyle.actionSheetHandleWidth,
              height: GrokStyle.actionSheetHandleHeight,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withAlpha(90),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.hermesQuickActionsManage,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.hermesQuickBarActiveHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _resetDefaults,
                    child: Text(l10n.hermesQuickActionsReset),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.dividerColor.withAlpha(110)),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          l10n.hermesQuickBarActiveZone,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 13,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              l10n.hermesQuickActionSendDirect,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              Icons.edit_outlined,
                              size: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              l10n.hermesQuickActionFillInput,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withAlpha(75),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: theme.dividerColor.withAlpha(70),
                        ),
                      ),
                      child: _actions.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Center(
                                child: Text(
                                  l10n.hermesQuickActionsEmpty,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (var i = 0; i < _actions.length; i++)
                                  _buildDraggableActivePill(context, i),
                              ],
                            ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      l10n.hermesQuickBarLibraryZone,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final name in libraryNames)
                          _LibraryTogglePill(
                            command: name,
                            selected: activeNames.contains(name),
                            onTap: () => _toggleCommandFromLibrary(name),
                          ),
                        _AddCustomPill(
                          label: l10n.hermesQuickActionCustomAdd,
                          onTap: _addCustomCommand,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraggableActivePill(BuildContext context, int index) {
    final action = _actions[index];
    final theme = Theme.of(context);
    final isDragging = _draggingIndex == index;

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != index,
      onAcceptWithDetails: (details) => _moveItem(details.data, index),
      builder: (context, candidateData, rejectedData) {
        final isTarget = candidateData.isNotEmpty;
        return LongPressDraggable<int>(
          data: index,
          delay: const Duration(milliseconds: 220),
          onDragStarted: () {
            HapticFeedback.mediumImpact();
            setState(() => _draggingIndex = index);
          },
          onDragEnd: (_) => setState(() => _draggingIndex = null),
          onDraggableCanceled: (_, _) => setState(() => _draggingIndex = null),
          feedback: Material(
            color: Colors.transparent,
            child: Transform.scale(
              scale: 1.06,
              child: _ActiveEditablePill(
                action: action,
                highlighted: true,
                onTap: () {},
                onRemove: () {},
              ),
            ),
          ),
          childWhenDragging: Opacity(
            opacity: 0.3,
            child: _ActiveEditablePill(
              action: action,
              highlighted: false,
              onTap: () {},
              onRemove: () {},
            ),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: isTarget
                  ? Border.all(color: theme.colorScheme.primary, width: 1.5)
                  : null,
            ),
            child: Opacity(
              opacity: isDragging ? 0.5 : 1,
              child: _ActiveEditablePill(
                action: action,
                highlighted: isTarget,
                onTap: () => _toggleImmediateAt(index),
                onRemove: () => _removeAt(index),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ActiveEditablePill extends StatelessWidget {
  final HermesQuickAction action;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _ActiveEditablePill({
    required this.action,
    required this.highlighted,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = MessageStyle.current.isGrok;
    final bgColor = isGrok
        ? theme.composerColor
        : theme.colorScheme.surfaceContainerHigh;
    final fgColor = theme.colorScheme.onSurface;

    final opensPicker = action.command == 'model';
    return Material(
      color: bgColor,
      shape: StadiumBorder(
        side: BorderSide(
          color: highlighted
              ? theme.colorScheme.primary
              : theme.composerBorderColor,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: opensPicker ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hermesQuickActionIcon(action.command),
                size: 14,
                color: fgColor.withAlpha(210),
              ),
              const SizedBox(width: 5),
              Text(
                '/${action.command}',
                style: TextStyle(
                  fontFamily: 'RobotoMono',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: fgColor,
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                opensPicker
                    ? Icons.open_in_new_rounded
                    : (action.immediate
                          ? Icons.bolt_rounded
                          : Icons.edit_outlined),
                size: 13,
                color: !opensPicker && action.immediate
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 3),
              InkWell(
                onTap: onRemove,
                customBorder: const CircleBorder(),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryTogglePill extends StatelessWidget {
  final String command;
  final bool selected;
  final VoidCallback onTap;

  const _LibraryTogglePill({
    required this.command,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = MessageStyle.current.isGrok;
    final bgColor = selected
        ? (isGrok
              ? theme.colorScheme.onSurface
              : theme.colorScheme.primaryContainer)
        : Colors.transparent;
    final fgColor = selected
        ? (isGrok
              ? theme.colorScheme.surface
              : theme.colorScheme.onPrimaryContainer)
        : theme.colorScheme.onSurface.withAlpha(190);

    return Material(
      color: bgColor,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? bgColor : theme.composerBorderColor,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_rounded : hermesQuickActionIcon(command),
                size: 14,
                color: fgColor,
              ),
              const SizedBox(width: 4),
              Text(
                '/$command',
                style: TextStyle(
                  fontFamily: 'RobotoMono',
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddCustomPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _AddCustomPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.primary.withAlpha(24),
      shape: StadiumBorder(
        side: BorderSide(
          color: theme.colorScheme.primary.withAlpha(110),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 14, color: theme.colorScheme.primary),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<HermesQuickAction?> _showAddCustomQuickActionDialog(
  BuildContext context, {
  required Set<String> existingCommands,
}) {
  final l10n = L10n.of(context);
  final formKey = GlobalKey<FormState>();
  final textController = TextEditingController();
  var immediate = true;

  return showAdaptiveDialog<HermesQuickAction>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) {
        final theme = Theme.of(context);
        return AlertDialog(
          title: Text(l10n.hermesQuickActionAdd),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: textController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: l10n.hermesCommandName,
                    hintText: l10n.hermesCommandNameHint,
                    prefixText: '/',
                  ),
                  validator: (value) {
                    final normalized = HermesCommand.normalizeName(value ?? '');
                    if (normalized == null) {
                      return l10n.hermesCommandInvalidName;
                    }
                    if (existingCommands.contains(normalized)) {
                      return l10n.hermesCommandAlreadyExists;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    l10n.hermesQuickActionImmediate,
                    style: theme.textTheme.bodyMedium,
                  ),
                  subtitle: Text(
                    l10n.hermesQuickActionImmediateDescription,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  value: immediate,
                  onChanged: (value) => setState(() => immediate = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                final normalized = HermesCommand.normalizeName(
                  textController.text,
                );
                if (normalized == null) return;
                Navigator.of(dialogContext).pop(
                  HermesQuickAction(command: normalized, immediate: immediate),
                );
              },
              child: Text(l10n.save),
            ),
          ],
        );
      },
    ),
  ).whenComplete(textController.dispose);
}
