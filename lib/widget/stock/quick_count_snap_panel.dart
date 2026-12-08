import "dart:io";
import "dart:typed_data";

import "package:camera/camera.dart";
import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/inventree/quick_count_snap_image.dart";
import "package:inventree/l10.dart";

typedef QuickCountSnapComplete =
    void Function(File uploadFile, int width, int height);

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

class _QuickCountSnapPanelState extends State<QuickCountSnapPanel> {
  CameraController? _camera;
  bool _initializing = true;
  String? _initError;

  @override
  void initState() {
    super.initState();
    if (widget.previewFile == null) {
      _initCamera();
    } else {
      _initializing = false;
    }
  }

  @override
  void didUpdateWidget(QuickCountSnapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.previewFile != null && widget.previewFile == null) {
      _initCamera();
    }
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
