import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

const proxyChainReservedNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

enum ProxyChainConflictReason {
  emptyName,
  reservedOrDerivedName,
  duplicateChainName,
  conflictsWithProxy,
  conflictsWithGroup,
  derivedNameCollision,
  duplicateNormalizedProxy,
  sideCountLimit,
  combinationLimit,
}

class ProxyChainConflict {
  final int chainId;
  final String chainName;
  final ProxyChainConflictReason reason;
  final String? detail;

  const ProxyChainConflict({
    required this.chainId,
    required this.chainName,
    required this.reason,
    this.detail,
  });

  factory ProxyChainConflict.fromJson(Map<String, Object?> json) {
    return ProxyChainConflict(
      chainId: (json['chainId'] as num).toInt(),
      chainName: json['chainName'] as String? ?? '',
      reason: ProxyChainConflictReason.values.byName(json['reason'] as String),
      detail: json['detail'] as String?,
    );
  }
}

enum ProxyChainValidationError {
  emptyName,
  reservedOrDerivedName,
  duplicateName,
  conflictsWithConfig,
  emptyNodes,
  overlappingNodes,
  tooManyHops,
  groupNotAllowedInHop,
  sideCountLimit,
  combinationLimit,
  invalidTestUrl,
  invalidExpectedStatus,
  invalidInterval,
  invalidTimeout,
  invalidMaxFailedTimes,
  invalidTolerance,
}

typedef ProxyChainApplyResult = ({
  Map<String, dynamic> config,
  Set<String> generatedGroupNames,
  List<ProxyChainConflict> conflicts,
});

bool isReservedOrDerivedProxyChainName(String name) =>
    isReservedOrDerivedChainNameSync(name: name);

bool isValidProxyChainTestUrl(String raw) => isValidChainTestUrlSync(raw: raw);

bool isValidProxyChainExpectedStatus(String raw) =>
    isValidChainExpectedStatusSync(raw: raw);

int? parseNonNegativeInt(String raw) {
  final value = int.tryParse(raw.trim());
  if (value == null || value < 0) {
    return null;
  }
  return value;
}

int estimateProxyChainDerivedProxyCount(List<int> stageCounts) {
  if (stageCounts.length < 2 || stageCounts.any((count) => count <= 0)) {
    return 0;
  }
  return estimateChainDerivedCountSync(
    stageCounts: Uint64List.fromList(stageCounts),
  ).toInt();
}

ProxyChainValidationError? validateProxyChainTestSettings({
  required String testUrl,
  required String expectedStatus,
  required int interval,
  required int timeout,
  required int maxFailedTimes,
  required int tolerance,
  required ProxyChainStrategy strategy,
}) {
  if (!isValidProxyChainTestUrl(testUrl)) {
    return ProxyChainValidationError.invalidTestUrl;
  }
  if (!isValidProxyChainExpectedStatus(expectedStatus)) {
    return ProxyChainValidationError.invalidExpectedStatus;
  }
  if (interval < 0) {
    return ProxyChainValidationError.invalidInterval;
  }
  if (timeout < 0) {
    return ProxyChainValidationError.invalidTimeout;
  }
  if (maxFailedTimes < 0) {
    return ProxyChainValidationError.invalidMaxFailedTimes;
  }
  if (strategy == ProxyChainStrategy.urlTest && tolerance < 0) {
    return ProxyChainValidationError.invalidTolerance;
  }
  return null;
}

String buildProxyChainDerivedName({
  required int chainId,
  required String landingName,
  required List<String> relaysInOrder,
  required Set<String> takenInChain,
  bool isIntermediate = false,
}) {
  final path = isIntermediate
      ? [...relaysInOrder.reversed]
      : [landingName, ...relaysInOrder.reversed];
  final kindPrefix = isIntermediate ? 'hop_' : '';
  final base =
      '$proxyChainDerivedPrefix${chainId}_$kindPrefix${path.join(' <- ')}';
  if (takenInChain.add(base)) {
    return base;
  }
  final hash = fnv1AHexSync(input: json.encode(path));
  final hashed = '$base [h:$hash]';
  if (takenInChain.add(hashed)) {
    return hashed;
  }
  var suffix = 2;
  while (!takenInChain.add('$hashed ($suffix)')) {
    suffix++;
  }
  return '$hashed ($suffix)';
}

