/*
 * Shop-floor Quick Count helpers: placard barcode rules and stock matching.
 */

import "package:meta/meta.dart";

import "package:inventree/api.dart";
import "package:inventree/barcode/match.dart";
import "package:inventree/inventree/model.dart";
import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";

/// Primary scan control on the Quick Count Count tab.
enum QuickCountPrimaryScanMode { camera, barcode }

/// MO/SO placard barcodes (matches web `DEFAULT_ORDER_REF_REGEX`).
final RegExp quickCountOrderRefPattern = RegExp(
  r"^[A-Z]{2,8}\d{6,7}-\d{3}(?:-\d{2,4})?$",
);

/// Trim, uppercase, and strip Code 39 start/stop asterisks when present.
String normalizeQuickCountBarcode(String raw) {
  String value = raw.trim();

  if (value.length >= 2 && value.startsWith("*") && value.endsWith("*")) {
    value = value.substring(1, value.length - 1).trim();
  }

  return value.toUpperCase();
}

bool isQuickCountOrderRefBarcode(String value) {
  return quickCountOrderRefPattern.hasMatch(normalizeQuickCountBarcode(value));
}

/// Prefer the longest / most specific order barcode when several are visible.
String? pickQuickCountOrderRef(Iterable<String> barcodes) {
  final List<String> matches = barcodes
      .map(normalizeQuickCountBarcode)
      .where((b) => b.isNotEmpty)
      .where(isQuickCountOrderRefBarcode)
      .toList();

  if (matches.isEmpty) {
    return null;
  }

  matches.sort((a, b) => b.length.compareTo(a.length));

  return matches.first;
}

/// Prefer the longer (more specific) MO/SO when merging scans or typed values.
String preferQuickCountOrderRef(String current, String next) {
  final String normalized = normalizeQuickCountBarcode(next);

  if (current.trim().isEmpty) {
    return normalized;
  }

  final String existing = normalizeQuickCountBarcode(current);

  return normalized.length > existing.length ? normalized : existing;
}

String? unmatchedPartIpnFromBarcodeResponse(Map<String, dynamic> data) {
  final dynamic raw = data["unmatched_part_ipn"];

  if (raw == null) {
    return null;
  }

  final String ipn = raw.toString().trim();

  return ipn.isEmpty ? null : ipn;
}

int? partPkFromBarcodeResponse(Map<String, dynamic> data) {
  if (!data.containsKey(InvenTreePart.MODEL_TYPE)) {
    return null;
  }

  final int pk = (data[InvenTreePart.MODEL_TYPE]?["pk"] ?? -1) as int;

  if (pk > 0) {
    return pk;
  }

  return null;
}

double? quickCountQtyFromBarcodeResponse(Map<String, dynamic> data) {
  final dynamic rawQty = data["qty"];

  if (rawQty is num) {
    final double qty = rawQty.toDouble();

    return qty > 0 ? qty : null;
  }

  return null;
}

/// Guards for MO lookup autofill on an already partially filled form.
bool quickCountShouldApplyMoAutofillPart({required int? currentPartPk}) {
  return currentPartPk == null;
}

bool quickCountShouldApplyMoAutofillQuantity({
  required bool userEditedQty,
  required String quantityText,
}) {
  if (userEditedQty) {
    return false;
  }

  final String trimmed = quantityText.trim();

  return trimmed.isEmpty || trimmed == "1";
}

@visibleForTesting
typedef QuickCountPostBarcodeFn =
    Future<Map<String, dynamic>?> Function(String barcode);

@visibleForTesting
QuickCountPostBarcodeFn? quickCountPostBarcodeOverride;

Future<Map<String, dynamic>?> quickCountPostBarcode(String barcode) async {
  final QuickCountPostBarcodeFn? override = quickCountPostBarcodeOverride;

  if (override != null) {
    return override(barcode);
  }

  final APIResponse response = await InvenTreeAPI().post(
    "barcode/",
    body: {"barcode": barcode.trim()},
    expectedStatusCode: null,
  );

  if (!response.isValid() || !response.isMap()) {
    return null;
  }

  final Map<String, dynamic> data = response.asMap();

  if (!isBarcodeMatchResponse(data)) {
    return null;
  }

  return data;
}

