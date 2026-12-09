import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/app_colors.dart";

Widget quickCountWarningRow(BuildContext context, String warningText) {
  final Color orange = COLOR_WARNING;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(TablerIcons.alert_triangle, size: 18, color: orange),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          warningText,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: orange),
        ),
      ),
    ],
  );
}

InputDecoration quickCountInputDecoration(
  BuildContext context, {
  required String labelText,
  String? helperText,
  String? warningText,
  Widget? suffixIcon,
}) {
  final bool warn = warningText != null && warningText.isNotEmpty;

  return InputDecoration(
    labelText: labelText,
    suffixIcon: suffixIcon,
    helper: warn
        ? quickCountWarningRow(context, warningText)
        : (helperText != null && helperText.isNotEmpty
              ? Text(helperText)
              : null),
    helperMaxLines: warn ? 4 : 2,
  );
}
