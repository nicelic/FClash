import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

const defaultForceProxySubRuleName = 'flclash_force_proxy';

class ProxyFallbackResolution {
  final String? group;
  final ProxyFallbackSource source;
  final String? previousManualGroup;

  const ProxyFallbackResolution({
    required this.group,
    required this.source,
    this.previousManualGroup,
  });

  bool get needsSelection => group == null;

  factory ProxyFallbackResolution.fromJson(Map<String, Object?> json) {
    return ProxyFallbackResolution(
      group: json['group'] as String?,
      source: ProxyFallbackSource.values.byName(json['source'] as String),
      previousManualGroup: json['previousManualGroup'] as String?,
    );
  }
}

class BuiltAppAccessRules {
  final List<String> prependRules;
  final Map<String, List<String>> subRules;
  final ProxyFallbackResolution resolution;
  final bool hasProxyEntries;
  final List<String> candidates;
  final String? autoFallbackGroup;

  const BuiltAppAccessRules({
    required this.prependRules,
    required this.subRules,
    required this.resolution,
    required this.hasProxyEntries,
    this.candidates = const [],
    this.autoFallbackGroup,
  });
}

class SeenProcessEntry {
  final String key;
  final String process;
  final String processPath;
  final int lastSeenMillis;
  final int hitCount;
  final bool manual;

  const SeenProcessEntry({
    required this.key,
    required this.process,
    required this.processPath,
    required this.lastSeenMillis,
    this.hitCount = 1,
    this.manual = false,
  });

  String get displayName {
    if (process.isNotEmpty) {
      return process;
    }
    if (processPath.isNotEmpty) {
      return extractProcessBasename(processPath);
    }
    return key;
  }

  SeenProcessEntry copyWith({
    String? process,
    String? processPath,
    int? lastSeenMillis,
    int? hitCount,
    bool? manual,
  }) {
    return SeenProcessEntry(
      key: key,
      process: process ?? this.process,
      processPath: processPath ?? this.processPath,
      lastSeenMillis: lastSeenMillis ?? this.lastSeenMillis,
      hitCount: hitCount ?? this.hitCount,
      manual: manual ?? this.manual,
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'process': process,
    'processPath': processPath,
    'lastSeenMillis': lastSeenMillis,
    'hitCount': hitCount,
    'manual': manual,
  };

  factory SeenProcessEntry.fromJson(Map<String, Object?> json) {
    final process = json['process'] is String ? json['process']! as String : '';
    final processPath = json['processPath'] is String
        ? json['processPath']! as String
        : '';
    final key = json['key'] is String ? json['key']! as String : '';
    final lastSeenMillis = json['lastSeenMillis'] is num
        ? (json['lastSeenMillis']! as num).toInt()
        : 0;
    final hitCount = json['hitCount'] is num
        ? (json['hitCount']! as num).toInt()
        : 1;
    final manual = json['manual'] == true;
    return SeenProcessEntry(
      key: key,
      process: process,
      processPath: processPath,
      lastSeenMillis: lastSeenMillis,
      hitCount: hitCount < 1 ? 1 : hitCount,
      manual: manual,
    );
  }
}

String currentAccessControlPlatformKey() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  return 'other';
}

String normalizeProcessKey({
  required String process,
  required String processPath,
  AppAccessMatchType matchType = AppAccessMatchType.processPath,
  bool isWindows = false,
}) {
  return normalizeProcessKeySync(
    process: process,
    processPath: processPath,
    matchType: matchType.name,
    isWindows: isWindows,
  );
}

typedef AppAccessCloseTarget = ({
  AppAccessMatchType matchType,
  String targetKey,
  bool isWindows,
});

String processKeyForRuleMatching({
  required String process,
  required String processPath,
  required AppAccessMatchType matchType,
  required bool isWindows,
}) {
  return processKeyForRuleMatchingSync(
    process: process,
    processPath: processPath,
    matchType: matchType.name,
    isWindows: isWindows,
  );
}

AppAccessMatchType effectiveAppAccessMatchType(AppAccessRule rule) {
  return rule.matchType == AppAccessMatchType.processPath &&
          rule.processPath.trim().isNotEmpty
      ? AppAccessMatchType.processPath
      : AppAccessMatchType.processName;
}

String _resolveRuleProcessValue(
  AppAccessRule rule,
  AppAccessMatchType matchType,
) {
  if (matchType == AppAccessMatchType.processPath) {
    return rule.processPath.trim();
  }
  final name = rule.processName.trim();
  if (name.isNotEmpty) {
    return name;
  }
  final path = rule.processPath.trim();
  return path.isNotEmpty ? extractProcessBasename(path) : '';
}

AppAccessCloseTarget? resolveAppAccessCloseTarget(
  AppAccessRule rule, {
  required bool isWindows,
}) {
  final matchType = effectiveAppAccessMatchType(rule);
  final rawValue = _resolveRuleProcessValue(rule, matchType);
  if (rawValue.isEmpty) {
    return null;
  }
  return (
    matchType: matchType,
    targetKey: isWindows ? rawValue.toLowerCase() : rawValue,
    isWindows: isWindows,
  );
}

