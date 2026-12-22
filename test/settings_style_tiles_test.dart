// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/widgets/appearance_selection_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('appearance tile exposes selection and responds to taps', (
    tester,
  ) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppearanceSelectionTile(
              label: 'Dark',
              selected: selected,
              onTap: () => setState(() => selected = true),
              child: const Icon(Icons.dark_mode),
            ),
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(AppearanceSelectionTile)),
      matchesSemantics(
        label: 'Dark',
        isButton: true,
        hasSelectedState: true,
        isSelected: false,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.byIcon(Icons.dark_mode));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(
      tester.getSemantics(find.byType(AppearanceSelectionTile)),
      matchesSemantics(
        label: 'Dark',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });
}
