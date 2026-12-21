import "dart:async";
import "dart:io";

import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";
import "package:one_context/one_context.dart";

import "package:inventree/barcode/barcode.dart";
import "package:inventree/barcode/handler.dart";
import "package:inventree/barcode/quick_count_placard_ocr.dart";
import "package:inventree/barcode/stock.dart";
import "package:inventree/barcode/tones.dart";
import "package:inventree/helpers.dart";
import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";
import "package:inventree/l10.dart";
import "package:inventree/preferences.dart";
import "package:inventree/widget/progress.dart";
import "package:inventree/widget/snacks.dart";
import "package:inventree/widget/stock/location_list.dart";
import "package:inventree/widget/stock/quick_count_form_helpers.dart";
import "package:inventree/widget/stock/quick_count_inline_barcode_scanner.dart";
import "package:inventree/widget/stock/quick_count_placard_scanner.dart";
import "package:inventree/widget/stock/quick_count_snap_panel.dart";
import "package:inventree/widget/system_ui.dart"
    show inventreeFullBleedRouteMarker, inventreeScaffoldBodyInsets;

enum QuickCountAdjustMode { add, subtract }

class QuickCountFindHandoff {
  const QuickCountFindHandoff({
    required this.partPk,
    required this.partLabel,
    required this.locationId,
    required this.locationLabel,
    required this.orderRef,
    required this.systemQuantity,
    this.partDescription = "",
  });

  final int partPk;
  final String partLabel;
  final String partDescription;
  final int locationId;
  final String locationLabel;
  final String orderRef;
  final double systemQuantity;
}

class QuickCountWorkbenchPage extends StatefulWidget {
  const QuickCountWorkbenchPage({
    super.key,
    this.countTabActive = true,
    this.findHandoff,
    this.onFindHandoffApplied,
  });

  final bool countTabActive;
  final QuickCountFindHandoff? findHandoff;
  final VoidCallback? onFindHandoffApplied;

  @override
  State<QuickCountWorkbenchPage> createState() =>
      _QuickCountWorkbenchPageState();
}

class _QuickCountWorkbenchPageState extends State<QuickCountWorkbenchPage> {
  int? _partPk;
  String _partLabel = "";
  String? _unmatchedPartIpn;
  int? _locationId;
  String _locationLabel = "";
  late final TextEditingController _manualPartController;
  late final TextEditingController _orderRefController;
  late final TextEditingController _quantityController;
  final FocusNode _manualPartFocus = FocusNode();
  final FocusNode _orderRefFocus = FocusNode();
  final FocusNode _quantityFocus = FocusNode();

  QuickCountAdjustMode _mode = QuickCountAdjustMode.add;
  bool _committing = false;
  bool _snapping = false;
  bool _highlightQuantity = false;
  bool _userEditedOrder = false;
  bool _userEditedQty = false;
  bool _onlyFillEmptyPlacardFields = false;
  bool _suppressFieldEditHooks = false;

  QuickCountReadPlacardExpect _snapExpect = QuickCountReadPlacardExpect.placard;
  File? _snapPreviewFile;
  String? _scanError;
  String? _orderRefTextHint;
  QuickCountPlacardExtras _placardExtras = const QuickCountPlacardExtras();
  double? _systemQtyHint;
  bool _missingPartWarning = false;
  bool _missingLocationWarning = false;
  bool _missingOrderWarning = false;
  bool _missingQuantityWarning = false;
  bool _manualPartBusy = false;
  QuickCountPrimaryScanMode _primaryScanMode = QuickCountPrimaryScanMode.camera;
  int _inlineScanResumeNonce = 0;