/// Resolve a scanned value to an MO/SO string (regex or server plugin).
Future<String?> resolveQuickCountOrderRef(String barcode) async {
  final String normalized = normalizeQuickCountBarcode(barcode);

  if (normalized.isEmpty) {
    return null;
  }

  if (isQuickCountOrderRefBarcode(normalized)) {
    return normalized;
  }

  final Map<String, dynamic>? data = await quickCountPostBarcode(normalized);

  if (data == null) {
    return null;
  }

  return barcodeOrderRefFromResponse(data);
}

class QuickCountScanResult {
  const QuickCountScanResult({
    this.partPk,
    this.unmatchedPartIpn,
    this.orderRef = "",
    this.partName = "",
    this.suggestedQuantity,
    this.highlightSuggestedQuantity = false,
    this.moLookupAutofill = false,
    this.placardExtras = const QuickCountPlacardExtras(),
  });

  final int? partPk;
  final String? unmatchedPartIpn;
  final String orderRef;
  final String partName;

  /// When set, prefill quantity on the form; user must confirm before Apply.
  final double? suggestedQuantity;
  final bool highlightSuggestedQuantity;

  /// Part/qty came from `/api/barcode/` on an MO scan; do not replace user edits.
  final bool moLookupAutofill;
  final QuickCountPlacardExtras placardExtras;
}

/// Resolve part (server) and MO/SO (local regex first) from gathered placard scans.
Future<QuickCountScanResult?> resolveQuickCountFromBarcodes(
  Iterable<String> rawBarcodes,
) async {
  for (final String raw in rawBarcodes) {
    final QuickCountPlacardQrFields? placardQr = parseQuickCountPlacardQr(raw);

    if (placardQr != null) {
      return resolveQuickCountFromPlacardQr(placardQr);
    }
  }

  final Map<String, String> rawByNormalized = {};

  for (final String raw in rawBarcodes) {
    final String normalized = normalizeQuickCountBarcode(raw);

    if (normalized.isEmpty) {
      continue;
    }

    rawByNormalized.putIfAbsent(normalized, () => raw.trim());
  }

  if (rawByNormalized.isEmpty) {
    return null;
  }

  String resolvedOrderRef = pickQuickCountOrderRef(rawByNormalized.keys) ?? "";

  int? partPk;
  String partName = "";
  String? unmatchedPartIpn;
  double? suggestedQuantity;
  bool highlightSuggestedQuantity = false;
  bool moLookupAutofill = false;
  bool partFromNonOrderBarcode = false;

  /// `true` when a part was merged, `false` when unchanged, `null` on conflict.
  bool? mergePartFromBarcode(Map<String, dynamic> data) {
    final String? unmatched = unmatchedPartIpnFromBarcodeResponse(data);

    if (unmatched != null) {
      unmatchedPartIpn = unmatched;

      return false;
    }

    final int? pk = partPkFromBarcodeResponse(data);

    if (pk == null || pk <= 0) {
      return false;
    }

    if (partPk != null && partPk != pk) {
      return null;
    }

    partPk = pk;
    unmatchedPartIpn = null;

    final dynamic part = data[InvenTreePart.MODEL_TYPE];

    if (part is Map) {
      final QuickCountPartJsonFields fields = quickCountPartFieldsFromJson(
        Map<String, dynamic>.from(part),
      );
      partName = quickCountPartPrimaryLabel(
        fields.ipn ?? "",
        fields.name ?? "",
      );
    }

    return true;
  }

  void mergeOrderAndQtyFromBarcode(Map<String, dynamic> data) {
    final String? fromApi = barcodeOrderRefFromResponse(data);

    if (fromApi != null) {
      resolvedOrderRef = preferQuickCountOrderRef(resolvedOrderRef, fromApi);
    }

    if (suggestedQuantity != null) {
      return;
    }

    final double? qty = quickCountQtyFromBarcodeResponse(data);

    if (qty != null) {
      suggestedQuantity = qty;
      highlightSuggestedQuantity = true;
    }
  }

  for (final MapEntry<String, String> entry in rawByNormalized.entries) {
    final bool orderShaped = isQuickCountOrderRefBarcode(entry.key);
    final Map<String, dynamic>? data = await quickCountPostBarcode(entry.value);

    if (data == null) {
      if (orderShaped) {
        resolvedOrderRef = preferQuickCountOrderRef(
          resolvedOrderRef,
          entry.key,
        );
      }

      continue;
    }

    final double? qtyBefore = suggestedQuantity;
    mergeOrderAndQtyFromBarcode(data);

    if (orderShaped) {
      if (partPk == null) {
        final bool? merged = mergePartFromBarcode(data);

        if (merged == null) {
          return null;
        }

        if (merged) {
          moLookupAutofill = true;
        }
      }

      if (suggestedQuantity != null && qtyBefore == null) {
        moLookupAutofill = true;
      }

      continue;
    }

    final bool? merged = mergePartFromBarcode(data);

    if (merged == null) {
      return null;
    }

    if (merged) {
      partFromNonOrderBarcode = true;
    }
  }

  if (partFromNonOrderBarcode) {
    moLookupAutofill = false;
  }

  if (resolvedOrderRef.isEmpty &&
      partPk == null &&
      unmatchedPartIpn == null) {
    return null;
  }

  return QuickCountScanResult(
    partPk: partPk,
    unmatchedPartIpn: unmatchedPartIpn,
    orderRef: resolvedOrderRef,
    partName: partName,
    suggestedQuantity: suggestedQuantity,
    highlightSuggestedQuantity: highlightSuggestedQuantity,
    moLookupAutofill: moLookupAutofill,
  );
}

