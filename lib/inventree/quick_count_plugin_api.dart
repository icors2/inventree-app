/*
 * Shop-floor Quick Count plugin HTTP API (matches icors2/InvenTree web).
 */

import "dart:convert";
import "dart:io";

import "package:inventree/api.dart";
import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";

const String kShopfloorQuickCountPath = "plugin/shopfloorbarcode/quick-count/";
const String kShopfloorReadPlacardPath =
    "plugin/shopfloorbarcode/read-placard/";
const String kShopfloorOcrQtyPath = "plugin/shopfloorbarcode/ocr-qty/";
const String kShopfloorFindPath = "plugin/shopfloorbarcode/find/";
const String kShopfloorMoveLocationPreviewPath =
    "plugin/shopfloorbarcode/move-location/preview/";
const String kShopfloorMoveLocationPath =
    "plugin/shopfloorbarcode/move-location/";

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
    this.orderRefSource,
    this.orderRefTextHint,
    this.qty,
    this.unmatchedPartIpn,
    this.error,
    this.rawText,
    this.placardExtras = const QuickCountPlacardExtras(),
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

    final QuickCountPartJsonFields partFields = quickCountPartFieldsFromJson(
      part,
    );

    Map<String, dynamic>? loc;

    if (json["stocklocation"] is Map) {
      loc = json["stocklocation"] as Map<String, dynamic>;
    }

    QuickCountPlacardExtras? extrasFromQrText;

    final String? rawTextField = json["raw_text"]?.toString();

    if (rawTextField != null && rawTextField.trim().isNotEmpty) {
      final QuickCountPlacardQrFields? parsed = parseQuickCountPlacardQr(
        rawTextField,
      );

      if (parsed != null) {
        extrasFromQrText = QuickCountPlacardExtras(
          countOf: parsed.countOf,
          operation: parsed.operation,
          dueDate: parsed.dueDate,
        );
      }
    }

    final QuickCountPlacardExtras extras =
        quickCountPlacardExtrasFromReadPlacardJson(
          json,
        ).merge(extrasFromQrText);

    return ReadPlacardResult(
      partPk: partFields.pk,
      partName: partFields.name,
      partIpn: partFields.ipn,
      locationPk: loc?["pk"] as int?,
      locationName: loc?["name"]?.toString(),
      orderRef: json["order_ref"]?.toString(),
      orderRefSource: json["order_ref_source"]?.toString(),
      orderRefTextHint: json["order_ref_text_hint"]?.toString(),
      qty: qty,
      unmatchedPartIpn: json["unmatched_part_ipn"]?.toString(),
      error: json["error"]?.toString(),
      rawText: rawTextField,
      placardExtras: extras,
    );
  }

  final int? partPk;
  final String? partName;
  final String? partIpn;
  final int? locationPk;
  final String? locationName;
  final String? orderRef;
  final String? orderRefSource;
  final String? orderRefTextHint;
  final double? qty;
  final String? unmatchedPartIpn;
  final String? error;
  final String? rawText;
  final QuickCountPlacardExtras placardExtras;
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
    useApiPrefix: false,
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
    useApiPrefix: false,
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
    useApiPrefix: false,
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

enum QuickCountFindSearchType { part, order, location }

extension QuickCountFindSearchTypeWire on QuickCountFindSearchType {
  String get wire => switch (this) {
    QuickCountFindSearchType.part => "part",
    QuickCountFindSearchType.order => "order",
    QuickCountFindSearchType.location => "location",
  };
}

class QuickCountFindResultRow {
  const QuickCountFindResultRow({
    required this.locationPk,
    required this.locationName,
    required this.locationPath,
    required this.partPk,
    required this.partIpn,
    required this.partName,
    required this.partDescription,
    required this.partPending,
    required this.orderRef,
    required this.quantity,
    required this.mock,
  });

