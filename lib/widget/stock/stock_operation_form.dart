import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/api_form.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/snacks.dart";

/*
 * Launch a stock count / add / remove / transfer / create form with an
 * optional MO/SO Number field and post-submit metadata + tracking notes.
 */
Future<void> launchStockOperationForm(
  BuildContext context,
  String title,
  String url,
  Map<String, dynamic> fields, {
  int stockItemPk = 0,
  String method = "POST",
  Map<String, dynamic> modelData = const {},
  Function(Map<String, dynamic>)? onSuccess,
  bool Function(Map<String, dynamic>)? validate,
  IconData icon = TablerIcons.device_floppy,
}) async {
  final Map<String, dynamic> mergedFields = Map<String, dynamic>.from(fields);

  mergedFields[stockOrderRefFormField] = {
    "type": "order_ref",
    "label": L10().orderRefMoSo,
    "help_text": L10().orderRefMoSoDetail,
    "value": "",
    "client_only": true,
  };

  await launchApiForm(
    context,
    title,
    url,
    mergedFields,
    modelData: modelData,
    method: method,
    onSuccess: onSuccess,
    validate: validate,
    formHandler: StockOperationFormState(fallbackStockPk: stockItemPk),
    icon: icon,
  );
}

class StockOperationFormState extends APIFormWidgetState {
  StockOperationFormState({this.fallbackStockPk = 0});

  final int fallbackStockPk;

  String _orderRefValue() {
    for (final field in formFields) {
      if (field.name == stockOrderRefFormField) {
        return (field.value ?? "").toString().trim();
      }
    }

    return "";
  }

  @override
  void preprocessSubmitData(Map<String, dynamic> data) {
    final String orderRef = _orderRefValue();

    if (orderRef.isEmpty) {
      return;
    }

    data["notes"] = mergeStockNotesWithOrderRef(
      orderRef: orderRef,
      existingNotes: data["notes"]?.toString(),
    );
  }

  @override
  Future<void> postProcessSuccess(
    Map<String, dynamic> submitted,
    Map<String, dynamic> response,
  ) async {
    final String orderRef = _orderRefValue();

    if (orderRef.isEmpty) {
      return;
    }

    final List<int> pks = stockItemPksFromFormResponse(
      response,
      fallbackPk: fallbackStockPk,
    );

    if (pks.isEmpty) {
      return;
    }

    bool anyFailure = false;

    for (final int pk in pks) {
      final bool ok = await InvenTreeStockItem.fromJson({
        "pk": pk,
      }).mergeOrderRefMetadata(orderRef);

      anyFailure |= !ok;
    }

    if (anyFailure) {
      showSnackIcon(L10().orderRefMetadataFailed, success: false);
    }
  }
}
