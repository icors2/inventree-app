/*
 * Display helpers shared by Quick Count Find / Count tabs.
 */

import "package:inventree/inventree/quick_count_plugin_api.dart";

String quickCountPartPrimaryLabel(String ipn, String name) {
  final String trimmedIpn = ipn.trim();
  final String trimmedName = name.trim();

  if (trimmedIpn.isNotEmpty) {
    return trimmedIpn;
  }

  return trimmedName;
}

String quickCountMoveLocationLabel(QuickCountMoveLocationInfo info) {
  if (info.path.trim().isNotEmpty) {
    return info.path;
  }

  return info.name;
}
