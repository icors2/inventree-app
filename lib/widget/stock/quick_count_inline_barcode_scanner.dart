import "dart:async";
import "dart:io";

import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";
import "package:mobile_scanner/mobile_scanner.dart";

import "package:inventree/app_colors.dart";
import "package:inventree/barcode/scan_selection.dart"
    show barcodeDecodedValue, quickCountPlacardScanWindow;
import "package:inventree/barcode/tones.dart";
import "package:inventree/inventree/app_route_observer.dart";
import "package:inventree/inventree/quick_count.dart";
import "package:inventree/inventree/quick_count_placard_scan_session.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/snacks.dart";

@visibleForTesting
bool quickCountInlineBarcodeScannerSkipHardwareInit =
    !kIsWeb && Platform.environment.containsKey("FLUTTER_TEST");

bool _skipInlineScannerForTests() {
  return quickCountInlineBarcodeScannerSkipHardwareInit;
}

typedef QuickCountInlineScanResultHandler =
    Future<void> Function(QuickCountScanResult scan);

typedef QuickCountInlineMobileScannerBuilder =
    Widget Function(
      BuildContext context, {
      required MobileScannerController controller,
      required Rect scanWindow,
      required void Function(BarcodeCapture capture) onDetect,
      required Widget Function(BuildContext, MobileScannerException)
      errorBuilder,
      WidgetBuilder? placeholderBuilder,
    });

@visibleForTesting
typedef QuickCountInlineScannerControllerFactory =
    MobileScannerController Function();

@visibleForTesting
QuickCountInlineScannerControllerFactory?
quickCountInlineScannerControllerFactory;

/// What the inline scanner resolves after a successful read.
enum QuickCountInlineBarcodeScannerPurpose {
  /// Multi-barcode placard gather (Count tab).
  placard,

  /// Single stock-location barcode / QR (Move Location tab).
  location,
}

typedef QuickCountInlineLocationBarcodeHandler =
    Future<void> Function(String barcode);

/// Inline live barcode / placard QR preview for the Count tab (barcode scan mode).
class QuickCountInlineBarcodeScannerPanel extends StatefulWidget {
  const QuickCountInlineBarcodeScannerPanel({
    super.key,
    required this.active,
    required this.busy,
    required this.onOpenFullScreen,
    this.purpose = QuickCountInlineBarcodeScannerPurpose.placard,
    this.onScanResult,
    this.onLocationBarcode,
    this.resumeScanNonce = 0,
    @visibleForTesting this.mobileScannerBuilder,
  }) : assert(
         purpose == QuickCountInlineBarcodeScannerPurpose.placard
             ? onScanResult != null
             : onLocationBarcode != null,
       );

  /// False when another tab is selected, camera snap mode is active, or lifecycle paused.
  final bool active;
  final bool busy;
  final QuickCountInlineBarcodeScannerPurpose purpose;
  final QuickCountInlineScanResultHandler? onScanResult;
  final QuickCountInlineLocationBarcodeHandler? onLocationBarcode;
  final VoidCallback onOpenFullScreen;

  /// Increment to request resuming detection after a successful scan.
  final int resumeScanNonce;

  @visibleForTesting
  final QuickCountInlineMobileScannerBuilder? mobileScannerBuilder;

  @override
  State<QuickCountInlineBarcodeScannerPanel> createState() =>
      _QuickCountInlineBarcodeScannerPanelState();
}

