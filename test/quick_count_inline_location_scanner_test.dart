import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:inventree/widget/stock/quick_count_inline_barcode_scanner.dart";

import "setup.dart";

void main() {
  setupTestEnv();

  setUp(() {
    quickCountInlineBarcodeScannerSkipHardwareInit = true;
  });

  testWidgets("location purpose shows location full-screen label", (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuickCountInlineBarcodeScannerPanel(
            active: true,
            busy: false,
            purpose: QuickCountInlineBarcodeScannerPurpose.location,
            onLocationBarcode: (_) async {},
            onOpenFullScreen: () {},
          ),
        ),
      ),
    );

    await tester.pump();

    expect(find.text("Scan stock location"), findsWidgets);
  });
}
