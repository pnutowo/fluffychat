// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/hermes_sse_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

final Stopwatch _monotonicClock = Stopwatch()..start();

int hermesMonotonicNowMs() => _monotonicClock.elapsedMilliseconds;

typedef HermesLaneKey = ({
  String baseUrl,
  String roomId,
  String? threadId,
  String? userId,
});

class HermesMatrixModelRoute {
  final String model;
  final String? provider;
  final String? source;
  final String? appliesTo;
  final bool fallback;

  const HermesMatrixModelRoute({
    required this.model,
    this.provider,
    this.source,
    this.appliesTo,
    this.fallback = false,
  });

  String get shortModelName => shortHermesModelName(model);

  static HermesMatrixModelRoute? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final model = raw['model']?.toString().trim() ?? '';
    if (model.isEmpty) return null;
    final provider = raw['provider']?.toString().trim();
    final source = raw['source']?.toString().trim();
    final appliesTo = raw['applies_to']?.toString().trim();
    return HermesMatrixModelRoute(
      model: model,
      provider: provider?.isNotEmpty == true ? provider : null,
      source: source?.isNotEmpty == true ? source : null,
      appliesTo: appliesTo?.isNotEmpty == true ? appliesTo : null,
      fallback: raw['fallback'] == true,
    );
  }
}

class HermesMatrixContextInfo {
  final int? contextTokens;
  final int? contextLimit;
  final double? windowUsagePercent;
  final String measurement;
  final int? compressionCount;
  final String? compressionState;
  final DateTime? asOf;

  const HermesMatrixContextInfo({
    this.contextTokens,
    this.contextLimit,
    this.windowUsagePercent,
    this.measurement = 'unknown',
    this.compressionCount,
    this.compressionState,
    this.asOf,
  });

  bool get isMeasured => measurement == 'provider_usage';
  bool get isUnknown =>
      measurement == 'unknown' ||
      (contextTokens == null && windowUsagePercent == null);

  double? get effectivePercent {
    if (windowUsagePercent != null) return windowUsagePercent;
    if (contextTokens != null && contextLimit != null && contextLimit! > 0) {
      return (contextTokens! / contextLimit!) * 100.0;
    }
    return null;
  }

  /// Compact summary for the chat quick bar. Returns null when measurement is
  /// unknown so the UI never masquerades unknown/null as 0.
  String? get quickBarSummary {
    if (isUnknown) return null;
    final pct = effectivePercent;
    final prefix = isMeasured ? '' : '~';
    if (pct != null) {
      return '$prefix${pct.round()}%';
    }
    if (contextTokens != null && contextLimit != null && contextLimit! > 0) {
      return '$prefix${formatCompactTokens(contextTokens!)}/${formatCompactTokens(contextLimit!)}';
    }
    if (contextTokens != null) {
      return '${prefix}ctx ${formatCompactTokens(contextTokens!)}';
    }
    return null;
  }

  static HermesMatrixContextInfo fromJson(Object? raw) {
    if (raw is! Map) return const HermesMatrixContextInfo();
    final compression = raw['compression'] is Map
        ? raw['compression'] as Map
        : const {};
    return HermesMatrixContextInfo(
      contextTokens: _asInt(raw['context_tokens']),
      contextLimit: _asInt(raw['context_limit']),
      windowUsagePercent: _asDouble(raw['window_usage_percent']),
      measurement: raw['measurement']?.toString().trim().isNotEmpty == true
          ? raw['measurement'].toString().trim()
          : 'unknown',
      compressionCount:
          _asInt(raw['compression_count']) ?? _asInt(compression['count']),
      compressionState: compression['state']?.toString().trim(),
      asOf: _asDateTime(raw['as_of']),
    );
  }
}

class HermesMatrixCostInfo {
  final String currency;
  final double? actual;
  final double? estimated;
  final String status;
  final String? source;

  const HermesMatrixCostInfo({
    this.currency = 'USD',
    this.actual,
    this.estimated,
    this.status = 'unknown',
    this.source,
  });

  /// Returns a formatted cost string only when [status] indicates a known cost.
  /// Never turns `status == 'unknown'` with `estimated == 0.0` into `$0.00`.
  String? get formattedKnownCost {
    switch (status) {
      case 'actual':
        if (actual == null) return null;
        return '\$${actual!.toStringAsFixed(4)}';
      case 'estimated':
        if (estimated == null) return null;
        return '~\$${estimated!.toStringAsFixed(4)}';
      default:
        return null;
    }
  }

  static HermesMatrixCostInfo fromJson(Object? raw) {
    if (raw is! Map) return const HermesMatrixCostInfo();
    return HermesMatrixCostInfo(
      currency: raw['currency']?.toString().trim().isNotEmpty == true
          ? raw['currency'].toString().trim()
          : 'USD',
      actual: _asDouble(raw['actual']),
      estimated: _asDouble(raw['estimated']),
      status: raw['status']?.toString().trim().isNotEmpty == true
          ? raw['status'].toString().trim()
          : 'unknown',
      source: raw['source']?.toString().trim(),
    );
  }
}

class HermesMatrixUsageBucket {
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final int promptTokens;
  final int totalTokens;
  final int apiCalls;
  final HermesMatrixCostInfo cost;

