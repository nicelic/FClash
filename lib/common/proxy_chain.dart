import 'dart:convert';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const proxyChainReservedNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const proxyChainMaxIntervalSeconds = 86400;
const proxyChainMaxMaxFailedTimes = 100;
const proxyChainMaxToleranceMillis = 10000;

const _autoGroupTypes = {'url-test', 'fallback', 'load-balance'};
const _udpDependentProxyTypes = {
  'hysteria',
  'hysteria2',
  'tuic',
  'shadowquic',
  'wireguard',
};
const _suspiciousShrinkMaxNodes = 3;
const _ruleTrailingFlags = {'no-resolve', 'src'};

final _proxyChainExcludePattern = '^${RegExp.escape(proxyChainDerivedPrefix)}';
final _httpStatusTokenPattern = RegExp(r'^(\d{3})(?:-(\d{3}))?$');
final _derivedDisplayPattern = RegExp(
  '^${RegExp.escape(proxyChainDerivedPrefix)}\\d+_(.+?)(?: \\[h:[0-9a-f]{8}\\])?\$',
);

enum ProxyChainConflictReason {
  emptyName,
  reservedOrDerivedName,
  duplicateChainName,
  conflictsWithProxy,
  conflictsWithGroup,
  derivedNameCollision,
  duplicateNormalizedProxy,
  sideCountLimit,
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
}

enum ProxyChainValidationError {
  emptyName,
  reservedOrDerivedName,
  duplicateName,
  conflictsWithConfig,
  emptyNodes,
  overlappingNodes,
  sideCountLimit,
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

bool isReservedOrDerivedProxyChainName(String name) {
  final trimmed = name.trim();
  return proxyChainReservedNames.contains(trimmed) ||
      trimmed.startsWith(proxyChainDerivedPrefix);
}

bool isValidProxyChainTestUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return true;
  }
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

bool isValidProxyChainExpectedStatus(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return true;
  }
  for (final part in trimmed.split('/')) {
    final match = _httpStatusTokenPattern.firstMatch(part.trim());
    if (match == null) {
      return false;
    }
    final start = int.parse(match.group(1)!);
    final endText = match.group(2);
    final end = endText == null ? start : int.parse(endText);
    if (start < 100 || end > 599 || start > end) {
      return false;
    }
  }
  return true;
}

int? parseBoundedInt(String raw, {required int min, required int max}) {
  final value = int.tryParse(raw.trim());
  if (value == null || value < min || value > max) {
    return null;
  }
  return value;
}

