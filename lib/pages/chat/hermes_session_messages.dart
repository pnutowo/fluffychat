// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';

enum HermesSessionFilter { all, chatOnly, toolsOnly }

class HermesToolCallViewData {
  final String name;
  final String summary;
  final String prettyArgs;
  final int lineCount;
  final String searchableLower;

  const HermesToolCallViewData({
    required this.name,
    required this.summary,
    required this.prettyArgs,
    required this.lineCount,
    required this.searchableLower,
  });

  bool matchesQuery(String lowerQuery) =>
      lowerQuery.isNotEmpty && searchableLower.contains(lowerQuery);
}

class HermesSessionMessageViewData {
  final String role;
  final String? toolName;
  final String textContent;
  final String? reasoning;
  final List<HermesToolCallViewData> toolCalls;
  final DateTime? timestamp;
  final String searchableLower;

  const HermesSessionMessageViewData({
    required this.role,
    this.toolName,
    required this.textContent,
    this.reasoning,
    required this.toolCalls,
    this.timestamp,
    required this.searchableLower,
  });

  String get normalizedRole => role.toLowerCase();
  bool get isUser => normalizedRole == 'user';
  bool get isAssistant => normalizedRole == 'assistant';
  bool get isTool => normalizedRole == 'tool';
  bool get isSystem => normalizedRole == 'system';
  bool get isToolOrSystem => isTool || isSystem;

  bool get hasDialogueContent =>
      isUser ||
      (isAssistant &&
          (textContent.isNotEmpty || (reasoning?.isNotEmpty ?? false)));

  bool get hasToolContent => isToolOrSystem || toolCalls.isNotEmpty;

  bool matchesFilter(HermesSessionFilter filter) {
    return switch (filter) {
      HermesSessionFilter.all => true,
      HermesSessionFilter.chatOnly => hasDialogueContent,
      HermesSessionFilter.toolsOnly => hasToolContent,
    };
  }

  bool matchesQuery(String lowerQuery) =>
      lowerQuery.isEmpty || searchableLower.contains(lowerQuery);

  String buildCopyText() {
    final parts = <String>[];
    if (reasoning != null && reasoning!.isNotEmpty) {
      parts.add(reasoning!);
    }
    if (textContent.isNotEmpty) {
      parts.add(textContent);
    }
    for (final call in toolCalls) {
      if (call.prettyArgs.isEmpty) {
        parts.add('⚙ ${call.name}()');
      } else {
        parts.add('⚙ ${call.name}\n${call.prettyArgs}');
      }
    }
    return parts.isEmpty ? '—' : parts.join('\n\n');
  }

  static HermesSessionMessageViewData parse(Map<String, dynamic> message) {
    final role = (message['role'] ?? '—').toString();
    final toolNameRaw = (message['name'] ?? message['tool_name'])
        ?.toString()
        .trim();
    final toolName = (toolNameRaw != null && toolNameRaw.isNotEmpty)
        ? toolNameRaw
        : null;

    final extracted = _extractContentAndReasoning(message);
    final toolCalls = _parseToolCalls(message['tool_calls']);
    final timestamp = parseTimestamp(message);

    final searchBuf = StringBuffer()
      ..write(role)
      ..write('\n');
    if (toolName != null) {
      searchBuf
        ..write(toolName)
        ..write('\n');
    }
    if (extracted.reasoning != null) {
      searchBuf
        ..write(extracted.reasoning)
        ..write('\n');
    }
    if (extracted.text.isNotEmpty) {
      searchBuf
        ..write(extracted.text)
        ..write('\n');
    }
    for (final call in toolCalls) {
      searchBuf
        ..write(call.name)
        ..write('\n')
        ..write(call.prettyArgs)
        ..write('\n');
    }

    return HermesSessionMessageViewData(
      role: role,
      toolName: toolName,
      textContent: extracted.text,
      reasoning: extracted.reasoning,
      toolCalls: toolCalls,
      timestamp: timestamp,
      searchableLower: searchBuf.toString().toLowerCase(),
    );
  }