/// Result of resolving a typed part value (barcode API, Find, or part search).
class QuickCountManualPartLookup {
  QuickCountManualPartLookup({
    this.partPk,
    this.partLabel = "",
    this.unmatchedPartIpn,
  });

  final int? partPk;
  final String partLabel;
  final String? unmatchedPartIpn;
}

QuickCountManualPartLookup? quickCountManualPartLookupFromBarcode(
  Map<String, dynamic> data,
) {
  final String? unmatched = unmatchedPartIpnFromBarcodeResponse(data);

  if (unmatched != null) {
    return QuickCountManualPartLookup(
      unmatchedPartIpn: unmatched,
      partLabel: unmatched,
    );
  }

  final int? pk = partPkFromBarcodeResponse(data);

  if (pk == null) {
    return null;
  }

  String label = "";
  final dynamic part = data[InvenTreePart.MODEL_TYPE];

  if (part is Map) {
    final QuickCountPartJsonFields fields = quickCountPartFieldsFromJson(
      Map<String, dynamic>.from(part),
    );
    label = quickCountPartPrimaryLabel(fields.ipn ?? "", fields.name ?? "");
  }

  return QuickCountManualPartLookup(partPk: pk, partLabel: label);
}

/// Fields still empty after a placard snap (drives orange manual-entry hints).
class QuickCountPlacardMissingFields {
  const QuickCountPlacardMissingFields({
    this.part = false,
    this.location = false,
    this.order = false,
    this.quantity = false,
  });

  final bool part;
  final bool location;
  final bool order;
  final bool quantity;

  bool get any => part || location || order || quantity;
}

QuickCountPlacardMissingFields quickCountPlacardMissingFields({
  required bool hasPart,
  required bool hasLocation,
  required bool hasOrderRef,
  required bool hasOrderTextHint,
  required double? placardQty,
  required bool quantityHighlighted,
}) {
  return QuickCountPlacardMissingFields(
    part: !hasPart,
    location: !hasLocation,
    order: !hasOrderRef && !hasOrderTextHint,
    quantity: (placardQty == null || placardQty <= 0) && !quantityHighlighted,
  );
}

Future<QuickCountManualPartLookup> _quickCountEnrichManualPartLookup(
  QuickCountManualPartLookup lookup,
) async {
  if (lookup.partPk == null ||
      !quickCountPartDisplayLabelNeedsResolve(lookup.partLabel)) {
    return lookup;
  }

  final String fetched = await resolveQuickCountPartDisplayLabel(
    partPk: lookup.partPk,
  );

  if (fetched.isEmpty || quickCountPartDisplayLabelNeedsResolve(fetched)) {
    return lookup;
  }

  return QuickCountManualPartLookup(
    partPk: lookup.partPk,
    partLabel: fetched,
    unmatchedPartIpn: lookup.unmatchedPartIpn,
  );
}

