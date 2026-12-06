/*
 * Parse placard quantity from on-device OCR text (Quick Count).
 */

/// Tolerant match for the first quantity after a QTY label (not OF / NEXT OP).
final RegExp quickCountPlacardQtyPattern = RegExp(
  r"Q\s*T\s*Y\s*[:.]?\s*([0-9OlI]{1,6})",
  caseSensitive: false,
);

/// Fix common OCR digit confusions inside a captured quantity token.
String normalizeQuickCountPlacardQtyToken(String raw) {
  final StringBuffer out = StringBuffer();

  for (final int codeUnit in raw.runes) {
    final String char = String.fromCharCode(codeUnit);

    if (char == "O" || char == "o") {
      out.write("0");
    } else if (char == "l" || char == "I") {
      out.write("1");
    } else {
      out.write(char);
    }
  }

  return out.toString();
}

/// Returns a positive quantity when OCR text contains a QTY line, else null.
double? parseQuickCountPlacardQuantity(String ocrText) {
  if (ocrText.trim().isEmpty) {
    return null;
  }

  final RegExpMatch? match = quickCountPlacardQtyPattern.firstMatch(ocrText);

  if (match == null) {
    return null;
  }

  final String digits = normalizeQuickCountPlacardQtyToken(
    match.group(1) ?? "",
  );

  if (digits.isEmpty || !RegExp(r"^\d+$").hasMatch(digits)) {
    return null;
  }

  final double? value = double.tryParse(digits);

  if (value == null || value <= 0 || value > 999999) {
    return null;
  }

  return value;
}
