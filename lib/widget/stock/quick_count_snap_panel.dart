import "dart:io";

import "package:camera/camera.dart";
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/inventree/app_route_observer.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/quick_count_snap_image.dart";
import "package:inventree/l10.dart";

typedef QuickCountSnapComplete =
    void Function(File uploadFile, int width, int height);

bool _skipLiveCameraInitForTests() {
  return !kIsWeb && Platform.environment.containsKey("FLUTTER_TEST");
}

/*
 * High-resolution placard snap (square cover JPEG) for read-placard uploads.
 */
class QuickCountSnapPanel extends StatefulWidget {
  const QuickCountSnapPanel({
    super.key,
    required this.expect,
    required this.busy,
    required this.onSnapComplete,
    required this.onRetake,
    this.previewFile,
    this.onlyFillEmptyRetake = false,
  });

  final QuickCountReadPlacardExpect expect;
  final bool busy;
  final QuickCountSnapComplete onSnapComplete;
  final VoidCallback onRetake;
  final File? previewFile;
  final bool onlyFillEmptyRetake;

  @override
  State<QuickCountSnapPanel> createState() => _QuickCountSnapPanelState();
}

class _QuickCountSnapPanelState extends State<QuickCountSnapPanel>
    with WidgetsBindingObserver, RouteAware {
  CameraController? _camera;
  bool _initializing = true;
  String? _initError;
  bool _routeSubscribed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.previewFile == null) {
      if (_skipLiveCameraInitForTests()) {
        _initializing = false;
      } else {
        _initCamera();
      }
    } else {
      _initializing = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final ModalRoute<void>? route = ModalRoute.of(context);
    // Subscribe to the enclosing page route (e.g. Quick Count). Pushed barcode
    // routes (MaterialPageRoute / PageRouteBuilder) trigger didPushNext/didPopNext.
    if (route is PageRoute) {
      if (_routeSubscribed) {
        inventreeRouteObserver.unsubscribe(this);
      }
      inventreeRouteObserver.subscribe(this, route);
      _routeSubscribed = true;
    }
  }

  @override
  void didUpdateWidget(QuickCountSnapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.previewFile != null && widget.previewFile == null) {
      _initCamera();
    }
  }

  @override
  void didPushNext() {
    _releaseCamera();
  }

  @override
  void didPopNext() {
    _restartLivePreview();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.previewFile != null) {
      return;
    }

    if (state == AppLifecycleState.resumed) {
      _restartLivePreview();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _releaseCamera();
    }
  }

  Future<void> _releaseCamera() async {
    if (widget.previewFile != null) {
      return;
    }

    final CameraController? existing = _camera;
    _camera = null;

    if (existing != null) {
      await existing.dispose();
    }

    if (mounted && widget.previewFile == null) {
      setState(() {
        _initializing = true;
        _initError = null;
      });
    }
  }

  Future<void> _restartLivePreview() async {
    if (widget.previewFile != null || !mounted) {
      return;
    }

    await _releaseCamera();
    await _initCamera();
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _initError = null;
    });

    try {
      final List<CameraDescription> cameras = await availableCameras();
      final CameraDescription back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final CameraController controller = CameraController(
        back,
        ResolutionPreset.max,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();
      await _camera?.dispose();
      _camera = controller;
    } catch (e) {
      _initError = e.toString();
    }

    if (mounted) {
      setState(() {
        _initializing = false;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_routeSubscribed) {
      inventreeRouteObserver.unsubscribe(this);
    }
    _camera?.dispose();
    super.dispose();
  }

  String _snapLabel() {
    return switch (widget.expect) {
      QuickCountReadPlacardExpect.placard => L10().quickCountSnapPlacard,
      QuickCountReadPlacardExpect.location => L10().quickCountSnapLocation,
      QuickCountReadPlacardExpect.order => L10().quickCountSnapOrder,
      QuickCountReadPlacardExpect.qty => L10().quickCountSnapQty,
      QuickCountReadPlacardExpect.part => L10().quickCountSnapPlacard,
    };
  }

  Future<void> _performSnap() async {
    final CameraController? camera = _camera;

    if (camera == null || !camera.value.isInitialized) {
      return;
    }

    try {
      final XFile shot = await camera.takePicture();
      final File raw = File(shot.path);
      final List<int> bytes = await raw.readAsBytes();
      final PlacardPreparedUpload prepared = await preparePlacardUploadJpegFile(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      );

      mergeQuickCountSnapClientMeta({
        "scanTarget": widget.expect.wire,
        "capturePath": "camera_takePicture",
        "sourceBytes": bytes.length,
        "uploadBytes": await prepared.file.length(),
        "uploadWidth": prepared.width,
        "uploadHeight": prepared.height,
      });

      widget.onSnapComplete(prepared.file, prepared.width, prepared.height);

      try {
        await raw.delete();
      } catch (_) {}
    } catch (_) {
      // Caller shows errors from read-placard; silent here.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.previewFile != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              widget.previewFile!,
              height: 240,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.busy
                      ? null
                      : () {
                          widget.onRetake();
                        },
                  icon: const Icon(TablerIcons.camera_rotate),
                  label: Text(L10().quickCountRetakePhoto),
                ),
              ),
            ],
          ),
          if (widget.onlyFillEmptyRetake)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                L10().quickCountRetakeFillEmptyHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      );
    }

    if (_initializing) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_initError != null || _camera == null) {
      return Text(L10().quickCountCameraUnavailable);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // CameraPreview already wraps the stream in an orientation-aware
              // AspectRatio; do not add another AspectRatio here.
              final double maxPreviewHeight =
                  MediaQuery.sizeOf(context).height * 0.55;

              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth,
                  maxHeight: maxPreviewHeight,
                ),
                child: CameraPreview(_camera!),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: widget.busy ? null : () => _performSnap(),
          icon: const Icon(TablerIcons.camera),
          label: Text(_snapLabel()),
        ),
      ],
    );
  }
}
