import "package:test/test.dart";

import "package:inventree/inventree/quick_count_placard_qr.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";

void main() {
  group("parseQuickCountPlacardQr", () {
    const String fullPayload =
        "PN:EXAMPLE-1001-A|MO:MO-000123-001|QTY:250|OF:3|OP:OP20|DUE:2026-12-31";
    const String versionedPayload =
        "V:1|PN:EXAMPLE-1001-A|MO:MO-000123-001|QTY:250|OF:3|OP:OP20|DUE:2026-12-31";

    test("parses full placard QR", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        fullPayload,
      );

      expect(fields, isNotNull);
      expect(fields!.partIpn, "EXAMPLE-1001-A");
      expect(fields.orderMo, "MO-000123-001");
      expect(fields.quantity, 250);
      expect(fields.countOf, "3");
      expect(fields.operation, "OP20");
      expect(fields.dueDate, "2026-12-31");
      expect(fields.formatVersion, isNull);
    });

    test("parses optional V:1 prefix", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        versionedPayload,
      );

      expect(fields?.formatVersion, 1);
      expect(fields?.partIpn, "EXAMPLE-1001-A");
    });

    test("ignores unknown fields", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        "PN:EXAMPLE-1001-A|MO:MO-000123-001|QTY:10|FUTURE:soon",
      );

      expect(fields?.quantity, 10);
    });

    test("allows missing optional OF OP DUE", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        "PN:EXAMPLE-1001-A|MO:MO-000123-001|QTY:12",
      );

      expect(fields?.countOf, isNull);
      expect(fields?.operation, isNull);
      expect(fields?.dueDate, isNull);
    });

    test("allows partial payload with PN and MO only", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        "PN:EXAMPLE-1001-A|MO:MO-000123-001",
      );

      expect(fields?.partIpn, "EXAMPLE-1001-A");
      expect(fields?.orderMo, "MO-000123-001");
      expect(fields?.quantity, isNull);
    });

    test("trims whitespace around segments", () {
      final QuickCountPlacardQrFields? fields = parseQuickCountPlacardQr(
        " PN:EXAMPLE-1001-A | MO: MO-000123-001 | QTY: 5 ",
      );

      expect(fields?.partIpn, "EXAMPLE-1001-A");
      expect(fields?.orderMo, "MO-000123-001");
      expect(fields?.quantity, 5);
    });

    test("rejects non-placard strings", () {
      expect(parseQuickCountPlacardQr("EXAMPLE-1001-A"), isNull);
      expect(parseQuickCountPlacardQr("https://example.com/page"), isNull);
      expect(parseQuickCountPlacardQr(""), isNull);
    });

    test("rejects malformed placard QR", () {
      expect(parseQuickCountPlacardQr("PN:|MO:MO-000123-001"), isNull);
      expect(parseQuickCountPlacardQr("PN:EXAMPLE|badsegment"), isNull);
      expect(parseQuickCountPlacardQr("PN:EXAMPLE|QTY:abc"), isNull);
      expect(parseQuickCountPlacardQr("PN:EXAMPLE|QTY:0"), isNull);
      expect(parseQuickCountPlacardQr("PN:EXAMPLE|DUE:not-a-date"), isNull);
      expect(
        parseQuickCountPlacardQr("V:beta|PN:EXAMPLE-1001-A|QTY:1"),
        isNull,
      );
    });
  });

  group("quickCountPlacardQrScanDraft", () {
    test("maps PN MO QTY to form fields", () {
      final QuickCountPlacardQrScanDraft draft = quickCountPlacardQrScanDraft(
        const QuickCountPlacardQrFields(
          partIpn: "EXAMPLE-1001-A",
          orderMo: "mo-000123-001",
          quantity: 250,
          countOf: "3",
          operation: "OP20",
          dueDate: "2026-12-31",
        ),
      );

      expect(draft.partIpn, "EXAMPLE-1001-A");
      expect(draft.orderRef, "MO-000123-001");
      expect(draft.quantity, 250);
      expect(draft.countOf, "3");
      expect(draft.operation, "OP20");
      expect(draft.dueDate, "2026-12-31");
    });
  });

  group("formatQuickCountPlacardExtrasLine", () {
    test("joins OF OP Due when present", () {
      expect(
        formatQuickCountPlacardExtrasLine(
          const QuickCountPlacardExtras(
            countOf: "3",
            operation: "OP20",
            dueDate: "2026-12-31",
          ),
        ),
        "OF 3 · OP OP20 · Due 2026-12-31",
      );
    });
  });

  group("ReadPlacardResult placard QR metadata", () {
    test("parses op due of from read-placard JSON", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "part": {"pk": 1, "name": "Widget", "IPN": "EXAMPLE-1001-A"},
        "order_ref": "MO-000123-001",
        "qty": 250,
        "order_ref_source": "qr",
        "of": "3",
        "op": "OP20",
        "due": "2026-12-31",
      });

      expect(result.orderRefSource, "qr");
      expect(result.placardExtras.countOf, "3");
      expect(result.placardExtras.operation, "OP20");
      expect(result.placardExtras.dueDate, "2026-12-31");
    });

    test("parses nested qr object", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "qty": 9,
        "qr": {"of": "2", "op": "OP10", "due": "2026-06-01"},
      });

      expect(result.placardExtras.operation, "OP10");
    });

    test("extracts extras from raw_text placard QR", () {
      final ReadPlacardResult result = ReadPlacardResult.fromJson({
        "raw_text":
            "PN:EXAMPLE-1001-A|MO:MO-000123-001|QTY:7|OF:1|OP:OP20|DUE:2026-12-31",
      });

      expect(result.placardExtras.countOf, "1");
      expect(result.placardExtras.operation, "OP20");
    });
  });
}
