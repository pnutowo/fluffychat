// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math' as math;

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/hermes_status_sheet.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_bot_indicator.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/typing_animation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class TypingIndicators extends StatelessWidget {
  final ChatController controller;
  const TypingIndicators(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isGrok = MessageStyle.current.isGrok;

    const avatarSize = Avatar.defaultSize / 2;

    return ListenableBuilder(
      listenable: controller.hermesStatusRevision,
      builder: (context, _) => StreamBuilder<Object>(
        stream: controller.room.client.onSync.stream.where(
          (syncUpdate) =>
              syncUpdate.rooms?.join?[controller.room.id]?.ephemeral?.any(
                (ephemeral) => ephemeral.type == 'm.typing',
              ) ??
              false,
        ),
        builder: (context, _) {
          final typingUsers = controller.room.typingUsers
            ..removeWhere((u) => u.stateKey == Matrix.of(context).client.userID);

          User? hermesTypingUser;
          for (final user in typingUsers) {
            if (HermesBotHelper.isHermesUser(
              user,
              configuredRaw: AppSettings.hermesBotIds.value,
            )) {
              hermesTypingUser = user;
              break;
            }
          }

          final liveIndicatorEnabled =
              AppSettings.hermesLiveThinkingIndicatorEnabled.value;
          final liveState = controller.hermesMatrixStatusState;
          final liveSnap = liveState?.snapshot;
          final liveActive =
              liveIndicatorEnabled &&
              liveSnap != null &&
              !(liveState?.isUnsupported ?? false) &&
              liveSnap.runtime.isActive;
          final hermesBot = liveIndicatorEnabled
              ? (liveActive
                    ? (hermesTypingUser ?? controller.hermesUser)
                    : hermesTypingUser)
              : null;
          final showIndicator = typingUsers.isNotEmpty || (liveActive && hermesBot != null);
          final displayUser = hermesBot ?? (typingUsers.isNotEmpty ? typingUsers.first : null);

          if (isGrok || hermesBot != null) {
            final phaseText = liveActive
                ? describeHermesRuntimePhase(l10n, liveSnap.runtime)
                : null;
            final baseText = phaseText != null && phaseText.isNotEmpty
                ? phaseText
                : (hermesBot != null ? l10n.hermesStatusPhaseReasoning : '');

            return Container(
              width: double.infinity,
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: FluffyThemes.maxTimelineWidth,
                ),
                child: AnimatedSize(
                  duration: FluffyThemes.animationDuration,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: AnimatedOpacity(
                    opacity: showIndicator ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: !showIndicator || displayUser == null
                        ? const SizedBox(width: double.infinity, height: 0)
                        : Padding(
                            padding: isGrok && hermesBot != null
                                ? const EdgeInsets.fromLTRB(20, 6, 18, 10)
                                : EdgeInsets.symmetric(
                                    horizontal: isGrok ? 18 : 12,
                                    vertical: 6,
                                  ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: isGrok && hermesBot != null
                                  ? _GrokHermesThinkingRow(
                                      avatar: Avatar(
                                        size: 22,
                                        mxContent: displayUser.avatarUrl,
                                        name: displayUser.calcDisplayname(),
                                      ),
                                      fallbackText: baseText,
                                      startedAt: liveActive
                                          ? null
                                          : controller.hermesThinkingStartedAt,
                                      liveSnapshot: liveActive
                                          ? liveSnap
                                          : null,
                                      isStale: liveState?.isStale ?? false,
                                    )
                                  : Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.composerColor,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: theme.composerBorderColor,
                                          width: 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Avatar(
                                            size: 20,
                                            mxContent: displayUser.avatarUrl,
                                            name: displayUser.calcDisplayname(),
                                          ),
                                          const SizedBox(width: 8),
                                          if (hermesBot != null) ...[
                                            Icon(
                                              Icons.auto_awesome,
                                              size: 13,
                                              color: theme.colorScheme.primary,
                                            ),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: _HermesThinkingLabel(
                                                baseText: baseText,
                                                startedAt: liveActive
                                                    ? null
                                                    : controller
                                                          .hermesThinkingStartedAt,
                                                liveSnapshot: liveActive
                                                    ? liveSnap
                                                    : null,
                                                isStale:
                                                    liveState?.isStale ?? false,
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: theme
                                                          .colorScheme
                                                          .onSurface
                                                          .withAlpha(210),
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                          const TypingAnimation(),
                                        ],
                                      ),
                                    ),
                            ),
                          ),
                  ),
                ),
              ),
            );
          }

        return Container(
          width: double.infinity,
          alignment: Alignment.center,
          child: AnimatedContainer(
            constraints: const BoxConstraints(
              maxWidth: FluffyThemes.maxTimelineWidth,
            ),
            height: typingUsers.isEmpty ? 0 : avatarSize + 8,
            duration: FluffyThemes.animationDuration,
            curve: FluffyThemes.animationCurve,
            alignment:
                controller.timeline!.events.isNotEmpty &&
                    controller.timeline!.events.first.senderId ==
                        Matrix.of(context).client.userID
                ? Alignment.topRight
                : Alignment.topLeft,
            clipBehavior: Clip.hardEdge,
            decoration: const BoxDecoration(),
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            child: Row(
              children: [
                Container(
                  alignment: Alignment.center,
                  height: avatarSize,
                  width: Avatar.defaultSize,
                  child: Stack(
                    children: [
                      if (typingUsers.isNotEmpty)
                        Avatar(
                          size: avatarSize,
                          mxContent: typingUsers.first.avatarUrl,
                          name: typingUsers.first.calcDisplayname(),
                        ),
                      if (typingUsers.length == 2)
                        Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Avatar(
                            size: avatarSize,
                            mxContent: typingUsers.length == 2
                                ? typingUsers.last.avatarUrl
                                : null,
                            name: typingUsers.length == 2
                                ? typingUsers.last.calcDisplayname()
                                : '+${typingUsers.length - 1}',
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppConfig.borderRadius),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: typingUsers.isEmpty ? null : const TypingAnimation(),
                  ),
                ),
              ],
            ),
          ),
        );
        },
      ),
    );
  }
}