  factory QuickCountFindResultRow.fromJson(Map<String, dynamic> json) {
    return QuickCountFindResultRow(
      locationPk: (json["location_pk"] as num?)?.toInt() ?? 0,
      locationName: json["location_name"]?.toString() ?? "",
      locationPath: json["location_path"]?.toString() ?? "",
      partPk: (json["part_pk"] as num?)?.toInt() ?? 0,
      partIpn: json["part_ipn"]?.toString() ?? "",
      partName: json["part_name"]?.toString() ?? "",
      partDescription: json["part_description"]?.toString() ?? "",
      partPending: json["part_pending"] == true,
      orderRef: json["order_ref"]?.toString(),
      quantity: (json["quantity"] as num?)?.toDouble() ?? 0,
      mock: json["mock"] == true,
    );
  }

  final int locationPk;
  final String locationName;
  final String locationPath;
  final int partPk;
  final String partIpn;
  final String partName;
  final String partDescription;
  final bool partPending;
  final String? orderRef;
  final double quantity;
  final bool mock;
}

class QuickCountFindResponse {
  const QuickCountFindResponse({
    required this.searchType,
    required this.query,
    this.error,
    required this.results,
    required this.truncated,
    this.locationAmbiguousMessage,
  });

  factory QuickCountFindResponse.fromJson(Map<String, dynamic> json) {
    final List<QuickCountFindResultRow> rows = [];

    if (json["results"] is List) {
      for (final dynamic entry in json["results"] as List) {
        if (entry is Map<String, dynamic>) {
          rows.add(QuickCountFindResultRow.fromJson(entry));
        }
      }
    }

    return QuickCountFindResponse(
      searchType: json["search_type"]?.toString() ?? "",
      query: json["query"]?.toString() ?? "",
      error: json["error"]?.toString(),
      results: rows,
      truncated: json["truncated"] == true,
      locationAmbiguousMessage: json["location_ambiguous_message"]?.toString(),
    );
  }

  final String searchType;
  final String query;
  final String? error;
  final List<QuickCountFindResultRow> results;
  final bool truncated;
  final String? locationAmbiguousMessage;
}

QuickCountFindResponse quickCountFindFromApiResponse(
  APIResponse response, {
  required QuickCountFindSearchType searchType,
  required String query,
}) {
  final String trimmed = query.trim();
  final String typeWire = searchType.wire;

  if (!response.isValid()) {
    return QuickCountFindResponse(
      searchType: typeWire,
      query: trimmed,
      error: "request_failed",
      results: const [],
      truncated: false,
    );
  }

  if (response.statusCode == 404) {
    return QuickCountFindResponse(
      searchType: typeWire,
      query: trimmed,
      error: "plugin_not_found",
      results: const [],
      truncated: false,
    );
  }

  if (!response.isMap()) {
    return QuickCountFindResponse(
      searchType: typeWire,
      query: trimmed,
      error: "invalid_response",
      results: const [],
      truncated: false,
    );
  }

  final QuickCountFindResponse data = QuickCountFindResponse.fromJson(
    response.asMap(),
  );

  final String resolvedType = data.searchType.isNotEmpty
      ? data.searchType
      : typeWire;
  final String resolvedQuery = data.query.isNotEmpty ? data.query : trimmed;

  if (!response.successful()) {
    return QuickCountFindResponse(
      searchType: resolvedType,
      query: resolvedQuery,
      error: data.error ?? "http_${response.statusCode}",
      results: data.results,
      truncated: data.truncated,
      locationAmbiguousMessage: data.locationAmbiguousMessage,
    );
  }

  if ((data.error == null || data.error!.isEmpty) && data.results.isEmpty) {
    return QuickCountFindResponse(
      searchType: resolvedType,
      query: resolvedQuery,
      error: "no_matches",
      results: data.results,
      truncated: data.truncated,
      locationAmbiguousMessage: data.locationAmbiguousMessage,
    );
  }

  return QuickCountFindResponse(
    searchType: resolvedType,
    query: resolvedQuery,
    error: data.error,
    results: data.results,
    truncated: data.truncated,
    locationAmbiguousMessage: data.locationAmbiguousMessage,
  );
}

