import "dart:io";

import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/barcode/barcode.dart";
import "package:inventree/barcode/stock.dart";
import "package:inventree/barcode/tones.dart";
import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_messages.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/progress.dart";
import "package:inventree/widget/stock/location_list.dart";
import "package:inventree/widget/system_ui.dart";
import "package:inventree/widget/stock/quick_count_snap_panel.dart";

enum _MoveStep { source, destination, confirm, success }

class QuickCountMoveLocationPanel extends StatefulWidget {
  const QuickCountMoveLocationPanel({super.key});

  @override
  State<QuickCountMoveLocationPanel> createState() =>
      _QuickCountMoveLocationPanelState();
}

class _QuickCountMoveLocationPanelState
    extends State<QuickCountMoveLocationPanel> {
  _MoveStep _step = _MoveStep.source;
  int? _sourcePk;
  int? _destinationPk;
  String _sourceLabel = "";
  String _destinationLabel = "";
  String? _sourceScanError;
  String? _destinationScanError;
  String? _scanError;
  bool _snapping = false;
  File? _snapPreviewFile;
  QuickCountReadPlacardExpect _snapExpect =
      QuickCountReadPlacardExpect.location;

  QuickCountMoveLocationPreview? _preview;
  bool _previewLoading = false;
  String? _previewError;
  bool _committing = false;
  QuickCountMoveLocationResult? _result;

  bool get _showScanner =>
      _step == _MoveStep.source || _step == _MoveStep.destination;

  bool get _confirmReady =>
      _step == _MoveStep.confirm &&
      !_previewLoading &&
      _preview != null &&
      (_preview!.error == null || _preview!.error!.isEmpty) &&
      _preview!.partSummary.isNotEmpty;

  void _applySource(int pk, String label) {
    setState(() {
      _sourcePk = pk;
      _sourceLabel = label;
      _sourceScanError = null;
      _scanError = null;
      _step = _MoveStep.destination;
      _snapPreviewFile = null;
      _snapExpect = QuickCountReadPlacardExpect.location;
    });
  }

  void _applyDestination(int pk, String label) {
    setState(() {
      _destinationPk = pk;
      _destinationLabel = label;
      _destinationScanError = null;
      _scanError = null;
      _step = _MoveStep.confirm;
      _snapPreviewFile = null;
    });

    _loadPreview();
  }

  Future<void> _loadPreview() async {
    if (_sourcePk == null || _destinationPk == null) {
      return;
    }

    setState(() {
      _previewLoading = true;
      _previewError = null;
      _preview = null;
    });

    try {
      final QuickCountMoveLocationPreview data =
          await postQuickCountMoveLocationPreview(
            sourcePk: _sourcePk!,
            destinationPk: _destinationPk!,
          );

      if (!mounted) {
        return;
      }

      setState(() {
        _preview = data;

        if (data.error != null && data.error!.isNotEmpty) {
          _previewError = quickCountMoveLocationErrorLabel(data.error!);
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _previewError = L10().quickCountMovePreviewFailed;
        _step = _MoveStep.destination;
      });
    } finally {
      if (mounted) {
        setState(() {
          _previewLoading = false;
        });
      }
    }
  }

  void _resetFlow() {
    setState(() {
      _step = _MoveStep.source;
      _sourcePk = null;
      _destinationPk = null;
      _sourceLabel = "";
      _destinationLabel = "";
      _sourceScanError = null;
      _destinationScanError = null;
      _scanError = null;
      _preview = null;
      _previewError = null;
      _result = null;
      _snapPreviewFile = null;
    });
  }

  Future<void> _commitMove() async {
    if (!_confirmReady || _sourcePk == null || _destinationPk == null) {
      return;
    }

    if (!InvenTreeStockItem().canEdit) {
      setState(() {
        _previewError = L10().quickCountMoveTransferPermission;
      });
      return;
    }

    setState(() {
      _committing = true;
    });

    showLoadingOverlay();

    try {
      final QuickCountMoveLocationResult data =
          await postQuickCountMoveLocation(
            sourcePk: _sourcePk!,
            destinationPk: _destinationPk!,
          );

      if (!mounted) {
        return;
      }

      if (data.error != null && data.error!.isNotEmpty) {
        setState(() {
          _previewError = quickCountMoveLocationErrorLabel(data.error!);
        });
        return;
      }

      setState(() {
        _result = data;
        _step = _MoveStep.success;
      });
      barcodeSuccessTone();
    } finally {
      hideLoadingOverlay();

      if (mounted) {
        setState(() {
          _committing = false;
        });
      }
    }
  }

  Future<void> _scanLocation({required bool forSource}) async {
    await scanBarcode(
      context,
      handler: _MoveLocationBarcodeHandler(
        onResolved: (pk, label) {
          if (forSource) {
            _applySource(pk, label);
          } else {
            _applyDestination(pk, label);
          }
        },
        onError: (message) {
          setState(() {
            if (forSource) {
              _sourceScanError = message;
            } else {
              _destinationScanError = message;
            }
          });
        },
      ),
    );
  }

  Future<void> _pickLocation({required bool forSource}) async {
    final InvenTreeStockLocation? picked = await Navigator.of(context)
        .push<InvenTreeStockLocation>(
          MaterialPageRoute(
            builder: (context) => Scaffold(
              appBar: AppBar(title: Text(L10().quickCountPickLocation)),
              body: inventreeScaffoldBodyInsets(
                PaginatedStockLocationList(
                  {},
                  title: L10().quickCountPickLocation,
                  onPick: (_) {},
                ),
              ),
            ),
          ),
        );

    if (picked == null || !mounted) {
      return;
    }

    if (forSource) {
      _applySource(picked.pk, picked.pathstring);
    } else {
      _applyDestination(picked.pk, picked.pathstring);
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
        expect: QuickCountReadPlacardExpect.location,
      );

      if (result.error != null && result.error!.isNotEmpty) {
        setState(() {
          _scanError = result.error;
        });
      }

      if (result.locationPk != null && result.locationPk! > 0) {
        final String label = result.locationName ?? "#${result.locationPk}";

        if (_step == _MoveStep.source) {
          _applySource(result.locationPk!, label);
        } else if (_step == _MoveStep.destination) {
          _applyDestination(result.locationPk!, label);
        }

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

  Widget _locationCard({
    required String title,
    required int? locationPk,
    required String locationLabel,
    required String? scanError,
    required bool forSource,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(
              locationPk != null && locationLabel.isNotEmpty
                  ? locationLabel
                  : L10().quickCountLocationHint,
            ),
            if (scanError != null && scanError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  scanError,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  icon: const Icon(TablerIcons.camera),
                  tooltip: L10().quickCountSnapLocation,
                  onPressed: () => setState(() {
                    _snapExpect = QuickCountReadPlacardExpect.location;
                  }),
                ),
                IconButton(
                  icon: const Icon(TablerIcons.barcode),
                  tooltip: L10().barcodeScanLocation,
                  onPressed: () => _scanLocation(forSource: forSource),
                ),
                IconButton(
                  icon: const Icon(TablerIcons.list),
                  tooltip: L10().quickCountPickLocation,
                  onPressed: () => _pickLocation(forSource: forSource),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          L10().quickCountMoveIntro,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (_showScanner) ...[
          if (_scanError != null)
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
            onlyFillEmptyRetake: false,
            onRetake: () => setState(() => _snapPreviewFile = null),
            onSnapComplete: _onSnapComplete,
          ),
          const SizedBox(height: 12),
        ],
        if (_step == _MoveStep.source)
          _locationCard(
            title: L10().quickCountMoveSourceTitle,
            locationPk: _sourcePk,
            locationLabel: _sourceLabel,
            scanError: _sourceScanError,
            forSource: true,
          ),
        if (_step == _MoveStep.destination) ...[
          _locationCard(
            title: L10().quickCountMoveDestinationTitle,
            locationPk: _destinationPk,
            locationLabel: _destinationLabel,
            scanError: _destinationScanError,
            forSource: false,
          ),
          OutlinedButton(
            onPressed: _resetFlow,
            child: Text(L10().quickCountMoveStartOver),
          ),
        ],
        if (_step == _MoveStep.confirm) ...[
          Text(
            L10().quickCountMoveConfirmTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          if (_previewLoading) const LinearProgressIndicator(minHeight: 2),
          if (_preview?.source != null && _preview?.destination != null) ...[
            Text(
              L10().quickCountMoveFrom(
                quickCountMoveLocationLabel(_preview!.source!),
              ),
            ),
            Text(
              L10().quickCountMoveTo(
                quickCountMoveLocationLabel(_preview!.destination!),
              ),
            ),
          ],
          if (_previewError != null && _previewError!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _previewError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_preview?.childLocationsWithStock.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(
              L10().quickCountMoveChildWarning,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final QuickCountMoveChildLocation child
                in _preview!.childLocationsWithStock)
              Text(
                L10().quickCountMoveChildRow(
                  child.path.isNotEmpty ? child.path : child.name,
                  "${child.stockRowCount}",
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
          if (_confirmReady)
            for (final QuickCountMoveLocationLine row in _preview!.partSummary)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  "${row.partIpn.isNotEmpty ? row.partIpn : row.partName}: ${row.quantity}",
                ),
                subtitle: row.orderRef?.isNotEmpty == true
                    ? Text(L10().quickCountMoveLineMoSo(row.orderRef!))
                    : null,
              ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _resetFlow,
                  child: Text(L10().quickCountMoveStartOver),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_confirmReady && !_committing)
                      ? _commitMove
                      : null,
                  icon: const Icon(TablerIcons.arrows_move),
                  label: Text(L10().quickCountMoveCommit),
                ),
              ),
            ],
          ),
          if (!InvenTreeStockItem().canEdit)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                L10().quickCountMoveTransferPermission,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
        if (_step == _MoveStep.success && _result?.source != null)
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    L10().quickCountMoveSuccessTitle,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    L10().quickCountMoveSuccessDetail(
                      "${_result!.movedStockRowCount}",
                      "${_result!.distinctPartCount}",
                      quickCountMoveLocationLabel(_result!.source!),
                      quickCountMoveLocationLabel(_result!.destination!),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _resetFlow,
                    child: Text(L10().quickCountMoveAnother),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _MoveLocationBarcodeHandler extends BarcodeScanStockLocationHandler {
  _MoveLocationBarcodeHandler({
    required this.onResolved,
    required this.onError,
  });

  final void Function(int pk, String label) onResolved;
  final void Function(String message) onError;

  @override
  Future<bool> onLocationScanned(int locationId) async {
    final dynamic loc = await InvenTreeStockLocation().get(locationId);

    if (loc is InvenTreeStockLocation) {
      barcodeSuccessTone();
      onResolved(locationId, loc.pathstring);

      return true;
    }

    onError(L10().quickCountMoveLocationNotFound);

    return false;
  }
}