  static ({String text, String? reasoning}) _extractContentAndReasoning(
    Map<String, dynamic> message,
  ) {
    final reasoningParts = <String>[];
    final rawReasoning = message['reasoning'] ?? message['reasoning_content'];
    if (rawReasoning is String && rawReasoning.trim().isNotEmpty) {
      reasoningParts.add(rawReasoning.trim());
    }

    final textParts = <String>[];
    final content = message['content'];
    if (content is String) {
      var trimmed = content.trim();
      final thinkRegex = RegExp(r'<think>([\s\S]*?)</think>');
      if (thinkRegex.hasMatch(trimmed)) {
        for (final match in thinkRegex.allMatches(trimmed)) {
          final chunk = match.group(1)?.trim() ?? '';
          if (chunk.isNotEmpty) reasoningParts.add(chunk);
        }
        trimmed = trimmed.replaceAll(thinkRegex, '').trim();
      }
      if (trimmed.isNotEmpty) {
        textParts.add(trimmed);
      }
    } else if (content is List) {
      final fallbackBlocks = <Object?>[];
      for (final item in content) {
        if (item is Map) {
          final type = item['type']?.toString().toLowerCase();
          if (type == 'text' || type == 'output_text' || type == 'input_text') {
            final t = item['text']?.toString().trim() ?? '';
            if (t.isNotEmpty) textParts.add(t);
          } else if (type == 'thinking' || type == 'reasoning') {
            final t = (item['thinking'] ?? item['text'] ?? item['summary'])
                ?.toString()
                .trim();
            if (t != null && t.isNotEmpty) reasoningParts.add(t);
          } else if (type == 'image_url' || type == 'image') {
            textParts.add('[image]');
          } else {
            fallbackBlocks.add(item);
          }
        } else if (item is String && item.trim().isNotEmpty) {
          textParts.add(item.trim());
        } else if (item != null) {
          fallbackBlocks.add(item);
        }
      }
      if (fallbackBlocks.isNotEmpty) {
        textParts.add(prettyJson(fallbackBlocks));
      }
    } else if (content != null) {
      textParts.add(prettyJson(content));
    }

    final reasoning = reasoningParts.isEmpty
        ? null
        : reasoningParts.join('\n\n');
    return (text: textParts.join('\n\n'), reasoning: reasoning);
  }

  static List<HermesToolCallViewData> _parseToolCalls(Object? rawToolCalls) {
    if (rawToolCalls == null) return const [];
    final items = <HermesToolCallViewData>[];
    if (rawToolCalls is List) {
      for (final call in rawToolCalls) {
        if (call is Map) {
          final fn = call['function'] is Map
              ? call['function'] as Map
              : const <String, dynamic>{};
          final name = (fn['name'] ?? call['name'] ?? 'tool').toString();
          final rawArgs = fn['arguments'] ?? call['arguments'];
          final pretty =
              rawArgs == null || rawArgs.toString().trim().isEmpty
              ? ''
              : prettyJson(rawArgs);
          final summary = extractToolArgsSummary(rawArgs);
          final lines = pretty.isEmpty ? 0 : '\n'.allMatches(pretty).length + 1;
          items.add(
            HermesToolCallViewData(
              name: name,
              summary: summary,
              prettyArgs: pretty,
              lineCount: lines,
              searchableLower: '$name\n$pretty'.toLowerCase(),
            ),
          );
        } else if (call != null) {
          final pretty = prettyJson(call);
          final lines = '\n'.allMatches(pretty).length + 1;
          items.add(
            HermesToolCallViewData(
              name: 'tool',
              summary: firstLinePreview(pretty),
              prettyArgs: pretty,
              lineCount: lines,
              searchableLower: pretty.toLowerCase(),
            ),
          );
        }
      }
    } else {
      final pretty = prettyJson(rawToolCalls);
      final lines = '\n'.allMatches(pretty).length + 1;
      items.add(
        HermesToolCallViewData(
          name: 'tool_calls',
          summary: firstLinePreview(pretty),
          prettyArgs: pretty,
          lineCount: lines,
          searchableLower: pretty.toLowerCase(),
        ),
      );
    }
    return items;
  }