int _clampInt(int value, {required int min, required int max}) {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

String _fnv1aHex(String input) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

String buildProxyChainDerivedName({
  required int chainId,
  required String landingName,
  required List<String> relaysInOrder,
  required Set<String> takenInChain,
}) {
  final path = [landingName, ...relaysInOrder.reversed];
  final base = '$proxyChainDerivedPrefix${chainId}_${path.join(' <- ')}';
  if (takenInChain.add(base)) {
    return base;
  }
  final hash = _fnv1aHex(json.encode(path));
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

String formatProxyChainDisplayName(String rawName) {
  if (!rawName.startsWith(proxyChainDerivedPrefix)) {
    return rawName;
  }
  final match = _derivedDisplayPattern.firstMatch(rawName);
  if (match == null) {
    return rawName;
  }
  return match.group(1) ?? rawName;
}

String _rewriteRuleTarget(
  String rawRule,
  Map<String, String> renameMap,
  Set<String> allTrimmedNames,
) {
  final parts = rawRule.split(',');
  if (parts.length < 2) {
    return rawRule;
  }
  final action = parts.first.trim().toUpperCase();
  if (action == 'SUB-RULE') {
    return rawRule;
  }
  var targetIndex = parts.length - 1;
  while (targetIndex > 1 &&
      _ruleTrailingFlags.contains(parts[targetIndex].trim().toLowerCase())) {
    targetIndex--;
  }
  if (targetIndex < 1) {
    return rawRule;
  }
  final rawTarget = parts[targetIndex];
  final mapped = renameMap[rawTarget];
  if (mapped != null) {
    parts[targetIndex] = mapped;
    return parts.join(',');
  }
  final trimmed = rawTarget.trim();
  if (trimmed != rawTarget && allTrimmedNames.contains(trimmed)) {
    parts[targetIndex] = trimmed;
    return parts.join(',');
  }
  return rawRule;
}

Map<String, dynamic> normalizeConfigNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  final rawGroups = rawConfig['proxy-groups'];
  final renameMap = <String, String>{};
  final allTrimmedNames = <String>{};
  var changed = false;

  void collect(Object? rawList) {
    if (rawList is! List) {
      return;
    }
    for (final entry in rawList) {
      if (entry is! Map) {
        continue;
      }
      final name = entry['name'];
      if (name is! String) {
        continue;
      }
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      allTrimmedNames.add(trimmed);
      if (trimmed != name) {
        renameMap[name] = trimmed;
        changed = true;
      }
    }
  }

  collect(rawProxies);
  collect(rawGroups);
  if (!changed) {
    var hasDirtyRef = false;
    if (rawProxies is List) {
      for (final entry in rawProxies) {
        if (entry is Map && entry['dialer-proxy'] is String) {
          final dialer = entry['dialer-proxy'] as String;
          final trimmed = dialer.trim();
          if (trimmed != dialer && allTrimmedNames.contains(trimmed)) {
            hasDirtyRef = true;
            break;
          }
        }
      }
    }
    if (!hasDirtyRef && rawGroups is List) {
      for (final entry in rawGroups) {
        if (entry is! Map) {
          continue;
        }
        final fallback = entry['empty-fallback'];
        if (fallback is String &&
            fallback.trim() != fallback &&
            allTrimmedNames.contains(fallback.trim())) {
          hasDirtyRef = true;
          break;
        }
        final members = entry['proxies'];
        if (members is List) {
          for (final item in members) {
            if (item is String &&
                item.trim() != item &&
                allTrimmedNames.contains(item.trim())) {
              hasDirtyRef = true;
              break;
            }
          }
        }
        if (hasDirtyRef) {
          break;
        }
      }
    }
    if (!hasDirtyRef) {
      return rawConfig;
    }
  }

  String resolveRef(String raw) {
    final mapped = renameMap[raw];
    if (mapped != null) {
      return mapped;
    }
    final trimmed = raw.trim();
    if (trimmed != raw && allTrimmedNames.contains(trimmed)) {
      return trimmed;
    }
    return raw;
  }

  final nextConfig = Map<String, dynamic>.from(rawConfig);
  if (rawProxies is List) {
    nextConfig['proxies'] = [
      for (final entry in rawProxies)
        if (entry is Map)
          _normalizeProxyEntry(entry, resolveRef)
        else
          entry,
    ];
  }
  if (rawGroups is List) {
    nextConfig['proxy-groups'] = [
      for (final entry in rawGroups)
        if (entry is Map)
          _normalizeGroupEntry(entry, resolveRef)
        else
          entry,
    ];
  }
  if (renameMap.isNotEmpty) {
    final rawRules = rawConfig['rules'];
    if (rawRules is List) {
      nextConfig['rules'] = [
        for (final item in rawRules)
          if (item is String)
            _rewriteRuleTarget(item, renameMap, allTrimmedNames)
          else
            item,
      ];
    }
    final rawSubRules = rawConfig['sub-rules'];
    if (rawSubRules is Map) {
      nextConfig['sub-rules'] = {
        for (final entry in rawSubRules.entries)
          entry.key: entry.value is List
              ? [
                  for (final item in entry.value as List)
                    if (item is String)
                      _rewriteRuleTarget(item, renameMap, allTrimmedNames)
                    else
                      item,
                ]
              : entry.value,
      };
    }
  }
  return nextConfig;
}

Map<String, dynamic> _normalizeProxyEntry(
  Map<dynamic, dynamic> raw,
  String Function(String) resolveRef,
) {
  final proxy = Map<String, dynamic>.from(raw);
  final name = proxy['name'];
  if (name is String) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty && trimmed != name) {
      proxy['name'] = trimmed;
    }
  }
  final dialer = proxy['dialer-proxy'];
  if (dialer is String) {
    final nextDialer = resolveRef(dialer);
    if (nextDialer != dialer) {
      proxy['dialer-proxy'] = nextDialer;
    }
  }
  return proxy;
}