Future<QuickCountFindResponse> postQuickCountFind({
  required QuickCountFindSearchType searchType,
  required String query,
}) async {
  final APIResponse response = await InvenTreeAPI().post(
    kShopfloorFindPath,
    body: {"search_type": searchType.wire, "query": query.trim()},
    expectedStatusCode: null,
    useApiPrefix: false,
  );

  return quickCountFindFromApiResponse(
    response,
    searchType: searchType,
    query: query,
  );
}

class QuickCountMoveLocationInfo {
  const QuickCountMoveLocationInfo({
    required this.pk,
    required this.name,
    required this.path,
  });

  factory QuickCountMoveLocationInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const QuickCountMoveLocationInfo(pk: 0, name: "", path: "");
    }

    return QuickCountMoveLocationInfo(
      pk: (json["pk"] as num?)?.toInt() ?? 0,
      name: json["name"]?.toString() ?? "",
      path: json["path"]?.toString() ?? "",
    );
  }

  final int pk;
  final String name;
  final String path;
}

class QuickCountMoveLocationLine {
  const QuickCountMoveLocationLine({
    required this.partPk,
    required this.partIpn,
    required this.partName,
    required this.quantity,
    this.orderRef,
  });

  factory QuickCountMoveLocationLine.fromJson(Map<String, dynamic> json) {
    return QuickCountMoveLocationLine(
      partPk: (json["part_pk"] as num?)?.toInt() ?? 0,
      partIpn: json["part_ipn"]?.toString() ?? "",
      partName: json["part_name"]?.toString() ?? "",
      quantity: (json["quantity"] as num?)?.toDouble() ?? 0,
      orderRef: json["order_ref"]?.toString(),
    );
  }

  final int partPk;
  final String partIpn;
  final String partName;
  final double quantity;
  final String? orderRef;
}

class QuickCountMoveChildLocation {
  const QuickCountMoveChildLocation({
    required this.pk,
    required this.name,
    required this.path,
    required this.stockRowCount,
    required this.partCount,
  });

  factory QuickCountMoveChildLocation.fromJson(Map<String, dynamic> json) {
    return QuickCountMoveChildLocation(
      pk: (json["pk"] as num?)?.toInt() ?? 0,
      name: json["name"]?.toString() ?? "",
      path: json["path"]?.toString() ?? "",
      stockRowCount: (json["stock_row_count"] as num?)?.toInt() ?? 0,
      partCount: (json["part_count"] as num?)?.toInt() ?? 0,
    );
  }

  final int pk;
  final String name;
  final String path;
  final int stockRowCount;
  final int partCount;
}

class QuickCountMoveLocationPreview {
  const QuickCountMoveLocationPreview({
    this.error,
    this.source,
    this.destination,
    this.partSummary = const [],
    this.childLocationsWithStock = const [],
    this.stockRowCount = 0,
    this.distinctPartCount = 0,
  });

  factory QuickCountMoveLocationPreview.fromJson(Map<String, dynamic> json) {
    final List<QuickCountMoveLocationLine> summary = [];

    if (json["part_summary"] is List) {
      for (final dynamic row in json["part_summary"] as List) {
        if (row is Map<String, dynamic>) {
          summary.add(QuickCountMoveLocationLine.fromJson(row));
        }
      }
    }

    final List<QuickCountMoveChildLocation> children = [];

    if (json["child_locations_with_stock"] is List) {
      for (final dynamic row in json["child_locations_with_stock"] as List) {
        if (row is Map<String, dynamic>) {
          children.add(QuickCountMoveChildLocation.fromJson(row));
        }
      }
    }

    return QuickCountMoveLocationPreview(
      error: json["error"]?.toString(),
      source: json["source"] is Map
          ? QuickCountMoveLocationInfo.fromJson(
              json["source"] as Map<String, dynamic>,
            )
          : null,
      destination: json["destination"] is Map
          ? QuickCountMoveLocationInfo.fromJson(
              json["destination"] as Map<String, dynamic>,
            )
          : null,
      partSummary: summary,
      childLocationsWithStock: children,
      stockRowCount: (json["stock_row_count"] as num?)?.toInt() ?? 0,
      distinctPartCount: (json["distinct_part_count"] as num?)?.toInt() ?? 0,
    );
  }

