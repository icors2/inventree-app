import "package:flutter_test/flutter_test.dart";

import "package:inventree/api.dart";
import "package:inventree/barcode/barcode.dart";
import "package:inventree/barcode/match.dart";
import "package:inventree/helpers.dart";

import "setup.dart";

void main() {
  setupTestEnv();

  setUp(() {
    clearDebugMessage();
  });

  group("isBarcodeMatchResponse", () {
    test("ShopFloorBarcodePlugin order_ref shape with string success", () {
      final Map<String, dynamic> data = {
        "order_ref": "FAB0018526-003-0102",
        "match_type": "order_ref",
        "success": "Recognized order reference barcode",
        "plugin": "ShopFloorBarcodePlugin",
        "barcode_data": "FAB0018526-003-0102",
        "barcode_hash": "abc123",
      };

      expect(barcodeOrderRefFromResponse(data), "FAB0018526-003-0102");
      expect(isBarcodeMatchResponse(data), isTrue);
    });

    test("order_ref alone is a match without success key", () {
      final data = {"order_ref": "FIT0027362-002-01"};

      expect(isBarcodeMatchResponse(data), isTrue);
    });

    test("boolean success still matches", () {
      expect(
        isBarcodeMatchResponse({
          "success": true,
          "part": {"pk": 1},
        }),
        isTrue,
      );
    });

    test("error blocks match even with order_ref", () {
      expect(
        isBarcodeMatchResponse({
          "error": "Denied",
          "order_ref": "FAB0018526-003-0102",
        }),
        isFalse,
      );
    });
  });

  group("BarcodeScanHandler order_ref", () {
    test("isScanSuccessful for plugin string-success response", () {
      final handler = BarcodeScanHandler();
      final data = {
        "order_ref": "FAB0018526-003-0102",
        "success": "Recognized order reference barcode",
      };

      expect(
        handler.isScanSuccessful(
          APIResponse(statusCode: 200, data: data),
          data,
        ),
        isTrue,
      );
    });

    test(
      "onBarcodeMatched shows friendly message for string success",
      () async {
        final handler = BarcodeScanHandler();

        await handler.onBarcodeMatched({
          "order_ref": "FAB0018526-003-0102",
          "match_type": "order_ref",
          "success": "Recognized order reference barcode",
          "plugin": "ShopFloorBarcodePlugin",
        });

        expect(
          debugContains(
            "showSnackIcon: 'Order reference recognized: FAB0018526-003-0102'",
          ),
          isTrue,
        );
      },
    );
  });
}