  static String extractToolArgsSummary(Object? rawArgs) {
    if (rawArgs == null) return '';
    Object? decoded = rawArgs;
    if (rawArgs is String) {
      final trimmed = rawArgs.trim();
      if (trimmed.isEmpty) return '';
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return firstLinePreview(trimmed);
      }
    }
    if (decoded is Map) {
      if (decoded.isEmpty) return '';
      const priorityKeys = [
        'command',
        'cmd',
        'path',
        'file_path',
        'filepath',
        'file',
        'target',
        'query',
        'url',
        'pattern',
        'regex',
        'prompt',
        'task',
        'message',
        'title',
        'name',
      ];
      for (final key in priorityKeys) {
        final value = decoded[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          return '$key: ${firstLinePreview(value.toString(), maxChars: 72)}';
        }
      }
      for (final entry in decoded.entries) {
        final val = entry.value;
        if (val != null && val.toString().trim().isNotEmpty) {
          return '${entry.key}: ${firstLinePreview(val.toString(), maxChars: 72)}';
        }
      }
      return '';
    }
    return firstLinePreview(decoded.toString());
  }

  static String firstLinePreview(String text, {int maxChars = 84}) {
    final line = text
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (line.length <= maxChars) return line;
    return '${line.substring(0, maxChars - 1)}…';
  }

  static String prettyJson(Object value) {
    try {
      final decoded = value is String ? jsonDecode(value) : value;
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return value.toString();
    }
  }

  static DateTime? parseTimestamp(Map<String, dynamic> message) {
    final raw = message['created_at'] ?? message['timestamp'];
    if (raw == null) return null;
    if (raw is num) {
      final ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
      if (ms.abs() <= 8640000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
      }
      return null;
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toLocal();
    }
    return null;
  }

  static int countLines(String text) =>
      text.isEmpty ? 0 : '\n'.allMatches(text).length + 1;

  static bool isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class HermesSessionMessagesPage extends StatefulWidget {
  final HermesApiClient client;
  final String sessionId;

  const HermesSessionMessagesPage({
    required this.client,
    required this.sessionId,
    super.key,
  });

  @override
  State<HermesSessionMessagesPage> createState() =>
      _HermesSessionMessagesPageState();
}

sealed class _SessionListEntry {
  const _SessionListEntry();
}

class _HeaderEntry extends _SessionListEntry {
  const _HeaderEntry();
}

class _ErrorEntry extends _SessionListEntry {
  final String error;
  const _ErrorEntry(this.error);
}

class _LoadEarlierEntry extends _SessionListEntry {
  const _LoadEarlierEntry();
}

class _EmptyEntry extends _SessionListEntry {
  final bool isSearchEmpty;
  const _EmptyEntry({required this.isSearchEmpty});
}

class _DateDividerEntry extends _SessionListEntry {
  final DateTime date;
  const _DateDividerEntry(this.date);
}

class _MessageEntry extends _SessionListEntry {
  final HermesSessionMessageViewData message;
  final int messageKey;
  const _MessageEntry(this.message, this.messageKey);
}

class _HermesSessionMessagesPageState extends State<HermesSessionMessagesPage> {
  final _parsedMessages = <HermesSessionMessageViewData>[];
  final _messageKeys = <int>[];
  int _nextMessageKey = 0;

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  HermesSessionFilter _filter = HermesSessionFilter.all;
  bool _searchVisible = false;
  String _searchQuery = '';

