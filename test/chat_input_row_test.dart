// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/chat_input_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final canRecord in [false, true]) {
    for (final editing in [false, true]) {
      for (final hasText in [false, true]) {
        testWidgets(
          'Grok accent: record=$canRecord edit=$editing text=$hasText',
          (tester) async {
            var sends = 0;
            var recordings = 0;
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: GrokComposerAccentButton(
                    platformCanRecord: canRecord,
                    isEditing: editing,
                    hasText: hasText,
                    onSend: () => sends++,
                    onRecord: () => recordings++,
                    sendTooltip: 'Send',
                    voiceTooltip: 'Record',
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            );
            final recordingMode = canRecord && !editing && !hasText;
            final button = find.byType(IconButton);
            expect(
              tester.widget<IconButton>(button).tooltip,
              recordingMode ? 'Record' : 'Send',
            );
            expect(
              find.byIcon(Icons.arrow_upward_rounded),
              recordingMode ? findsNothing : findsOneWidget,
            );
            await tester.tap(button);
            expect(sends, recordingMode ? 0 : 1);
            expect(recordings, recordingMode ? 1 : 0);
            await tester.longPress(button);
            expect(sends, recordingMode ? 0 : 1);
            expect(recordings, recordingMode ? 2 : 0);
          },
        );
      }
    }
  }
}