  @override
  void initState() {
    super.initState();
    _manualPartController = TextEditingController();
    _orderRefController = TextEditingController();
    _quantityController = TextEditingController(text: "1");
    _orderRefController.addListener(_onOrderEdited);
    _quantityController.addListener(_onQuantityEdited);
    _bootstrap();

    if (widget.findHandoff != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _applyFindHandoff(widget.findHandoff!);
      });
    }
  }

  @override
  void didUpdateWidget(covariant QuickCountWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.findHandoff != null &&
        widget.findHandoff != oldWidget.findHandoff) {
      final QuickCountFindHandoff pending = widget.findHandoff!;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }

        if (widget.findHandoff != pending) {
          return;
        }

        _applyFindHandoff(pending);
      });
    }
  }

  void _applyFindHandoff(QuickCountFindHandoff handoff) {
    setState(() {
      _partPk = handoff.partPk;
      _partLabel = handoff.partLabel;
      _unmatchedPartIpn = null;
      _locationId = handoff.locationId;
      _locationLabel = handoff.locationLabel;
      _orderRefController.text = handoff.orderRef;
      _quantityController.text = "";
      _userEditedQty = true;
      _userEditedOrder = handoff.orderRef.trim().isNotEmpty;
      _orderRefTextHint = null;
      _systemQtyHint = handoff.systemQuantity;
      _scanError = null;
      _missingPartWarning = false;
      _missingLocationWarning = false;
      _missingOrderWarning = false;
      _missingQuantityWarning = false;
    });
    _syncManualPartField();

    InvenTreeSettingsManager().setValue(
      INV_QUICK_COUNT_LAST_LOCATION,
      handoff.locationId,
    );
    widget.onFindHandoffApplied?.call();
  }

  void _onOrderEdited() {
    if (_suppressFieldEditHooks) {
      return;
    }

    _userEditedOrder = true;

    if (_missingOrderWarning && mounted) {
      setState(() {
        _missingOrderWarning = false;
      });
    }
  }

  void _onQuantityEdited() {
    if (_suppressFieldEditHooks) {
      return;
    }

    _userEditedQty = true;

    if (_highlightQuantity && mounted) {
      setState(() {
        _highlightQuantity = false;
      });
    }

    if (_missingQuantityWarning && mounted) {
      setState(() {
        _missingQuantityWarning = false;
      });
    }
  }

  Future<void> _bootstrap() async {
    final int savedScanMode =
        await InvenTreeSettingsManager().getValue(
              INV_QUICK_COUNT_PRIMARY_SCAN_MODE,
              QUICK_COUNT_PRIMARY_SCAN_CAMERA,
            )
            as int;

    if (mounted) {
      setState(() {
        _primaryScanMode = savedScanMode == QUICK_COUNT_PRIMARY_SCAN_BARCODE
            ? QuickCountPrimaryScanMode.barcode
            : QuickCountPrimaryScanMode.camera;
      });
    }

    final int savedLoc =
        await InvenTreeSettingsManager().getValue(
              INV_QUICK_COUNT_LAST_LOCATION,
              -1,
            )
            as int;

    if (savedLoc > 0) {
      final dynamic loc = await InvenTreeStockLocation().get(savedLoc);

      if (loc is InvenTreeStockLocation && mounted) {
        setState(() {
          _locationId = loc.pk;
          _locationLabel = loc.pathstring;
        });
      }
    }
  }

  @override
  void dispose() {
    _manualPartController.dispose();
    _orderRefController.dispose();
    _quantityController.dispose();
    _manualPartFocus.dispose();
    _orderRefFocus.dispose();
    _quantityFocus.dispose();
    super.dispose();
  }

  void _syncManualPartField() {
    _suppressFieldEditHooks = true;

    if (_partPk != null && _partLabel.isNotEmpty) {
      _manualPartController.text = _partLabel;
    } else if (_unmatchedPartIpn != null && _unmatchedPartIpn!.isNotEmpty) {
      _manualPartController.text = _unmatchedPartIpn!;
    }

    _suppressFieldEditHooks = false;
  }

  void _clearPlacardMissingWarnings() {
    _missingPartWarning = false;
    _missingLocationWarning = false;
    _missingOrderWarning = false;
    _missingQuantityWarning = false;
  }

  QuickCountPlacardMissingFields _applyPlacardMissingWarnings(
    ReadPlacardResult result,
  ) {
    final QuickCountPlacardMissingFields missing =
        quickCountPlacardMissingFields(
          hasPart: _hasPartOrUnknown,
          hasLocation: _locationId != null && _locationId! > 0,
          hasOrderRef: _hasOrder,
          hasOrderTextHint: _orderRefTextHint?.trim().isNotEmpty ?? false,
          placardQty: result.qty,
          quantityHighlighted: _highlightQuantity,
        );

    setState(() {
      _missingPartWarning = missing.part;
      _missingLocationWarning = missing.location;
      _missingOrderWarning = missing.order;
      _missingQuantityWarning = missing.quantity;

      if (missing.any) {
        _scanError ??= L10().quickCountPlacardFailed;
      }
    });

    return missing;
  }

  Future<void> _applyManualPartLookup(QuickCountManualPartLookup lookup) async {
    if (lookup.unmatchedPartIpn != null &&
        lookup.unmatchedPartIpn!.isNotEmpty) {
      _applyUnmatchedPartIpn(lookup.unmatchedPartIpn!.trim());
    } else if (lookup.partPk != null) {
      String partLabel = lookup.partLabel;

      if (quickCountPartDisplayLabelNeedsResolve(partLabel)) {
        partLabel = await resolveQuickCountPartDisplayLabel(
          partPk: lookup.partPk,
        );
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _partPk = lookup.partPk;
        _partLabel = partLabel;
        _unmatchedPartIpn = null;
        _scanError = null;
        _missingPartWarning = false;
      });
    }

    _syncManualPartField();
  }

  Future<void> _resolveManualPartFromField() async {
    final String query = _manualPartController.text.trim();

    if (query.isEmpty) {
      setState(() {
        _partPk = null;
        _partLabel = "";
        _unmatchedPartIpn = null;
      });
      return;
    }

    if (_partPk != null &&
        (_partLabel == query || _unmatchedPartIpn == query)) {
      return;
    }

    setState(() {
      _manualPartBusy = true;
    });

    showLoadingOverlay();

    try {
      final QuickCountManualPartLookup? lookup =
          await resolveQuickCountManualPart(query);

      if (!mounted) {
        return;
      }

      if (lookup != null) {
        await _applyManualPartLookup(lookup);
      } else {
        showSnackIcon(L10().quickCountFindNoMatchingParts, success: false);
      }
    } finally {
      hideLoadingOverlay();

      if (mounted) {
        setState(() {
          _manualPartBusy = false;
        });
      }
    }
  }

  Future<void> _scanPart() async {
    await scanBarcode(
      context,
      handler: _QuickCountPartBarcodeHandler(
        onResolved: (QuickCountManualPartLookup lookup) async {
          if (!mounted) {
            return;
          }

          await _applyManualPartLookup(lookup);
        },
      ),
    );
  }

  String _formatQuantity(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toString();
  }

  void _setSnapExpect(QuickCountReadPlacardExpect expect) {
    setState(() {
      _snapExpect = expect;
      _scanError = null;
    });
  }

  void _applyUnmatchedPartIpn(String ipn) {
    setState(() {
      _partPk = null;
      _partLabel = "";
      _unmatchedPartIpn = ipn;
      _missingPartWarning = false;
      if (_mode == QuickCountAdjustMode.subtract) {
        _mode = QuickCountAdjustMode.add;
      }
    });
    _syncManualPartField();
  }

  void _clearUnmatchedPartIpn() {
    if (_unmatchedPartIpn == null) {
      return;
    }

    setState(() {
      _unmatchedPartIpn = null;
    });
  }

  String _pluginErrorLabel(String code) {
    switch (code) {
      case "pending_part_add_only":
        return L10().quickCountPendingPartAddOnly;
      case "invalid_ipn":
        return L10().quickCountInvalidIpn;
      case "permission_denied":
        return L10().permissionRequired;
      case "location_not_found":
        return L10().quickCountLocationRequired;
      case "invalid_quantity":
        return L10().quickCountQuantityRequired;
      case "insufficient_stock":
        return L10().quickCountInsufficientStock;
      default:
        return code;
    }
  }

  String? _snapBanner() {
    return switch (_snapExpect) {
      QuickCountReadPlacardExpect.location =>
        L10().quickCountSnapBannerLocation,
      QuickCountReadPlacardExpect.order => L10().quickCountSnapBannerOrder,
      QuickCountReadPlacardExpect.qty => L10().quickCountSnapBannerQty,
      _ => null,
    };
  }

  Future<void> _applyQuantity(double qty, {bool highlight = true}) async {
    if (qty <= 0) {
      return;
    }

    _suppressFieldEditHooks = true;
    setState(() {
      _quantityController.text = _formatQuantity(qty);
      _highlightQuantity = highlight;
      _missingQuantityWarning = false;
    });
    _suppressFieldEditHooks = false;
    _quantityFocus.requestFocus();
  }

  void _applyPlacardExtras(QuickCountPlacardExtras extras) {
    if (extras.isEmpty) {
      return;
    }

    setState(() {
      _placardExtras = _placardExtras.merge(extras);
    });
  }

  void _mergeOrderRef(String? value) {
    if (value == null || value.trim().isEmpty) {
      return;
    }

    final String? picked = pickQuickCountOrderRef([value]);
    final String incoming = picked ?? normalizeQuickCountBarcode(value);

    _suppressFieldEditHooks = true;
    _orderRefController.text = preferQuickCountOrderRef(
      _orderRefController.text,
      incoming,
    );
    _orderRefTextHint = null;
    _suppressFieldEditHooks = false;
  }

  Future<void> _applyReadPlacard(
    ReadPlacardResult result, {
    required QuickCountReadPlacardExpect expect,
  }) async {
    if (result.error != null && result.error!.isNotEmpty) {
      setState(() {
        _scanError = result.error;
      });
    }

    final bool onlyEmpty = _onlyFillEmptyPlacardFields;
    final bool fillPart =
        expect == QuickCountReadPlacardExpect.placard ||
        expect == QuickCountReadPlacardExpect.part;
    final bool fillLocation =
        expect == QuickCountReadPlacardExpect.placard ||
        expect == QuickCountReadPlacardExpect.location;
    final bool fillOrder =
        expect == QuickCountReadPlacardExpect.placard ||
        expect == QuickCountReadPlacardExpect.order;
    final bool fillQty =
        expect == QuickCountReadPlacardExpect.placard ||
        expect == QuickCountReadPlacardExpect.qty;

    if (fillPart &&
        result.unmatchedPartIpn != null &&
        result.unmatchedPartIpn!.isNotEmpty &&
        (!onlyEmpty || _partPk == null)) {
      _applyUnmatchedPartIpn(result.unmatchedPartIpn!.trim());
    } else if (fillPart &&
        result.partPk != null &&
        (!onlyEmpty || _partPk == null)) {
      final String partLabel = await resolveQuickCountPartDisplayLabel(
        partPk: result.partPk,
        partIpn: result.partIpn,
        partName: result.partName,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _partPk = result.partPk;
        _partLabel = partLabel;
        _scanError = null;
        _missingPartWarning = false;
      });
      _clearUnmatchedPartIpn();
      _syncManualPartField();
    }

    if (fillLocation &&
        result.locationPk != null &&
        (!onlyEmpty || _locationId == null)) {
      setState(() {
        _locationId = result.locationPk;
        _locationLabel = result.locationName ?? "";
        _missingLocationWarning = false;
      });

      await InvenTreeSettingsManager().setValue(
        INV_QUICK_COUNT_LAST_LOCATION,
        result.locationPk,
      );
    }

    if (fillOrder) {
      if (result.orderRef != null &&
          result.orderRef!.isNotEmpty &&
          (!onlyEmpty ||
              (!_userEditedOrder && _orderRefController.text.isEmpty))) {
        _mergeOrderRef(result.orderRef);
        setState(() {
          _missingOrderWarning = false;
        });
      } else if (result.orderRefTextHint != null &&
          result.orderRefTextHint!.trim().isNotEmpty &&
          (!onlyEmpty ||
              (!_userEditedOrder && _orderRefController.text.isEmpty))) {
        setState(() {
          _orderRefTextHint = result.orderRefTextHint!.trim();
        });
      } else if (!onlyEmpty) {
        setState(() {
          _orderRefTextHint = null;
        });
      }
    }

    if (fillQty &&
        result.qty != null &&
        result.qty! > 0 &&
        (!onlyEmpty ||
            (!_userEditedQty &&
                (_quantityController.text.isEmpty ||
                    _quantityController.text == "1")))) {
      await _applyQuantity(result.qty!);
      setState(() {
        _missingQuantityWarning = false;
      });
    }

    if (fillPart || expect == QuickCountReadPlacardExpect.placard) {
      _applyPlacardExtras(result.placardExtras);
    }

    setState(() {
      _onlyFillEmptyPlacardFields = false;
    });
  }

  Future<void> _qtyFallbacks(File imageFile) async {
    final double? serverQty = await postPlacardOcrQty(imageFile);

    if (serverQty != null && serverQty > 0) {
      await _applyQuantity(serverQty);

      return;
    }

    final bytes = await imageFile.readAsBytes();
    final double? localQty = await recognizeQuickCountPlacardQuantityFromJpeg(
      bytes,
    );

    if (localQty != null && localQty > 0) {
      await _applyQuantity(localQty);
    }
  }

  Future<void> _onSnapComplete(File upload, int width, int height) async {
    setState(() {
      _snapping = true;
      _snapPreviewFile = upload;
    });

    showLoadingOverlay();

    try {
      setQuickCountSnapClientMeta({
        "uploadWidth": width,
        "uploadHeight": height,
      });

      final ReadPlacardResult result = await postReadPlacard(
        upload,
        expect: _snapExpect,
      );

      await _applyReadPlacard(result, expect: _snapExpect);

      if ((_quantityController.text.isEmpty ||
              _quantityController.text == "1") &&
          (result.qty == null || result.qty! <= 0)) {
        await _qtyFallbacks(upload);
      }

      QuickCountPlacardMissingFields missing =
          const QuickCountPlacardMissingFields();

      if (_snapExpect == QuickCountReadPlacardExpect.placard) {
        missing = _applyPlacardMissingWarnings(result);
      }

      if (!missing.any) {
        barcodeSuccessTone();
      }
    } finally {
      hideLoadingOverlay();

      if (mounted) {
        setState(() {
          _snapping = false;
        });
      }
    }
  }

  void _onRetake() {
    setState(() {
      _onlyFillEmptyPlacardFields = true;
      _snapPreviewFile = null;
    });
  }

  Future<void> _setPrimaryScanMode(QuickCountPrimaryScanMode mode) async {
    if (_primaryScanMode == mode) {
      return;
    }

    setState(() {
      _primaryScanMode = mode;

      if (mode == QuickCountPrimaryScanMode.barcode) {
        _snapPreviewFile = null;
        _snapExpect = QuickCountReadPlacardExpect.placard;
      }
    });

    await InvenTreeSettingsManager().setValue(
      INV_QUICK_COUNT_PRIMARY_SCAN_MODE,
      mode == QuickCountPrimaryScanMode.barcode
          ? QUICK_COUNT_PRIMARY_SCAN_BARCODE
          : QUICK_COUNT_PRIMARY_SCAN_CAMERA,
    );
  }

  Future<String> _resolvedPartLabelForScan(QuickCountScanResult scan) async {
    String partLabel = scan.partName.trim();

    if (quickCountPartDisplayLabelNeedsResolve(partLabel)) {
      partLabel = await resolveQuickCountPartDisplayLabel(partPk: scan.partPk);
    }

    return partLabel;
  }

  bool _shouldApplyPlacardScanPart(
    QuickCountScanResult scan,
    bool onlyFillEmpty,
  ) {
    if (scan.partPk == null) {
      return false;
    }

    if (scan.moLookupAutofill) {
      return quickCountShouldApplyMoAutofillPart(currentPartPk: _partPk);
    }

    return !onlyFillEmpty || _partPk == null;
  }

  bool _shouldApplyPlacardScanQuantity(
    QuickCountScanResult scan,
    bool onlyFillEmpty,
  ) {
    if (scan.moLookupAutofill) {
      return quickCountShouldApplyMoAutofillQuantity(
        userEditedQty: _userEditedQty,
        quantityText: _quantityController.text,
      );
    }

    return !onlyFillEmpty ||
        (!_userEditedQty && _quantityController.text.isEmpty);
  }

  Future<void> _applyPlacardScanResult(QuickCountScanResult scan) async {
    final bool onlyEmpty = _onlyFillEmptyPlacardFields;

    if (scan.unmatchedPartIpn != null &&
        scan.unmatchedPartIpn!.isNotEmpty &&
        (!onlyEmpty || _partPk == null)) {
      _applyUnmatchedPartIpn(scan.unmatchedPartIpn!.trim());
    } else if (scan.partPk != null &&
        _shouldApplyPlacardScanPart(scan, onlyEmpty)) {
      final String partLabel = await _resolvedPartLabelForScan(scan);

      if (!mounted) {
        return;
      }

      setState(() {
        _partPk = scan.partPk;
        _partLabel = partLabel;
        _unmatchedPartIpn = null;
        _missingPartWarning = false;
      });
      _syncManualPartField();
    }

    if (!mounted) {
      return;
    }

    setState(() {
      if (scan.orderRef.isNotEmpty &&
          (!onlyEmpty ||
              (!_userEditedOrder && _orderRefController.text.isEmpty))) {
        _mergeOrderRef(scan.orderRef);
      }

      if (scan.suggestedQuantity != null &&
          scan.suggestedQuantity! > 0 &&
          _shouldApplyPlacardScanQuantity(scan, onlyEmpty)) {
        _quantityController.text = _formatQuantity(scan.suggestedQuantity!);
        _highlightQuantity = scan.highlightSuggestedQuantity;
      }

      _placardExtras = scan.placardExtras;
    });

    if (quickCountPartDisplayLabelNeedsResolve(_partLabel) &&
        _partPk != null &&
        mounted) {
      final String fetched = await resolveQuickCountPartDisplayLabel(
        partPk: _partPk,
      );

      if (mounted &&
          fetched.isNotEmpty &&
          !quickCountPartDisplayLabelNeedsResolve(fetched)) {
        setState(() {
          _partLabel = fetched;
        });
        _syncManualPartField();
      }
    }
  }

  Future<void> _liveBarcodeFallback() async {
    final QuickCountScanResult? scan = await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(arguments: inventreeFullBleedRouteMarker),
        builder: (context) => const QuickCountCameraScannerPage(),
      ),
    );

    if (scan == null || !mounted) {
      return;
    }

    await _applyPlacardScanResult(scan);
  }

  Future<void> _scanLocation() async {
    await scanBarcode(
      context,
      handler: _QuickCountLocationHandler(
        onLocation: (int id, String label) {
          if (!mounted) {
            return;
          }

          setState(() {
            _locationId = id;
            _locationLabel = label;
            _missingLocationWarning = false;
          });

          InvenTreeSettingsManager().setValue(
            INV_QUICK_COUNT_LAST_LOCATION,
            id,
          );
        },
      ),
    );
  }

  Future<void> _pickLocation() async {
    final InvenTreeStockLocation? picked = await Navigator.of(context)
        .push<InvenTreeStockLocation>(
          MaterialPageRoute(
            builder: (context) => const QuickCountLocationPickerPage(),
          ),
        );

    if (picked == null || !mounted) {
      return;
    }

    setState(() {
      _locationId = picked.pk;
      _locationLabel = picked.pathstring;
      _missingLocationWarning = false;
    });

    await InvenTreeSettingsManager().setValue(
      INV_QUICK_COUNT_LAST_LOCATION,
      picked.pk,
    );
  }

  double? _readQuantity() => double.tryParse(_quantityController.text.trim());

  String? _orderRefWarningText() {
    if (_orderRefTextHint != null && _orderRefTextHint!.trim().isNotEmpty) {
      return _orderRefTextHint;
    }

    if (_missingOrderWarning) {
      return L10().quickCountPlacardFieldMissing;
    }

    return null;
  }

  Future<void> _commit({bool pendingAddOnly = false}) async {
    if (_committing) {
      return;
    }

    final bool pendingAdd =
        _mode == QuickCountAdjustMode.add &&
        _partPk == null &&
        _unmatchedPartIpn != null &&
        _unmatchedPartIpn!.isNotEmpty;

    if (_mode == QuickCountAdjustMode.subtract &&
        (_partPk == null || _partPk! <= 0 || _unmatchedPartIpn != null)) {
      showSnackIcon(L10().quickCountSubtractNeedsExistingPart, success: false);
      return;
    }

    if (!pendingAdd && (_partPk == null || _partPk! <= 0)) {
      showSnackIcon(L10().quickCountScanPartFirst, success: false);
      return;
    }

    if (pendingAddOnly && !pendingAdd) {
      return;
    }

    if (_locationId == null || _locationId! <= 0) {
      showSnackIcon(L10().quickCountLocationRequired, success: false);
      return;
    }

    final double? quantity = _readQuantity();

    if (quantity == null || quantity <= 0) {
      showSnackIcon(L10().quickCountQuantityRequired, success: false);
      _quantityFocus.requestFocus();
      return;
    }

    if (!pendingAdd) {
      final dynamic part = await InvenTreePart().get(_partPk!);

      if (part is! InvenTreePart) {
        showSnackIcon(L10().serverError, success: false);
        return;
      }

      if (part.isTrackable) {
        showSnackIcon(L10().quickCountNoSerialized, success: false);
        return;
      }
    }

    final String orderRef = _orderRefController.text.trim();
    final String notes = mergeStockNotesWithOrderRef(orderRef: orderRef);

    setState(() {
      _committing = true;
    });

    showLoadingOverlay();

    try {
      final String mode = _mode == QuickCountAdjustMode.add
          ? "add"
          : "subtract";

      final QuickCountPluginAdjustResult outcome = await postQuickCountAdjust(
        mode: mode,
        partPk: pendingAdd ? null : _partPk!,
        locationPk: _locationId!,
        quantity: quantity,
        orderRef: orderRef,
        notes: notes,
        createPendingPart: pendingAdd,
        pendingPartIpn: pendingAdd ? _unmatchedPartIpn : null,
      );

      if (pendingAdd && outcome.pending && mounted) {
        showSnackIcon(L10().quickCountPendingFlagged, success: true);
      }

      if (mode == "subtract" &&
          outcome.orderFallback &&
          orderRef.isNotEmpty &&
          mounted) {
        showSnackIcon(L10().quickCountMoFallback, success: true);
      }

      final String qtyLabel = quantity.toString();
      final String message = _mode == QuickCountAdjustMode.add
          ? L10().quickCountAdded(qtyLabel)
          : L10().quickCountRemoved(qtyLabel);

      if (pendingAdd && outcome.partPk != null && mounted) {
        setState(() {
          _partPk = outcome.partPk;
          _partLabel = outcome.partIpn?.trim().isNotEmpty == true
              ? outcome.partIpn!.trim()
              : (outcome.partName ?? "#${outcome.partPk}");
          _unmatchedPartIpn = null;
        });
      }

      showSnackIcon(message, success: true);
      _prepareForNextPlacard();
    } on QuickCountInsufficientStockError catch (e) {
      showSnackIcon(
        L10().quickCountInsufficientStockDetail(
          e.requested.toString(),
          e.available.toString(),
        ),
        success: false,
      );
    } catch (e) {
      final String code = quickCountPluginErrorMessage(e);
      showSnackIcon(
        L10().quickCountPluginFailed(_pluginErrorLabel(code)),
        success: false,
      );
    } finally {
      hideLoadingOverlay();

      if (mounted) {
        setState(() {
          _committing = false;
        });
      }
    }
  }

  void _prepareForNextPlacard() {
    setState(() {
      _partPk = null;
      _partLabel = "";
      _unmatchedPartIpn = null;
      _manualPartController.clear();
      _orderRefController.clear();
      _quantityController.text = "1";
      _mode = QuickCountAdjustMode.add;
      _highlightQuantity = false;
      _userEditedOrder = false;
      _userEditedQty = false;
      _onlyFillEmptyPlacardFields = false;
      _snapPreviewFile = null;
      _scanError = null;
      _orderRefTextHint = null;
      _placardExtras = const QuickCountPlacardExtras();
      _systemQtyHint = null;
      _snapExpect = QuickCountReadPlacardExpect.placard;
      _clearPlacardMissingWarnings();
      _inlineScanResumeNonce++;
    });
  }

  bool get _hasOrder => _orderRefController.text.trim().isNotEmpty;

  bool get _hasPartOrUnknown =>
      _partPk != null || (_unmatchedPartIpn?.isNotEmpty ?? false);

  bool get _showsUnmatchedPart =>
      _unmatchedPartIpn != null &&
      _unmatchedPartIpn!.isNotEmpty &&
      _partPk == null;

  @override
  Widget build(BuildContext context) {
    final String? banner = _snapBanner();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          L10().quickCountPrimaryScanModeLabel,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        SegmentedButton<QuickCountPrimaryScanMode>(
          segments: [
            ButtonSegment(
              value: QuickCountPrimaryScanMode.camera,
              label: Text(L10().quickCountPrimaryScanCamera),
              icon: const Icon(TablerIcons.camera),
            ),
            ButtonSegment(
              value: QuickCountPrimaryScanMode.barcode,
              label: Text(L10().quickCountPrimaryScanBarcode),
              icon: const Icon(TablerIcons.barcode),
            ),
          ],
          selected: {_primaryScanMode},
          onSelectionChanged: (Set<QuickCountPrimaryScanMode> selected) {
            _setPrimaryScanMode(selected.first);
          },
        ),
        const SizedBox(height: 12),
        Text(
          L10().quickCountIntro,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (banner != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(banner),
              ),
            ),
          ),
        if (_showsUnmatchedPart)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      L10().quickCountNoPartWithIpn(_unmatchedPartIpn!),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      L10().quickCountUnmatchedPartDetail,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      L10().quickCountSubtractUnavailablePending,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed:
                          (_committing ||
                              _locationId == null ||
                              _readQuantity() == null ||
                              _readQuantity()! <= 0)
                          ? null
                          : () => _commit(pendingAddOnly: true),
                      child: Text(L10().quickCountPendingAddButton),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_scanError != null && !_showsUnmatchedPart)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _scanError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_primaryScanMode == QuickCountPrimaryScanMode.camera)
          QuickCountSnapPanel(
            expect: _snapExpect,
            busy: _snapping || _committing,
            previewFile: _snapPreviewFile,
            onlyFillEmptyRetake: _onlyFillEmptyPlacardFields,
            onRetake: _onRetake,
            onSnapComplete: (file, w, h) => _onSnapComplete(file, w, h),
          )
        else
          QuickCountInlineBarcodeScannerPanel(
            active:
                widget.countTabActive &&
                _primaryScanMode == QuickCountPrimaryScanMode.barcode,
            busy: _snapping || _committing,
            resumeScanNonce: _inlineScanResumeNonce,
            onScanResult: _applyPlacardScanResult,
            onOpenFullScreen: _liveBarcodeFallback,
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _manualPartController,
          focusNode: _manualPartFocus,
          enabled: !_manualPartBusy && !_committing,
          decoration: quickCountInputDecoration(
            context,
            labelText: L10().part,
            helperText: L10().quickCountManualPartDetail,
            warningText: _missingPartWarning
                ? L10().quickCountPlacardFieldMissing
                : null,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(TablerIcons.camera),
                  tooltip: L10().quickCountSnapPart,
                  onPressed: _committing || _manualPartBusy
                      ? null
                      : () => _setSnapExpect(QuickCountReadPlacardExpect.part),
                ),
                IconButton(
                  icon: const Icon(TablerIcons.barcode),
                  tooltip: L10().barcodeScanPart,
                  onPressed: _committing || _manualPartBusy ? null : _scanPart,
                ),
              ],
            ),
          ),
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_missingPartWarning) {
              setState(() {
                _missingPartWarning = false;
              });
            }
          },
          onEditingComplete: _resolveManualPartFromField,
          onSubmitted: (_) => _resolveManualPartFromField(),
        ),
        if (!_hasPartOrUnknown && !_showsUnmatchedPart)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              L10().quickCountScanPartFirst,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(L10().stockLocation),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _locationLabel.isNotEmpty
                    ? _locationLabel
                    : L10().quickCountLocationHint,
              ),
              if (_missingLocationWarning)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: quickCountWarningRow(
                    context,
                    L10().quickCountPlacardFieldMissing,
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(TablerIcons.camera),
                tooltip: L10().quickCountSnapLocation,
                onPressed: () =>
                    _setSnapExpect(QuickCountReadPlacardExpect.location),
              ),
              IconButton(
                icon: const Icon(TablerIcons.barcode),
                tooltip: L10().barcodeScanLocation,
                onPressed: _scanLocation,
              ),
              IconButton(
                icon: const Icon(TablerIcons.list),
                tooltip: L10().quickCountPickLocation,
                onPressed: _pickLocation,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (_systemQtyHint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              L10().quickCountFindSystemQuantity(
                _formatQuantity(_systemQtyHint!),
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        TextField(
          controller: _orderRefController,
          focusNode: _orderRefFocus,
          onChanged: (_) {
            setState(() {
              _orderRefTextHint = null;
              _missingOrderWarning = false;
            });
          },
          decoration: quickCountInputDecoration(
            context,
            labelText: L10().orderRefMoSo,
            helperText: _orderRefWarningText() == null
                ? L10().orderRefMoSoDetail
                : null,
            warningText: _orderRefWarningText(),
            suffixIcon: IconButton(
              icon: const Icon(TablerIcons.camera),
              tooltip: L10().quickCountSnapOrder,
              onPressed: () =>
                  _setSnapExpect(QuickCountReadPlacardExpect.order),
            ),
          ),
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _quantityFocus.requestFocus(),
        ),
        if (formatQuickCountPlacardExtrasLine(_placardExtras) != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              formatQuickCountPlacardExtrasLine(_placardExtras)!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_hasPartOrUnknown &&
            !_hasOrder &&
            _mode == QuickCountAdjustMode.subtract)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              L10().quickCountSubtractNoMoHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _quantityController,
          focusNode: _quantityFocus,
          decoration:
              quickCountInputDecoration(
                context,
                labelText: L10().quantity,
                helperText: _highlightQuantity
                    ? L10().quickCountQuantityConfirm
                    : null,
                warningText: _missingQuantityWarning
                    ? L10().quickCountPlacardFieldMissing
                    : null,
                suffixIcon: IconButton(
                  icon: const Icon(TablerIcons.camera),
                  tooltip: L10().quickCountSnapQty,
                  onPressed: () =>
                      _setSnapExpect(QuickCountReadPlacardExpect.qty),
                ),
              ).copyWith(
                filled: _highlightQuantity,
                fillColor: _highlightQuantity
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : null,
              ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp("[0-9.,]")),
          ],
        ),
        const SizedBox(height: 16),
        SegmentedButton<QuickCountAdjustMode>(
          segments: [
            ButtonSegment(
              value: QuickCountAdjustMode.add,
              label: Text(L10().quickCountAdd),
              icon: const Icon(TablerIcons.circle_plus),
            ),
            ButtonSegment(
              value: QuickCountAdjustMode.subtract,
              label: Text(L10().quickCountSubtract),
              icon: const Icon(TablerIcons.circle_minus),
              enabled: !_showsUnmatchedPart,
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (Set<QuickCountAdjustMode> selected) {
            if (_showsUnmatchedPart &&
                selected.first == QuickCountAdjustMode.subtract) {
              showSnackIcon(
                L10().quickCountSubtractUnavailablePending,
                success: false,
              );
              return;
            }

            setState(() {
              _mode = selected.first;
            });
          },
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _committing ? null : _commit,
          icon: const Icon(TablerIcons.check),
          label: Text(L10().quickCountCommit),
        ),
      ],
    );
  }
}

