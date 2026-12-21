import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:inventree/widget/stock/quick_count_inline_barcode_scanner.dart";
import "package:inventree/widget/stock/quick_count_move_location_panel.dart";
import "package:inventree/widget/stock/quick_count_snap_panel.dart";

import "setup.dart";

void main() {
  setupTestEnv();

  setUp(() {
    quickCountInlineBarcodeScannerSkipHardwareInit = true;
  });

  testWidgets("Move Location uses inline barcode scanner, not placard snap", (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: QuickCountMoveLocationPanel(moveTabActive: true),
        ),
      ),
    );

    expect(find.byType(QuickCountInlineBarcodeScannerPanel), findsOneWidget);
    expect(find.byType(QuickCountSnapPanel), findsNothing);

    final QuickCountInlineBarcodeScannerPanel panel = tester.widget(
      find.byType(QuickCountInlineBarcodeScannerPanel),
    );
    expect(panel.purpose, QuickCountInlineBarcodeScannerPurpose.location);
    expect(panel.active, isTrue);
  });

  testWidgets("Move Location inline scanner inactive when tab not selected", (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: QuickCountMoveLocationPanel(moveTabActive: false),
        ),
      ),
    );

    final QuickCountInlineBarcodeScannerPanel panel = tester.widget(
      find.byType(QuickCountInlineBarcodeScannerPanel),
    );
    expect(panel.active, isFalse);
  });

}