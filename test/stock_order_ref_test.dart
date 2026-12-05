import "package:test/test.dart";

import "package:inventree/inventree/stock_order_ref.dart";

void main() {
  group("stock order reference helpers", () {
    test("mergeStockNotesWithOrderRef appends MO/SO line", () {
      expect(
        mergeStockNotesWithOrderRef(
          orderRef: "FAB0018526-003-0102",
          existingNotes: "Cycle count",
        ),
        "Cycle count\nMO/SO: FAB0018526-003-0102",
      );
    });

    test("mergeStockNotesWithOrderRef empty ref leaves notes unchanged", () {
      expect(
        mergeStockNotesWithOrderRef(
          orderRef: "  ",
          existingNotes: "Only notes",
        ),
        "Only notes",
      );
    });

    test("stockItemPksFromFormResponse uses fallback when needed", () {
      expect(stockItemPksFromFormResponse({}, fallbackPk: 42), [42]);
    });

    test("stockItemPksFromFormResponse collects results list", () {
      final pks = stockItemPksFromFormResponse({
        "results": [
          {"pk": 7},
          {"pk": 8},
        ],
      });

      expect(pks, unorderedEquals([7, 8]));
    });
  });
}