class _QuickCountInlineBarcodeScannerPanelState
    extends State<QuickCountInlineBarcodeScannerPanel>
    with WidgetsBindingObserver, RouteAware {
  MobileScannerController? _controller;
  late QuickCountPlacardBarcodeScanSession _session;
  bool _routeSubscribed = false;
  int _lastResumeNonce = 0;
  bool _restartingScanner = false;
  bool _locationPaused = false;
  bool _locationProcessing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = QuickCountPlacardBarcodeScanSession(
      onResolved: _onPlacardResolved,
      onFailed: _onPlacardFailed,
      onStateChanged: () {
        if (mounted) {
          setState(() {});
        }
      },
    );

    if (!_skipInlineScannerForTests() && widget.active) {
      unawaited(_startScanner());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final ModalRoute<void>? route = ModalRoute.of(context);

    if (route is PageRoute) {
      if (_routeSubscribed) {
        inventreeRouteObserver.unsubscribe(this);
      }
      inventreeRouteObserver.subscribe(this, route);
      _routeSubscribed = true;
    }
  }

  @override
  void didUpdateWidget(
    covariant QuickCountInlineBarcodeScannerPanel oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (widget.active && !oldWidget.active) {
      unawaited(_startScanner());
    } else if (!widget.active && oldWidget.active) {
      unawaited(_stopScanner());
    }

    if (widget.resumeScanNonce != _lastResumeNonce &&
        widget.resumeScanNonce != oldWidget.resumeScanNonce) {
      _lastResumeNonce = widget.resumeScanNonce;
      if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.placard) {
        _session.resume();
      } else {
        _locationPaused = false;
        _locationProcessing = false;
      }
      if (widget.active) {
        unawaited(_resumeDetectionIfAttached());
      }
    }
  }

  @override
  void didPushNext() {
    unawaited(_pauseDetection());
  }

  @override
  void didPopNext() {
    if (widget.active) {
      unawaited(_resumeDetectionIfAttached());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.active) {
      return;
    }

    if (state == AppLifecycleState.resumed) {
      unawaited(_resumeDetectionIfAttached());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_pauseDetection());
    }
  }

  Future<void> _pauseDetection() async {
    final MobileScannerController? controller = _controller;
    if (controller == null) {
      return;
    }

    try {
      await controller.stop();
    } catch (_) {}
  }

  Future<void> _resumeDetectionIfAttached() async {
    final MobileScannerController? controller = _controller;
    if (controller == null || _scannerPaused || !widget.active) {
      return;
    }

    try {
      if (!controller.value.isRunning) {
        await controller.start();
      }
    } catch (_) {}
  }

  Future<void> _startScanner() async {
    if (_skipInlineScannerForTests() || !widget.active) {
      return;
    }

    if (_restartingScanner) {
      return;
    }

    _restartingScanner = true;
    final MobileScannerController? existing = _controller;

    if (mounted) {
      setState(() {
        _controller = null;
      });
    }

    try {
      await existing?.stop();
    } catch (_) {}
    await existing?.dispose();

    if (!mounted || !widget.active) {
      _restartingScanner = false;
      return;
    }

    final MobileScannerController next =
        quickCountInlineScannerControllerFactory?.call() ??
        MobileScannerController(
          autoZoom: false,
          detectionSpeed: DetectionSpeed.normal,
          detectionTimeoutMs: 500,
          cameraResolution: const Size(1920, 1080),
          returnImage: true,
        );

    if (mounted) {
      setState(() {
        _controller = next;
      });
    } else {
      await next.dispose();
    }

    _restartingScanner = false;
  }

  Future<void> _stopScanner() async {
    final MobileScannerController? existing = _controller;
    _controller = null;

    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.placard) {
      _session.pause();
    } else {
      _locationPaused = true;
      _locationProcessing = false;
    }

    if (existing != null) {
      try {
        await existing.stop();
      } catch (_) {}
      await existing.dispose();
    }

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _onPlacardResolved(QuickCountScanResult result) async {
    await _pauseDetection();
    barcodeSuccessTone();
    await widget.onScanResult!(result);
  }

  Future<void> _onLocationBarcode(String value) async {
    if (_locationProcessing || _locationPaused) {
      return;
    }

    _locationProcessing = true;

    try {
      await _pauseDetection();
      await widget.onLocationBarcode!(value);
      _locationPaused = true;
    } finally {
      _locationProcessing = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _onLocationDetect(BarcodeCapture capture) {
    if (_locationProcessing || _locationPaused) {
      return;
    }

    for (final Barcode code in capture.barcodes) {
      final String value = barcodeDecodedValue(code).trim();

      if (value.isNotEmpty) {
        unawaited(_onLocationBarcode(value));
        return;
      }
    }
  }

  Future<void> _onPlacardFailed() async {
    barcodeFailureTone();
    showSnackIcon(L10().quickCountPlacardFailed, success: false);

    if (widget.active) {
      await _resumeDetectionIfAttached();
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      _onLocationDetect(capture);
    } else {
      _session.onDetect(capture);
    }
  }

  bool get _scannerPaused {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      return _locationPaused;
    }

    return _session.paused;
  }

  void _resumeAfterPause() {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      _locationPaused = false;
    } else {
      _session.resume();
    }

    unawaited(_resumeDetectionIfAttached());
    setState(() {});
  }

  String _overlayText() {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      return _locationPaused
          ? L10().quickCountBarcodeScanNext
          : L10().barcodeScanLocation;
    }

    if (_session.paused) {
      return L10().quickCountBarcodeScanNext;
    }

    String text = L10().quickCountPlacardGather(_session.barcodeCount);

    if (_session.ocrSuggestedQuantity != null) {
      final double value = _session.ocrSuggestedQuantity!;
      final String qtyLabel = value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toString();
      text = "$text\n${L10().quickCountPlacardQtyHint(qtyLabel)}";
    }

    return text;
  }

  String _placeholderDetailText() {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      return L10().barcodeScanLocation;
    }

    return L10().quickCountBarcodeScanDetail;
  }

  String _fullScreenButtonLabel() {
    if (widget.purpose == QuickCountInlineBarcodeScannerPurpose.location) {
      return L10().barcodeScanLocation;
    }

    return L10().quickCountBarcodeScanPlacard;
  }

  Widget _scannerError(BuildContext context, MobileScannerException error) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                L10().quickCountCameraUnavailable,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: widget.busy
                    ? null
                    : () => unawaited(_startScanner()),
                icon: const Icon(TablerIcons.refresh),
                label: Text(L10().refresh),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileScanner({
    required BuildContext context,
    required MobileScannerController scannerController,
    required Rect window,
  }) {
    final QuickCountInlineMobileScannerBuilder? builder =
        widget.mobileScannerBuilder;

    if (builder != null) {
      return builder(
        context,
        controller: scannerController,
        scanWindow: window,
        onDetect: _onDetect,
        errorBuilder: _scannerError,
        placeholderBuilder: (context) =>
            const Center(child: CircularProgressIndicator()),
      );
    }

    return MobileScanner(
      controller: scannerController,
      scanWindow: window,
      onDetect: _onDetect,
      useAppLifecycleState: false,
      errorBuilder: _scannerError,
      placeholderBuilder: (context) =>
          const Center(child: CircularProgressIndicator()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_routeSubscribed) {
      inventreeRouteObserver.unsubscribe(this);
    }
    _session.dispose();
    final MobileScannerController? controller = _controller;
    _controller = null;
    unawaited(controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double maxPreviewHeight = MediaQuery.sizeOf(context).height * 0.55;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxPreviewHeight),
            child: _buildPreviewBody(context),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (_scannerPaused)
              Expanded(
                child: FilledButton.tonal(
                  onPressed: widget.busy ? null : _resumeAfterPause,
                  child: Text(L10().quickCountBarcodeScanNext),
                ),
              ),
            if (_scannerPaused) const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: widget.busy ? null : widget.onOpenFullScreen,
                icon: const Icon(TablerIcons.arrows_maximize),
                label: Text(_fullScreenButtonLabel()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewBody(BuildContext context) {
    if (_skipInlineScannerForTests() || !widget.active || _controller == null) {
      return SizedBox(
        height: 200,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _placeholderDetailText(),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        ),
      );
    }

    final MobileScannerController scannerController = _controller!;

    return AspectRatio(
      aspectRatio: 3 / 4,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Size size = constraints.biggest;
          final Rect window = quickCountPlacardScanWindow(size);

          return Stack(
            fit: StackFit.expand,
            children: [
              _buildMobileScanner(
                context: context,
                scannerController: scannerController,
                window: window,
              ),
              Positioned.fill(
                child: _scannerPaused
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.busy ? null : _resumeAfterPause,
                        child: Container(
                          color: Colors.black54,
                          alignment: Alignment.center,
                          child: Text(
                            L10().quickCountBarcodeScanNext,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(color: Colors.white),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              Positioned.fromRect(
                rect: window,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color:
                            widget.purpose ==
                                    QuickCountInlineBarcodeScannerPurpose
                                        .placard &&
                                _session.finalizing
                            ? COLOR_WARNING
                            : COLOR_ACTION,
                        width: 3,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                top: 8,
                child: Material(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _overlayText(),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      textAlign: TextAlign.center,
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