Map<String, dynamic> _normalizeGroupEntry(
  Map<dynamic, dynamic> raw,
  String Function(String) resolveRef,
) {
  final group = Map<String, dynamic>.from(raw);
  final name = group['name'];
  if (name is String) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty && trimmed != name) {
      group['name'] = trimmed;
    }
  }
  final fallback = group['empty-fallback'];
  if (fallback is String) {
    final nextFallback = resolveRef(fallback);
    if (nextFallback != fallback) {
      group['empty-fallback'] = nextFallback;
    }
  }
  final members = group['proxies'];
  if (members is List) {
    group['proxies'] = [
      for (final item in members)
        if (item is String) resolveRef(item) else item,
    ];
  }
  return group;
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

List<String> _dedupeExisting(Iterable<String> names, Set<String> available) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in names) {
    final name = raw.trim();
    if (available.contains(name) && seen.add(name)) {
      result.add(name);
    }
  }
  return result;
}

bool _isPureReservedGroup(Map<String, dynamic> group) {
  if (group['include-all'] == true ||
      group['include-all-proxies'] == true ||
      group['include-all-providers'] == true ||
      (group['use'] is List && (group['use'] as List).isNotEmpty)) {
    return false;
  }
  final rawMembers = group['proxies'];
  if (rawMembers is! List || rawMembers.isEmpty) {
    return false;
  }
  return rawMembers.every(
    (item) => proxyChainReservedNames.contains(item.toString().trim()),
  );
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

ProxyChainValidationError? validateProxyChainFields(
  ProxyChain chain, {
  required Set<String> existingChainNames,
  required Set<String> rawProxyAllNames,
  required Set<String> rawGroupNames,
}) {
  final trimmedName = chain.name.trim();
  if (trimmedName.isEmpty) {
    return ProxyChainValidationError.emptyName;
  }
  if (isReservedOrDerivedProxyChainName(trimmedName)) {
    return ProxyChainValidationError.reservedOrDerivedName;
  }
  if (existingChainNames.contains(trimmedName)) {
    return ProxyChainValidationError.duplicateName;
  }
  if (rawProxyAllNames.contains(trimmedName) ||
      rawGroupNames.contains(trimmedName)) {
    return ProxyChainValidationError.conflictsWithConfig;
  }
  final relays = [
    for (final node in chain.relayNodes)
      if (node.trim().isNotEmpty) node.trim(),
  ];
  final landings = [
    for (final node in chain.landingNodes)
      if (node.trim().isNotEmpty) node.trim(),
  ];
  if (relays.isEmpty || landings.isEmpty) {
    return ProxyChainValidationError.emptyNodes;
  }
  final landingSet = landings.toSet();
  final relaySet = relays.toSet();
  if (relaySet.intersection(landingSet).isNotEmpty) {
    return ProxyChainValidationError.overlappingNodes;
  }
  if (!canSetProxyChainSideCounts(
    relayCount: relaySet.length,
    landingCount: landingSet.length,
  )) {
    return ProxyChainValidationError.sideCountLimit;
  }
  final usesAutoCheck = relaySet.length > 1 || landingSet.length > 1;
  if (usesAutoCheck) {
    if (!isValidProxyChainTestUrl(chain.testUrl)) {
      return ProxyChainValidationError.invalidTestUrl;
    }
    if (!isValidProxyChainExpectedStatus(chain.expectedStatus)) {
      return ProxyChainValidationError.invalidExpectedStatus;
    }
    if (chain.interval < proxyChainMinIntervalSeconds ||
        chain.interval > proxyChainMaxIntervalSeconds) {
      return ProxyChainValidationError.invalidInterval;
    }
    if (chain.timeout < proxyChainMinTimeoutMillis ||
        chain.timeout > proxyChainMaxTimeoutMillis) {
      return ProxyChainValidationError.invalidTimeout;
    }
    if (chain.maxFailedTimes < proxyChainMinMaxFailedTimes ||
        chain.maxFailedTimes > proxyChainMaxMaxFailedTimes) {
      return ProxyChainValidationError.invalidMaxFailedTimes;
    }
    if (chain.strategy == ProxyChainStrategy.urlTest &&
        (chain.tolerance < 0 ||
            chain.tolerance > proxyChainMaxToleranceMillis)) {
      return ProxyChainValidationError.invalidTolerance;
    }
  }
  return null;
}

List<ProxyChainConflict> findProxyChainNameConflicts({
  required List<ProxyChain> chains,
  required Map<String, dynamic> rawConfig,
}) {
  final normalized = normalizeConfigNames(rawConfig);
  final rawProxyAllNames = extractAllRawProxyNames(normalized);
  final rawGroupNames = extractRawGroupNames(normalized);
  final duplicateProxies = extractDuplicateRawProxyNames(normalized);
  final seenChainNames = <String>{};
  final conflicts = <ProxyChainConflict>[];
  for (final chain in chains) {
    final trimmedName = chain.name.trim();
    if (trimmedName.isEmpty) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: chain.name,
          reason: ProxyChainConflictReason.emptyName,
        ),
      );
      continue;
    }
    if (isReservedOrDerivedProxyChainName(trimmedName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: trimmedName,
          reason: ProxyChainConflictReason.reservedOrDerivedName,
        ),
      );
      continue;
    }
    if (!seenChainNames.add(trimmedName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: trimmedName,
          reason: ProxyChainConflictReason.duplicateChainName,
        ),
      );
      continue;
    }
    if (rawProxyAllNames.contains(trimmedName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: trimmedName,
          reason: ProxyChainConflictReason.conflictsWithProxy,
        ),
      );
      continue;
    }
    if (rawGroupNames.contains(trimmedName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: trimmedName,
          reason: ProxyChainConflictReason.conflictsWithGroup,
        ),
      );
      continue;
    }
    final referenced = {
      for (final name in chain.relayNodes) name.trim(),
      for (final name in chain.landingNodes) name.trim(),
    };
    final dupRef = referenced.intersection(duplicateProxies);
    if (dupRef.isNotEmpty) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: trimmedName,
          reason: ProxyChainConflictReason.duplicateNormalizedProxy,
          detail: dupRef.join(', '),
        ),
      );
    }
  }
  return conflicts;
}

