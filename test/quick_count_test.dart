import "package:test/test.dart";

import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/stock.dart";

void main() {
  group("Quick Count unmatched part IPN", () {
    test("reads unmatched_part_ipn from barcode JSON", () {
      expect(
        unmatchedPartIpnFromBarcodeResponse({
          "unmatched_part_ipn": "QC-FICTIONAL-42",
          "match_type": "unmatched_part_ipn",
        }),
        "QC-FICTIONAL-42",
      );
      expect(unmatchedPartIpnFromBarcodeResponse({}), isNull);
    });
  });

  group("Quick Count order barcode regex", () {
    test("recognizes full and short order refs", () {
      expect(isQuickCountOrderRefBarcode("FIT0027362-002-0101"), isTrue);
      expect(isQuickCountOrderRefBarcode("FIT0027362-002-01"), isTrue);
      expect(isQuickCountOrderRefBarcode("FAB0018526-003-0102"), isTrue);
      expect(isQuickCountOrderRefBarcode("FIT027362-002-01"), isTrue);
      expect(isQuickCountOrderRefBarcode("ANX70LFT-P01"), isFalse);
    });

    test("preferQuickCountOrderRef keeps longer MO/SO", () {
      expect(
        preferQuickCountOrderRef(
          "SYN0001234-001-01",
          "SYN0001234-001-0101",
        ),
        "SYN0001234-001-0101",
      );
    });

    test("normalizeQuickCountBarcode trims Code 39 start/stop", () {
      expect(
        normalizeQuickCountBarcode("*FAB0018526-003-0102*"),
        "FAB0018526-003-0102",
      );
      expect(
        normalizeQuickCountBarcode("  fit0027362-002-01  "),
        "FIT0027362-002-01",
      );
      expect(isQuickCountOrderRefBarcode("  fit0027362-002-01  "), isTrue);
    });

    test("pickQuickCountOrderRef prefers longest match", () {
      expect(
        pickQuickCountOrderRef([
          "FIT0027362-002-01",
          "FIT0027362-002-0101",
          "ANX70LFT-P01",
        ]),
        "FIT0027362-002-0101",
      );
    });
  });

  group("Quick Count stock matching", () {
    InvenTreeStockItem item({
      required int pk,
      required double qty,
      String orderRef = "",
    }) {
      return InvenTreeStockItem.fromJson({
        "pk": pk,
        "quantity": qty,
        "serial": "",
        "metadata": orderRef.isEmpty ? {} : {"order_ref": orderRef},
      });
    }

    test("matches empty MO/SO only to items without metadata", () {
      final a = item(pk: 1, qty: 5);
      final b = item(pk: 2, qty: 3, orderRef: "FAB0018526-003-01");

      expect(
        selectQuickCountStockMatch(
          [a, b],
          "",
          subtract: false,
          quantity: 1,
        )?.pk,
        1,
      );
    });

    test("subtract picks a row with enough quantity", () {
      final low = item(pk: 1, qty: 2, orderRef: "FIT0027362-002-01");
      final high = item(pk: 2, qty: 10, orderRef: "FIT0027362-002-01");

      expect(
        selectQuickCountStockMatch(
          [low, high],
          "FIT0027362-002-01",
          subtract: true,
          quantity: 5,
        )?.pk,
        2,
      );
    });
  });
}
