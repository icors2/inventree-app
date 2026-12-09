import "dart:io";

import "package:flutter/material.dart";
import "package:flutter/services.dart";

/// Optional [RouteSettings.arguments] marker on full-bleed camera/barcode routes.
const Object inventreeFullBleedRouteMarker = Object();

bool inventreeRouteIsFullBleed(RouteSettings? settings) {
  return settings?.arguments == inventreeFullBleedRouteMarker;
}

/// Android 15+ / SDK 36 draws behind the system bars; call once at startup.
void configurePlatformSystemUi() {
  if (!Platform.isAndroid) {
    return;
  }

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );
}

/// Bottom inset for system navigation (home/back/gesture bar).
double inventreeSystemNavigationBottomInset(BuildContext context) {
  return MediaQuery.viewPaddingOf(context).bottom;
}

/// [Scaffold] body wrapper: keep the app bar edge-to-edge, inset scrollable content.
Widget inventreeScaffoldBodyInsets(Widget child, {bool insetBottom = true}) {
  if (!insetBottom) {
    return child;
  }

  return SafeArea(top: false, bottom: true, child: child);
}

/// Bottom navigation / [BottomAppBar] inset above the system gesture area.
Widget inventreeBottomNavigationInsets(Widget child) {
  return SafeArea(top: false, left: false, right: false, child: child);
}

/// Keep dialog / bottom-sheet actions above the system navigation bar.
Widget inventreeInsetDialog(Widget dialog) {
  return Builder(
    builder: (BuildContext context) {
      final double bottom = inventreeSystemNavigationBottomInset(context);

      if (bottom <= 0) {
        return dialog;
      }

      return Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: dialog,
      );
    },
  );
}
