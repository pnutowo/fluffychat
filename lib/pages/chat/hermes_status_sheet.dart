// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/hermes_session_messages.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/utils/hermes_model_history.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Human-readable phase label derived from authoritative server runtime
/// state/phase and active tool calls.
String? describeHermesRuntimePhase(
  L10n l10n,
  HermesMatrixRuntimeInfo runtime, {
  bool compact = false,
}) {
  if (runtime.isQueued) {
    return l10n.hermesStatusQueued(
      runtime.queueDepth > 0 ? runtime.queueDepth : 1,
    );
  }
  if (!runtime.isRunning) return null;
  if (runtime.activeTools.isNotEmpty) {
    final first = runtime.activeTools.first.name;
    final extra = runtime.activeTools.length - 1;
    if (compact) {
      return extra > 0 ? '$first +$extra' : first;
    }
    return extra > 0
        ? '${l10n.hermesStatusPhaseTool}: $first +$extra'
        : '${l10n.hermesStatusPhaseTool}: $first';
  }
  return switch (runtime.phase) {
    'waiting_model' => l10n.hermesStatusPhaseWaitingModel,
    'reasoning' => l10n.hermesStatusPhaseReasoning,
    'generating' => l10n.hermesStatusPhaseGenerating,
    'tool' => l10n.hermesStatusPhaseTool,
    'compressing' => l10n.hermesStatusPhaseCompressing,
    'preparing' => l10n.hermesStatusPhasePreparing,
    'waiting_approval' => l10n.hermesStatusPhaseWaitingApproval,
    'waiting_user' => l10n.hermesStatusPhaseWaitingUser,
    'retry_backoff' => l10n.hermesStatusPhaseRetry,
    _ => l10n.hermesStatusPhaseWaitingModel,
  };
}

Future<void> showHermesStatusSheet(
  BuildContext context,
  ChatController controller,
) async {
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
    builder: (sheetContext) => ListenableBuilder(
      listenable: Listenable.merge([
        controller.hermesStatusRevision,
        hermesModelHistoryRevision,
      ]),
      builder: (context, child) => _HermesStatusSheet(controller: controller),
    ),
  );
}

class _HermesStatusSheet extends StatefulWidget {
  final ChatController controller;

  const _HermesStatusSheet({required this.controller});

  @override
  State<_HermesStatusSheet> createState() => _HermesStatusSheetState();
}

class _HermesStatusSheetState extends State<_HermesStatusSheet> {
  bool _refreshing = false;
  Timer? _elapsedTicker;

  @override
  void initState() {
    super.initState();
    if (HermesApiClient.isConfigured) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _elapsedTicker?.cancel();
    super.dispose();
  }