ProxyChainReconcileResult reconcileProxyChains({
  required List<ProxyChain> chains,
  required Set<String> availableProxyNames,
  Map<String, dynamic>? rawConfig,
  bool allowTinyReplace = false,
}) {
  final trimmedAvailable = {
    for (final name in availableProxyNames)
      if (name.trim().isNotEmpty) name.trim(),
  };
  if (chains.isEmpty || trimmedAvailable.isEmpty) {
    return ProxyChainReconcileResult(
      keptChains: chains,
      removedChains: const [],
      removedNodesByChain: const {},
      skippedEmptySubscription: chains.isNotEmpty && trimmedAvailable.isEmpty,
      availableNodeCount: trimmedAvailable.length,
    );
  }
  final kept = <ProxyChain>[];
  final removed = <ProxyChain>[];
  final removedNodesByChain = <String, List<String>>{};
  var anyOverlap = false;
  for (final chain in chains) {
    for (final name in chain.relayNodes) {
      if (trimmedAvailable.contains(name.trim())) {
        anyOverlap = true;
      }
    }
    for (final name in chain.landingNodes) {
      if (trimmedAvailable.contains(name.trim())) {
        anyOverlap = true;
      }
    }
    final validLandings = _dedupeExisting(chain.landingNodes, trimmedAvailable);
    final landingSet = validLandings.toSet();
    final validRelays = _dedupeExisting(
      chain.relayNodes,
      trimmedAvailable,
    ).where((name) => !landingSet.contains(name)).toList();
    final removedNodes = <String>[
      for (final name in chain.relayNodes)
        if (!validRelays.contains(name.trim())) name,
      for (final name in chain.landingNodes)
        if (!validLandings.contains(name.trim())) name,
    ];
    if (validRelays.isEmpty || validLandings.isEmpty) {
      removed.add(chain);
      continue;
    }
    final trimmedName = chain.name.trim();
    if (removedNodes.isNotEmpty) {
      removedNodesByChain[trimmedName] = removedNodes.toSet().toList();
    }
    kept.add(
      chain.copyWith(
        name: trimmedName,
        relayNodes: validRelays,
        landingNodes: validLandings,
      ),
    );
  }
  // Guard against expired subscriptions that replace nodes with a few notices.
  if (!allowTinyReplace &&
      removed.length == chains.length &&
      !anyOverlap &&
      trimmedAvailable.length <= _suspiciousShrinkMaxNodes) {
    return ProxyChainReconcileResult(
      keptChains: chains,
      removedChains: const [],
      removedNodesByChain: const {},
      skippedSuspiciousShrink: true,
      availableNodeCount: trimmedAvailable.length,
    );
  }
  final conflicts = rawConfig == null
      ? const <ProxyChainConflict>[]
      : findProxyChainNameConflicts(chains: kept, rawConfig: rawConfig);
  return ProxyChainReconcileResult(
    keptChains: kept,
    removedChains: removed,
    removedNodesByChain: removedNodesByChain,
    conflicts: conflicts,
    availableNodeCount: trimmedAvailable.length,
  );
}

