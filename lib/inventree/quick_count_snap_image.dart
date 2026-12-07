/*
 * Prepare placard JPEG uploads: square center cover, no downscale, ~0.95 quality.
 */

import "dart:io";
import "dart:typed_data";

import "package:image/image.dart" as img;
import "package:path_provider/path_provider.dart";

const int kPlacardUploadJpegQuality = 95;

class PlacardPreparedUpload {
  const PlacardPreparedUpload({
    required this.file,
    required this.width,
    required this.height,
  });

  final File file;
  final int width;
  final int height;
}

/// Center-crop to square, then encode JPEG without resizing pixels.
Future<PlacardPreparedUpload> preparePlacardUploadJpegFile(
  Uint8List sourceBytes, {
  String? basename,
}) async {
  final img.Image? decoded = img.decodeImage(sourceBytes);

  if (decoded == null) {
    final File file = await _writeTempJpeg(sourceBytes, basename: basename);

    return PlacardPreparedUpload(file: file, width: 0, height: 0);
  }

  final int side = decoded.width < decoded.height
      ? decoded.width
      : decoded.height;
  final int left = ((decoded.width - side) / 2).floor();
  final int top = ((decoded.height - side) / 2).floor();

  final img.Image square = img.copyCrop(
    decoded,
    x: left,
    y: top,
    width: side,
    height: side,
  );

  final List<int> jpeg = img.encodeJpg(
    square,
    quality: kPlacardUploadJpegQuality,
  );

  final File file = await _writeTempJpeg(
    Uint8List.fromList(jpeg),
    basename: basename,
  );

  return PlacardPreparedUpload(file: file, width: side, height: side);
}

Future<File> _writeTempJpeg(Uint8List bytes, {String? basename}) async {
  final Directory dir = await getTemporaryDirectory();
  final String name =
      basename ?? "placard_${DateTime.now().microsecondsSinceEpoch}.jpg";
  final File file = File("${dir.path}/$name");
  await file.writeAsBytes(bytes, flush: true);

  return file;
}