  const HermesMatrixUsageBucket({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.promptTokens = 0,
    this.totalTokens = 0,
    this.apiCalls = 0,
    this.cost = const HermesMatrixCostInfo(),
  });

  /// Percentage of total prompt input tokens served from prompt cache.
  double? get cacheHitRate {
    if (cacheReadTokens <= 0) return null;
    final denom = promptTokens > 0
        ? promptTokens
        : (inputTokens + cacheReadTokens + cacheWriteTokens);
    if (denom <= 0) return null;
    return ((cacheReadTokens / denom) * 100.0).clamp(0.0, 100.0);
  }

  static HermesMatrixUsageBucket? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final input = _asInt(raw['input_tokens']);
    final output = _asInt(raw['output_tokens']);
    final cacheRead = _asInt(raw['cache_read_tokens']);
    final cacheWrite = _asInt(raw['cache_write_tokens']);
    final reasoning = _asInt(raw['reasoning_tokens']);
    final prompt = _asInt(raw['prompt_tokens']);
    final total = _asInt(raw['total_tokens']);
    final apiCalls = _asInt(raw['api_calls']);
    if (input == null &&
        output == null &&
        cacheRead == null &&
        total == null &&
        apiCalls == null) {
      return null;
    }
    return HermesMatrixUsageBucket(
      inputTokens: input ?? 0,
      outputTokens: output ?? 0,
      cacheReadTokens: cacheRead ?? 0,
      cacheWriteTokens: cacheWrite ?? 0,
      reasoningTokens: reasoning ?? 0,
      promptTokens:
          prompt ?? ((input ?? 0) + (cacheRead ?? 0) + (cacheWrite ?? 0)),
      totalTokens:
          total ??
          ((prompt ?? ((input ?? 0) + (cacheRead ?? 0) + (cacheWrite ?? 0))) +
              (output ?? 0)),
      apiCalls: apiCalls ?? 0,
      cost: HermesMatrixCostInfo.fromJson(raw['cost']),
    );
  }
}

class HermesMatrixActiveTool {
  final String toolCallId;
  final String name;

  const HermesMatrixActiveTool({required this.toolCallId, required this.name});

  static HermesMatrixActiveTool? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    final id = raw['tool_call_id']?.toString().trim() ?? name;
    return HermesMatrixActiveTool(toolCallId: id, name: name);
  }
}

class HermesMatrixRuntimeInfo {
  final String state;
  final String? phase;
  final List<HermesMatrixActiveTool> activeTools;
  final String? runId;
  final int? executionGeneration;
  final int queueDepth;
  final int? elapsedMs;
  final int? phaseElapsedMs;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? lastOutcome;

  const HermesMatrixRuntimeInfo({
    this.state = 'unknown',
    this.phase,
    this.activeTools = const [],
    this.runId,
    this.executionGeneration,
    this.queueDepth = 0,
    this.elapsedMs,
    this.phaseElapsedMs,
    this.startedAt,
    this.finishedAt,
    this.lastOutcome,
  });

  bool get isRunning => state == 'running';
  bool get isQueued => state == 'queued';
  bool get isActive => isRunning || isQueued;

  static HermesMatrixRuntimeInfo fromJson(Object? raw) {
    if (raw is! Map) return const HermesMatrixRuntimeInfo();
    final toolsRaw = raw['active_tools'];
    final tools = <HermesMatrixActiveTool>[];
    if (toolsRaw is List) {
      for (final item in toolsRaw) {
        final parsed = HermesMatrixActiveTool.fromJson(item);
        if (parsed != null) tools.add(parsed);
      }
    }
    final phase = raw['phase']?.toString().trim();
    return HermesMatrixRuntimeInfo(
      state: raw['state']?.toString().trim().isNotEmpty == true
          ? raw['state'].toString().trim()
          : 'unknown',
      phase: phase?.isNotEmpty == true ? phase : null,
      activeTools: List.unmodifiable(tools),
      runId: raw['run_id']?.toString().trim(),
      executionGeneration: _asInt(raw['execution_generation']),
      queueDepth: _asInt(raw['queue_depth']) ?? 0,
      elapsedMs: _asInt(raw['elapsed_ms']),
      phaseElapsedMs: _asInt(raw['phase_elapsed_ms']),
      startedAt: _asDateTime(raw['started_at']),
      finishedAt: _asDateTime(raw['finished_at']),
      lastOutcome: raw['last_outcome']?.toString().trim(),
    );
  }
}

class HermesMatrixBindingInfo {
  final String status;
  final String? sessionId;
  final String? lineageRootId;
  final String? segmentId;
  final String? laneId;
  final int generation;

  const HermesMatrixBindingInfo({
    this.status = 'unbound',
    this.sessionId,
    this.lineageRootId,
    this.segmentId,
    this.laneId,
    this.generation = 0,
  });

  bool get isBound => status == 'bound' && (sessionId?.isNotEmpty ?? false);

