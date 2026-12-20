import "package:test/test.dart";

import "package:inventree/api.dart";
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

    test("reads lowercase ipn and full_name from part JSON", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "part": {
          "pk": 99,
          "ipn": "EXAMPLE-1001-A",
          "full_name": "Example synthetic widget",
        },
      });

      expect(result.partPk, 99);
      expect(result.partIpn, "EXAMPLE-1001-A");
      expect(result.partName, "Example synthetic widget");
    });

    test("part with pk only omits ipn and name", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "part": {"pk": 12345},
      });

      expect(result.partPk, 12345);
      expect(result.partIpn, isNull);
      expect(result.partName, isNull);
    });
  });

  group("quickCountPluginErrorMessage", () {
    test("maps insufficient stock type", () {
      expect(
        quickCountPluginErrorMessage(QuickCountInsufficientStockError(5, 2)),
        "insufficient_stock",
      );
    });

    test("parses find and move location JSON", () {
      final QuickCountFindResponse find = QuickCountFindResponse.fromJson({
        "search_type": "part",
        "query": "SYN-PART-1",
        "results": [
          {
            "location_pk": 10,
            "location_name": "SYN-SHELF-A",
            "location_path": "SYN-BIN/SYN-SHELF-A",
            "part_pk": 20,
            "part_ipn": "SYN-PART-1",
            "part_name": "Widget",
            "part_description": "Synthetic test part",
            "part_pending": false,
            "order_ref": "SYN0001000-001-01",
            "quantity": 3,
            "mock": false,
          },
        ],
        "truncated": false,
      });

      expect(find.results, hasLength(1));
      expect(find.results.first.partDescription, "Synthetic test part");

      final QuickCountMoveLocationPreview preview =
          QuickCountMoveLocationPreview.fromJson({
            "source": {"pk": 1, "name": "SYN-SRC", "path": "SYN/SYN-SRC"},
            "destination": {"pk": 2, "name": "SYN-DST", "path": "SYN/SYN-DST"},
            "part_summary": [
              {
                "part_pk": 9,
                "part_ipn": "SYN-PART-9",
                "part_name": "Nine",
                "quantity": 5,
                "order_ref": null,
              },
            ],
            "stock_row_count": 1,
            "distinct_part_count": 1,
            "child_locations_with_stock": [],
          });

      expect(preview.partSummary.first.partIpn, "SYN-PART-9");
    });

    test("parses order_ref_text_hint on placard read", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "order_ref_text_hint": "ORD HEADER SYN-MO-1",
      });

      expect(result.orderRefTextHint, "ORD HEADER SYN-MO-1");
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

  group("quickCountFindFromApiResponse", () {
    test("maps HTTP 404 to plugin_not_found", () {
      final QuickCountFindResponse find = quickCountFindFromApiResponse(
        APIResponse(
          statusCode: 404,
          data: const <String, dynamic>{"detail": "Not found."},
        ),
        searchType: QuickCountFindSearchType.part,
        query: "SYN-PART-1",
      );

      expect(find.error, "plugin_not_found");
      expect(find.query, "SYN-PART-1");
    });

    test("maps non-JSON response to invalid_response", () {
      final QuickCountFindResponse find = quickCountFindFromApiResponse(
        APIResponse(statusCode: 200, data: "not-a-map"),
        searchType: QuickCountFindSearchType.order,
        query: "SYN0001000-001-01",
      );

      expect(find.error, "invalid_response");
    });

    test("maps successful empty results to no_matches", () {
      final QuickCountFindResponse find = quickCountFindFromApiResponse(
        APIResponse(
          statusCode: 200,
          data: const <String, dynamic>{
            "search_type": "part",
            "query": "SYN-MISSING",
            "results": <dynamic>[],
            "truncated": false,
          },
        ),
        searchType: QuickCountFindSearchType.part,
        query: "SYN-MISSING",
      );

      expect(find.error, "no_matches");
      expect(find.results, isEmpty);
    });
  });
}
