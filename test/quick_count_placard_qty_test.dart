import "package:test/test.dart";

import "package:inventree/inventree/quick_count_placard_qty.dart";

void main() {
  group("Quick Count placard QTY parser", () {
    const String placardOcr = """
PLX99ABC-Q01
ORD0099999
QTY:  4   OF:  4   NEXT OP: 800
FAB0099999-001-0101
FAB0099999-001-01
Parent: PLX99ABC-A00
""";

    test("reads first number after QTY, not OF or NEXT OP", () {
      expect(parseQuickCountPlacardQuantity(placardOcr), 4);
    });

    test("tolerates spacing and punctuation on QTY label", () {
      expect(parseQuickCountPlacardQuantity("Q T Y . 12 OF 99"), 12);
      expect(parseQuickCountPlacardQuantity("qty:7 remaining"), 7);
    });

    test("normalizes OCR O and l in quantity token", () {
      expect(parseQuickCountPlacardQuantity("QTY: O4   OF:  4"), 4);
      expect(parseQuickCountPlacardQuantity("QTY: l2"), 12);
    });

    test("returns null when QTY line missing or invalid", () {
      expect(parseQuickCountPlacardQuantity("OF: 4 NEXT OP: 800"), isNull);
      expect(parseQuickCountPlacardQuantity(""), isNull);
      expect(parseQuickCountPlacardQuantity("QTY: 0"), isNull);
    });

    test("normalizeQuickCountPlacardQtyToken", () {
      expect(normalizeQuickCountPlacardQtyToken("O4l"), "041");
    });
  });
}
