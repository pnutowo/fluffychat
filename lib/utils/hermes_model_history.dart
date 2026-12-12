// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:flutter/foundation.dart';

typedef HermesConversation = ({
  String? userId,
  String roomId,
  String? threadId,
});

final hermesModelHistoryRevision = ValueNotifier<int>(0);

class HermesModelRequest {
  final String modelId;
  final DateTime sentAt;

  const HermesModelRequest(this.modelId, this.sentAt);

  static HermesModelRequest? _tryParse(Object? raw) {
    if (raw case {
      'model': final String model,
      'time': final int time,
    } when model.trim().isNotEmpty && time.abs() <= 8640000000000000) {
      return HermesModelRequest(
        model,
        DateTime.fromMillisecondsSinceEpoch(time),
      );
    }
    return null;
  }

  Map<String, Object> _toJson() => {
    'model': modelId,
    'time': sentAt.millisecondsSinceEpoch,
  };
}

class HermesModelHistory {
  final List<HermesModelRequest> _recorded;
  final Set<String> _dismissed;
  final HermesModelRequest? _lastRequested;

  const HermesModelHistory._(
    this._recorded,
    this._dismissed,
    this._lastRequested,
  );

  static Map<String, dynamic> _readAll() {
    try {
      final raw = jsonDecode(AppSettings.hermesRoomModelHistory.value);
      if (raw is Map<String, dynamic>) return raw;
    } on FormatException {
      // Broken local history must not prevent the picker from opening.
    }
    return {};
  }

  static String _key(HermesConversation conversation) => jsonEncode([
    conversation.userId,
    conversation.roomId,
    conversation.threadId,
  ]);

  static HermesModelHistory _fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      return const HermesModelHistory._([], {}, null);
    }
    final recorded = raw['recent'];
    final dismissed = raw['dismissed'];
    return HermesModelHistory._(
      recorded is List
          ? recorded.map(HermesModelRequest._tryParse).nonNulls.toList()
          : [],
      dismissed is List ? dismissed.whereType<String>().toSet() : {},
      HermesModelRequest._tryParse(raw['lastRequested']),
    );
  }

  static HermesModelHistory read(HermesConversation conversation) =>
      _fromJson(_readAll()[_key(conversation)]);

  static Future<void> _update(
    HermesConversation conversation,
    HermesModelHistory Function(HermesModelHistory) update,
  ) async {
    // Use one settings write so a dismissal and its corresponding history
    // update cannot be interleaved with another room's write.
    final all = _readAll();
    final key = _key(conversation);
    final next = update(_fromJson(all[key]));
    all[key] = {
      'recent': next._recorded.map((request) => request._toJson()).toList(),
      'dismissed': next._dismissed.toList(),
      'lastRequested': next._lastRequested?._toJson(),
    };
    await AppSettings.hermesRoomModelHistory.setItem(jsonEncode(all));
    hermesModelHistoryRevision.value++;
  }

  List<String> recentModels(Iterable<HermesModelRequest> timeline) {
    final requests = [..._recorded, ...timeline]
      ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    return mergeHermesRecentModels(
      recorded: requests.map((request) => request.modelId),
      fromTimeline: const [],
      dismissed: _dismissed,
    );
  }

  HermesModelRequest? latestRequest(Iterable<HermesModelRequest> timeline) {
    var latest = _lastRequested;
    for (final request in timeline) {
      if (latest == null || request.sentAt.isAfter(latest.sentAt)) {
        latest = request;
      }
    }
    return latest;
  }

  String? lastRequestedModel(Iterable<HermesModelRequest> timeline) =>
      latestRequest(timeline)?.modelId;

  static Future<void> record(
    HermesConversation conversation,
    String modelId,
    DateTime sentAt,
  ) async {
    final trimmed = modelId.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    final request = HermesModelRequest(trimmed, sentAt);
    await _update(conversation, (history) {
      final matches = history._recorded.where(
        (r) => r.modelId.toLowerCase() == lower,
      );
      final latest = matches.isNotEmpty && matches.first.sentAt.isAfter(sentAt)
          ? matches.first
          : request;
      final recorded = [
        latest,
        ...history._recorded.where((r) => r.modelId.toLowerCase() != lower),
      ]..sort((a, b) => b.sentAt.compareTo(a.sentAt));
      final lastRequested = history._lastRequested;
      return HermesModelHistory._(
        recorded.take(10).toList(),
        {...history._dismissed}..remove(lower),
        lastRequested != null && lastRequested.sentAt.isAfter(sentAt)
            ? lastRequested
            : request,
      );
    });
  }

  static Future<void> remove(HermesConversation conversation, String modelId) {
    final target = modelId.trim().toLowerCase();
    return _update(
      conversation,
      (history) => HermesModelHistory._(
        history._recorded
            .where((r) => r.modelId.toLowerCase() != target)
            .toList(),
        {...history._dismissed, target},
        history._lastRequested,
      ),
    );
  }

  static Future<void> clear(
    HermesConversation conversation,
    Iterable<HermesModelRequest> timeline,
  ) => _update(
    conversation,
    (history) => HermesModelHistory._(const [], {
      ...history._dismissed,
      for (final r in [...history._recorded, ...timeline])
        r.modelId.toLowerCase(),
    }, history._lastRequested),
  );
}
