import "dart:io";

import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/barcode/barcode.dart";
import "package:inventree/barcode/quick_count_placard_ocr.dart";
import "package:inventree/barcode/stock.dart";
import "package:inventree/barcode/tones.dart";
import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";
import "package:inventree/l10.dart";
import "package:inventree/preferences.dart";
import "package:inventree/widget/progress.dart";
import "package:inventree/widget/snacks.dart";
import "package:inventree/widget/stock/location_list.dart";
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
    this.findHandoff,
    this.onFindHandoffApplied,
  });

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
  late final TextEditingController _orderRefController;
  late final TextEditingController _quantityController;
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
  double? _systemQtyHint;

  @override
  void initState() {
    super.initState();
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
    });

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
  }

  Future<void> _bootstrap() async {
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
    _orderRefController.dispose();
    _quantityController.dispose();
    _orderRefFocus.dispose();
    _quantityFocus.dispose();
    super.dispose();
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
      if (_mode == QuickCountAdjustMode.subtract) {
        _mode = QuickCountAdjustMode.add;
      }
    });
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
    });
    _suppressFieldEditHooks = false;
    _quantityFocus.requestFocus();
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
      setState(() {
        _partPk = result.partPk;
        _partLabel = result.partIpn?.trim().isNotEmpty == true
            ? result.partIpn!.trim()
            : (result.partName ?? "#${result.partPk}");
        _scanError = null;
      });
      _clearUnmatchedPartIpn();
    }

    if (fillLocation &&
        result.locationPk != null &&
        (!onlyEmpty || _locationId == null)) {
      setState(() {
        _locationId = result.locationPk;
        _locationLabel = result.locationName ?? "";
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

      barcodeSuccessTone();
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

    final bool onlyEmpty = _onlyFillEmptyPlacardFields;

    if (scan.unmatchedPartIpn != null &&
        scan.unmatchedPartIpn!.isNotEmpty &&
        (!onlyEmpty || _partPk == null)) {
      _applyUnmatchedPartIpn(scan.unmatchedPartIpn!.trim());
    } else if (scan.partPk != null && (!onlyEmpty || _partPk == null)) {
      setState(() {
        _partPk = scan.partPk;
        _partLabel = scan.partName;
        _unmatchedPartIpn = null;
      });
    }

    setState(() {
      if (scan.orderRef.isNotEmpty &&
          (!onlyEmpty ||
              (!_userEditedOrder && _orderRefController.text.isEmpty))) {
        _mergeOrderRef(scan.orderRef);
      }

      if (scan.suggestedQuantity != null &&
          scan.suggestedQuantity! > 0 &&
          (!onlyEmpty ||
              (!_userEditedQty && _quantityController.text.isEmpty))) {
        _quantityController.text = _formatQuantity(scan.suggestedQuantity!);
        _highlightQuantity = scan.highlightSuggestedQuantity;
      }
    });

    if (_partLabel.isEmpty && _partPk != null) {
      final dynamic part = await InvenTreePart().get(_partPk!);

      if (part is InvenTreePart && mounted) {
        setState(() {
          _partLabel = part.fullname;
        });
      }
    }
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
    });

    await InvenTreeSettingsManager().setValue(
      INV_QUICK_COUNT_LAST_LOCATION,
      picked.pk,
    );
  }

  double? _readQuantity() => double.tryParse(_quantityController.text.trim());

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
      _systemQtyHint = null;
      _snapExpect = QuickCountReadPlacardExpect.placard;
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
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            icon: const Icon(TablerIcons.barcode),
            tooltip: L10().quickCountLiveBarcodeScan,
            onPressed: _liveBarcodeFallback,
          ),
        ),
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
        QuickCountSnapPanel(
          expect: _snapExpect,
          busy: _snapping || _committing,
          previewFile: _snapPreviewFile,
          onlyFillEmptyRetake: _onlyFillEmptyPlacardFields,
          onRetake: _onRetake,
          onSnapComplete: (file, w, h) => _onSnapComplete(file, w, h),
        ),
        const SizedBox(height: 16),
        if (_partPk != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(L10().part),
            subtitle: Text(
              _partLabel.isNotEmpty ? _partLabel : "#$_partPk",
              style: Theme.of(context).textTheme.titleMedium,
            ),
          )
        else if (!_showsUnmatchedPart)
          Text(L10().quickCountScanPartFirst),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(L10().stockLocation),
          subtitle: Text(
            _locationLabel.isNotEmpty
                ? _locationLabel
                : L10().quickCountLocationHint,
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
            });
          },
          decoration: InputDecoration(
            labelText: L10().orderRefMoSo,
            helperText: _orderRefTextHint ?? L10().orderRefMoSoDetail,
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
          decoration: InputDecoration(
            labelText: L10().quantity,
            helperText: _highlightQuantity
                ? L10().quickCountQuantityConfirm
                : null,
            suffixIcon: IconButton(
              icon: const Icon(TablerIcons.camera),
              tooltip: L10().quickCountSnapQty,
              onPressed: () => _setSnapExpect(QuickCountReadPlacardExpect.qty),
            ),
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
