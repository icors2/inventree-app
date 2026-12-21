/*
 * Structured placard QR payloads for Quick Count (pipe-delimited KEY:value).
 */

import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_labels.dart";

/// Parsed fields from a shop-floor placard QR code (plain ASCII, `|` separated).
class QuickCountPlacardQrFields {
  const QuickCountPlacardQrFields({
    required this.partIpn,
    this.formatVersion,
    this.orderMo,
    this.quantity,
    this.countOf,
    this.operation,
    this.dueDate,
  });

  final int? formatVersion;
  final String partIpn;
  final String? orderMo;
  final int? quantity;
  final String? countOf;
  final String? operation;
  final String? dueDate;
}

/// Values mapped from a placard QR before server part resolution.
class QuickCountPlacardQrScanDraft {
  const QuickCountPlacardQrScanDraft({
    required this.partIpn,
    this.orderRef = "",
    this.quantity,
    this.countOf,
    this.operation,
    this.dueDate,
  });

  final String partIpn;
  final String orderRef;
  final double? quantity;
  final String? countOf;
  final String? operation;
  final String? dueDate;
}

final RegExp _placardQrDuePattern = RegExp(r"^\d{4}-\d{2}-\d{2}$");
final RegExp _placardQrQtyPattern = RegExp(r"^\d+$");

/// Returns null when [raw] is not a structured placard QR (fallback to barcodes/OCR).
QuickCountPlacardQrFields? parseQuickCountPlacardQr(String raw) {
  final String trimmed = raw.trim();

  if (!trimmed.contains("|")) {
    return null;
  }

  final Map<String, String> fields = {};

  for (final String segment in trimmed.split("|")) {
    final String piece = segment.trim();

    if (piece.isEmpty) {
      continue;
    }

    final int colon = piece.indexOf(":");

    if (colon <= 0) {
      return null;
    }

    final String key = piece.substring(0, colon).trim().toUpperCase();
    final String value = piece.substring(colon + 1).trim();

    if (key.isEmpty) {
      return null;
    }

    fields[key] = value;
  }

  final String partIpn = fields["PN"]?.trim() ?? "";

  if (partIpn.isEmpty) {
    return null;
  }

  int? formatVersion;

  if (fields.containsKey("V")) {
    final String versionRaw = fields["V"]!.trim();

    if (versionRaw.isEmpty) {
      return null;
    }

    formatVersion = int.tryParse(versionRaw);

    if (formatVersion == null) {
      return null;
    }
  }

  int? quantity;

  if (fields.containsKey("QTY")) {
    final String qtyRaw = fields["QTY"]!.trim();

    if (qtyRaw.isEmpty || !_placardQrQtyPattern.hasMatch(qtyRaw)) {
      return null;
    }

    final int parsed = int.parse(qtyRaw);

    if (parsed <= 0) {
      return null;
    }

    quantity = parsed;
  }

  String? dueDate;

  if (fields.containsKey("DUE")) {
    final String dueRaw = fields["DUE"]!.trim();

    if (dueRaw.isNotEmpty && !_placardQrDuePattern.hasMatch(dueRaw)) {
      return null;
    }

    dueDate = dueRaw.isEmpty ? null : dueRaw;
  }

  String? trimOptional(String? value) {
    if (value == null) {
      return null;
    }

    final String t = value.trim();

    return t.isEmpty ? null : t;
  }

  return QuickCountPlacardQrFields(
    formatVersion: formatVersion,
    partIpn: partIpn,
    orderMo: trimOptional(fields["MO"]),
    quantity: quantity,
    countOf: trimOptional(fields["OF"]),
    operation: trimOptional(fields["OP"]),
    dueDate: dueDate,
  );
}

QuickCountPlacardQrScanDraft quickCountPlacardQrScanDraft(
  QuickCountPlacardQrFields fields,
) {
  String orderRef = "";

  if (fields.orderMo != null && fields.orderMo!.trim().isNotEmpty) {
    orderRef = normalizeQuickCountBarcode(fields.orderMo!);
  }

  return QuickCountPlacardQrScanDraft(
    partIpn: fields.partIpn.trim(),
    orderRef: orderRef,
    quantity: fields.quantity?.toDouble(),
    countOf: fields.countOf,
    operation: fields.operation,
    dueDate: fields.dueDate,
  );
}

