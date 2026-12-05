/*
 * Helpers for optional MO/SO order reference tracking on stock operations.
 */

/// API form field name for the client-only MO/SO input (not sent to stock endpoints).
const String stockOrderRefFormField = "_mo_so_number";

/// Key stored in StockItem.metadata on the server.
const String stockOrderRefMetadataKey = "order_ref";

/// Prefix appended to stock-tracking notes when an order reference is supplied.
String stockOrderRefNotesLine(String orderRef) => "MO/SO: $orderRef";

/// Extract stock item PK values to attach metadata after an API operation.
List<int> stockItemPksFromFormResponse(
  Map<String, dynamic> response, {
  int fallbackPk = 0,
}) {
  final Set<int> pks = {};

  void addPk(dynamic value) {
    final int pk = int.tryParse(value?.toString() ?? "") ?? -1;
    if (pk > 0) {
      pks.add(pk);
    }
  }

  addPk(response["pk"]);

  final dynamic results = response["results"];
  if (results is List) {
    for (final dynamic entry in results) {
      if (entry is Map) {
        addPk(entry["pk"]);
      }
    }
  }

  if (pks.isEmpty && fallbackPk > 0) {
    pks.add(fallbackPk);
  }

  return pks.toList();
}

/// Merge an optional user notes value with the MO/SO tracking line.
String mergeStockNotesWithOrderRef({
  required String orderRef,
  String? existingNotes,
}) {
  final String trimmed = orderRef.trim();
  if (trimmed.isEmpty) {
    return existingNotes ?? "";
  }

  final String line = stockOrderRefNotesLine(trimmed);
  final String notes = (existingNotes ?? "").trim();

  if (notes.isEmpty) {
    return line;
  }

  return "$notes\n$line";
}
