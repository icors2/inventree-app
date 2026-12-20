import "dart:async";
import "dart:typed_data";

import "package:flutter/material.dart";
import "package:mobile_scanner/mobile_scanner.dart";
import "package:wakelock_plus/wakelock_plus.dart";

import "package:inventree/app_colors.dart";
import "package:inventree/barcode/quick_count_placard_ocr.dart";
import "package:inventree/barcode/scan_selection.dart";
import "package:inventree/barcode/tones.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/progress.dart";
import "package:inventree/widget/snacks.dart";

/// How long to keep collecting barcodes before resolving a placard scan.
const Duration kQuickCountPlacardGatherDuration = Duration(milliseconds: 1400);

enum QuickCountCameraScanMode {
  /// Collect multiple barcodes, resolve part + MO/SO.
  placard,

  /// Stop on the first MO/SO-shaped barcode (local regex or server).
  orderRefOnly,
}

/*
 * Camera scanner for Quick Count that gathers barcodes across frames (placard)
 * or scans a single MO/SO code.
 */
class QuickCountCameraScannerPage extends StatefulWidget {
  const QuickCountCameraScannerPage({
    super.key,
    this.mode = QuickCountCameraScanMode.placard,
  });

  final QuickCountCameraScanMode mode;

  @override
  State<QuickCountCameraScannerPage> createState() =>
      _QuickCountCameraScannerPageState();
}

