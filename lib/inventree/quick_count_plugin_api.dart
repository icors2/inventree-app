/*
 * Shop-floor Quick Count plugin HTTP API (matches icors2/InvenTree web).
 */

import "dart:convert";
import "dart:io";

import "package:inventree/api.dart";

const String kShopfloorQuickCountPath = "plugin/shopfloorbarcode/quick-count/";
const String kShopfloorReadPlacardPath =
    "plugin/shopfloorbarcode/read-placard/";
const String kShopfloorOcrQtyPath = "plugin/shopfloorbarcode/ocr-qty/";

/// `expect` field for [postReadPlacard].
enum QuickCountReadPlacardExpect { placard, part, location, order, qty }

extension QuickCountReadPlacardExpectWire on QuickCountReadPlacardExpect {
  String get wire => switch (this) {
    QuickCountReadPlacardExpect.placard => "placard",
    QuickCountReadPlacardExpect.part => "part",
    QuickCountReadPlacardExpect.location => "location",
    QuickCountReadPlacardExpect.order => "order",
    QuickCountReadPlacardExpect.qty => "qty",
  };
}

Map<String, dynamic> _lastSnapClientMeta = {};

void setQuickCountSnapClientMeta(Map<String, dynamic>? meta) {
  _lastSnapClientMeta = meta == null ? {} : Map<String, dynamic>.from(meta);
}

void mergeQuickCountSnapClientMeta(Map<String, dynamic> patch) {
  _lastSnapClientMeta = {..._lastSnapClientMeta, ...patch};
}

String? _snapClientMetaJson() {
  final Map<String, dynamic> meta = {
    ..._lastSnapClientMeta,
    "platform": Platform.operatingSystem,
  };

  if (meta.isEmpty) {
    return null;
  }

  return jsonEncode(meta);
}

class ReadPlacardResult {
  const ReadPlacardResult({
    this.partPk,
    this.partName,
    this.partIpn,
    this.locationPk,
    this.locationName,
    this.orderRef,
    this.qty,
    this.unmatchedPartIpn,
    this.error,
    this.rawText,
  });

  factory ReadPlacardResult.fromJson(Map<String, dynamic> json) {
    double? qty;
    final dynamic rawQty = json["qty"];

    if (rawQty is num) {
      qty = rawQty.toDouble();
    }

    Map<String, dynamic>? part;

    if (json["part"] is Map) {
      part = json["part"] as Map<String, dynamic>;
    }

    Map<String, dynamic>? loc;

    if (json["stocklocation"] is Map) {
      loc = json["stocklocation"] as Map<String, dynamic>;
    }

    return ReadPlacardResult(
      partPk: part?["pk"] as int?,
      partName: part?["name"]?.toString(),
      partIpn: part?["IPN"]?.toString(),
      locationPk: loc?["pk"] as int?,
      locationName: loc?["name"]?.toString(),
      orderRef: json["order_ref"]?.toString(),
      qty: qty,
      unmatchedPartIpn: json["unmatched_part_ipn"]?.toString(),
      error: json["error"]?.toString(),
      rawText: json["raw_text"]?.toString(),
    );
  }

  final int? partPk;
  final String? partName;
  final String? partIpn;
  final int? locationPk;
  final String? locationName;
  final String? orderRef;
  final double? qty;
  final String? unmatchedPartIpn;
  final String? error;
  final String? rawText;
}

Future<ReadPlacardResult> postReadPlacard(
  File imageFile, {
  QuickCountReadPlacardExpect expect = QuickCountReadPlacardExpect.placard,
}) async {
  final Map<String, dynamic> fields = {"expect": expect.wire};

  final String? metaJson = _snapClientMetaJson();

  if (metaJson != null) {
    fields["snap_client_meta"] = metaJson;
  }

  final APIResponse response = await InvenTreeAPI().uploadFile(
    kShopfloorReadPlacardPath,
    imageFile,
    name: "image",
    fields: fields,
  );

  if (!response.isMap()) {
    return const ReadPlacardResult(error: "invalid_response");
  }

  return ReadPlacardResult.fromJson(response.asMap());
}

Future<double?> postPlacardOcrQty(File imageFile) async {
  final Map<String, dynamic> fields = {};

  final String? metaJson = _snapClientMetaJson();

  if (metaJson != null) {
    fields["snap_client_meta"] = metaJson;
  }

  final APIResponse response = await InvenTreeAPI().uploadFile(
    kShopfloorOcrQtyPath,
    imageFile,
    name: "image",
    fields: fields,
  );

  if (!response.isMap()) {
    return null;
  }

  final Map<String, dynamic> body = response.asMap();
  final dynamic rawQty = body["qty"];

  if (rawQty is num && rawQty > 0) {
    return rawQty.toDouble();
  }

  return null;
}