  bool _showScrollToBottom = false;
  bool _showScrollToTop = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
    _load(initial: true);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    widget.client.close();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final shouldShowBottom =
        pos.maxScrollExtent > 180 && (pos.maxScrollExtent - pos.pixels) > 240;
    final shouldShowTop = pos.pixels > 420;
    if (shouldShowBottom != _showScrollToBottom ||
        shouldShowTop != _showScrollToTop) {
      setState(() {
        _showScrollToBottom = shouldShowBottom;
        _showScrollToTop = shouldShowTop;
      });
    }
  }

  Future<void> _scrollToBottom() async {
    if (!_scrollController.hasClients) return;
    await _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _scrollToTop() async {
    if (!_scrollController.hasClients) return;
    await _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _toggleSearch() {
    setState(() {
      _searchVisible = !_searchVisible;
      if (!_searchVisible) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
    if (_searchVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    }
  }

  Future<void> _copyText(String text) async {
    await copyTextToClipboard(text);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text(L10n.of(context).copiedToClipboard),
        ),
      );
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _parsedMessages.clear();
      _messageKeys.clear();
      _hasMore = true;
      _error = null;
    });
    await _load(initial: true);
  }

  Future<void> _load({bool initial = false}) async {
    if (_loading) return;
    final previousMax = !initial && _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : null;
    final previousOffset = !initial && _scrollController.hasClients
        ? _scrollController.offset
        : null;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.client.fetchSessionMessages(
        widget.sessionId,
        offset: _parsedMessages.length,
      );
      if (!mounted) return;
      final parsedBatch = rows
          .where((row) => row['role'] != 'session_meta')
          .map(HermesSessionMessageViewData.parse)
          .toList(growable: false);
      final keysBatch = List<int>.generate(
        parsedBatch.length,
        (_) => _nextMessageKey++,
        growable: false,
      );
      setState(() {
        _parsedMessages.insertAll(0, parsedBatch);
        _messageKeys.insertAll(0, keysBatch);
        _hasMore = rows.length == 50;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        if (initial) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        } else if (previousMax != null && previousOffset != null) {
          final delta = _scrollController.position.maxScrollExtent - previousMax;
          if (delta > 0) {
            _scrollController.jumpTo(previousOffset + delta);
          }
        }
        _onScrollChanged();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatDateLabel(BuildContext context, DateTime date) {
    final l10n = L10n.of(context);
    final now = DateTime.now();
    if (HermesSessionMessageViewData.isSameCalendarDay(date, now)) {
      return l10n.today;
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (HermesSessionMessageViewData.isSameCalendarDay(date, yesterday)) {
      return l10n.yesterday;
    }
    if (date.year == now.year) {
      return '${date.month}/${date.day}';
    }
    return '${date.year}/${date.month}/${date.day}';
  }

  String? _formatTimeOnly(DateTime? dt) {
    if (dt == null) return null;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isGrok = GrokStyle.isActive;
    final lowerQuery = _searchQuery.trim().toLowerCase();

    final allCount = _parsedMessages.length;
    var chatCount = 0;
    var toolCount = 0;
    final filteredIndices = <int>[];
    for (var i = 0; i < _parsedMessages.length; i++) {
      final msg = _parsedMessages[i];
      if (msg.hasDialogueContent) chatCount++;
      if (msg.hasToolContent) toolCount++;
      if (msg.matchesFilter(_filter) && msg.matchesQuery(lowerQuery)) {
        filteredIndices.add(i);
      }
    }

    final entries = <_SessionListEntry>[
      const _HeaderEntry(),
      if (_error != null) _ErrorEntry(_error!),
      if (!_loading && _hasMore && _error == null) const _LoadEarlierEntry(),
      if (!_loading && _error == null && filteredIndices.isEmpty)
        _EmptyEntry(isSearchEmpty: lowerQuery.isNotEmpty || _parsedMessages.isNotEmpty),
    ];

    DateTime? lastDividerDate;
    for (final i in filteredIndices) {
      final msg = _parsedMessages[i];
      final ts = msg.timestamp;
      if (ts != null &&
          (lastDividerDate == null ||
              !HermesSessionMessageViewData.isSameCalendarDay(
                lastDividerDate,
                ts,
              ))) {
        entries.add(_DateDividerEntry(ts));
        lastDividerDate = ts;
      }
      entries.add(_MessageEntry(msg, _messageKeys[i]));
    }

    final topInset = isGrok ? GrokStyle.floatingHeaderExtent : 0.0;

    return GrokPage(
      title: l10n.hermesSessionMessages,
      scrollBehindHeader: true,
      actions: [
        GrokHeaderAction(
          tooltip: l10n.search,
          onTap: _toggleSearch,
          icon: _searchVisible ? Icons.close_rounded : Icons.search_rounded,
        ),
        GrokHeaderAction(
          tooltip: l10n.hermesStatusRefresh,
          onTap: _loading ? null : _refresh,
          icon: Icons.refresh_rounded,
        ),
      ],
      body: MaxWidthBody(
        withScrolling: false,
        child: Stack(
          children: [
            Column(
              children: [
                if (_searchVisible)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, topInset + 4, 16, 8),
                    child: _buildSearchBar(
                      context,
                      matchCount: filteredIndices.length,
                      hasQuery: lowerQuery.isNotEmpty,
                    ),
                  ),
                if (_loading)
                  Padding(
                    padding: EdgeInsets.only(
                      top: _searchVisible ? 0 : topInset,
                    ),
                    child: const LinearProgressIndicator(minHeight: 2),
                  ),
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      _searchVisible || _loading ? 6 : topInset + 6,
                      16,
                      80,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return switch (entry) {
                        _HeaderEntry() => _buildTopControls(
                          context,
                          allCount: allCount,
                          chatCount: chatCount,
                          toolCount: toolCount,
                        ),
                        _ErrorEntry(:final error) => _buildErrorCard(
                          context,
                          error,
                        ),
                        _LoadEarlierEntry() => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Center(
                            child: OutlinedButton.icon(
                              onPressed: () => _load(initial: false),
                              icon: const Icon(Icons.history_rounded, size: 17),
                              label: Text(l10n.hermesLoadEarlier),
                            ),
                          ),
                        ),
                        _EmptyEntry(:final isSearchEmpty) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              isSearchEmpty
                                  ? l10n.hermesSessionSearchEmpty
                                  : l10n.hermesSessionMessagesEmpty,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        _DateDividerEntry(:final date) => _DateDivider(
                          label: _formatDateLabel(context, date),
                        ),
                        _MessageEntry(:final message, :final messageKey) =>
                          _SessionMessageCard(
                            key: ValueKey('msg_$messageKey'),
                            message: message,
                            filter: _filter,
                            searchQuery: lowerQuery,
                            timeLabel: _formatTimeOnly(message.timestamp),
                            onCopy: _copyText,
                          ),
                      };
                    },
                  ),
                ),
              ],
            ),
            if (_showScrollToTop || _showScrollToBottom)
              PositionedDirectional(
                end: 16,
                bottom: 20,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_showScrollToTop)
                      _ScrollJumpChip(
                        tooltip: l10n.hermesSessionScrollToTop,
                        icon: Icons.keyboard_arrow_up_rounded,
                        onTap: _scrollToTop,
                      ),
                    if (_showScrollToTop && _showScrollToBottom)
                      const SizedBox(height: 8),
                    if (_showScrollToBottom)
                      _ScrollJumpChip(
                        tooltip: l10n.hermesSessionScrollToBottom,
                        icon: Icons.keyboard_arrow_down_rounded,
                        onTap: _scrollToBottom,
                        emphasized: true,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(
    BuildContext context, {
    required int matchCount,
    required bool hasQuery,
  }) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: GrokStyle.isActive
            ? theme.grokCardColor
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.35 : 0.6,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _searchQuery = value),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: l10n.hermesSessionSearchHint,
              ),
            ),
          ),
          if (hasQuery) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                l10n.hermesSessionSearchMatches(matchCount),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              tooltip: l10n.clear,
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTopControls(
    BuildContext context, {
    required int allCount,
    required int chatCount,
    required int toolCount,
  }) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  widget.sessionId,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'RobotoMono',
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: l10n.copy,
                onPressed: () => _copyText(widget.sessionId),
                icon: Icon(
                  Icons.copy_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterPill(
                  label: '${l10n.hermesSessionFilterAll} ($allCount)',
                  selected: _filter == HermesSessionFilter.all,
                  onTap: () =>
                      setState(() => _filter = HermesSessionFilter.all),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: '${l10n.hermesSessionFilterChatOnly} ($chatCount)',
                  selected: _filter == HermesSessionFilter.chatOnly,
                  onTap: () =>
                      setState(() => _filter = HermesSessionFilter.chatOnly),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: '${l10n.hermesSessionFilterToolsOnly} ($toolCount)',
                  selected: _filter == HermesSessionFilter.toolsOnly,
                  onTap: () =>
                      setState(() => _filter = HermesSessionFilter.toolsOnly),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(BuildContext context, String error) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withAlpha(80),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.hermesApiConnectionFailed(error),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: () => _load(initial: _parsedMessages.isEmpty),
            child: Text(l10n.tryAgain),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: isDark ? 0.24 : 0.14)
          : (GrokStyle.isActive
                ? theme.grokCardColor
                : theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.55,
                  )),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary.withValues(alpha: 0.55)
                  : theme.colorScheme.outlineVariant.withValues(
                      alpha: isDark ? 0.32 : 0.55,
                    ),
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _DateDivider extends StatelessWidget {
  final String label;

  const _DateDivider({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Divider(
              height: 1,
              color: theme.dividerColor.withValues(alpha: 0.5),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Divider(
              height: 1,
              color: theme.dividerColor.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScrollJumpChip extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool emphasized;

  const _ScrollJumpChip({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = emphasized
        ? theme.colorScheme.primaryContainer
        : (GrokStyle.isActive
              ? theme.grokCardColor
              : theme.colorScheme.surfaceContainerHigh);
    final fg = emphasized
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
        shape: CircleBorder(
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(
              alpha: isDark ? 0.35 : 0.5,
            ),
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 22, color: fg),
          ),
        ),
      ),
    );
  }
}

class _SessionMessageCard extends StatefulWidget {
  final HermesSessionMessageViewData message;
  final HermesSessionFilter filter;
  final String searchQuery;
  final String? timeLabel;
  final Future<void> Function(String text) onCopy;

  const _SessionMessageCard({
    super.key,
    required this.message,
    required this.filter,
    required this.searchQuery,
    required this.onCopy,
    this.timeLabel,
  });

  @override
  State<_SessionMessageCard> createState() => _SessionMessageCardState();
}

class _SessionMessageCardState extends State<_SessionMessageCard> {
  bool _toolOutputExpanded = false;
  bool _longTextExpanded = false;

  static const _longTextLineThreshold = 18;
  static const _longTextCharThreshold = 1400;
  static const _previewMaxLines = 12;
  static const _previewMaxChars = 900;

  bool get _isLongText {
    final text = widget.message.textContent;
    return text.length > _longTextCharThreshold ||
        HermesSessionMessageViewData.countLines(text) > _longTextLineThreshold;
  }

  String _truncatePreview(String text) {
    final lines = text.split('\n');
    var clipped = lines.length > _previewMaxLines
        ? lines.take(_previewMaxLines).join('\n')
        : text;
    if (clipped.length > _previewMaxChars) {
      clipped = clipped.substring(0, _previewMaxChars);
    }
    return '${clipped.trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final msg = widget.message;
    final query = widget.searchQuery;

    // Compact collapsible card for `tool` role and long `system` messages
    final shouldCollapseWholeCard =
        msg.isTool ||
        (msg.isSystem &&
            (msg.textContent.length > 240 ||
                HermesSessionMessageViewData.countLines(msg.textContent) > 4));
    if (shouldCollapseWholeCard) {
      final matchesInside =
          query.isNotEmpty && msg.textContent.toLowerCase().contains(query);
      final expanded = _toolOutputExpanded || matchesInside;
      final lineCount = HermesSessionMessageViewData.countLines(
        msg.textContent,
      );
      final title = msg.toolName != null
          ? '${msg.role} · ${msg.toolName}'
          : (msg.isTool ? l10n.hermesSessionToolOutput : msg.role);
      final preview = HermesSessionMessageViewData.firstLinePreview(
        msg.textContent,
      );

      return Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withAlpha(55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.dividerColor.withAlpha(65)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () =>
                  setState(() => _toolOutputExpanded = !_toolOutputExpanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      msg.isSystem
                          ? Icons.tune_rounded
                          : Icons.build_outlined,
                      size: 15,
                      color: theme.colorScheme.tertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.tertiary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (lineCount > 1) ...[
                                const SizedBox(width: 6),
                                Text(
                                  l10n.hermesSessionLineCount(lineCount),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (!expanded && preview.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'RobotoMono',
                                fontSize: 11.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.timeLabel != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        widget.timeLabel!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...[
              Divider(
                height: 1,
                color: theme.dividerColor.withValues(alpha: 0.45),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HighlightedSelectableText(
                      text: msg.textContent.isEmpty ? '—' : msg.textContent,
                      query: query,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'RobotoMono',
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                        ),
                        onPressed: () => widget.onCopy(msg.textContent),
                        icon: const Icon(Icons.copy_rounded, size: 14),
                        label: Text(l10n.copy),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    final isUser = msg.isUser;
    final isTool = msg.isToolOrSystem;
    final accent = isUser
        ? theme.colorScheme.primary
        : isTool
        ? theme.colorScheme.tertiary
        : theme.colorScheme.secondary;
    final icon = isUser
        ? Icons.person_outline_rounded
        : isTool
        ? Icons.build_outlined
        : Icons.smart_toy_outlined;

    final showText =
        msg.textContent.isNotEmpty &&
        (widget.filter != HermesSessionFilter.toolsOnly ||
            (query.isNotEmpty &&
                msg.textContent.toLowerCase().contains(query)));
    final showReasoning =
        (msg.reasoning?.isNotEmpty ?? false) &&
        widget.filter != HermesSessionFilter.toolsOnly;
    final showToolCalls =
        msg.toolCalls.isNotEmpty &&
        widget.filter != HermesSessionFilter.chatOnly;

    final textMatchesQuery =
        query.isNotEmpty && msg.textContent.toLowerCase().contains(query);
    final isTruncated = _isLongText && !_longTextExpanded && !textMatchesQuery;
    final displayText = isTruncated
        ? _truncatePreview(msg.textContent)
        : msg.textContent;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: isUser
            ? theme.colorScheme.primaryContainer.withAlpha(65)
            : theme.colorScheme.surfaceContainerHighest.withAlpha(
                isTool ? 55 : 85,
              ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isUser ? accent : theme.dividerColor).withAlpha(65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                msg.toolName != null ? '${msg.role} · ${msg.toolName}' : msg.role,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (widget.timeLabel != null) ...[
                Text(
                  widget.timeLabel!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => widget.onCopy(msg.buildCopyText()),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.copy_rounded,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (showReasoning) ...[
            const SizedBox(height: 8),
            _CollapsibleInsetBlock(
              icon: Icons.psychology_alt_outlined,
              title: l10n.hermesSessionReasoning,
              summary: HermesSessionMessageViewData.firstLinePreview(
                msg.reasoning!,
              ),
              body: msg.reasoning!,
              query: query,
              monospace: false,
              onCopy: widget.onCopy,
            ),
          ],
          if (showText) ...[
            const SizedBox(height: 8),
            _HighlightedSelectableText(
              text: displayText,
              query: query,
              style: isTool
                  ? theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'RobotoMono',
                    )
                  : theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
            if (_isLongText && !textMatchesQuery)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () =>
                      setState(() => _longTextExpanded = !_longTextExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      _longTextExpanded
                          ? l10n.hermesSessionCollapse
                          : l10n.hermesSessionExpandAll,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          if (showToolCalls) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < msg.toolCalls.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _CollapsibleInsetBlock(
                icon: Icons.settings_outlined,
                title: msg.toolCalls[i].name,
                summary: msg.toolCalls[i].summary,
                badge: msg.toolCalls[i].lineCount > 1
                    ? l10n.hermesSessionLineCount(msg.toolCalls[i].lineCount)
                    : null,
                body: msg.toolCalls[i].prettyArgs,
                query: query,
                monospace: true,
                onCopy: widget.onCopy,
              ),
            ],
          ],
          if (!showReasoning && !showText && !showToolCalls) ...[
            const SizedBox(height: 8),
            Text(
              '—',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CollapsibleInsetBlock extends StatefulWidget {
  final IconData icon;
  final String title;
  final String summary;
  final String? badge;
  final String body;
  final String query;
  final bool monospace;
  final Future<void> Function(String text) onCopy;

  const _CollapsibleInsetBlock({
    required this.icon,
    required this.title,
    required this.summary,
    required this.body,
    required this.query,
    required this.monospace,
    required this.onCopy,
    this.badge,
  });

  @override
  State<_CollapsibleInsetBlock> createState() => _CollapsibleInsetBlockState();
}

class _CollapsibleInsetBlockState extends State<_CollapsibleInsetBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final hasBody = widget.body.isNotEmpty;
    final matchesInside =
        widget.query.isNotEmpty &&
        (widget.body.toLowerCase().contains(widget.query) ||
            widget.title.toLowerCase().contains(widget.query));
    final expanded = hasBody && (_expanded || matchesInside);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: hasBody
                ? () => setState(() => _expanded = !_expanded)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: 14,
                    color: theme.colorScheme.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontFamily: widget.monospace
                                      ? 'RobotoMono'
                                      : null,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (widget.badge != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                widget.badge!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (!expanded && widget.summary.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: widget.monospace
                                  ? 'RobotoMono'
                                  : null,
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasBody)
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 17,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(
              height: 1,
              color: theme.dividerColor.withValues(alpha: 0.45),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HighlightedSelectableText(
                    text: widget.body,
                    query: widget.query,
                    style: widget.monospace
                        ? theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'RobotoMono',
                            height: 1.4,
                          )
                        : theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => widget.onCopy(widget.body),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              l10n.copy,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HighlightedSelectableText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle? style;

  const _HighlightedSelectableText({
    required this.text,
    required this.query,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    if (query.isEmpty) {
      return SelectableText(text, style: style);
    }
    final lowerText = text.toLowerCase();
    if (!lowerText.contains(query)) {
      return SelectableText(text, style: style);
    }

    final theme = Theme.of(context);
    final highlightStyle = (style ?? const TextStyle()).copyWith(
      backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.28),
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );

    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final hit = lowerText.indexOf(query, start);
      if (hit == -1) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start)));
        }
        break;
      }
      if (hit > start) {
        spans.add(TextSpan(text: text.substring(start, hit)));
      }
      spans.add(
        TextSpan(
          text: text.substring(hit, hit + query.length),
          style: highlightStyle,
        ),
      );
      start = hit + query.length;
    }

    return SelectableText.rich(TextSpan(style: style, children: spans));
  }
}