Future<QuickCountManualPartLookup?> resolveQuickCountManualPart(
  String raw,
) async {
  final String query = raw.trim();

  if (query.isEmpty) {
    return null;
  }

  final Map<String, dynamic>? barcodeData = await quickCountPostBarcode(query);

  if (barcodeData != null) {
    final QuickCountManualPartLookup? fromBarcode =
        quickCountManualPartLookupFromBarcode(barcodeData);

    if (fromBarcode != null) {
      return _quickCountEnrichManualPartLookup(fromBarcode);
    }
  }

  final QuickCountFindResponse find = await postQuickCountFind(
    searchType: QuickCountFindSearchType.part,
    query: query,
  );

  if ((find.error == null || find.error!.isEmpty) && find.results.isNotEmpty) {
    final Set<int> partPks = find.results.map((row) => row.partPk).toSet();

    if (partPks.length == 1) {
      final QuickCountFindResultRow row = find.results.first;
      final String label = row.partIpn.trim().isNotEmpty
          ? row.partIpn.trim()
          : row.partName.trim();

      return _quickCountEnrichManualPartLookup(
        QuickCountManualPartLookup(partPk: row.partPk, partLabel: label),
      );
    }
  }

  final List<InvenTreeModel> parts = await InvenTreePart().search(
    query,
    limit: 10,
  );

  InvenTreePart? exactIpn;
  InvenTreePart? only;

  for (final InvenTreeModel entry in parts) {
    if (entry is! InvenTreePart) {
      continue;
    }

    if (entry.IPN.toUpperCase() == query.toUpperCase()) {
      exactIpn = entry;
      break;
    }

    only ??= entry;
  }

  final InvenTreePart? picked = exactIpn ?? (parts.length == 1 ? only : null);

  if (picked != null) {
    return QuickCountManualPartLookup(
      partPk: picked.pk,
      partLabel: picked.fullname,
    );
  }

  return null;
}

bool quickCountOrderRefMatches(InvenTreeStockItem item, String orderRef) {
  final String want = orderRef.trim();
  final String have = item.orderRef.trim();

  if (want.isEmpty) {
    return have.isEmpty;
  }

  return have == want;
}

/// Pick a single stock row to add to or remove from at this location.
InvenTreeStockItem? selectQuickCountStockMatch(
  List<InvenTreeStockItem> items,
  String orderRef, {
  required bool subtract,
  required double quantity,
}) {
  final List<InvenTreeStockItem> usable = items
      .where((item) => !item.isSerialized())
      .where((item) => quickCountOrderRefMatches(item, orderRef))
      .toList();

  if (usable.isEmpty) {
    return null;
  }

  if (usable.length == 1) {
    return usable.first;
  }

  usable.sort((a, b) => b.quantity.compareTo(a.quantity));

  if (subtract) {
    for (final InvenTreeStockItem item in usable) {
      if (item.quantity >= quantity) {
        return item;
      }
    }

    return null;
  }

  return usable.first;
}

Future<List<InvenTreeStockItem>> listQuickCountStockCandidates({
  required int partId,
  required int locationId,
}) async {
  final List<InvenTreeModel> raw = await InvenTreeStockItem().list(
    filters: {"part": "$partId", "location": "$locationId", "in_stock": "true"},
  );

  final List<InvenTreeStockItem> items = [];

  for (final InvenTreeModel entry in raw) {
    if (entry is! InvenTreeStockItem) {
      continue;
    }

    items.add(entry);

    // Ensure metadata (order_ref) is available for matching.
    if (entry.orderRef.isEmpty && entry.pk > 0) {
      final dynamic refreshed = await InvenTreeStockItem().get(entry.pk);

      if (refreshed is InvenTreeStockItem) {
        items[items.length - 1] = refreshed;
      }
    }
  }

  return items;
}

Future<bool> quickCountCreateStock({
  required int partId,
  required int locationId,
  required double quantity,
  required String orderRef,
}) async {
  final String notes = mergeStockNotesWithOrderRef(orderRef: orderRef);

  final APIResponse response = await InvenTreeAPI().post(
    InvenTreeStockItem().URL,
    body: {
      "part": partId,
      "location": locationId,
      "quantity": quantity,
      "notes": notes,
    },
  );

  if (!response.isValid() ||
      (response.statusCode != 200 && response.statusCode != 201)) {
    return false;
  }

  if (!response.isMap()) {
    return true;
  }

  final Map<String, dynamic> body = response.asMap();
  final List<int> pks = stockItemPksFromFormResponse(body);

  for (final int pk in pks) {
    await InvenTreeStockItem.fromJson({
      "pk": pk,
    }).mergeOrderRefMetadata(orderRef);
  }

  return true;
}