  static HermesMatrixBindingInfo fromJson(Object? raw) {
    if (raw is! Map) return const HermesMatrixBindingInfo();
    final sessionId = raw['session_id']?.toString().trim();
    final lineageRootId = raw['lineage_root_id']?.toString().trim();
    final segmentId = raw['segment_id']?.toString().trim();
    final laneId = raw['lane_id']?.toString().trim();
    return HermesMatrixBindingInfo(
      status: raw['status']?.toString().trim().isNotEmpty == true
          ? raw['status'].toString().trim()
          : 'unbound',
      sessionId: sessionId?.isNotEmpty == true ? sessionId : null,
      lineageRootId: lineageRootId?.isNotEmpty == true ? lineageRootId : null,
      segmentId: segmentId?.isNotEmpty == true ? segmentId : null,
      laneId: laneId?.isNotEmpty == true ? laneId : null,
      generation: _asInt(raw['generation']) ?? 0,
    );
  }
}

class HermesMatrixStatusSnapshot {
  final int schemaVersion;
  final String gatewayEpoch;
  final int revision;
  final String? cursor;
  final DateTime? serverTime;
  final String? roomId;
  final String? threadId;
  final String? userId;
  final HermesMatrixBindingInfo binding;
  final HermesMatrixModelRoute? selectedModel;
  final HermesMatrixModelRoute? executingModel;
  final HermesMatrixContextInfo context;
  final HermesMatrixUsageBucket? sessionUsage;
  final HermesMatrixUsageBucket? runUsage;
  final String? pendingRequestId;
  final HermesMatrixRuntimeInfo runtime;
  final String freshnessSource;
  final bool freshnessStale;
  final int receivedMonoMs;

  const HermesMatrixStatusSnapshot({
    required this.schemaVersion,
    required this.gatewayEpoch,
    required this.revision,
    this.cursor,
    this.serverTime,
    this.roomId,
    this.threadId,
    this.userId,
    required this.binding,
    this.selectedModel,
    this.executingModel,
    required this.context,
    this.sessionUsage,
    this.runUsage,
    this.pendingRequestId,
    required this.runtime,
    this.freshnessSource = 'live',
    this.freshnessStale = false,
    required this.receivedMonoMs,
  });

  /// Effective active model for display: executing model while running, else
  /// selected model for the next run.
  HermesMatrixModelRoute? get effectiveModel => executingModel ?? selectedModel;

  /// Computes live elapsed duration anchored on the server monotonic
  /// `elapsed_ms`. Increments locally while `runtime.isRunning` and not stale;
  /// freezes once idle/finished.
  Duration? liveElapsed({int? nowMonoMs, bool stale = false}) {
    final baseMs = runtime.elapsedMs;
    if (baseMs == null || baseMs < 0) return null;
    if (!runtime.isRunning || stale || freshnessStale) {
      return Duration(milliseconds: baseMs);
    }
    final delta = (nowMonoMs ?? hermesMonotonicNowMs()) - receivedMonoMs;
    return Duration(milliseconds: baseMs + (delta > 0 ? delta : 0));
  }

  /// Converts to a legacy [HermesSessionStats] view when bound, so existing
  /// session-messages and model-picker helpers stay compatible.
  HermesSessionStats? toLegacySessionStats() {
    final sessionId = binding.sessionId;
    if (!binding.isBound || sessionId == null) return null;
    final usage = sessionUsage;
    final route = effectiveModel;
    return HermesSessionStats(
      sessionId: sessionId,
      platform: 'matrix',
      model: route?.model,
      provider: route?.provider,
      inputTokens: usage?.inputTokens ?? 0,
      outputTokens: usage?.outputTokens ?? 0,
      cacheReadTokens: usage?.cacheReadTokens ?? 0,
      cacheWriteTokens: usage?.cacheWriteTokens ?? 0,
      reasoningTokens: usage?.reasoningTokens ?? 0,
      contextTokens: context.isUnknown ? null : context.contextTokens,
      contextLimit: context.contextLimit,
      contextPercent: context.isUnknown ? null : context.windowUsagePercent,
      contextEstimated: !context.isUnknown && !context.isMeasured,
      costUsd: usage?.cost.status == 'actual'
          ? usage?.cost.actual
          : (usage?.cost.status == 'estimated' ? usage?.cost.estimated : null),
      updatedAt: serverTime,
    );
  }