String formatProxyChainDisplayName(String rawName) =>
    formatChainDisplayNameSync(rawName: rawName);

Map<String, dynamic> normalizeConfigNames(Map<String, dynamic> rawConfig) {
  final encoded = normalizeConfigNamesJsonSync(
    configJson: json.encode(toYamlJsonValue(rawConfig)),
  );
  return Map<String, dynamic>.from(
    json.decode(encoded) as Map<Object?, Object?>,
  );
}

class ProxyChainReconcileResult {
  final List<ProxyChain> keptChains;
  final List<ProxyChain> removedChains;
  final Map<String, List<String>> removedNodesByChain;
  final List<ProxyChainConflict> conflicts;
  final bool skippedEmptySubscription;
  final bool skippedSuspiciousShrink;
  final int availableNodeCount;

  const ProxyChainReconcileResult({
    required this.keptChains,
    required this.removedChains,
    required this.removedNodesByChain,
    this.conflicts = const [],
    this.skippedEmptySubscription = false,
    this.skippedSuspiciousShrink = false,
    this.availableNodeCount = 0,
  });

  bool get isSkipped => skippedEmptySubscription || skippedSuspiciousShrink;

  bool get hasChanges =>
      removedChains.isNotEmpty || removedNodesByChain.isNotEmpty;
}

Set<String> extractAllRawProxyNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const {};
  }
  final names = <String>{};
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) {
        names.add(trimmed);
      }
    }
  }
  return names;
}

Set<String> extractDuplicateRawProxyNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const {};
  }
  final seen = <String>{};
  final duplicates = <String>{};
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty && !seen.add(trimmed)) {
        duplicates.add(trimmed);
      }
    }
  }
  return duplicates;
}

Set<String> extractRawProxyNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const {};
  }
  final names = <String>{};
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty && !trimmed.startsWith(proxyChainDerivedPrefix)) {
        names.add(trimmed);
      }
    }
  }
  return names;
}

Set<String> extractRawGroupNames(Map<String, dynamic> rawConfig) {
  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is! List) {
    return const {};
  }
  final names = <String>{};
  for (final entry in rawGroups) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) {
        names.add(trimmed);
      }
    }
  }
  return names;
}

Set<String> extractSelectableRelayGroupNames(Map<String, dynamic> rawConfig) {
  return {
    for (final name in extractRawGroupNames(rawConfig))
      if (!isReservedOrDerivedProxyChainName(name)) name,
  };
}

ProxyChainValidationError? validateProxyChainFields(
  ProxyChain chain, {
  required Set<String> existingChainNames,
  required Set<String> rawProxyAllNames,
  required Set<String> rawGroupNames,
}) {
  final rawError = validateProxyChainJsonSync(
    chainJson: json.encode(chain.toJson()),
    existingChainNames: existingChainNames.toList(),
    rawProxyAllNames: rawProxyAllNames.toList(),
    rawGroupNames: rawGroupNames.toList(),
  );
  if (rawError == null) {
    return null;
  }
  final decoded = json.decode(rawError) as String;
  return ProxyChainValidationError.values.byName(decoded);
}

List<ProxyChainConflict> findProxyChainNameConflicts({
  required List<ProxyChain> chains,
  required Map<String, dynamic> rawConfig,
}) {
  final encoded = findProxyChainConflictsJsonSync(
    chainsJson: json.encode([for (final c in chains) c.toJson()]),
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
  );
  final list = json.decode(encoded) as List<Object?>;
  return [
    for (final item in list)
      ProxyChainConflict.fromJson(
        Map<String, Object?>.from(item as Map<Object?, Object?>),
      ),
  ];
}

