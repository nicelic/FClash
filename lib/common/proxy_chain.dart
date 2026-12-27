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

const _autoGroupTypes = {'url-test', 'fallback', 'load-balance'};
const _udpDependentProxyTypes = {
  'hysteria',
  'hysteria2',
  'tuic',
  'shadowquic',
  'wireguard',
};
const _suspiciousShrinkMaxNodes = 3;

final _proxyChainExcludePattern = '^${RegExp.escape(proxyChainDerivedPrefix)}';
final _httpStatusTokenPattern = RegExp(r'^(\d{3})(?:-(\d{3}))?$');

typedef ProxyChainApplyResult = ({
  Map<String, dynamic> config,
  Set<String> generatedGroupNames,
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

class ProxyChainReconcileResult {
  final List<ProxyChain> keptChains;
  final List<ProxyChain> removedChains;
  final Map<String, List<String>> removedNodesByChain;
  final bool skippedEmptySubscription;
  final bool skippedSuspiciousShrink;

  const ProxyChainReconcileResult({
    required this.keptChains,
    required this.removedChains,
    required this.removedNodesByChain,
    this.skippedEmptySubscription = false,
    this.skippedSuspiciousShrink = false,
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

ProxyChainReconcileResult reconcileProxyChains({
  required List<ProxyChain> chains,
  required Set<String> availableProxyNames,
}) {
  if (chains.isEmpty || availableProxyNames.isEmpty) {
    return ProxyChainReconcileResult(
      keptChains: chains,
      removedChains: const [],
      removedNodesByChain: const {},
      skippedEmptySubscription:
          chains.isNotEmpty && availableProxyNames.isEmpty,
    );
  }
  final trimmedAvailable = {
    for (final name in availableProxyNames) name.trim(),
  };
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
  if (removed.length == chains.length &&
      !anyOverlap &&
      trimmedAvailable.length <= _suspiciousShrinkMaxNodes) {
    return ProxyChainReconcileResult(
      keptChains: chains,
      removedChains: const [],
      removedNodesByChain: const {},
      skippedSuspiciousShrink: true,
    );
  }
  return ProxyChainReconcileResult(
    keptChains: kept,
    removedChains: removed,
    removedNodesByChain: removedNodesByChain,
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
        result[trimmed] = Map<String, dynamic>.from(entry);
      }
    }
  }
  return result;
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
  if (chains.isEmpty) {
    return (config: rawConfig, generatedGroupNames: const {});
  }
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return (config: rawConfig, generatedGroupNames: const {});
  }
  final proxyMap = extractRawProxyMap(rawConfig);
  if (proxyMap.isEmpty) {
    return (config: rawConfig, generatedGroupNames: const {});
  }
  final availableNames = proxyMap.keys.toSet();
  final rawGroupsList = rawConfig['proxy-groups'] is List
      ? rawConfig['proxy-groups'] as List
      : const [];
  final existingNames = <String>{
    ...proxyChainReservedNames,
    ...availableNames,
    ...extractRawGroupNames(rawConfig),
  };

  final addedProxies = <Map<String, dynamic>>[];
  final addedGroups = <Map<String, dynamic>>[];
  final exposedGroupNames = <String>[];

  for (final chain in chains) {
    var landings = _dedupeExisting(chain.landingNodes, availableNames);
    final landingSet = landings.toSet();
    var relays = _dedupeExisting(
      chain.relayNodes,
      availableNames,
    ).where((name) => !landingSet.contains(name)).toList();
    if (relays.isEmpty || landings.isEmpty) {
      continue;
    }
    if (relays.length > 1 && landings.length > 1) {
      if (relays.length > proxyChainMaxDualSideCount) {
        relays = relays.sublist(0, proxyChainMaxDualSideCount);
      }
      if (landings.length > proxyChainMaxDualSideCount) {
        landings = landings.sublist(0, proxyChainMaxDualSideCount);
      }
    }

    final groupName = _uniqueName(chain.name.trim(), existingNames);
    final derivedNames = <String>[];
    // Landing-major ordering keeps fallback on the same landing IP across relays.
    for (var l = 0; l < landings.length; l++) {
      final landingName = landings[l];
      final landingMap = proxyMap[landingName]!;
      for (var r = 0; r < relays.length; r++) {
        final relayName = relays[r];
        final derivedName = _uniqueName(
          '$proxyChainDerivedPrefix${chain.id}_${l}_${r}_$landingName <- $relayName',
          existingNames,
        );
        final derivedMap = Map<String, dynamic>.from(landingMap)
          ..['name'] = derivedName
          ..['dialer-proxy'] = relayName;
        addedProxies.add(derivedMap);
        derivedNames.add(derivedName);
      }
    }

    if (derivedNames.length == 1) {
      addedGroups.add({
        'name': groupName,
        'type': 'select',
        'proxies': derivedNames,
        if (chain.disableUdp) 'disable-udp': true,
      });
    } else {
      final expectedStatus = chain.expectedStatus.trim();
      final testUrl = chain.testUrl.trim();
      final interval = chain.interval < proxyChainMinIntervalSeconds
          ? proxyChainMinIntervalSeconds
          : chain.interval;
      final timeout = chain.timeout < proxyChainMinTimeoutMillis
          ? proxyChainMinTimeoutMillis
          : chain.timeout;
      final maxFailedTimes = chain.maxFailedTimes < proxyChainMinMaxFailedTimes
          ? proxyChainMinMaxFailedTimes
          : chain.maxFailedTimes;
      addedGroups.add({
        'name': groupName,
        'type': chain.strategy.yamlValue,
        'proxies': derivedNames,
        'url': testUrl.isEmpty ? defaultTestUrl : testUrl,
        'interval': interval,
        'timeout': timeout,
        'max-failed-times': maxFailedTimes,
        'lazy': chain.lazy,
        'empty-fallback': 'REJECT',
        if (expectedStatus.isNotEmpty) 'expected-status': expectedStatus,
        if (chain.strategy == ProxyChainStrategy.urlTest && chain.tolerance > 0)
          'tolerance': chain.tolerance,
        if (chain.disableUdp) 'disable-udp': true,
      });
    }
    exposedGroupNames.add(groupName);
  }

  if (exposedGroupNames.isEmpty) {
    return (config: rawConfig, generatedGroupNames: const {});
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

  final nextConfig = Map<String, dynamic>.from(rawConfig);
  nextConfig['proxies'] = [...rawProxies, ...addedProxies];
  nextConfig['proxy-groups'] = [...updatedGroups, ...addedGroups];
  return (config: nextConfig, generatedGroupNames: exposedGroupNames.toSet());
}

String _uniqueName(String base, Set<String> taken) {
  final candidate = base.isEmpty ? 'chain' : base;
  if (taken.add(candidate)) {
    return candidate;
  }
  var index = 2;
  while (!taken.add('$candidate ($index)')) {
    index++;
  }
  return '$candidate ($index)';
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
