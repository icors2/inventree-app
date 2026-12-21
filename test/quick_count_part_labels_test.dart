import "package:test/test.dart";

import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";

void main() {
  group("quickCountPartFieldsFromJson", () {
    test("reads IPN and name from nested part.instance", () {
      final QuickCountPartJsonFields fields = quickCountPartFieldsFromJson({
        "pk": 12345,
        "api_url": "http://example.test/api/part/12345/",
        "instance": {
          "IPN": "EXAMPLE-1001",
          "name": "EXAMPLE-1001",
          "full_name": "EXAMPLE-1001 — Synthetic widget",
          "description": "Placeholder description",
        },
      });

      expect(fields.pk, 12345);
      expect(fields.ipn, "EXAMPLE-1001");
      expect(fields.name, "EXAMPLE-1001 — Synthetic widget");
    });

    test("top-level fields win over instance", () {
      final QuickCountPartJsonFields fields = quickCountPartFieldsFromJson({
        "pk": 1,
        "IPN": "TOP-LEVEL",
        "instance": {"IPN": "NESTED"},
      });

      expect(fields.ipn, "TOP-LEVEL");
    });
  });

  group("quickCountManualPartLookupFromBarcode", () {
    test("uses instance IPN when top-level part fields are absent", () {
      final QuickCountManualPartLookup? lookup =
          quickCountManualPartLookupFromBarcode({
            "part": {
              "pk": 12345,
              "api_url": "http://example.test/api/part/12345/",
              "instance": {
                "IPN": "EXAMPLE-1001",
                "name": "EXAMPLE-1001",
                "full_name": "EXAMPLE-1001",
              },
            },
            "success": true,
          });

      expect(lookup?.partPk, 12345);
      expect(lookup?.partLabel, "EXAMPLE-1001");
    });

    test("pk-only part leaves empty label for later display resolve", () {
      final QuickCountManualPartLookup? lookup =
          quickCountManualPartLookupFromBarcode({
            "part": {"pk": 99},
            "success": true,
          });

      expect(lookup?.partPk, 99);
      expect(lookup?.partLabel, "");
    });
  });

  group("quickCountPartDisplayLabelNeedsResolve", () {
    test("treats hash-pk labels as unresolved", () {
      expect(quickCountPartDisplayLabelNeedsResolve(""), isTrue);
      expect(quickCountPartDisplayLabelNeedsResolve("#12345"), isTrue);
      expect(quickCountPartDisplayLabelNeedsResolve("#99"), isTrue);
      expect(quickCountPartDisplayLabelNeedsResolve("EXAMPLE-1001"), isFalse);
      expect(quickCountPartDisplayLabelNeedsResolve("#not-pk"), isFalse);
    });
  });

  group("quickCountPlacardQrResolvedPartLabel", () {
    test("preserves scanned PN instead of pk fallback", () {
      expect(
        quickCountPlacardQrResolvedPartLabel(
          lookupPartLabel: "#12345",
          scannedPartIpn: "EXAMPLE-1001-A",
        ),
        "EXAMPLE-1001-A",
      );
    });

    test("keeps server IPN when present", () {
      expect(
        quickCountPlacardQrResolvedPartLabel(
          lookupPartLabel: "EXAMPLE-2002",
          scannedPartIpn: "EXAMPLE-1001-A",
        ),
        "EXAMPLE-2002",
      );
    });
  });
}