/// Informational placard metadata shown on the Quick Count form.
class QuickCountPlacardExtras {
  const QuickCountPlacardExtras({this.countOf, this.operation, this.dueDate});

  final String? countOf;
  final String? operation;
  final String? dueDate;

  bool get isEmpty =>
      (countOf == null || countOf!.isEmpty) &&
      (operation == null || operation!.isEmpty) &&
      (dueDate == null || dueDate!.isEmpty);

  QuickCountPlacardExtras merge(QuickCountPlacardExtras? other) {
    if (other == null || other.isEmpty) {
      return this;
    }

    return QuickCountPlacardExtras(
      countOf: countOf ?? other.countOf,
      operation: operation ?? other.operation,
      dueDate: dueDate ?? other.dueDate,
    );
  }
}

String? formatQuickCountPlacardExtrasLine(QuickCountPlacardExtras extras) {
  if (extras.isEmpty) {
    return null;
  }

  final List<String> parts = [];

  if (extras.countOf != null && extras.countOf!.isNotEmpty) {
    parts.add("OF ${extras.countOf}");
  }

  if (extras.operation != null && extras.operation!.isNotEmpty) {
    parts.add("OP ${extras.operation}");
  }

  if (extras.dueDate != null && extras.dueDate!.isNotEmpty) {
    parts.add("Due ${extras.dueDate}");
  }

  if (parts.isEmpty) {
    return null;
  }

  return parts.join(" · ");
}

QuickCountPlacardExtras quickCountPlacardExtrasFromReadPlacardJson(
  Map<String, dynamic> json,
) {
  String? readString(Map<String, dynamic> map, String key) {
    final dynamic raw = map[key];

    if (raw == null) {
      return null;
    }

    final String text = raw.toString().trim();

    return text.isEmpty ? null : text;
  }

  Map<String, dynamic>? nested;

  if (json["qr"] is Map) {
    nested = json["qr"] as Map<String, dynamic>;
  }

  final Map<String, dynamic> source = nested ?? json;

  return QuickCountPlacardExtras(
    countOf: readString(source, "of") ?? readString(json, "of"),
    operation: readString(source, "op") ?? readString(json, "op"),
    dueDate: readString(source, "due") ?? readString(json, "due"),
  );
}

/// Prefer a scanned PN when the server only returned `#<pk>` or an empty label.
String quickCountPlacardQrResolvedPartLabel({
  required String lookupPartLabel,
  required String scannedPartIpn,
}) {
  String partName = lookupPartLabel.trim();

  if (quickCountPartDisplayLabelNeedsResolve(partName) &&
      scannedPartIpn.trim().isNotEmpty) {
    partName = scannedPartIpn.trim();
  }

  return partName;
}

Future<QuickCountScanResult?> resolveQuickCountFromPlacardQr(
  QuickCountPlacardQrFields fields,
) async {
  final QuickCountPlacardQrScanDraft draft = quickCountPlacardQrScanDraft(
    fields,
  );
  final QuickCountManualPartLookup? lookup = await resolveQuickCountManualPart(
    draft.partIpn,
  );

  if (lookup == null) {
    return QuickCountScanResult(
      unmatchedPartIpn: draft.partIpn,
      orderRef: draft.orderRef,
      suggestedQuantity: draft.quantity,
      highlightSuggestedQuantity: draft.quantity != null,
      placardExtras: QuickCountPlacardExtras(
        countOf: draft.countOf,
        operation: draft.operation,
        dueDate: draft.dueDate,
      ),
    );
  }

  final String partName = quickCountPlacardQrResolvedPartLabel(
    lookupPartLabel: lookup.partLabel,
    scannedPartIpn: draft.partIpn,
  );

  return QuickCountScanResult(
    partPk: lookup.partPk,
    unmatchedPartIpn: lookup.unmatchedPartIpn,
    orderRef: draft.orderRef,
    partName: partName,
    suggestedQuantity: draft.quantity,
    highlightSuggestedQuantity: draft.quantity != null,
    placardExtras: QuickCountPlacardExtras(
      countOf: draft.countOf,
      operation: draft.operation,
      dueDate: draft.dueDate,
    ),
  );
}
