// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/hermes_session_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HermesSessionMessageViewData', () {
    test('parses tool_calls with smart arg summary and pretty JSON', () {
      final msg = HermesSessionMessageViewData.parse({
        'role': 'assistant',
        'content': 'Checking logs now.',
        'tool_calls': [
          {
            'function': {
              'name': 'run_shell',
              'arguments': '{"command":"ls -la /var/log","timeout":30}',
            },
          },
        ],
        'created_at': 1765000000,
      });

      expect(msg.isAssistant, isTrue);
      expect(msg.textContent, 'Checking logs now.');
      expect(msg.toolCalls, hasLength(1));
      expect(msg.toolCalls.single.name, 'run_shell');
      expect(msg.toolCalls.single.summary, 'command: ls -la /var/log');
      expect(msg.toolCalls.single.prettyArgs, contains('"command": "ls -la /var/log"'));
      expect(msg.hasDialogueContent, isTrue);
      expect(msg.hasToolContent, isTrue);
      expect(msg.matchesFilter(HermesSessionFilter.all), isTrue);
      expect(msg.matchesFilter(HermesSessionFilter.chatOnly), isTrue);
      expect(msg.matchesFilter(HermesSessionFilter.toolsOnly), isTrue);
      expect(msg.matchesQuery('var/log'), isTrue);
      expect(msg.matchesQuery('nonexistent'), isFalse);
    });

    test('separates tool-only assistant messages from chatOnly filter', () {
      final msg = HermesSessionMessageViewData.parse({
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'function': {
              'name': 'read_file',
              'arguments': '{"path":"lib/main.dart"}',
            },
          },
        ],
      });

      expect(msg.hasDialogueContent, isFalse);
      expect(msg.hasToolContent, isTrue);
      expect(msg.matchesFilter(HermesSessionFilter.chatOnly), isFalse);
      expect(msg.matchesFilter(HermesSessionFilter.toolsOnly), isTrue);
      expect(msg.toolCalls.single.summary, 'path: lib/main.dart');
    });

    test('extracts reasoning from <think> tags and structured content blocks', () {
      final thinkMsg = HermesSessionMessageViewData.parse({
        'role': 'assistant',
        'content': '<think>Step 1\nStep 2</think>\nFinal answer.',
      });
      expect(thinkMsg.reasoning, 'Step 1\nStep 2');
      expect(thinkMsg.textContent, 'Final answer.');
      expect(thinkMsg.matchesQuery('step 2'), isTrue);

      final blockMsg = HermesSessionMessageViewData.parse({
        'role': 'assistant',
        'content': [
          {'type': 'thinking', 'thinking': 'Checking state'},
          {'type': 'text', 'text': 'All good.'},
        ],
      });
      expect(blockMsg.reasoning, 'Checking state');
      expect(blockMsg.textContent, 'All good.');
    });

    test('parses tool role messages with tool name and calendar day comparison', () {
      final toolMsg = HermesSessionMessageViewData.parse({
        'role': 'tool',
        'name': 'grep_search',
        'content': 'line 1\nline 2\nline 3',
        'created_at': '2026-12-06T12:00:00Z',
      });
      expect(toolMsg.isTool, isTrue);
      expect(toolMsg.toolName, 'grep_search');
      expect(toolMsg.hasDialogueContent, isFalse);
      expect(toolMsg.hasToolContent, isTrue);
      expect(HermesSessionMessageViewData.countLines(toolMsg.textContent), 3);
      expect(
        HermesSessionMessageViewData.isSameCalendarDay(
          DateTime(2026, 12, 6, 1, 0),
          DateTime(2026, 12, 6, 23, 59),
        ),
        isTrue,
      );
      expect(
        HermesSessionMessageViewData.isSameCalendarDay(
          DateTime(2026, 12, 6),
          DateTime(2026, 12, 7),
        ),
        isFalse,
      );
    });
  });
}
