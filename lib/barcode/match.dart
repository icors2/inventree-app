/*
 * Shared rules for interpreting InvenTree barcode scan API responses.
 *
 * Server plugins (e.g. ShopFloorBarcodePlugin) may return `success` as a
 * human-readable string rather than boolean true.
 */

/// Non-empty `order_ref` from a scan response, if present.
String? barcodeOrderRefFromResponse(Map<String, dynamic> data) {
  if (!data.containsKey("order_ref")) {
    return null;
  }

  final String value = (data["order_ref"] ?? "").toString().trim();

  if (value.isEmpty) {
    return null;
  }

  return value;
}

/// True when the server response should be handled as a successful barcode match.
bool isBarcodeMatchResponse(Map<String, dynamic> data) {
  if (data.containsKey("error")) {
    return false;
  }

  if (barcodeOrderRefFromResponse(data) != null) {
    return true;
  }

  if (!data.containsKey("success")) {
    return false;
  }

  final dynamic success = data["success"];

  if (success == false) {
    return false;
  }

  if (success == true) {
    return true;
  }

  if (success is String) {
    return success.trim().isNotEmpty;
  }

  // Other non-false success values (legacy / plugin-specific)
  return success != null;
}