  final String? error;
  final QuickCountMoveLocationInfo? source;
  final QuickCountMoveLocationInfo? destination;
  final List<QuickCountMoveLocationLine> partSummary;
  final List<QuickCountMoveChildLocation> childLocationsWithStock;
  final int stockRowCount;
  final int distinctPartCount;
}

class QuickCountMoveLocationResult {
  const QuickCountMoveLocationResult({
    this.error,
    this.source,
    this.destination,
    this.movedStockRowCount = 0,
    this.distinctPartCount = 0,
    this.partSummary = const [],
  });

  factory QuickCountMoveLocationResult.fromJson(Map<String, dynamic> json) {
    final List<QuickCountMoveLocationLine> summary = [];

    if (json["part_summary"] is List) {
      for (final dynamic row in json["part_summary"] as List) {
        if (row is Map<String, dynamic>) {
          summary.add(QuickCountMoveLocationLine.fromJson(row));
        }
      }
    }

    return QuickCountMoveLocationResult(
      error: json["error"]?.toString(),
      source: json["source"] is Map
          ? QuickCountMoveLocationInfo.fromJson(
              json["source"] as Map<String, dynamic>,
            )
          : null,
      destination: json["destination"] is Map
          ? QuickCountMoveLocationInfo.fromJson(
              json["destination"] as Map<String, dynamic>,
            )
          : null,
      movedStockRowCount: (json["moved_stock_row_count"] as num?)?.toInt() ?? 0,
      distinctPartCount: (json["distinct_part_count"] as num?)?.toInt() ?? 0,
      partSummary: summary,
    );
  }

  final String? error;
  final QuickCountMoveLocationInfo? source;
  final QuickCountMoveLocationInfo? destination;
  final int movedStockRowCount;
  final int distinctPartCount;
  final List<QuickCountMoveLocationLine> partSummary;
}

Future<QuickCountMoveLocationPreview> postQuickCountMoveLocationPreview({
  required int sourcePk,
  required int destinationPk,
}) async {
  final APIResponse response = await InvenTreeAPI().post(
    kShopfloorMoveLocationPreviewPath,
    body: {"source": sourcePk, "destination": destinationPk},
    expectedStatusCode: null,
    useApiPrefix: false,
  );

  if (!response.isMap()) {
    return const QuickCountMoveLocationPreview(error: "invalid_response");
  }

  return QuickCountMoveLocationPreview.fromJson(response.asMap());
}

Future<QuickCountMoveLocationResult> postQuickCountMoveLocation({
  required int sourcePk,
  required int destinationPk,
  String notes = "",
}) async {
  final Map<String, dynamic> body = {
    "source": sourcePk,
    "destination": destinationPk,
  };

  if (notes.trim().isNotEmpty) {
    body["notes"] = notes.trim();
  }

  final APIResponse response = await InvenTreeAPI().post(
    kShopfloorMoveLocationPath,
    body: body,
    expectedStatusCode: null,
    useApiPrefix: false,
  );

  if (!response.isMap()) {
    return const QuickCountMoveLocationResult(error: "invalid_response");
  }

  return QuickCountMoveLocationResult.fromJson(response.asMap());
}

String quickCountMoveLocationErrorCode(Object error) {
  final String msg = error.toString().replaceFirst("Exception: ", "");

  return msg;
}

String quickCountMoveLocationErrorCodeFromPreview(
  QuickCountMoveLocationPreview preview,
) {
  return preview.error ?? "";
}
