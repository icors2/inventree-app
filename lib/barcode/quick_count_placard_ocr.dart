/*
 * On-device placard OCR for Quick Count quantity (google_mlkit_text_recognition).
 */

import "dart:io";

import "package:flutter/foundation.dart";
import "package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart";
import "package:path_provider/path_provider.dart";

import "package:inventree/inventree/quick_count_placard_qty.dart";

/// Run Latin script OCR on a JPEG camera frame and parse placard QTY, if present.
///
/// Returns null on failure or when no QTY line is found (no UI errors).
Future<double?> recognizeQuickCountPlacardQuantityFromJpeg(
  Uint8List jpegBytes,
) async {
  if (kIsWeb || jpegBytes.isEmpty) {
    return null;
  }

  TextRecognizer? recognizer;
  File? tempFile;

  try {
    final Directory dir = await getTemporaryDirectory();
    tempFile = File(
      "${dir.path}/quick_count_placard_${DateTime.now().microsecondsSinceEpoch}.jpg",
    );
    await tempFile.writeAsBytes(jpegBytes, flush: true);

    final InputImage image = InputImage.fromFilePath(tempFile.path);
    recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final RecognizedText result = await recognizer.processImage(image);

    return parseQuickCountPlacardQuantity(result.text);
  } catch (_) {
    return null;
  } finally {
    await recognizer?.close();
    try {
      await tempFile?.delete();
    } catch (_) {}
  }
}