class QuickCountInsufficientStockError implements Exception {
  QuickCountInsufficientStockError(this.requested, this.available);

  final double requested;
  final double available;
}

class QuickCountPluginAdjustResult {
  const QuickCountPluginAdjustResult.added({
    this.pending = false,
    this.pendingPartCreated = false,
    this.partPk,
    this.partIpn,
    this.partName,
  }) : action = QuickCountAddAction.added,
       orderFallback = false;

  const QuickCountPluginAdjustResult.created({
    this.pending = false,
    this.pendingPartCreated = false,
    this.partPk,
    this.partIpn,
    this.partName,
  }) : action = QuickCountAddAction.created,
       orderFallback = false;

  const QuickCountPluginAdjustResult.subtract({required this.orderFallback})
    : action = null,
      pending = false,
      pendingPartCreated = false,
      partPk = null,
      partIpn = null,
      partName = null;

  final QuickCountAddAction? action;
  final bool orderFallback;
  final bool pending;
  final bool pendingPartCreated;
  final int? partPk;
  final String? partIpn;
  final String? partName;
}

enum QuickCountAddAction { added, created }

Future<QuickCountPluginAdjustResult> postQuickCountAdjust({
  required String mode,
  int? partPk,
  required int locationPk,
  required double quantity,
  String orderRef = "",
  String notes = "",
  bool createPendingPart = false,
  String? pendingPartIpn,
  String source = "android_quick_count",
}) async {
  final Map<String, dynamic> requestBody = {
    "mode": mode,
    "location": locationPk,
    "order_ref": orderRef,
    "quantity": quantity,
    "notes": notes,
  };

  if (createPendingPart) {
    requestBody["create_pending_part"] = true;
    requestBody["pending_part_ipn"] = pendingPartIpn ?? "";
    requestBody["source"] = source;
  } else {
    requestBody["part"] = partPk;
  }

  final APIResponse response = await InvenTreeAPI().post(
    kShopfloorQuickCountPath,
    body: requestBody,
    expectedStatusCode: null,
  );

  if (!response.isMap()) {
    throw Exception("quick_count_invalid_response");
  }

  final Map<String, dynamic> data = response.asMap();

  if (response.statusCode == 400 && data["error"] == "insufficient_stock") {
    throw QuickCountInsufficientStockError(
      (data["requested"] as num?)?.toDouble() ?? quantity,
      (data["available"] as num?)?.toDouble() ?? 0,
    );
  }

  if (!response.successful()) {
    final String err =
        data["error"]?.toString() ?? "quick_count_http_${response.statusCode}";
    throw Exception(err);
  }

  if (mode == "subtract") {
    return QuickCountPluginAdjustResult.subtract(
      orderFallback: data["order_fallback"] == true,
    );
  }

  final bool pending = data["pending"] == true;
  final bool pendingPartCreated = data["pending_part_created"] == true;
  Map<String, dynamic>? part;

  if (data["part"] is Map) {
    part = data["part"] as Map<String, dynamic>;
  }

  final int? resultingPartPk = part?["pk"] as int?;
  final String? resultingPartIpn = part?["IPN"]?.toString();
  final String? resultingPartName = part?["name"]?.toString();

  final String action = data["action"]?.toString() ?? "added";

  if (action == "created") {
    return QuickCountPluginAdjustResult.created(
      pending: pending,
      pendingPartCreated: pendingPartCreated,
      partPk: resultingPartPk,
      partIpn: resultingPartIpn,
      partName: resultingPartName,
    );
  }

  return QuickCountPluginAdjustResult.added(
    pending: pending,
    pendingPartCreated: pendingPartCreated,
    partPk: resultingPartPk,
    partIpn: resultingPartIpn,
    partName: resultingPartName,
  );
}

String quickCountPluginErrorMessage(Object error) {
  if (error is QuickCountInsufficientStockError) {
    return "insufficient_stock";
  }

  final String msg = error.toString();

  if (msg.contains("permission_denied")) {
    return "permission_denied";
  }

  if (msg.contains("part_not_found")) {
    return "part_not_found";
  }

  if (msg.contains("location_not_found")) {
    return "location_not_found";
  }

  if (msg.contains("invalid_quantity")) {
    return "invalid_quantity";
  }

  if (msg.contains("pending_part_add_only")) {
    return "pending_part_add_only";
  }

  if (msg.contains("invalid_ipn") ||
      msg.contains("ipn_too_long") ||
      msg.contains("ipn_invalid_characters")) {
    return "invalid_ipn";
  }

  return msg.replaceFirst("Exception: ", "");
}

bool quickCountPluginErrorIsInvalidIpn(String code) => code == "invalid_ipn";