  static HermesMatrixStatusSnapshot? fromJson(
    Object? raw, {
    int? receivedMonoMs,
  }) {
    if (raw is! Map) return null;
    final scope = raw['scope'] is Map ? raw['scope'] as Map : const {};
    final model = raw['model'] is Map ? raw['model'] as Map : const {};
    final usage = raw['usage'] is Map ? raw['usage'] as Map : const {};
    final pending = usage['pending_request'] is Map
        ? usage['pending_request'] as Map
        : const {};
    final freshness = raw['freshness'] is Map
        ? raw['freshness'] as Map
        : const {};

    final cursor = raw['cursor']?.toString().trim();
    final pendingId = pending['request_id']?.toString().trim();
    return HermesMatrixStatusSnapshot(
      schemaVersion: _asInt(raw['schema_version']) ?? 1,
      gatewayEpoch: raw['gateway_epoch']?.toString().trim() ?? '',
      revision: _asInt(raw['revision']) ?? 0,
      cursor: cursor?.isNotEmpty == true ? cursor : null,
      serverTime: _asDateTime(raw['server_time']),
      roomId: scope['room_id']?.toString().trim(),
      threadId: scope['thread_id']?.toString().trim(),
      userId: scope['user_id']?.toString().trim(),
      binding: HermesMatrixBindingInfo.fromJson(raw['binding']),
      selectedModel: HermesMatrixModelRoute.fromJson(model['selected']),
      executingModel: HermesMatrixModelRoute.fromJson(model['executing']),
      context: HermesMatrixContextInfo.fromJson(raw['context']),
      sessionUsage: HermesMatrixUsageBucket.fromJson(usage['session']),
      runUsage: HermesMatrixUsageBucket.fromJson(usage['run']),
      pendingRequestId: pendingId?.isNotEmpty == true ? pendingId : null,
      runtime: HermesMatrixRuntimeInfo.fromJson(raw['runtime']),
      freshnessSource:
          freshness['source']?.toString().trim().isNotEmpty == true
          ? freshness['source'].toString().trim()
          : 'live',
      freshnessStale: freshness['stale'] == true,
      receivedMonoMs: receivedMonoMs ?? hermesMonotonicNowMs(),
    );
  }
}

enum HermesMatrixConnectionState {
  disconnected,
  connecting,
  connected,
  fallbackPolling,
  unsupported,
  unauthorized,
  error,
}

class HermesLaneStatusState {
  final HermesMatrixStatusSnapshot? snapshot;
  final HermesMatrixConnectionState connectionState;
  final bool isStale;
  final String? lastCursor;
  final String? lastError;
  final HermesMatrixContextInfo? lastKnownContext;
  final String? lastKnownContextSessionId;
  final String? lastKnownContextSegmentId;
  final int? lastKnownContextCompressionCount;

  const HermesLaneStatusState({
    this.snapshot,
    this.connectionState = HermesMatrixConnectionState.disconnected,
    this.isStale = false,
    this.lastCursor,
    this.lastError,
    this.lastKnownContext,
    this.lastKnownContextSessionId,
    this.lastKnownContextSegmentId,
    this.lastKnownContextCompressionCount,
  });

  bool get isLiveConnected =>
      connectionState == HermesMatrixConnectionState.connected && !isStale;

  bool get isUnsupported =>
      connectionState == HermesMatrixConnectionState.unsupported;

  /// Returns the context to render. During an in-flight multi-step tool loop
  /// within the same session/segment/compression count, carries over the last
  /// measured context so the UI doesn't flicker between a percentage and
  /// "waiting for measurement" on every tool call. Immediately clears on
  /// compression or session/segment changes.
  ({HermesMatrixContextInfo info, bool carriedOver})? get effectiveContext {
    final snap = snapshot;
    if (snap == null) return null;
    if (!snap.context.isUnknown) {
      return (info: snap.context, carriedOver: false);
    }
    if (lastKnownContext != null &&
        snap.binding.isBound &&
        snap.runtime.phase != 'compressing') {
      return (info: lastKnownContext!, carriedOver: true);
    }
    return (info: snap.context, carriedOver: false);
  }

  HermesLaneStatusState copyWith({
    HermesMatrixStatusSnapshot? snapshot,
    bool clearSnapshot = false,
    HermesMatrixConnectionState? connectionState,
    bool? isStale,
    String? lastCursor,
    bool clearCursor = false,
    String? lastError,
    bool clearError = false,
    HermesMatrixContextInfo? lastKnownContext,
    String? lastKnownContextSessionId,
    String? lastKnownContextSegmentId,
    int? lastKnownContextCompressionCount,
    bool clearLastKnownContext = false,
  }) {
    return HermesLaneStatusState(
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      connectionState: connectionState ?? this.connectionState,
      isStale: isStale ?? this.isStale,
      lastCursor: clearCursor ? null : (lastCursor ?? this.lastCursor),
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastKnownContext: clearLastKnownContext
          ? null
          : (lastKnownContext ?? this.lastKnownContext),
      lastKnownContextSessionId: clearLastKnownContext
          ? null
          : (lastKnownContextSessionId ?? this.lastKnownContextSessionId),
      lastKnownContextSegmentId: clearLastKnownContext
          ? null
          : (lastKnownContextSegmentId ?? this.lastKnownContextSegmentId),
      lastKnownContextCompressionCount: clearLastKnownContext
          ? null
          : (lastKnownContextCompressionCount ??
                this.lastKnownContextCompressionCount),
    );
  }
}

class HermesSseEvent {
  final String? id;
  final String event;
  final String data;

  const HermesSseEvent({this.id, required this.event, required this.data});
}