  void _syncTicker(bool shouldTick) {
    if (shouldTick) {
      _elapsedTicker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _elapsedTicker?.cancel();
      _elapsedTicker = null;
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await widget.controller.refreshHermesStatus(force: true);
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _openMessages(String sessionId) async {
    final client = await HermesGatewayProfileStore.createClient(
      widget.controller.hermesGatewayProfile,
    );
    if (client == null) return;
    if (!mounted) {
      client.close();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            HermesSessionMessagesPage(client: client, sessionId: sessionId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final controller = widget.controller;
    final configured = HermesApiClient.isConfigured;
    final liveState = controller.hermesMatrixStatusState;
    final live = (liveState != null && !liveState.isUnsupported)
        ? liveState.snapshot
        : null;
    final isStale = liveState?.isStale ?? false;
    final isLiveMode = live != null;

    _syncTicker(isLiveMode && live.runtime.isRunning && !isStale);

    final health = controller.hermesHealth;
    final stats = controller.hermesSessionStats;
    final reported = controller.hermesStatusReportFromTimeline();
    final error = controller.hermesApiError;
    final latestRequest = HermesModelHistory.read(
      controller.hermesConversation,
    ).latestRequest(controller.hermesModelCommandsFromTimeline());
    final snapshot = controller.hermesModelSnapshot(latestRequest);
    final modelLabel = switch (snapshot) {
      (reportedByBot: true, modelId: _) => l10n.hermesModelReportedByBot,
      null when latestRequest != null => l10n.hermesModelLastRequested,
      _ => l10n.hermesModelConversationRecorded,
    };
    final model = snapshot?.modelId ?? latestRequest?.modelId;
    final elapsed = isLiveMode
        ? live.liveElapsed(stale: isStale)
        : controller.lastHermesElapsed;

    final matchingReport =
        reported != null &&
            (stats == null || stats.sessionId == reported.report.sessionId)
        ? reported.report
        : null;

    final int? contextTokens;
    final int? contextLimit;
    final double? ctxPercent;
    final bool contextEstimated;
    final bool contextWaiting;
    final int? compressionCount;
    if (isLiveMode) {
      final effectiveCtx = liveState?.effectiveContext;
      contextWaiting = effectiveCtx == null || effectiveCtx.info.isUnknown;
      contextTokens = contextWaiting ? null : effectiveCtx.info.contextTokens;
      contextLimit =
          live.context.contextLimit ?? effectiveCtx?.info.contextLimit;
      ctxPercent = contextWaiting ? null : effectiveCtx.info.effectivePercent;
      contextEstimated =
          !contextWaiting &&
          (effectiveCtx.carriedOver || !effectiveCtx.info.isMeasured);
      compressionCount = live.context.compressionCount;
    } else {
      contextWaiting = false;
      contextTokens = stats?.contextTokens ?? matchingReport?.contextTokens;
      contextLimit = stats?.contextLimit ?? matchingReport?.contextLimit;
      ctxPercent =
          stats?.effectiveContextPercent ??
          matchingReport?.contextPercent ??
          (contextTokens != null && contextLimit != null && contextLimit > 0
              ? ((contextTokens / contextLimit) * 100).clamp(0.0, 100.0)
              : null);
      contextEstimated = stats?.contextTokens != null && stats!.contextEstimated;
      compressionCount = null;
    }

    final ctxColor = ctxPercent == null
        ? theme.colorScheme.primary
        : ctxPercent >= 85
        ? theme.colorScheme.error
        : ctxPercent >= 65
        ? Colors.amber
        : theme.colorScheme.primary;
    final sessionId = isLiveMode
        ? live.binding.sessionId
        : (stats?.sessionId ?? reported?.report.sessionId);

    final Color dotColor;
    final String statusSubtitle;
    if (!configured) {
      dotColor = theme.colorScheme.outline;
      statusSubtitle = '';
    } else if (liveState != null && !liveState.isUnsupported) {
      if (liveState.isLiveConnected) {
        dotColor = Colors.green;
        statusSubtitle = l10n.hermesStatusLive;
      } else if (liveState.connectionState ==
          HermesMatrixConnectionState.unauthorized) {
        dotColor = theme.colorScheme.error;
        statusSubtitle = l10n.hermesGatewayUnavailable;
      } else if (liveState.isStale ||
          liveState.connectionState == HermesMatrixConnectionState.connecting) {
        dotColor = Colors.amber;
        statusSubtitle = l10n.hermesStatusStale;
      } else if (liveState.connectionState ==
          HermesMatrixConnectionState.fallbackPolling) {
        dotColor = Colors.green;
        statusSubtitle = l10n.hermesGatewayConnected;
      } else {
        dotColor = error != null
            ? theme.colorScheme.error
            : theme.colorScheme.outline;
        statusSubtitle = l10n.hermesGatewayUnavailable;
      }
    } else {
      dotColor = health?.ok == true
          ? Colors.green
          : (error != null
                ? theme.colorScheme.error
                : (health != null ? Colors.amber : theme.colorScheme.outline));
      statusSubtitle = health?.ok == true
          ? l10n.hermesGatewayConnected
          : l10n.hermesGatewayUnavailable;
    }

    final phaseLabel = isLiveMode
        ? describeHermesRuntimePhase(l10n, live.runtime)
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: GrokStyle.actionSheetHandleWidth,
                height: GrokStyle.actionSheetHandleHeight,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(90),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.hermesStatusTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (configured && statusSubtitle.isNotEmpty)
                        Text(
                          statusSubtitle,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: dotColor == theme.colorScheme.outline
                                ? theme.colorScheme.onSurfaceVariant
                                : dotColor,
                          ),
                        ),
                    ],
                  ),
                ),
                if (configured)
                  IconButton(
                    tooltip: l10n.hermesStatusRefresh,
                    onPressed: _refreshing ? null : _refresh,
                    icon: _refreshing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                  ),
                IconButton(
                  tooltip: l10n.hermesStatusConfigureApi,
                  onPressed: () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => const HermesGatewayProfilesPage(),
                      ),
                    );
                    if (mounted) {
                      await _refresh();
                    }
                  },
                  icon: const Icon(Icons.settings_outlined, size: 20),
                ),
              ],
            ),
            if (HermesGatewayProfileStore.loadProfiles().length > 1) ...[
              const SizedBox(height: 10),
              _RoomGatewayPickerRow(
                roomId: controller.roomId,
                activeProfile: controller.hermesGatewayProfile,
                onChanged: _refresh,
              ),
            ],
            const SizedBox(height: 12),
            if (configured && error != null) ...[
              _StatusCard(
                child: Text(
                  l10n.hermesApiConnectionFailed(error),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (isLiveMode &&
                (live.runtime.isActive ||
                    live.runtime.activeTools.isNotEmpty ||
                    live.runtime.queueDepth > 0)) ...[
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome,
                              size: 15,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              phaseLabel ?? live.runtime.state,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (elapsed != null)
                          Text(
                            formatHermesDuration(elapsed),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontFamily: 'RobotoMono',
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                    if (live.runtime.queueDepth > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        l10n.hermesStatusQueued(live.runtime.queueDepth),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (live.runtime.activeTools.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        l10n.hermesStatusActiveTools,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tool in live.runtime.activeTools)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer
                                    .withAlpha(140),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                tool.name,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontFamily: 'RobotoMono',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (isLiveMode && !live.binding.isBound) ...[
              _StatusCard(
                child: Text(
                  l10n.hermesStatusUnbound,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ] else if (sessionId != null) ...[
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.hermesSessionId,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      sessionId,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: 'RobotoMono',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!isLiveMode && stats == null) ...[
                      const SizedBox(height: 4),
                      Text(
                        l10n.hermesSessionReported,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if ((configured && (isLiveMode || stats != null)) ||
                        (!isLiveMode && stats == null)) ...[
                      const SizedBox(height: 12),
                      if (configured && (isLiveMode || stats != null))
                        FilledButton.tonalIcon(
                          onPressed: () => _openMessages(sessionId),
                          icon: const Icon(Icons.forum_outlined, size: 17),
                          label: Text(l10n.hermesSessionMessages),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            controller.sendHermesQuickCommand(
                              '/status',
                              immediate: true,
                            );
                          },
                          icon: const Icon(
                            Icons.manage_search_rounded,
                            size: 17,
                          ),
                          label: Text(l10n.hermesQuerySession),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            _StatusCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isLiveMode && live.selectedModel != null
                                  ? l10n.hermesStatusNextModel
                                  : modelLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              (isLiveMode
                                      ? live.selectedModel?.model
                                      : null) ??
                                  model ??
                                  '—',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontFamily: 'RobotoMono',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (isLiveMode &&
                                live.selectedModel?.provider != null)
                              Text(
                                live.selectedModel!.provider!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontFamily: 'RobotoMono',
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          controller.openHermesModelPicker();
                        },
                        child: Text(l10n.hermesStatusSwitchModel),
                      ),
                    ],
                  ),
                  if (isLiveMode &&
                      live.executingModel != null &&
                      (live.executingModel!.model !=
                              live.selectedModel?.model ||
                          live.executingModel!.provider !=
                              live.selectedModel?.provider ||
                          live.executingModel!.fallback)) ...[
                    const SizedBox(height: 8),
                    Divider(height: 1, color: theme.dividerColor.withAlpha(60)),
                    const SizedBox(height: 8),
                    Text(
                      l10n.hermesStatusExecutingModel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      live.executingModel!.provider != null
                          ? '${live.executingModel!.model} (${live.executingModel!.provider})'
                          : live.executingModel!.model,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'RobotoMono',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (contextWaiting ||
                ctxPercent != null ||
                contextTokens != null) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.hermesStatusContext,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (compressionCount != null &&
                                compressionCount > 0) ...[
                              const SizedBox(width: 8),
                              Text(
                                l10n.hermesStatusCompressions(compressionCount),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (contextWaiting)
                          Text(
                            contextLimit != null
                                ? '${l10n.hermesStatusContextWaiting} · ${formatCompactTokens(contextLimit)}'
                                : l10n.hermesStatusContextWaiting,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          )
                        else
                          Text(
                            [
                              if (ctxPercent != null)
                                '${contextEstimated ? '~' : ''}${ctxPercent.toStringAsFixed(1)}%',
                              if (contextTokens != null && contextLimit != null)
                                '${contextEstimated ? '~' : ''}${formatCompactTokens(contextTokens)} / ${formatCompactTokens(contextLimit)}'
                              else if (contextTokens != null)
                                '${contextEstimated ? '~' : ''}${formatCompactTokens(contextTokens)}',
                            ].join(' · '),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontFamily: 'RobotoMono',
                              fontWeight: FontWeight.w600,
                              color: ctxColor,
                            ),
                          ),
                      ],
                    ),
                    if (!contextWaiting && ctxPercent != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(
                            begin: 0,
                            end: (ctxPercent / 100).clamp(0.0, 1.0),
                          ),
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) =>
                              LinearProgressIndicator(
                                value: value,
                                minHeight: 6,
                                color: ctxColor,
                                backgroundColor:
                                    theme.colorScheme.surfaceContainerHighest,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (isLiveMode &&
                (live.runUsage != null || live.sessionUsage != null)) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (live.runUsage != null)
                      _UsageBucketSection(
                        title: l10n.hermesStatusCurrentRunTokens,
                        badge: live.pendingRequestId != null
                            ? l10n.hermesStatusPendingUsage
                            : null,
                        bucket: live.runUsage!,
                        l10n: l10n,
                      ),
                    if (live.runUsage != null && live.sessionUsage != null) ...[
                      const SizedBox(height: 12),
                      Divider(
                        height: 1,
                        color: theme.dividerColor.withAlpha(60),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (live.sessionUsage != null)
                      _UsageBucketSection(
                        title: l10n.hermesStatusSessionTokens,
                        bucket: live.sessionUsage!,
                        l10n: l10n,
                      ),
                  ],
                ),
              ),
            ] else if (!isLiveMode && configured && stats != null) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.hermesStatusTokens,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        _MetricCell(
                          label: l10n.hermesStatusInputTokens,
                          value: formatCompactTokens(stats.inputTokens),
                        ),
                        _MetricCell(
                          label: l10n.hermesStatusOutputTokens,
                          value: formatCompactTokens(stats.outputTokens),
                        ),
                        if (stats.cacheReadTokens > 0) ...[
                          _MetricCell(
                            label: l10n.hermesStatusCacheTokens,
                            value: formatCompactTokens(stats.cacheReadTokens),
                          ),
                          if (stats.inputTokens +
                                  stats.cacheReadTokens +
                                  stats.cacheWriteTokens >
                              0)
                            _MetricCell(
                              label: l10n.hermesStatusCacheRate,
                              value:
                                  '${((stats.cacheReadTokens / (stats.inputTokens + stats.cacheReadTokens + stats.cacheWriteTokens)) * 100).clamp(0.0, 100.0).toStringAsFixed(1)}%',
                            ),
                        ],
                        if (stats.reasoningTokens > 0)
                          _MetricCell(
                            label: l10n.hermesStatusReasoningTokens,
                            value: formatCompactTokens(stats.reasoningTokens),
                          ),
                        if (stats.costUsd != null && stats.costUsd! > 0)
                          _MetricCell(
                            label: l10n.hermesStatusCost,
                            value: '\$${stats.costUsd!.toStringAsFixed(4)}',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (elapsed != null && !(isLiveMode && live.runtime.isActive)) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isLiveMode
                          ? l10n.hermesStatusRunningElapsed
                          : l10n.hermesStatusElapsed,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      formatHermesDuration(elapsed),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: 'RobotoMono',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!isLiveMode &&
                configured &&
                stats == null &&
                reported == null &&
                error == null) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.hermesStatusNoSession,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        controller.sendHermesQuickCommand(
                          '/status',
                          immediate: true,
                        );
                      },
                      icon: const Icon(Icons.manage_search_rounded, size: 18),
                      label: Text(l10n.hermesQuerySession),
                    ),
                  ],
                ),
              ),
            ],
            if (!configured) ...[
              const SizedBox(height: 10),
              _StatusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.hermesApiSetupHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final saved = await showHermesApiConfigDialog(
                              context,
                            );
                            if (saved && mounted) {
                              await _refresh();
                            }
                          },
                          icon: const Icon(Icons.link, size: 18),
                          label: Text(l10n.hermesStatusConfigureApi),
                        ),
                        if (sessionId == null)
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              controller.sendHermesQuickCommand(
                                '/status',
                                immediate: true,
                              );
                            },
                            icon: const Icon(
                              Icons.manage_search_rounded,
                              size: 17,
                            ),
                            label: Text(l10n.hermesQuerySession),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UsageBucketSection extends StatelessWidget {
  final String title;
  final String? badge;
  final HermesMatrixUsageBucket bucket;
  final L10n l10n;

  const _UsageBucketSection({
    required this.title,
    this.badge,
    required this.bucket,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final knownCost = bucket.cost.formattedKnownCost;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (badge != null)
              Text(
                badge!,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _MetricCell(
              label: l10n.hermesStatusInputTokens,
              value: formatCompactTokens(bucket.inputTokens),
            ),
            _MetricCell(
              label: l10n.hermesStatusOutputTokens,
              value: formatCompactTokens(bucket.outputTokens),
            ),
            if (bucket.cacheReadTokens > 0) ...[
              _MetricCell(
                label: l10n.hermesStatusCacheTokens,
                value: formatCompactTokens(bucket.cacheReadTokens),
              ),
              if (bucket.cacheHitRate != null)
                _MetricCell(
                  label: l10n.hermesStatusCacheRate,
                  value: '${bucket.cacheHitRate!.toStringAsFixed(1)}%',
                ),
            ],
            if (bucket.reasoningTokens > 0)
              _MetricCell(
                label: l10n.hermesStatusReasoningTokens,
                value: formatCompactTokens(bucket.reasoningTokens),
              ),
            if (knownCost != null)
              _MetricCell(
                label: l10n.hermesStatusCost,
                value: knownCost,
              ),
          ],
        ),
      ],
    );
  }
}

class _RoomGatewayPickerRow extends StatelessWidget {
  final String roomId;
  final HermesGatewayProfile? activeProfile;
  final VoidCallback onChanged;

  const _RoomGatewayPickerRow({
    required this.roomId,
    required this.activeProfile,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final profiles = HermesGatewayProfileStore.loadProfiles();
    final explicitId = HermesGatewayProfileStore.roomBindingFor(roomId);
    final currentLabel = activeProfile?.displayName ?? '—';

    return _StatusCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.hermesProfileRoomBinding,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  explicitId == null
                      ? '$currentLabel (${l10n.hermesProfileAutoMatch})'
                      : currentLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              await HermesGatewayProfileStore.setRoomBinding(
                roomId,
                value == '__auto__' ? null : value,
              );
              onChanged();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: '__auto__',
                child: Text(l10n.hermesProfileAutoMatch),
              ),
              for (final p in profiles)
                PopupMenuItem(
                  value: p.id,
                  child: Text(p.displayName),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                l10n.hermesStatusSwitchModel,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final Widget child;
  const _StatusCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withAlpha(60)),
      ),
      child: child,
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  const _MetricCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: 'RobotoMono',
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