class _QuickCountCameraScannerPageState
    extends State<QuickCountCameraScannerPage> {
  late final MobileScannerController _controller;

  final Set<String> _rawBarcodes = {};
  final Set<String> _orderServerLookups = {};
  Uint8List? _latestJpegFrame;
  double? _ocrSuggestedQuantity;
  Timer? _gatherTimer;
  Timer? _ocrDebounce;
  bool _ocrInFlight = false;
  bool _finalizing = false;

  bool get _isPlacard => widget.mode == QuickCountCameraScanMode.placard;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      autoZoom: false,
      detectionSpeed: DetectionSpeed.normal,
      detectionTimeoutMs: 500,
      cameraResolution: const Size(1920, 1080),
      returnImage: _isPlacard,
    );
    WakelockPlus.enable();
  }

  @override
  void dispose() {
    _gatherTimer?.cancel();
    _ocrDebounce?.cancel();
    _controller.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_finalizing) {
      return;
    }

    if (_isPlacard && capture.image != null && capture.image!.isNotEmpty) {
      _latestJpegFrame = capture.image;
      _schedulePlacardOcr();
    }

    bool added = false;

    for (final Barcode code in capture.barcodes) {
      final String value = barcodeDecodedValue(code).trim();

      if (value.isEmpty) {
        continue;
      }

      if (_isPlacard) {
        final QuickCountPlacardQrFields? placardQr = parseQuickCountPlacardQr(
          value,
        );

        if (placardQr != null) {
          unawaited(_finalizePlacardQr(placardQr));
          return;
        }
      }

      if (_rawBarcodes.add(value)) {
        added = true;
      }
    }

    if (!added) {
      return;
    }

    if (!_isPlacard) {
      for (final String raw in _rawBarcodes) {
        final String normalized = normalizeQuickCountBarcode(raw);

        if (isQuickCountOrderRefBarcode(normalized)) {
          unawaited(_finishOrderRef(normalized));
          return;
        }

        if (_orderServerLookups.add(raw)) {
          unawaited(_lookupOrderOnServer(raw));
        }
      }

      return;
    }

    _gatherTimer?.cancel();
    _gatherTimer = Timer(
      kQuickCountPlacardGatherDuration,
      () => unawaited(_finalizePlacard()),
    );

    if (mounted) {
      setState(() {});
    }
  }

  void _schedulePlacardOcr() {
    _ocrDebounce?.cancel();
    _ocrDebounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(_runPlacardOcr());
    });
  }

  Future<void> _runPlacardOcr() async {
    if (_ocrInFlight || _finalizing || !_isPlacard) {
      return;
    }

    final Uint8List? frame = _latestJpegFrame;

    if (frame == null) {
      return;
    }

    _ocrInFlight = true;

    try {
      final double? qty = await recognizeQuickCountPlacardQuantityFromJpeg(
        frame,
      );

      if (qty != null && mounted && !_finalizing) {
        setState(() {
          _ocrSuggestedQuantity = qty;
        });
      }
    } finally {
      _ocrInFlight = false;
    }
  }

  Future<double?> _quantityForPlacardResult() async {
    if (_ocrSuggestedQuantity != null) {
      return _ocrSuggestedQuantity;
    }

    final Uint8List? frame = _latestJpegFrame;

    if (frame == null) {
      return null;
    }

    return recognizeQuickCountPlacardQuantityFromJpeg(frame);
  }

  Future<void> _readQtyFromPlacard() async {
    final double? qty = await _quantityForPlacardResult();

    if (qty != null && mounted && !_finalizing) {
      setState(() {
        _ocrSuggestedQuantity = qty;
      });
    }
  }

  Future<void> _lookupOrderOnServer(String raw) async {
    if (_finalizing) {
      return;
    }

    final String? ref = await resolveQuickCountOrderRef(raw);

    if (ref != null) {
      await _finishOrderRef(ref);
    }
  }

  Future<void> _finishOrderRef(String orderRef) async {
    if (_finalizing) {
      return;
    }

    _finalizing = true;
    _gatherTimer?.cancel();

    await _controller.stop();
    barcodeSuccessTone();

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop(orderRef);
  }

  Future<void> _finalizePlacardQr(QuickCountPlacardQrFields placardQr) async {
    if (_finalizing) {
      return;
    }

    _finalizing = true;
    _gatherTimer?.cancel();
    _ocrDebounce?.cancel();

    showLoadingOverlay();

    QuickCountScanResult? result;

    try {
      result = await resolveQuickCountFromPlacardQr(placardQr);
    } finally {
      hideLoadingOverlay();
    }

    await _completePlacardScan(result);
  }

  Future<void> _finalizePlacard() async {
    if (_finalizing) {
      return;
    }

    _finalizing = true;
    _gatherTimer?.cancel();

    showLoadingOverlay();

    QuickCountScanResult? result;

    double? suggestedQty;

    try {
      final results = await Future.wait([
        resolveQuickCountFromBarcodes(_rawBarcodes),
        _quantityForPlacardResult(),
      ]);
      result = results[0] as QuickCountScanResult?;
      suggestedQty = results[1] as double?;
    } finally {
      hideLoadingOverlay();
    }

    if (result != null &&
        result.suggestedQuantity == null &&
        suggestedQty != null) {
      result = QuickCountScanResult(
        partPk: result.partPk,
        unmatchedPartIpn: result.unmatchedPartIpn,
        orderRef: result.orderRef,
        partName: result.partName,
        suggestedQuantity: suggestedQty,
        highlightSuggestedQuantity: true,
        placardExtras: result.placardExtras,
      );
    }

    await _completePlacardScan(result);
  }

  Future<void> _completePlacardScan(QuickCountScanResult? result) async {
    await _controller.stop();

    if (!mounted) {
      return;
    }

    if (result == null) {
      barcodeFailureTone();
      showSnackIcon(L10().quickCountPlacardFailed, success: false);

      if (mounted) {
        setState(() {
          _finalizing = false;
          _rawBarcodes.clear();
          _gatherTimer = null;
        });
        await _controller.start();
      }

      return;
    }

    barcodeSuccessTone();
    Navigator.of(context).pop(result);
  }

  String _placardOverlayText() {
    String text = L10().quickCountPlacardGather(_rawBarcodes.length);

    if (_ocrSuggestedQuantity != null) {
      text =
          "$text\n${L10().quickCountPlacardQtyHint(_formatSuggestedQty(_ocrSuggestedQuantity!))}";
    }

    return text;
  }

  String _formatSuggestedQty(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final String title = _isPlacard
        ? L10().quickCountScanPart
        : L10().quickCountScanOrder;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_isPlacard)
            TextButton(
              onPressed: _finalizing
                  ? null
                  : () => unawaited(_readQtyFromPlacard()),
              child: Text(L10().quickCountReadQty),
            ),
          if (_isPlacard && _rawBarcodes.isNotEmpty)
            TextButton(
              onPressed: _finalizing ? null : () => _finalizePlacard(),
              child: Text(L10().quickCountPlacardDone),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final Size size = constraints.biggest;
          final Rect window = quickCountPlacardScanWindow(size);

          return Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                scanWindow: window,
                onDetect: _onDetect,
              ),
              Positioned.fromRect(
                rect: window,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _finalizing ? COLOR_WARNING : COLOR_ACTION,
                        width: 4,
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, left: 16, right: 16),
                    child: Material(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _isPlacard
                              ? _placardOverlayText()
                              : L10().quickCountScanOrder,
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
