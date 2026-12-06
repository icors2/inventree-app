/*
 * Shop-floor Quick Count helpers: placard barcode rules and stock matching.
 */

import "package:inventree/api.dart";
import "package:inventree/barcode/match.dart";
import "package:inventree/inventree/model.dart";
import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";

/// MO/SO placard barcodes, e.g. `FIT0027362-002-0101` or `FAB0018526-003-01`.
final RegExp quickCountOrderRefPattern = RegExp(
  r"^[A-Z]{2,8}\d{7}-\d{3}-\d{2,4}$",
);

bool isQuickCountOrderRefBarcode(String value) {
  return quickCountOrderRefPattern.hasMatch(value.trim());
}

/// Prefer the longest / most specific order barcode when several are visible.
String? pickQuickCountOrderRef(Iterable<String> barcodes) {
  final List<String> matches = barcodes
      .map((b) => b.trim())
      .where(isQuickCountOrderRefBarcode)
      .toList();

  if (matches.isEmpty) {
    return null;
  }

  matches.sort((a, b) => b.length.compareTo(a.length));

  return matches.first;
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

Future<Map<String, dynamic>?> quickCountPostBarcode(String barcode) async {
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
  final String trimmed = barcode.trim();

  if (trimmed.isEmpty) {
    return null;
  }

  if (isQuickCountOrderRefBarcode(trimmed)) {
    return trimmed;
  }

  final Map<String, dynamic>? data = await quickCountPostBarcode(trimmed);

  if (data == null) {
    return null;
  }

  return barcodeOrderRefFromResponse(data);
}

class QuickCountScanResult {
  const QuickCountScanResult({
    required this.partPk,
    this.orderRef = "",
    this.partName = "",
  });

  final int partPk;
  final String orderRef;
  final String partName;
}

/// Interpret several barcodes from one camera frame (placard scan).
Future<QuickCountScanResult?> resolveQuickCountPlacard(
  List<String> barcodes,
) async {
  final Set<String> unique = barcodes.map((b) => b.trim()).where((b) => b.isNotEmpty).toSet();

  if (unique.length < 2) {
    return null;
  }

  final String? orderRef = pickQuickCountOrderRef(unique);
  final Iterable<String> remainder = unique.where(
    (code) => !isQuickCountOrderRefBarcode(code),
  );

  int? partPk;
  String partName = "";

  for (final String code in remainder) {
    final Map<String, dynamic>? data = await quickCountPostBarcode(code);

    if (data == null) {
      continue;
    }

    final int? pk = partPkFromBarcodeResponse(data);

    if (pk == null || pk <= 0) {
      continue;
    }

    if (partPk != null && partPk != pk) {
      return null;
    }

    partPk = pk;

    final dynamic part = data[InvenTreePart.MODEL_TYPE];
    if (part is Map && part["name"] != null) {
      partName = part["name"].toString();
    }
  }

  if (partPk == null) {
    return null;
  }

  return QuickCountScanResult(
    partPk: partPk,
    orderRef: orderRef ?? "",
    partName: partName,
  );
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
    filters: {
      "part": "$partId",
      "location": "$locationId",
      "in_stock": "true",
    },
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