/*
 * Helpers aligned with camera package CameraPreview (0.11.x) layout.
 */

/// Width-to-height ratio used by [CameraPreview] for the given sensor aspect
/// ratio and device orientation (see camera_preview.dart).
double quickCountCameraPreviewDisplayAspectRatio({
  required double controllerAspectRatio,
  required bool isLandscapeOrientation,
}) {
  return isLandscapeOrientation
      ? controllerAspectRatio
      : 1 / controllerAspectRatio;
}
