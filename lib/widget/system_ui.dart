import "dart:io";

import "package:flutter/material.dart";
import "package:flutter/services.dart";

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

/// [Scaffold] body wrapper: keep the app bar edge-to-edge, inset bottom content.
Widget inventreeScaffoldBodyInsets(Widget child, {bool insetBottom = true}) {
  return SafeArea(top: false, bottom: insetBottom, child: child);
}

/// Bottom navigation / [BottomAppBar] inset above the system gesture area.
Widget inventreeBottomNavigationInsets(Widget child) {
  return SafeArea(top: false, left: false, right: false, child: child);
}
