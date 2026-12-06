import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";
import "package:inventree/api.dart";
import "package:inventree/barcode/barcode.dart";
import "package:inventree/widget/stock/quick_count_placard_scanner.dart";
import "package:inventree/barcode/stock.dart";
import "package:inventree/barcode/tones.dart";
import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/inventree/stock_order_ref.dart";
import "package:inventree/l10.dart";
import "package:inventree/preferences.dart";
import "package:inventree/widget/progress.dart";
import "package:inventree/widget/snacks.dart";
import "package:inventree/widget/stock/location_list.dart";

enum QuickCountAdjustMode { add, subtract }

/*
 * Entry: opens the part scanner immediately, then the minimal count form.
 */
Future<void> launchQuickCount(BuildContext context) async {
  if (!InvenTreeAPI().checkConnection()) {
    return;
  }

  if (!InvenTreeStockItem().canCreate) {
    showSnackIcon(L10().permissionRequired, success: false);
    return;
  }

  final QuickCountScanResult? scan = await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => const QuickCountCameraScannerPage(),
    ),
  );

  if (scan == null || !context.mounted) {
    return;
  }

  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => QuickCountFormPage(initialScan: scan),
    ),
  );
}

class QuickCountFormPage extends StatefulWidget {
  const QuickCountFormPage({super.key, required this.initialScan});

  final QuickCountScanResult initialScan;

  @override
  State<QuickCountFormPage> createState() => _QuickCountFormPageState();
}

class _QuickCountFormPageState extends State<QuickCountFormPage> {
  late int _partPk;
  String _partLabel = "";
  int? _locationId;
  String _locationLabel = "";
  late final TextEditingController _orderRefController;
  late final TextEditingController _quantityController;
  final FocusNode _orderRefFocus = FocusNode();
  final FocusNode _quantityFocus = FocusNode();
  QuickCountAdjustMode _mode = QuickCountAdjustMode.add;
  bool _committing = false;
  bool _highlightQuantity = false;

  @override
  void initState() {
    super.initState();
    _partPk = widget.initialScan.partPk;
    _partLabel = widget.initialScan.partName;
    _orderRefController = TextEditingController(
      text: widget.initialScan.orderRef,
    );
    _quantityController = TextEditingController();
    final double? suggested = widget.initialScan.suggestedQuantity;

    if (suggested != null && suggested > 0) {
      _quantityController.text = _formatQuantity(suggested);
      _highlightQuantity = widget.initialScan.highlightSuggestedQuantity;
    }

    _quantityController.addListener(_onQuantityEdited);
    _bootstrap();
  }

  String _formatQuantity(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toString();
  }

  void _onQuantityEdited() {
    if (_highlightQuantity && mounted) {
      setState(() {
        _highlightQuantity = false;
      });
    }
  }