/// Pure-Dart Server-Sent Events parser that ignores comment lines (such as
/// `: keepalive`) and invokes [onActivity] on every received chunk.
Stream<HermesSseEvent> parseHermesSseStream(
  Stream<List<int>> byteStream, {
  VoidCallback? onActivity,
}) async* {
  String? currentId;
  String? currentEvent;
  final dataLines = <String>[];

  final lineStream = byteStream
      .map((chunk) {
        onActivity?.call();
        return chunk;
      })
      .transform(utf8.decoder)
      .transform(const LineSplitter());

  await for (final line in lineStream) {
    if (line.isEmpty) {
      if (dataLines.isNotEmpty) {
        yield HermesSseEvent(
          id: currentId,
          event: currentEvent ?? 'message',
          data: dataLines.join('\n'),
        );
      }
      currentId = null;
      currentEvent = null;
      dataLines.clear();
      continue;
    }
    if (line.startsWith(':')) {
      // Keepalive or comment line.
      continue;
    }
    final colon = line.indexOf(':');
    final field = colon >= 0 ? line.substring(0, colon) : line;
    var value = colon >= 0 ? line.substring(colon + 1) : '';
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'id':
        currentId = value;
      case 'event':
        currentEvent = value;
      case 'data':
        dataLines.add(value);
    }
  }
  if (dataLines.isNotEmpty) {
    yield HermesSseEvent(
      id: currentId,
      event: currentEvent ?? 'message',
      data: dataLines.join('\n'),
    );
  }
}

/// Decides whether an incoming [next] snapshot should replace [current] using
/// `(gatewayEpoch, laneId, revision)` deduplication.
bool shouldApplyHermesStatusSnapshot(
  HermesMatrixStatusSnapshot? current,
  HermesMatrixStatusSnapshot next, {
  bool forceBaseline = false,
}) {
  if (forceBaseline || current == null) return true;
  if (current.gatewayEpoch != next.gatewayEpoch) return true;
  if (current.binding.laneId != next.binding.laneId) return true;
  if (current.binding.generation != next.binding.generation) {
    return next.binding.generation >= current.binding.generation;
  }
  return next.revision > current.revision;
}

/// Application-level Matrix realtime status manager.
/// Maintains cached snapshots per `(baseUrl, roomId, threadId, userId)` lane,
/// keeps a single SSE stream per actively watched room/thread, handles
/// reconnection with cursor replay, and pauses cleanly in the background.
class HermesMatrixStatusService with WidgetsBindingObserver {
  static final HermesMatrixStatusService instance =
      HermesMatrixStatusService._();

  final http.Client Function() _clientFactory;
  final http.Client Function() _sseClientFactory;
  final Future<String?> Function(String baseUrl) _readApiKey;
  final Random _random = Random();

  final Map<HermesLaneKey, _LaneEntry> _lanes = {};
  final Set<String> _unsupportedBaseUrls = {};
  bool _observerAttached = false;
  bool _inBackground = false;

  HermesMatrixStatusService._()
    : _clientFactory = http.Client.new,
      _sseClientFactory = createHermesSseClient,
      _readApiKey = HermesApiCredentials.instance.read;

  @visibleForTesting
  HermesMatrixStatusService.forTesting({
    required http.Client Function() clientFactory,
    http.Client Function()? sseClientFactory,
    required Future<String?> Function(String baseUrl) readApiKey,
  }) : _clientFactory = clientFactory,
       _sseClientFactory = sseClientFactory ?? clientFactory,
       _readApiKey = readApiKey;

