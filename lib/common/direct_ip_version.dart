import 'dart:convert';

import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';
import 'package:rust_api/rust_api.dart';

typedef DirectIpVersionResult = ({
  Map<String, dynamic> config,
  String? outboundName,
  Set<String> rewrittenGroups,
});

@immutable
class ActiveDirectOutboundSnapshot {
  const ActiveDirectOutboundSnapshot({
    required this.profileId,
    required this.outboundName,
    this.rewrittenGroups = const {},
  });

  final int profileId;
  final String outboundName;
  final Set<String> rewrittenGroups;

  bool appliesToProfile(int? targetProfileId) =>
      targetProfileId == null || profileId == targetProfileId;

  @override
  bool operator ==(Object other) =>
      other is ActiveDirectOutboundSnapshot &&
      other.profileId == profileId &&
      other.outboundName == outboundName &&
      setEquals(other.rewrittenGroups, rewrittenGroups);

  @override
  int get hashCode => Object.hash(
    profileId,
    outboundName,
    Object.hashAllUnordered(rewrittenGroups),
  );
}

String? directOutboundBaseName(IpVersion? version) {
  return switch (version) {
    IpVersion.ipv4Prefer => 'DIRECT-V4-PREFER',
    IpVersion.ipv6Prefer => 'DIRECT-V6-PREFER',
    IpVersion.ipv4 => 'DIRECT-V4',
    IpVersion.ipv6 => 'DIRECT-V6',
    null || IpVersion.dual => null,
  };
}

DirectIpVersionResult applyDirectIpVersion(
  Map<String, dynamic> rawConfig,
  IpVersion? version,
) {
  if (version == null || version == IpVersion.dual) {
    return (config: rawConfig, outboundName: null, rewrittenGroups: const {});
  }
  final encoded = applyDirectIpVersionJsonSync(
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
    versionJson: json.encode(version.name),
  );
  final decoded = json.decode(encoded) as Map<String, dynamic>;
  final rawGroups = decoded['rewrittenGroups'] as List<dynamic>? ?? const [];
  return (
    config: Map<String, dynamic>.from(decoded['config'] as Map),
    outboundName: decoded['outboundName'] as String?,
    rewrittenGroups: Set<String>.unmodifiable([
      for (final item in rawGroups) item as String,
    ]),
  );
}

Map<String, String> translateSelectedMapForDirectOutbound(
  Map<String, String> selectedMap,
  ActiveDirectOutboundSnapshot? active, {
  int? profileId,
}) {
  if (active == null ||
      active.rewrittenGroups.isEmpty ||
      selectedMap.isEmpty ||
      !active.appliesToProfile(profileId)) {
    return selectedMap;
  }
  Map<String, String>? next;
  for (final entry in selectedMap.entries) {
    if (entry.value == directOutbound &&
        active.rewrittenGroups.contains(entry.key)) {
      next ??= Map<String, String>.from(selectedMap);
      next[entry.key] = active.outboundName;
    }
  }
  return next ?? selectedMap;
}

String canonicalizeDirectSelection(
  String groupName,
  String proxyName,
  ActiveDirectOutboundSnapshot? active, {
  int? profileId,
}) {
  if (active != null &&
      active.appliesToProfile(profileId) &&
      proxyName == active.outboundName &&
      active.rewrittenGroups.contains(groupName)) {
    return directOutbound;
  }
  return proxyName;
}

bool isDirectOutboundTarget(
  String? name,
  ActiveDirectOutboundSnapshot? active,
) {
  return name == directOutbound ||
      (active != null && name == active.outboundName);
}
