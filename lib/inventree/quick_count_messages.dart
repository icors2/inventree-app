/*
 * User-facing Quick Count messages for Find and Move Location plugin errors.
 */

import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/l10.dart";

String quickCountFindErrorMessage({
  required QuickCountFindResponse? response,
  required QuickCountFindSearchType searchType,
}) {
  final String? code = response?.error;

  if (code == null || code.isEmpty) {
    return "";
  }

  switch (code) {
    case "part_not_found":
      return L10().quickCountFindNoMatchingParts;
    case "no_matches":
      return switch (searchType) {
        QuickCountFindSearchType.part => L10().quickCountFindNoMatchingParts,
        QuickCountFindSearchType.order => L10().quickCountFindOrderNoStock,
        QuickCountFindSearchType.location =>
          L10().quickCountFindLocationNoStock,
      };
    case "no_stock":
      return switch (searchType) {
        QuickCountFindSearchType.part => L10().quickCountFindPartsNoStock,
        QuickCountFindSearchType.order => L10().quickCountFindOrderNoStock,
        QuickCountFindSearchType.location =>
          L10().quickCountFindLocationNoStock,
      };
    case "location_not_found":
      return L10().quickCountFindLocationNotFound;
    case "location_ambiguous":
      return response?.locationAmbiguousMessage?.trim().isNotEmpty == true
          ? response!.locationAmbiguousMessage!
          : L10().quickCountFindLocationAmbiguous;
    case "location_structural":
      return L10().quickCountFindLocationStructural;
    case "empty_query":
      return L10().quickCountFindEmptyQuery;
    case "invalid_response":
    case "request_failed":
      return L10().quickCountFindSearchFailed;
    case "plugin_not_found":
      return L10().quickCountFindPluginUnavailable;
    default:
      if (code.startsWith("http_")) {
        return L10().quickCountFindSearchFailed;
      }
      return L10().quickCountFindSearchFailed;
  }
}

String quickCountMoveLocationErrorLabel(String code) {
  switch (code) {
    case "same_location":
      return L10().quickCountMoveSameLocation;
    case "empty_source":
      return L10().quickCountMoveEmptySource;
    case "destination_structural":
      return L10().quickCountMoveDestinationStructural;
    case "source_not_found":
    case "destination_not_found":
    case "location_not_found":
      return L10().quickCountMoveLocationNotFound;
    case "permission_denied":
      return L10().quickCountMovePermissionDenied;
    case "invalid_parameters":
      return L10().quickCountMoveInvalidParameters;
    case "stock_changed":
      return L10().quickCountMoveStockChanged;
    case "move_failed":
      return L10().quickCountMoveFailed;
    default:
      return L10().quickCountMovePreviewFailed;
  }
}
