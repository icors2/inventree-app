/*
 * Display helpers shared by Quick Count Find / Count tabs.
 */

import "package:inventree/inventree/part.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";

/// Part fields parsed from a nested `part` object in API / read-placard JSON.
class QuickCountPartJsonFields {
  const QuickCountPartJsonFields({this.pk, this.ipn, this.name});

  final int? pk;
  final String? ipn;
  final String? name;
}

int? _quickCountPartPkFromDynamic(dynamic raw) {
  if (raw is int) {
    return raw;
  }

  if (raw is num) {
    return raw.toInt();
  }

  if (raw is String) {
    return int.tryParse(raw.trim());
  }

  return null;
}

String? _quickCountPartStringFromMap(Map<String, dynamic> part, String key) {
  if (part.containsKey(key)) {
    final String? value = part[key]?.toString().trim();

    if (value != null && value.isNotEmpty) {
      return value;
    }
  }

  for (final MapEntry<String, dynamic> entry in part.entries) {
    if (entry.key.toLowerCase() == key.toLowerCase()) {
      final String? value = entry.value?.toString().trim();

      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
  }

  return null;
}

final RegExp _quickCountPartPkFallbackLabel = RegExp(r"^#\d+$");

/// True when the UI should fetch a real IPN/name instead of showing this label.
bool quickCountPartDisplayLabelNeedsResolve(String label) {
  final String trimmed = label.trim();

  if (trimmed.isEmpty) {
    return true;
  }

  return _quickCountPartPkFallbackLabel.hasMatch(trimmed);
}

QuickCountPartJsonFields quickCountPartFieldsFromJson(
  Map<String, dynamic>? part,
) {
  if (part == null) {
    return const QuickCountPartJsonFields();
  }

  final int? pk = _quickCountPartPkFromDynamic(part["pk"]);

  Map<String, dynamic>? instance;

  final dynamic instanceRaw = part["instance"];

  if (instanceRaw is Map) {
    instance = Map<String, dynamic>.from(instanceRaw);
  }

  String? ipn = _quickCountPartStringFromMap(part, "IPN");
  String? name =
      _quickCountPartStringFromMap(part, "full_name") ??
      _quickCountPartStringFromMap(part, "name");
  if (instance != null) {
    ipn ??= _quickCountPartStringFromMap(instance, "IPN");
    name ??=
        _quickCountPartStringFromMap(instance, "full_name") ??
        _quickCountPartStringFromMap(instance, "name");
  }

  name ??= ipn;

  return QuickCountPartJsonFields(pk: pk, ipn: ipn, name: name);
}

/// Resolves a user-facing part label, fetching the part when JSON omitted IPN/name.
Future<String> resolveQuickCountPartDisplayLabel({
  int? partPk,
  String? partIpn,
  String? partName,
}) async {
  final String fromPayload = quickCountPartPrimaryLabel(
    partIpn ?? "",
    partName ?? "",
  );

  if (fromPayload.isNotEmpty &&
      !quickCountPartDisplayLabelNeedsResolve(fromPayload)) {
    return fromPayload;
  }

  if (partPk == null || partPk <= 0) {
    return "";
  }

  final dynamic part = await InvenTreePart().get(partPk);

  if (part is InvenTreePart) {
    final String ipn = part.IPN.trim();

    if (ipn.isNotEmpty) {
      return ipn;
    }

    final String name = part.fullname.trim();

    if (name.isNotEmpty) {
      return name;
    }
  }

  return "#$partPk";
}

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
