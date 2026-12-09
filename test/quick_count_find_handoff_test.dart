import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "package:inventree/widget/stock/quick_count.dart";
import "package:inventree/widget/stock/quick_count_workbench.dart";

import "setup.dart";

const QuickCountFindHandoff _syntheticFindHandoff = QuickCountFindHandoff(
  partPk: 200,
  partLabel: "SYN-QC-PART-200",
  partDescription: "Synthetic widget-test part",
  locationId: 948,
  locationLabel: "SYN-AISLE/SYN-BIN",
  orderRef: "SYN0001000-001-01",
  systemQuantity: 4,
);

class _WorkbenchHandoffHost extends StatefulWidget {
  const _WorkbenchHandoffHost({super.key});

  @override
  State<_WorkbenchHandoffHost> createState() => _WorkbenchHandoffHostState();
}

class _WorkbenchHandoffHostState extends State<_WorkbenchHandoffHost> {
  QuickCountFindHandoff? handoff;

  void simulateFindRowTap(QuickCountFindHandoff value) {
    setState(() {
      handoff = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return QuickCountWorkbenchPage(
      key: const ValueKey("quick-count-workbench-under-test"),
      findHandoff: handoff,
      onFindHandoffApplied: () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            return;
          }

          setState(() {
            handoff = null;
          });
        });
      },
    );
  }
}

void main() {
  setupTestEnv();

  testWidgets(
    "find handoff applies on the next frame (no setState during build)",
    (WidgetTester tester) async {
      final GlobalKey<_WorkbenchHandoffHostState> hostKey =
          GlobalKey<_WorkbenchHandoffHostState>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: _WorkbenchHandoffHost(key: hostKey)),
        ),
      );
      await tester.pump();

      hostKey.currentState!.simulateFindRowTap(_syntheticFindHandoff);

      expect(tester.takeException(), isNull);
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text("SYN-QC-PART-200"), findsOneWidget);
      expect(find.text("SYN-AISLE/SYN-BIN"), findsOneWidget);
    },
  );

  testWidgets("QuickCountPage builds without throwing", (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: QuickCountPage()));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