class _HermesThinkingLabel extends StatefulWidget {
  final String baseText;
  final DateTime? startedAt;
  final HermesMatrixStatusSnapshot? liveSnapshot;
  final bool isStale;
  final TextStyle? style;

  const _HermesThinkingLabel({
    required this.baseText,
    this.startedAt,
    this.liveSnapshot,
    this.isStale = false,
    this.style,
  });

  @override
  State<_HermesThinkingLabel> createState() => _HermesThinkingLabelState();
}

class _HermesThinkingLabelState extends State<_HermesThinkingLabel> {
  late DateTime _origin;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _origin = widget.startedAt ?? DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _HermesThinkingLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.startedAt != null && widget.startedAt != oldWidget.startedAt) {
      _origin = widget.startedAt!;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liveElapsed = widget.liveSnapshot?.liveElapsed(stale: widget.isStale);
    final elapsed =
        liveElapsed ??
        Duration(
          seconds: DateTime.now().difference(_origin).inSeconds.clamp(0, 86400),
        );
    final label = elapsed.inSeconds >= 1
        ? '${widget.baseText} ${formatHermesDuration(elapsed)}'
        : widget.baseText;
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
  }
}

/// Grok-style borderless flush-left Hermes live thinking indicator:
/// bot's Matrix avatar + semantic shimmering status copy synced to SSE phases.
class _GrokHermesThinkingRow extends StatefulWidget {
  final Widget avatar;
  final String fallbackText;
  final DateTime? startedAt;
  final HermesMatrixStatusSnapshot? liveSnapshot;
  final bool isStale;

  const _GrokHermesThinkingRow({
    required this.avatar,
    required this.fallbackText,
    this.startedAt,
    this.liveSnapshot,
    this.isStale = false,
  });

  @override
  State<_GrokHermesThinkingRow> createState() => _GrokHermesThinkingRowState();
}

class _GrokHermesThinkingRowState extends State<_GrokHermesThinkingRow> {
  static final math.Random _rng = math.Random();

  late DateTime _origin;
  late final int _seedOffset;
  Timer? _timer;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _origin = widget.startedAt ?? DateTime.now();
    _seedOffset = _rng.nextInt(1000);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _ticks++);
    });
  }

  @override
  void didUpdateWidget(covariant _GrokHermesThinkingRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.startedAt != null && widget.startedAt != oldWidget.startedAt) {
      _origin = widget.startedAt!;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isZh =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'zh';
    final liveElapsed = widget.liveSnapshot?.liveElapsed(stale: widget.isStale);
    final elapsed =
        liveElapsed ??
        Duration(
          seconds: DateTime.now().difference(_origin).inSeconds.clamp(0, 86400),
        );
    final resolved = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
      l10n: l10n,
      runtime: widget.liveSnapshot?.runtime,
      elapsed: elapsed,
      phraseTick: _seedOffset + (_ticks ~/ 6),
      isChinese: isZh,
      fallbackText: widget.fallbackText,
    );
    final durationLabel = elapsed.inSeconds >= 1
        ? formatHermesDuration(elapsed)
        : null;
    final isDark = theme.brightness == Brightness.dark;
    final baseColor = theme.colorScheme.onSurfaceVariant;
    final highlightColor = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF111114);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        widget.avatar,
        const SizedBox(width: 9),
        Flexible(
          child: GrokShimmerText(
            text: resolved.label,
            suffix: durationLabel,
            baseColor: baseColor,
            highlightColor: highlightColor,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              fontSize: 14.5,
              height: 1.25,
            ),
          ),
        ),
      ],
    );
  }
}