List<String> selectMatchingConnectionIds(
  Iterable<TrackerInfo> connections,
  Iterable<AppAccessCloseTarget> targets,
) {
  final targetList = [
    for (final t in targets)
      if (t.targetKey.isNotEmpty)
        {
          'matchType': t.matchType.name,
          'targetKey': t.targetKey,
          'isWindows': t.isWindows,
        },
  ];
  if (targetList.isEmpty) {
    return const [];
  }
  final connList = [
    for (final info in connections)
      if (info.id.isNotEmpty)
        {
          'id': info.id,
          'process': info.metadata.process,
          'processPath': info.metadata.processPath,
        },
  ];
  if (connList.isEmpty) {
    return const [];
  }
  return selectMatchingConnectionIdsJsonSync(
    connectionsJson: json.encode(connList),
    targetsJson: json.encode(targetList),
  );
}

String extractProcessBasename(String path) =>
    extractProcessBasenameSync(path: path);

bool isPrivateDirectRule(String rawRule) =>
    isPrivateDirectRuleSync(rawRule: rawRule);

List<Map<String, dynamic>> extractProxyGroupDefs(
  Map<String, dynamic> rawConfig, {
  List<ProxyGroup> customProxyGroups = const [],
}) {
  if (customProxyGroups.isNotEmpty) {
    return [for (final group in customProxyGroups) group.definition];
  }
  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is! List) {
    return const [];
  }
  return [
    for (final item in rawGroups)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

List<String> extractProxyNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const [];
  }
  return [
    for (final item in rawProxies)
      if (item is Map && item['name'] is String)
        (item['name'] as String).trim(),
  ].where((name) => name.isNotEmpty).toList();
}

Map<String, List<String>> extractSubRules(Map<String, dynamic> rawConfig) {
  final rawSubRules = rawConfig['sub-rules'];
  if (rawSubRules is! Map) {
    return const {};
  }
  final result = <String, List<String>>{};
  for (final entry in rawSubRules.entries) {
    final name = entry.key.toString();
    final value = entry.value;
    if (value is List) {
      result[name] = [for (final rule in value) rule.toString()];
    }
  }
  return result;
}

List<String> listUsableProxyFallbackCandidates({
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
}) {
  return listUsableProxyFallbackCandidatesJsonSync(
    proxyGroupDefsJson: json.encode(toYamlJsonValue(proxyGroupDefs)),
    proxyNames: proxyNames,
  );
}

ProxyFallbackResolution resolveProxyFallbackGroup({
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  required List<String> rules,
  String? manualGroup,
  String? overrideMatchTarget,
}) {
  final encoded = resolveProxyFallbackGroupJsonSync(
    proxyGroupDefsJson: json.encode(toYamlJsonValue(proxyGroupDefs)),
    proxyNames: proxyNames,
    rules: rules,
    manualGroup: manualGroup,
    overrideMatchTarget: overrideMatchTarget,
  );
  return ProxyFallbackResolution.fromJson(
    Map<String, Object?>.from(json.decode(encoded) as Map<Object?, Object?>),
  );
}

BuiltAppAccessRules buildAppAccessControlRules({
  required AppAccessControlConfig config,
  required String platformKey,
  required List<String> effectiveRules,
  required Map<String, List<String>> existingSubRules,
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  String? manualGroup,
  String? overrideMatchTarget,
}) {
  final encoded = buildAppAccessRulesJsonSync(
    configJson: json.encode(config.toJson()),
    platformKey: platformKey,
    effectiveRules: effectiveRules,
    existingSubRulesJson: json.encode(existingSubRules),
    proxyGroupDefsJson: json.encode(toYamlJsonValue(proxyGroupDefs)),
    proxyNames: proxyNames,
    manualGroup: manualGroup,
    overrideMatchTarget: overrideMatchTarget,
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final rawPrepend = map['prependRules'] as List<Object?>? ?? const [];
  final rawSubRules = map['subRules'] as Map<Object?, Object?>? ?? const {};
  final rawCandidates = map['candidates'] as List<Object?>? ?? const [];
  return BuiltAppAccessRules(
    prependRules: [for (final item in rawPrepend) item.toString()],
    subRules: {
      for (final entry in rawSubRules.entries)
        entry.key.toString(): [
          for (final rule in entry.value as List<Object?>) rule.toString(),
        ],
    },
    resolution: ProxyFallbackResolution.fromJson(
      Map<String, Object?>.from(map['resolution'] as Map<Object?, Object?>),
    ),
    hasProxyEntries: map['hasProxyEntries'] == true,
    candidates: [for (final item in rawCandidates) item.toString()],
    autoFallbackGroup: map['autoFallbackGroup'] as String?,
  );
}