  Future<void> _bootstrap() async {
    if (_partLabel.isEmpty) {
      final dynamic part = await InvenTreePart().get(_partPk);

      if (part is InvenTreePart && mounted) {
        setState(() {
          _partLabel = part.fullname;
        });
      }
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

    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focusAfterLocation(),
      );
    }
  }

  void _focusAfterLocation() {
    if (_highlightQuantity) {
      _quantityFocus.requestFocus();
      return;
    }

    if (_locationId != null && _locationId! > 0) {
      _orderRefFocus.requestFocus();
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

          _focusAfterLocation();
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

    _focusAfterLocation();
  }

  Future<void> _scanOrderRef() async {
    final String? orderRef = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => const QuickCountCameraScannerPage(
          mode: QuickCountCameraScanMode.orderRefOnly,
        ),
      ),
    );

    if (orderRef == null || !mounted) {
      return;
    }

    setState(() {
      _orderRefController.text = orderRef;
    });

    _quantityFocus.requestFocus();
  }

  Future<void> _rescanPart() async {
    final QuickCountScanResult? scan = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const QuickCountCameraScannerPage(),
      ),
    );

    if (scan == null || !mounted) {
      return;
    }

    setState(() {
      _partPk = scan.partPk;
      _partLabel = scan.partName;
      if (scan.orderRef.isNotEmpty) {
        _orderRefController.text = scan.orderRef;
      }

      if (scan.suggestedQuantity != null && scan.suggestedQuantity! > 0) {
        _quantityController.text = _formatQuantity(scan.suggestedQuantity!);
        _highlightQuantity = scan.highlightSuggestedQuantity;
      }
    });

    if (_partLabel.isEmpty) {
      final dynamic part = await InvenTreePart().get(_partPk);

      if (part is InvenTreePart && mounted) {
        setState(() {
          _partLabel = part.fullname;
        });
      }
    }
  }

  double? _readQuantity() {
    return double.tryParse(_quantityController.text.trim());
  }

  Future<void> _commit() async {
    if (_committing) {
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

    final dynamic part = await InvenTreePart().get(_partPk);

    if (part is! InvenTreePart) {
      showSnackIcon(L10().serverError, success: false);
      return;
    }

    if (part.isTrackable) {
      showSnackIcon(L10().quickCountNoSerialized, success: false);
      return;
    }

    final String orderRef = _orderRefController.text.trim();
    final String notes = mergeStockNotesWithOrderRef(orderRef: orderRef);

    setState(() {
      _committing = true;
    });

    showLoadingOverlay();

    bool success = false;

    try {
      final List<InvenTreeStockItem> candidates =
          await listQuickCountStockCandidates(
            partId: _partPk,
            locationId: _locationId!,
          );

      final InvenTreeStockItem? match = selectQuickCountStockMatch(
        candidates,
        orderRef,
        subtract: _mode == QuickCountAdjustMode.subtract,
        quantity: quantity,
      );

      if (_mode == QuickCountAdjustMode.add) {
        if (match != null) {
          success = await match.addStock(quantity, notes: notes);

          if (success && orderRef.isNotEmpty) {
            await match.mergeOrderRefMetadata(orderRef);
          }
        } else {
          success = await quickCountCreateStock(
            partId: _partPk,
            locationId: _locationId!,
            quantity: quantity,
            orderRef: orderRef,
          );
        }
      } else {
        if (match == null) {
          showSnackIcon(L10().quickCountNoStockToRemove, success: false);
          return;
        }

        if (match.quantity < quantity) {
          showSnackIcon(L10().quickCountInsufficientStock, success: false);
          return;
        }

        success = await match.removeStock(quantity, notes: notes);
      }
    } finally {
      hideLoadingOverlay();

      if (mounted) {
        setState(() {
          _committing = false;
        });
      }
    }

    if (!success || !mounted) {
      showSnackIcon(L10().serverError, success: false);
      return;
    }

    final String qtyLabel = quantity.toString();
    final String message = _mode == QuickCountAdjustMode.add
        ? L10().quickCountAdded(qtyLabel)
        : L10().quickCountRemoved(qtyLabel);

    showSnackIcon(message, success: true);
    _resetForNextScan();
  }

  Future<void> _resetForNextScan() async {
    _orderRefController.clear();
    _quantityController.clear();
    _mode = QuickCountAdjustMode.add;
    _highlightQuantity = false;

    await _rescanPart();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(L10().quickCountTitle),
        actions: [
          IconButton(
            icon: const Icon(TablerIcons.barcode),
            tooltip: L10().quickCountRescanPart,
            onPressed: _rescanPart,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(L10().part),
            subtitle: Text(
              _partLabel.isNotEmpty ? _partLabel : "#$_partPk",
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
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
          TextField(
            controller: _orderRefController,
            focusNode: _orderRefFocus,
            decoration: InputDecoration(
              labelText: L10().orderRefMoSo,
              helperText: L10().orderRefMoSoDetail,
              suffixIcon: IconButton(
                icon: const Icon(TablerIcons.barcode),
                tooltip: L10().quickCountScanOrder,
                onPressed: _scanOrderRef,
              ),
            ),
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _quantityFocus.requestFocus(),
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
              filled: _highlightQuantity,
              fillColor: _highlightQuantity
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
              enabledBorder: _highlightQuantity
                  ? OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    )
                  : null,
              focusedBorder: _highlightQuantity
                  ? OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    )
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
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (Set<QuickCountAdjustMode> selected) {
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
      ),
    );
  }
}

class QuickCountLocationPickerPage extends StatelessWidget {
  const QuickCountLocationPickerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(L10().quickCountPickLocation)),
      body: PaginatedStockLocationList(
        const {},
        title: L10().quickCountPickLocation,
        onPick: (_) {},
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