  void _ensureObserver() {
    if (_observerAttached) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    } catch (_) {
      // Safe in pure unit tests without a widget binding.
    }
  }

  /// Clears cached unsupported flags when gateway settings change.
  void clearGatewayCache([String? baseUrl]) {
    if (baseUrl == null) {
      _unsupportedBaseUrls.clear();
    } else {
      _unsupportedBaseUrls.remove(baseUrl.trim());
    }
  }

  ValueListenable<HermesLaneStatusState> watchLane(
    HermesLaneKey key, {
    String? profileId,
    Iterable<String> fallbackKeyUrls = const [],
  }) {
    _ensureObserver();
    final entry = _lanes.putIfAbsent(key, () => _LaneEntry(key));
    if (profileId != null && profileId.isNotEmpty) {
      entry.profileId = profileId;
      entry.fallbackKeyUrls = fallbackKeyUrls.toList(growable: false);
    }
    entry.refCount++;
    if (entry.refCount == 1 && !_inBackground) {
      _startLane(entry);
    }
    return entry.notifier;
  }

  Future<String?> _readKeyForEntry(_LaneEntry entry) {
    final pid = entry.profileId;
    if (pid != null && pid.isNotEmpty) {
      return HermesApiCredentials.instance.readForProfile(pid, [
        entry.key.baseUrl,
        ...entry.fallbackKeyUrls,
      ]);
    }
    return _readApiKey(entry.key.baseUrl);
  }

  void unwatchLane(HermesLaneKey key) {
    final entry = _lanes[key];
    if (entry == null) return;
    entry.refCount = (entry.refCount - 1).clamp(0, 1 << 30);
    if (entry.refCount == 0) {
      entry.stopTransport();
    }
  }

  Future<void> refreshNow(HermesLaneKey key) async {
    final entry = _lanes[key];
    if (entry == null) return;
    _unsupportedBaseUrls.remove(key.baseUrl);
    await _fetchRestSnapshot(entry, includeUserId: entry.includeUserId);
    if (entry.refCount > 0 &&
        !_inBackground &&
        entry.notifier.value.connectionState !=
            HermesMatrixConnectionState.connected &&
        !entry.notifier.value.isUnsupported &&
        entry.notifier.value.connectionState !=
            HermesMatrixConnectionState.unauthorized) {
      entry.backoffAttempt = 0;
      _connectSse(entry);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _inBackground = true;
      for (final entry in _lanes.values) {
        entry.stopTransport(markStale: true);
      }
    } else if (state == AppLifecycleState.resumed && _inBackground) {
      _inBackground = false;
      for (final entry in _lanes.values) {
        if (entry.refCount > 0) {
          entry.backoffAttempt = 0;
          _startLane(entry);
        }
      }
    }
  }

  void _startLane(_LaneEntry entry) {
    if (_unsupportedBaseUrls.contains(entry.key.baseUrl)) {
      entry.notifier.value = entry.notifier.value.copyWith(
        connectionState: HermesMatrixConnectionState.unsupported,
        isStale: false,
      );
      return;
    }
    entry.stopTransport();
    entry.notifier.value = entry.notifier.value.copyWith(
      connectionState: HermesMatrixConnectionState.connecting,
      clearError: true,
    );
    unawaited(_bootstrapLane(entry));
  }

  Future<void> _bootstrapLane(_LaneEntry entry) async {
    final token = ++entry.sessionToken;
    final ok = await _fetchRestSnapshot(
      entry,
      includeUserId: entry.includeUserId,
    );
    if (!ok || entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
      return;
    }
    _connectSse(entry);
  }

  Map<String, String> _buildQuery(
    HermesLaneKey key, {
    required bool includeUserId,
    String? after,
  }) {
    return {
      'room_id': key.roomId,
      if (key.threadId != null && key.threadId!.trim().isNotEmpty)
        'thread_id': key.threadId!.trim(),
      if (includeUserId && key.userId != null && key.userId!.trim().isNotEmpty)
        'user_id': key.userId!.trim(),
      if (after != null && after.isNotEmpty) 'after': after,
    };
  }

  Future<bool> _fetchRestSnapshot(
    _LaneEntry entry, {
    required bool includeUserId,
  }) async {
    final uri = HermesApiClient.parseBaseUrl(entry.key.baseUrl);
    if (uri == null) return false;
    final apiKey = await _readKeyForEntry(entry);
    final endpoint = HermesApiClient.resolveEndpoint(
      uri,
      '/api/matrix/status',
      _buildQuery(entry.key, includeUserId: includeUserId),
    );
    final client = _clientFactory();
    try {
      final res = await client
          .get(
            endpoint,
            headers: {
              'Accept': 'application/json',
              if (apiKey != null && apiKey.trim().isNotEmpty)
                'Authorization': 'Bearer ${apiKey.trim()}',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (entry.refCount == 0) return false;

      if (res.statusCode == 404 || res.statusCode == 405 || res.statusCode == 501) {
        _unsupportedBaseUrls.add(entry.key.baseUrl);
        entry.notifier.value = entry.notifier.value.copyWith(
          connectionState: HermesMatrixConnectionState.unsupported,
          isStale: false,
          clearError: true,
        );
        return false;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        entry.notifier.value = entry.notifier.value.copyWith(
          connectionState: HermesMatrixConnectionState.unauthorized,
          isStale: true,
          lastError: 'HTTP ${res.statusCode} (Unauthorized)',
        );
        return false;
      }
      if (res.statusCode == 409 &&
          !includeUserId &&
          entry.key.userId != null &&
          entry.key.userId!.trim().isNotEmpty) {
        entry.includeUserId = true;
        return await _fetchRestSnapshot(entry, includeUserId: true);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        entry.notifier.value = entry.notifier.value.copyWith(
          connectionState: HermesMatrixConnectionState.error,
          isStale: true,
          lastError: 'HTTP ${res.statusCode}',
        );
        return false;
      }

      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final snap = HermesMatrixStatusSnapshot.fromJson(decoded);
      if (snap == null) return false;
      _applySnapshot(entry, snap, forceBaseline: entry.notifier.value.snapshot == null);
      return true;
    } catch (e) {
      if (entry.refCount > 0) {
        entry.notifier.value = entry.notifier.value.copyWith(
          connectionState: HermesMatrixConnectionState.error,
          isStale: true,
          lastError: e.toString().replaceFirst('Exception: ', ''),
        );
        final pid = entry.profileId;
        if (pid != null && pid.isNotEmpty) {
          unawaited(
            HermesGatewayProfileStore.tryFailoverProfile(
              pid,
              entry.key.baseUrl,
            ),
          );
        } else {
          unawaited(HermesGatewayEndpointPool.tryFailover(entry.key.baseUrl));
        }
      }
      return false;
    } finally {
      client.close();
    }
  }

  void _applySnapshot(
    _LaneEntry entry,
    HermesMatrixStatusSnapshot snap, {
    bool forceBaseline = false,
  }) {
    final current = entry.notifier.value;
    if (!shouldApplyHermesStatusSnapshot(
      current.snapshot,
      snap,
      forceBaseline: forceBaseline,
    )) {
      return;
    }

    final sameLineage =
        snap.binding.isBound &&
        current.lastKnownContext != null &&
        current.lastKnownContextSessionId == snap.binding.sessionId &&
        current.lastKnownContextSegmentId == snap.binding.segmentId &&
        (snap.context.compressionCount == null ||
            current.lastKnownContextCompressionCount ==
                snap.context.compressionCount);

    final bool shouldClearContext;
    final HermesMatrixContextInfo? nextKnownContext;
    final String? nextSessionId;
    final String? nextSegmentId;
    final int? nextCompressionCount;

    if (!snap.binding.isBound || snap.runtime.phase == 'compressing') {
      shouldClearContext = true;
      nextKnownContext = null;
      nextSessionId = null;
      nextSegmentId = null;
      nextCompressionCount = null;
    } else if (!snap.context.isUnknown) {
      shouldClearContext = false;
      nextKnownContext = snap.context;
      nextSessionId = snap.binding.sessionId;
      nextSegmentId = snap.binding.segmentId;
      nextCompressionCount = snap.context.compressionCount;
    } else if (sameLineage) {
      shouldClearContext = false;
      nextKnownContext = current.lastKnownContext;
      nextSessionId = current.lastKnownContextSessionId;
      nextSegmentId = current.lastKnownContextSegmentId;
      nextCompressionCount = current.lastKnownContextCompressionCount;
    } else {
      shouldClearContext = true;
      nextKnownContext = null;
      nextSessionId = null;
      nextSegmentId = null;
      nextCompressionCount = null;
    }

    entry.notifier.value = current.copyWith(
      snapshot: snap,
      isStale: snap.freshnessStale,
      lastCursor: snap.cursor ?? current.lastCursor,
      clearError: true,
      lastKnownContext: nextKnownContext,
      lastKnownContextSessionId: nextSessionId,
      lastKnownContextSegmentId: nextSegmentId,
      lastKnownContextCompressionCount: nextCompressionCount,
      clearLastKnownContext: shouldClearContext,
    );
  }

  void _connectSse(_LaneEntry entry) {
    if (entry.refCount == 0 || _inBackground) return;
    entry.stopTransport();
    final token = ++entry.sessionToken;
    unawaited(_runSseLoop(entry, token));
  }

  Future<void> _runSseLoop(_LaneEntry entry, int token) async {
    final uri = HermesApiClient.parseBaseUrl(entry.key.baseUrl);
    if (uri == null) return;
    final apiKey = await _readKeyForEntry(entry);
    if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
      return;
    }

    final cursor = entry.notifier.value.lastCursor;
    final endpoint = HermesApiClient.resolveEndpoint(
      uri,
      '/api/matrix/status/events',
      _buildQuery(
        entry.key,
        includeUserId: entry.includeUserId,
        after: cursor,
      ),
    );

    final client = _sseClientFactory();
    entry.activeClient = client;

    void resetWatchdog() {
      entry.watchdogTimer?.cancel();
      entry.watchdogTimer = Timer(const Duration(seconds: 35), () {
        if (entry.sessionToken != token) return;
        client.close();
      });
    }

    try {
      final request = http.Request('GET', endpoint);
      request.headers['Accept'] = 'text/event-stream';
      request.headers['Cache-Control'] = 'no-cache';
      if (apiKey != null && apiKey.trim().isNotEmpty) {
        request.headers['Authorization'] = 'Bearer ${apiKey.trim()}';
      }
      if (cursor != null && cursor.isNotEmpty) {
        request.headers['Last-Event-ID'] = cursor;
      }

      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 12));

      if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
        client.close();
        return;
      }

      if (response.statusCode == 404 ||
          response.statusCode == 405 ||
          response.statusCode == 501) {
        client.close();
        _startFallbackPolling(entry, token);
        return;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        client.close();
        entry.notifier.value = entry.notifier.value.copyWith(
          connectionState: HermesMatrixConnectionState.unauthorized,
          isStale: true,
          lastError: 'HTTP ${response.statusCode} (Unauthorized)',
        );
        return;
      }
      if (response.statusCode == 409 &&
          !entry.includeUserId &&
          entry.key.userId != null &&
          entry.key.userId!.trim().isNotEmpty) {
        client.close();
        entry.includeUserId = true;
        _connectSse(entry);
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        client.close();
        _scheduleReconnect(entry, token, error: 'HTTP ${response.statusCode}');
        return;
      }

      entry.backoffAttempt = 0;
      entry.notifier.value = entry.notifier.value.copyWith(
        connectionState: HermesMatrixConnectionState.connected,
        isStale: false,
        clearError: true,
      );
      resetWatchdog();

      var forceNextBaseline = false;
      await for (final sse in parseHermesSseStream(
        response.stream,
        onActivity: resetWatchdog,
      )) {
        if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
          break;
        }
        if (sse.event == 'status.resync_required') {
          forceNextBaseline = true;
          entry.notifier.value = entry.notifier.value.copyWith(
            clearCursor: true,
          );
          continue;
        }
        if (sse.event != 'status.snapshot' && sse.event != 'status.updated') {
          continue;
        }
        try {
          final decoded = jsonDecode(sse.data);
          final rawSnap = decoded is Map && decoded['snapshot'] is Map
              ? decoded['snapshot']
              : decoded;
          final snap = HermesMatrixStatusSnapshot.fromJson(rawSnap);
          if (snap != null) {
            final effectiveSnap = (sse.id != null &&
                    sse.id!.isNotEmpty &&
                    snap.cursor == null)
                ? HermesMatrixStatusSnapshot(
                    schemaVersion: snap.schemaVersion,
                    gatewayEpoch: snap.gatewayEpoch,
                    revision: snap.revision,
                    cursor: sse.id,
                    serverTime: snap.serverTime,
                    roomId: snap.roomId,
                    threadId: snap.threadId,
                    userId: snap.userId,
                    binding: snap.binding,
                    selectedModel: snap.selectedModel,
                    executingModel: snap.executingModel,
                    context: snap.context,
                    sessionUsage: snap.sessionUsage,
                    runUsage: snap.runUsage,
                    pendingRequestId: snap.pendingRequestId,
                    runtime: snap.runtime,
                    freshnessSource: snap.freshnessSource,
                    freshnessStale: snap.freshnessStale,
                    receivedMonoMs: snap.receivedMonoMs,
                  )
                : snap;
            _applySnapshot(
              entry,
              effectiveSnap,
              forceBaseline:
                  forceNextBaseline || sse.event == 'status.snapshot',
            );
            forceNextBaseline = false;
          }
        } catch (_) {
          // Ignore malformed SSE data frame without breaking the stream.
        }
      }

      if (entry.refCount > 0 && !_inBackground && entry.sessionToken == token) {
        _scheduleReconnect(entry, token);
      }
    } catch (e) {
      if (entry.refCount > 0 && !_inBackground && entry.sessionToken == token) {
        _scheduleReconnect(
          entry,
          token,
          error: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      entry.watchdogTimer?.cancel();
      if (identical(entry.activeClient, client)) {
        entry.activeClient = null;
      }
      client.close();
    }
  }

  void _scheduleReconnect(_LaneEntry entry, int token, {String? error}) {
    if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
      return;
    }
    const baseDelaysSec = [1, 2, 4, 8, 16, 30];
    final idx = entry.backoffAttempt.clamp(0, baseDelaysSec.length - 1);
    entry.backoffAttempt++;
    final baseMs = baseDelaysSec[idx] * 1000;
    final jitterMs = (_random.nextDouble() * 0.25 * baseMs).round();

    entry.notifier.value = entry.notifier.value.copyWith(
      connectionState: HermesMatrixConnectionState.connecting,
      isStale: true,
      lastError: error,
    );
    entry.reconnectTimer?.cancel();
    entry.reconnectTimer = Timer(Duration(milliseconds: baseMs + jitterMs), () {
      if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
        return;
      }
      _connectSse(entry);
    });
  }

  void _startFallbackPolling(_LaneEntry entry, int token) {
    if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
      return;
    }
    entry.notifier.value = entry.notifier.value.copyWith(
      connectionState: HermesMatrixConnectionState.fallbackPolling,
      isStale: false,
    );
    void scheduleNext() {
      if (entry.refCount == 0 || _inBackground || entry.sessionToken != token) {
        return;
      }
      final isActive =
          entry.notifier.value.snapshot?.runtime.isActive ?? false;
      final interval = isActive
          ? const Duration(seconds: 4)
          : const Duration(seconds: 30);
      entry.pollTimer?.cancel();
      entry.pollTimer = Timer(interval, () async {
        if (entry.refCount == 0 ||
            _inBackground ||
            entry.sessionToken != token) {
          return;
        }
        await _fetchRestSnapshot(entry, includeUserId: entry.includeUserId);
        scheduleNext();
      });
    }

    scheduleNext();
  }

  @visibleForTesting
  void disposeAll() {
    for (final entry in _lanes.values) {
      entry.stopTransport();
      entry.notifier.dispose();
    }
    _lanes.clear();
    _unsupportedBaseUrls.clear();
  }
}

