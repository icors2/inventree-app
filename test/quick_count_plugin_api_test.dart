import "package:test/test.dart";

import "package:inventree/inventree/quick_count_plugin_api.dart";

void main() {
  group("ReadPlacardResult.fromJson", () {
    test("parses unmatched_part_ipn without part", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "unmatched_part_ipn": "SNAP-IPN-PENDING-77",
        "stocklocation": {"pk": 7, "name": "Shelf A"},
      });

      expect(result.partPk, isNull);
      expect(result.unmatchedPartIpn, "SNAP-IPN-PENDING-77");
      expect(result.locationPk, 7);
    });

    test("parses fictional placard fields", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "part": {"pk": 42, "name": "Widget", "IPN": "QC-UNIT-99"},
        "stocklocation": {"pk": 7, "name": "Shelf A"},
        "order_ref": "FAB0099999-001-0101",
        "qty": 4,
      });

      expect(result.partPk, 42);
      expect(result.partIpn, "QC-UNIT-99");
      expect(result.locationPk, 7);
      expect(result.orderRef, "FAB0099999-001-0101");
      expect(result.qty, 4);
    });
  });

  group("quickCountPluginErrorMessage", () {
    test("maps insufficient stock type", () {
      expect(
        quickCountPluginErrorMessage(QuickCountInsufficientStockError(5, 2)),
        "insufficient_stock",
      );
    });

    test("maps pending add-only and invalid ipn", () {
      expect(
        quickCountPluginErrorMessage(Exception("pending_part_add_only")),
        "pending_part_add_only",
      );
      expect(
        quickCountPluginErrorMessage(Exception("ipn_too_long")),
        "invalid_ipn",
      );
    });
  });
}