ProxyChainReconcileResult reconcileProxyChains({
  required List<ProxyChain> chains,
  required Set<String> availableProxyNames,
  Set<String> availableGroupNames = const {},
  Map<String, dynamic>? rawConfig,
  bool allowTinyReplace = false,
}) {
  final encoded = reconcileProxyChainsJsonSync(
    chainsJson: json.encode([for (final c in chains) c.toJson()]),
    availableProxyNames: availableProxyNames.toList(),
    availableGroupNames: availableGroupNames.toList(),
    rawConfigJson: rawConfig == null
        ? null
        : json.encode(toYamlJsonValue(rawConfig)),
    allowTinyReplace: allowTinyReplace,
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final keptRaw = map['keptChains'] as List<Object?>? ?? const [];
  final removedRaw = map['removedChains'] as List<Object?>? ?? const [];
  final removedNodesRaw =
      map['removedNodesByChain'] as Map<Object?, Object?>? ?? const {};
  final conflictsRaw = map['conflicts'] as List<Object?>? ?? const [];
  return ProxyChainReconcileResult(
    keptChains: [
      for (final item in keptRaw)
        ProxyChain.fromJson(
          Map<String, Object?>.from(item as Map<Object?, Object?>),
        ),
    ],
    removedChains: [
      for (final item in removedRaw)
        ProxyChain.fromJson(
          Map<String, Object?>.from(item as Map<Object?, Object?>),
        ),
    ],
    removedNodesByChain: {
      for (final entry in removedNodesRaw.entries)
        entry.key.toString(): [
          for (final node in entry.value as List<Object?>) node.toString(),
        ],
    },
    conflicts: [
      for (final item in conflictsRaw)
        ProxyChainConflict.fromJson(
          Map<String, Object?>.from(item as Map<Object?, Object?>),
        ),
    ],
    skippedEmptySubscription: map['skippedEmptySubscription'] == true,
    skippedSuspiciousShrink: map['skippedSuspiciousShrink'] == true,
    availableNodeCount: (map['availableNodeCount'] as num?)?.toInt() ?? 0,
  );
}

Map<String, Map<String, dynamic>> extractRawProxyMap(
  Map<String, dynamic> rawConfig,
) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const {};
  }
  final result = <String, Map<String, dynamic>>{};
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty &&
          !trimmed.startsWith(proxyChainDerivedPrefix) &&
          !result.containsKey(trimmed)) {
        result[trimmed] = Map<String, dynamic>.from(entry)..['name'] = trimmed;
      }
    }
  }
  return result;
}

Set<String> computeProxyChainDerivedNames(
  ProxyChain chain,
  Map<String, dynamic> rawConfig,
) {
  return computeProxyChainDerivedNamesJsonSync(
    chainJson: json.encode(chain.toJson()),
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
  ).toSet();
}

Map<String, dynamic> applyProxyChainsToConfig(
  Map<String, dynamic> rawConfig,
  List<ProxyChain> chains,
) {
  return applyProxyChainsWithMetadata(rawConfig, chains).config;
}