class QuickCountLocationPickerPage extends StatelessWidget {
  const QuickCountLocationPickerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(L10().quickCountPickLocation)),
      body: inventreeScaffoldBodyInsets(
        PaginatedStockLocationList(
          {},
          title: L10().quickCountPickLocation,
          onPick: (_) {},
        ),
      ),
    );
  }
}

class _QuickCountPartBarcodeHandler extends BarcodeHandler {
  _QuickCountPartBarcodeHandler({required this.onResolved});

  final void Function(QuickCountManualPartLookup lookup) onResolved;

  @override
  String getOverlayText(BuildContext context) => L10().quickCountScanPart;

  @override
  Future<void> onBarcodeMatched(Map<String, dynamic> data) async {
    final QuickCountManualPartLookup? lookup =
        quickCountManualPartLookupFromBarcode(data);

    if (lookup == null) {
      return;
    }

    barcodeSuccessTone();
    onResolved(lookup);

    if (hasContext()) {
      OneContext().pop();
    }
  }
}

class _QuickCountLocationHandler extends BarcodeScanStockLocationHandler {
  _QuickCountLocationHandler({required this.onLocation});

  final void Function(int locationId, String label) onLocation;

  @override
  Future<bool> onLocationScanned(int locationId) async {
    final dynamic loc = await InvenTreeStockLocation().get(locationId);

    if (loc is InvenTreeStockLocation) {
      barcodeSuccessTone();
      onLocation(locationId, loc.pathstring);

      return true;
    }

    return false;
  }
}