class _LaneEntry {
  final HermesLaneKey key;
  final ValueNotifier<HermesLaneStatusState> notifier =
      ValueNotifier<HermesLaneStatusState>(const HermesLaneStatusState());
  int refCount = 0;
  int sessionToken = 0;
  int backoffAttempt = 0;
  bool includeUserId = false;
  String? profileId;
  List<String> fallbackKeyUrls = const [];
  http.Client? activeClient;
  Timer? watchdogTimer;
  Timer? reconnectTimer;
  Timer? pollTimer;

  _LaneEntry(this.key);

  void stopTransport({bool markStale = false}) {
    sessionToken++;
    watchdogTimer?.cancel();
    watchdogTimer = null;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    pollTimer?.cancel();
    pollTimer = null;
    activeClient?.close();
    activeClient = null;
    if (markStale && notifier.value.snapshot != null) {
      notifier.value = notifier.value.copyWith(
        connectionState: HermesMatrixConnectionState.disconnected,
        isStale: true,
      );
    }
  }
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? _asDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

DateTime? _asDateTime(Object? value) {
  if (value == null) return null;
  if (value is int) {
    final ms = value > 100000000000 ? value : value * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is num) {
    final ms = value > 100000000000 ? value.toInt() : (value * 1000).toInt();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  return null;
}
