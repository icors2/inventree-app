/*
 * Shared placard / multi-barcode gather logic for inline and full-screen scanners.
 */

import "dart:async";
import "dart:typed_data";

import "package:mobile_scanner/mobile_scanner.dart";

import "package:inventree/barcode/quick_count_placard_ocr.dart";
import "package:inventree/barcode/scan_selection.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_placard_qr.dart";

/// How long to keep collecting barcodes before resolving a placard scan.
const Duration kQuickCountPlacardGatherDuration = Duration(milliseconds: 1400);

typedef QuickCountPlacardScanLoadingHandler = void Function(bool visible);

/// Placard-mode barcode gather state machine (structured QR, multi-barcode, OCR qty).
class QuickCountPlacardBarcodeScanSession {
  QuickCountPlacardBarcodeScanSession({
    required this.onResolved,
    required this.onFailed,
    required this.onStateChanged,
    this.onLoadingChanged,
  });

  final Future<void> Function(QuickCountScanResult result) onResolved;
  final Future<void> Function() onFailed;
  final void Function() onStateChanged;
  final QuickCountPlacardScanLoadingHandler? onLoadingChanged;

  final Set<String> rawBarcodes = {};
  Uint8List? latestJpegFrame;
  double? ocrSuggestedQuantity;
  Timer? gatherTimer;
  Timer? ocrDebounce;
  bool ocrInFlight = false;
  bool finalizing = false;
  bool paused = false;

  int get barcodeCount => rawBarcodes.length;

  void dispose() {
    gatherTimer?.cancel();
    ocrDebounce?.cancel();
  }

  void pause() {
    paused = true;
    gatherTimer?.cancel();
    ocrDebounce?.cancel();
    onStateChanged();
  }

  void resume() {
    if (!paused) {
      return;
    }

    paused = false;
    resetGather();
    onStateChanged();
  }

  void resetGather() {
    rawBarcodes.clear();
    latestJpegFrame = null;
    ocrSuggestedQuantity = null;
    gatherTimer?.cancel();
    gatherTimer = null;
    ocrDebounce?.cancel();
    finalizing = false;
    onStateChanged();
  }

  void onDetect(BarcodeCapture capture) {
    if (finalizing || paused) {
      return;
    }

    if (capture.image != null && capture.image!.isNotEmpty) {
      latestJpegFrame = capture.image;
      _schedulePlacardOcr();
    }

    bool added = false;

    for (final Barcode code in capture.barcodes) {
      final String value = barcodeDecodedValue(code).trim();

      if (value.isEmpty) {
        continue;
      }

      final QuickCountPlacardQrFields? placardQr = parseQuickCountPlacardQr(
        value,
      );

      if (placardQr != null) {
        unawaited(_finalizePlacardQr(placardQr));
        return;
      }

      if (rawBarcodes.add(value)) {
        added = true;
      }
    }

    if (!added) {
      return;
    }

    gatherTimer?.cancel();
    gatherTimer = Timer(
      kQuickCountPlacardGatherDuration,
      () => unawaited(finalizePlacard()),
    );
    onStateChanged();
  }

  void _schedulePlacardOcr() {
    ocrDebounce?.cancel();
    ocrDebounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(_runPlacardOcr());
    });
  }

  Future<void> _runPlacardOcr() async {
    if (ocrInFlight || finalizing || paused) {
      return;
    }

    final Uint8List? frame = latestJpegFrame;

    if (frame == null) {
      return;
    }

    ocrInFlight = true;

    try {
      final double? qty = await recognizeQuickCountPlacardQuantityFromJpeg(
        frame,
      );

      if (qty != null && !finalizing && !paused) {
        ocrSuggestedQuantity = qty;
        onStateChanged();
      }
    } finally {
      ocrInFlight = false;
    }
  }

  Future<double?> quantityForPlacardResult() async {
    if (ocrSuggestedQuantity != null) {
      return ocrSuggestedQuantity;
    }

    final Uint8List? frame = latestJpegFrame;

    if (frame == null) {
      return null;
    }

    return recognizeQuickCountPlacardQuantityFromJpeg(frame);
  }

  Future<void> readQtyFromPlacard() async {
    final double? qty = await quantityForPlacardResult();

    if (qty != null && !finalizing && !paused) {
      ocrSuggestedQuantity = qty;
      onStateChanged();
    }
  }

  Future<void> _finalizePlacardQr(QuickCountPlacardQrFields placardQr) async {
    if (finalizing || paused) {
      return;
    }

    finalizing = true;
    gatherTimer?.cancel();
    ocrDebounce?.cancel();
    onStateChanged();

    onLoadingChanged?.call(true);

    QuickCountScanResult? result;

    try {
      result = await resolveQuickCountFromPlacardQr(placardQr);
    } finally {
      onLoadingChanged?.call(false);
    }

    await _completePlacardScan(result);
  }

  Future<void> finalizePlacard() async {
    if (finalizing || paused) {
      return;
    }

    finalizing = true;
    gatherTimer?.cancel();
    onStateChanged();

    onLoadingChanged?.call(true);

    QuickCountScanResult? result;
    double? suggestedQty;

    try {
      final results = await Future.wait([
        resolveQuickCountFromBarcodes(rawBarcodes),
        quantityForPlacardResult(),
      ]);
      result = results[0] as QuickCountScanResult?;
      suggestedQty = results[1] as double?;
    } finally {
      onLoadingChanged?.call(false);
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
    if (result == null) {
      finalizing = false;
      rawBarcodes.clear();
      gatherTimer = null;
      onStateChanged();
      await onFailed();
      return;
    }

    paused = true;
    await onResolved(result);
    finalizing = false;
    onStateChanged();
  }
}