bool proxyChainHasUdpMismatch({
  required List<String> relayNodes,
  required List<String> landingNodes,
  required Map<String, Map<String, dynamic>> proxyMap,
}) {
  final hasUdpLanding = landingNodes.any((name) {
    final type = proxyMap[name]?['type'];
    return type is String &&
        _udpDependentProxyTypes.contains(type.toLowerCase());
  });
  if (!hasUdpLanding) {
    return false;
  }
  return relayNodes.any((name) {
    final proxy = proxyMap[name];
    final type = proxy?['type'];
    if (type is String &&
        _udpDependentProxyTypes.contains(type.toLowerCase())) {
      return false;
    }
    return proxy?['udp'] != true;
  });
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
  final normalized = normalizeConfigNames(rawConfig);
  final proxyMap = extractRawProxyMap(normalized);
  if (proxyMap.isEmpty) {
    return const {};
  }
  final availableNames = proxyMap.keys.toSet();
  final landings = _dedupeExisting(chain.landingNodes, availableNames);
  final landingSet = landings.toSet();
  final relays = _dedupeExisting(
    chain.relayNodes,
    availableNames,
  ).where((name) => !landingSet.contains(name)).toList();
  if (relays.isEmpty || landings.isEmpty) {
    return const {};
  }
  if (!canSetProxyChainSideCounts(
    relayCount: relays.length,
    landingCount: landings.length,
  )) {
    return const {};
  }
  final takenInChain = <String>{};
  final names = <String>{};
  for (final landingName in landings) {
    for (final relayName in relays) {
      names.add(
        buildProxyChainDerivedName(
          chainId: chain.id,
          landingName: landingName,
          relaysInOrder: [relayName],
          takenInChain: takenInChain,
        ),
      );
    }
  }
  return names;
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
  final normalizedConfig = normalizeConfigNames(rawConfig);
  if (chains.isEmpty) {
    return (
      config: normalizedConfig,
      generatedGroupNames: const {},
      conflicts: const [],
    );
  }
  final rawProxies = normalizedConfig['proxies'];
  if (rawProxies is! List) {
    return (
      config: normalizedConfig,
      generatedGroupNames: const {},
      conflicts: const [],
    );
  }
  final proxyMap = extractRawProxyMap(normalizedConfig);
  if (proxyMap.isEmpty) {
    return (
      config: normalizedConfig,
      generatedGroupNames: const {},
      conflicts: const [],
    );
  }
  final availableNames = proxyMap.keys.toSet();
  final rawProxyAllNames = extractAllRawProxyNames(normalizedConfig);
  final rawGroupNames = extractRawGroupNames(normalizedConfig);
  final duplicateProxies = extractDuplicateRawProxyNames(normalizedConfig);
  final rawGroupsList = normalizedConfig['proxy-groups'] is List
      ? normalizedConfig['proxy-groups'] as List
      : const [];
  final takenGlobalNames = <String>{
    ...proxyChainReservedNames,
    ...rawProxyAllNames,
    ...rawGroupNames,
  };

  final addedProxies = <Map<String, dynamic>>[];
  final addedGroups = <Map<String, dynamic>>[];
  final exposedGroupNames = <String>[];
  final conflicts = <ProxyChainConflict>[];
  final seenChainNames = <String>{};

  for (final chain in chains) {
    final groupName = chain.name.trim();
    if (groupName.isEmpty) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: chain.name,
          reason: ProxyChainConflictReason.emptyName,
        ),
      );
      continue;
    }
    if (isReservedOrDerivedProxyChainName(groupName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.reservedOrDerivedName,
        ),
      );
      continue;
    }
    if (!seenChainNames.add(groupName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.duplicateChainName,
        ),
      );
      continue;
    }
    if (rawProxyAllNames.contains(groupName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.conflictsWithProxy,
        ),
      );
      continue;
    }
    if (rawGroupNames.contains(groupName)) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.conflictsWithGroup,
        ),
      );
      continue;
    }

    final landings = _dedupeExisting(chain.landingNodes, availableNames);
    final landingSet = landings.toSet();
    final relays = _dedupeExisting(
      chain.relayNodes,
      availableNames,
    ).where((name) => !landingSet.contains(name)).toList();
    if (relays.isEmpty || landings.isEmpty) {
      continue;
    }
    final dupRef = {
      ...relays,
      ...landings,
    }.intersection(duplicateProxies);
    if (dupRef.isNotEmpty) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.duplicateNormalizedProxy,
          detail: dupRef.join(', '),
        ),
      );
      continue;
    }
    if (!canSetProxyChainSideCounts(
      relayCount: relays.length,
      landingCount: landings.length,
    )) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.sideCountLimit,
        ),
      );
      continue;
    }

    final takenInChain = <String>{};
    final chainProxies = <Map<String, dynamic>>[];
    final derivedNames = <String>[];
    String? derivedCollision;
    // Landing-major ordering keeps fallback on the same landing IP across relays.
    for (final landingName in landings) {
      final landingMap = proxyMap[landingName]!;
      for (final relayName in relays) {
        final derivedName = buildProxyChainDerivedName(
          chainId: chain.id,
          landingName: landingName,
          relaysInOrder: [relayName],
          takenInChain: takenInChain,
        );
        if (takenGlobalNames.contains(derivedName)) {
          derivedCollision = derivedName;
          break;
        }
        final derivedMap = Map<String, dynamic>.from(landingMap)
          ..['name'] = derivedName
          ..['dialer-proxy'] = relayName;
        chainProxies.add(derivedMap);
        derivedNames.add(derivedName);
      }
      if (derivedCollision != null) {
        break;
      }
    }
    if (derivedCollision != null) {
      conflicts.add(
        ProxyChainConflict(
          chainId: chain.id,
          chainName: groupName,
          reason: ProxyChainConflictReason.derivedNameCollision,
          detail: derivedCollision,
        ),
      );
      continue;
    }

    takenGlobalNames.add(groupName);
    takenGlobalNames.addAll(derivedNames);
    addedProxies.addAll(chainProxies);

    if (derivedNames.length == 1) {
      addedGroups.add({
        'name': groupName,
        'type': 'select',
        'proxies': derivedNames,
        if (chain.disableUdp) 'disable-udp': true,
      });
    } else {
      final rawExpectedStatus = chain.expectedStatus.trim();
      final expectedStatus =
          rawExpectedStatus.isNotEmpty &&
              isValidProxyChainExpectedStatus(rawExpectedStatus)
          ? rawExpectedStatus
          : '';
      final rawTestUrl = chain.testUrl.trim();
      final testUrl =
          rawTestUrl.isNotEmpty && isValidProxyChainTestUrl(rawTestUrl)
          ? rawTestUrl
          : defaultTestUrl;
      final interval = _clampInt(
        chain.interval,
        min: proxyChainMinIntervalSeconds,
        max: proxyChainMaxIntervalSeconds,
      );
      final timeout = _clampInt(
        chain.timeout,
        min: proxyChainMinTimeoutMillis,
        max: proxyChainMaxTimeoutMillis,
      );
      final maxFailedTimes = _clampInt(
        chain.maxFailedTimes,
        min: proxyChainMinMaxFailedTimes,
        max: proxyChainMaxMaxFailedTimes,
      );
      final tolerance = _clampInt(
        chain.tolerance,
        min: 0,
        max: proxyChainMaxToleranceMillis,
      );
      addedGroups.add({
        'name': groupName,
        'type': chain.strategy.yamlValue,
        'proxies': derivedNames,
        'url': testUrl,
        'interval': interval,
        'timeout': timeout,
        'max-failed-times': maxFailedTimes,
        'lazy': chain.lazy,
        'empty-fallback': 'REJECT',
        if (expectedStatus.isNotEmpty) 'expected-status': expectedStatus,
        if (chain.strategy == ProxyChainStrategy.urlTest && tolerance > 0)
          'tolerance': tolerance,
        if (chain.disableUdp) 'disable-udp': true,
      });
    }
    exposedGroupNames.add(groupName);
  }

  if (exposedGroupNames.isEmpty) {
    return (
      config: normalizedConfig,
      generatedGroupNames: const {},
      conflicts: conflicts,
    );
  }

  final updatedGroups = <Map<String, dynamic>>[];
  for (final rawGroup in rawGroupsList) {
    if (rawGroup is! Map) {
      continue;
    }
    final group = Map<String, dynamic>.from(rawGroup);
    if (group['include-all'] == true || group['include-all-proxies'] == true) {
      group['exclude-filter'] = _mergeExcludeFilter(
        group['exclude-filter'],
        _proxyChainExcludePattern,
      );
    }
    final type = group['type'];
    final name = group['name'];
    final isHidden = group['hidden'] == true;
    final isAuto = type is String && _autoGroupTypes.contains(type);
    if (!isAuto &&
        !isHidden &&
        name != 'GLOBAL' &&
        !_isPureReservedGroup(group)) {
      final proxies = group['proxies'] is List
          ? List<String>.from(
              (group['proxies'] as List).map((e) => e.toString()),
            )
          : <String>[];
      for (final chainName in exposedGroupNames) {
        if (!proxies.contains(chainName)) {
          proxies.add(chainName);
        }
      }
      group['proxies'] = proxies;
    }
    updatedGroups.add(group);
  }

  final nextConfig = Map<String, dynamic>.from(normalizedConfig);
  nextConfig['proxies'] = [...rawProxies, ...addedProxies];
  nextConfig['proxy-groups'] = [...updatedGroups, ...addedGroups];
  return (
    config: nextConfig,
    generatedGroupNames: exposedGroupNames.toSet(),
    conflicts: conflicts,
  );
}

String _mergeExcludeFilter(Object? current, String pattern) {
  if (current is! String || current.trim().isEmpty) {
    return pattern;
  }
  final parts = current.split('`').map((item) => item.trim()).toList();
  if (parts.contains(pattern)) {
    return current;
  }
  return '$current`$pattern';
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