ProxyChainApplyResult applyProxyChainsWithMetadata(
  Map<String, dynamic> rawConfig,
  List<ProxyChain> chains,
) {
  final encoded = applyProxyChainsJsonSync(
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
    chainsJson: json.encode([for (final c in chains) c.toJson()]),
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final config = Map<String, dynamic>.from(
    map['config'] as Map<Object?, Object?>? ?? const {},
  );
  final groupsRaw = map['generatedGroupNames'] as List<Object?>? ?? const [];
  final conflictsRaw = map['conflicts'] as List<Object?>? ?? const [];
  return (
    config: config,
    generatedGroupNames: {for (final item in groupsRaw) item.toString()},
    conflicts: [
      for (final item in conflictsRaw)
        ProxyChainConflict.fromJson(
          Map<String, Object?>.from(item as Map<Object?, Object?>),
        ),
    ],
  );
}

String mergeExcludeFilter(Object? current, String pattern) {
  return mergeExcludeFilterSync(
    existing: current is String ? current : null,
    addition: pattern,
  );
}

Profile cleanRemovedProxyChainsFromProfile(
  Profile profile,
  Set<String> removedNames, {
  Set<int> removedChainIds = const {},
}) {
  if (removedNames.isEmpty && removedChainIds.isEmpty) {
    return profile;
  }
  final derivedPrefixes = [
    for (final id in removedChainIds) '$proxyChainDerivedPrefix${id}_',
  ];
  bool isDerived(String value) =>
      derivedPrefixes.any((prefix) => value.startsWith(prefix));
  bool isRemoved(String value) =>
      removedNames.contains(value) || isDerived(value);
  final nextSelected = <String, String>{
    for (final entry in profile.selectedMap.entries)
      if (!isRemoved(entry.key) && !isRemoved(entry.value))
        entry.key: entry.value,
  };
  final nextUnfold = {
    for (final name in profile.unfoldSet)
      if (!isRemoved(name)) name,
  };
  final nextCurrentGroup =
      profile.currentGroupName != null && isRemoved(profile.currentGroupName!)
      ? null
      : profile.currentGroupName;
  final nextMatchTarget =
      profile.matchTarget != null && isRemoved(profile.matchTarget!)
      ? null
      : profile.matchTarget;
  final nextFallbackGroup =
      profile.proxyFallbackGroup != null &&
          isRemoved(profile.proxyFallbackGroup!)
      ? null
      : profile.proxyFallbackGroup;
  return profile.copyWith(
    selectedMap: nextSelected,
    unfoldSet: nextUnfold,
    currentGroupName: nextCurrentGroup,
    matchTarget: nextMatchTarget,
    proxyFallbackGroup: nextFallbackGroup,
  );
}

Profile pruneStaleProxyChainSelections(
  Profile profile, {
  required int chainId,
  required String chainName,
  required Set<String> validDerivedNames,
  required bool isSelectGroup,
}) {
  final prefix = '$proxyChainDerivedPrefix${chainId}_';
  bool isStaleDerived(String value) =>
      value.startsWith(prefix) && !validDerivedNames.contains(value);
  final nextSelected = <String, String>{
    for (final entry in profile.selectedMap.entries)
      if (!isStaleDerived(entry.key) &&
          !isStaleDerived(entry.value) &&
          !(entry.key == chainName &&
              !isSelectGroup &&
              entry.value.startsWith(prefix)))
        entry.key: entry.value,
  };
  final nextUnfold = {
    for (final name in profile.unfoldSet)
      if (!isStaleDerived(name)) name,
  };
  final nextCurrentGroup =
      profile.currentGroupName != null &&
          isStaleDerived(profile.currentGroupName!)
      ? null
      : profile.currentGroupName;
  final nextMatchTarget =
      profile.matchTarget != null && isStaleDerived(profile.matchTarget!)
      ? null
      : profile.matchTarget;
  final nextFallbackGroup =
      profile.proxyFallbackGroup != null &&
          isStaleDerived(profile.proxyFallbackGroup!)
      ? null
      : profile.proxyFallbackGroup;
  return profile.copyWith(
    selectedMap: nextSelected,
    unfoldSet: nextUnfold,
    currentGroupName: nextCurrentGroup,
    matchTarget: nextMatchTarget,
    proxyFallbackGroup: nextFallbackGroup,
  );
}

Profile renameProxyChainInProfile(
  Profile profile, {
  required String oldName,
  required String newName,
}) {
  if (oldName == newName) {
    return profile;
  }
  final nextSelected = <String, String>{
    for (final entry in profile.selectedMap.entries)
      entry.key == oldName ? newName : entry.key: entry.value == oldName
          ? newName
          : entry.value,
  };
  final nextUnfold = {
    for (final name in profile.unfoldSet) name == oldName ? newName : name,
  };
  final nextCurrentGroup = profile.currentGroupName == oldName
      ? newName
      : profile.currentGroupName;
  final nextMatchTarget = profile.matchTarget == oldName
      ? newName
      : profile.matchTarget;
  final nextFallbackGroup = profile.proxyFallbackGroup == oldName
      ? newName
      : profile.proxyFallbackGroup;
  return profile.copyWith(
    selectedMap: nextSelected,
    unfoldSet: nextUnfold,
    currentGroupName: nextCurrentGroup,
    matchTarget: nextMatchTarget,
    proxyFallbackGroup: nextFallbackGroup,
  );
}
