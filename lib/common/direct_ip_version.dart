import 'package:fl_clash/common/proxy_chain.dart';
import 'package:fl_clash/common/rule_fields.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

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
  final baseName = directOutboundBaseName(version);
  if (baseName == null || version == null) {
    return (config: rawConfig, outboundName: null, rewrittenGroups: const {});
  }

  final rawProxies = rawConfig['proxies'] is List
      ? List<dynamic>.from(rawConfig['proxies'] as List)
      : <dynamic>[];
  final originalProxyNames = <String>[
    for (final item in rawProxies)
      if (item is Map &&
          item['name'] is String &&
          _isExpandableProxyType(item['type']))
        (item['name'] as String).trim(),
  ].where((name) => name.isNotEmpty).toList();

  final outboundName = _allocateDirectOutboundName(baseName, rawConfig);
  final excludePattern = '^${RegExp.escape(outboundName)}\$';
  final nextConfig = Map<String, dynamic>.from(rawConfig);

  final rawGroups = rawConfig['proxy-groups'];
  final rewrittenGroups = <String>{};
  if (rawGroups is List) {
    nextConfig['proxy-groups'] = [
      for (final rawGroup in rawGroups)
        if (rawGroup is Map)
          _rewriteProxyGroup(
            Map<String, dynamic>.from(rawGroup),
            outboundName: outboundName,
            excludePattern: excludePattern,
            originalProxyNames: originalProxyNames,
            rewrittenGroups: rewrittenGroups,
          )
        else
          rawGroup,
    ];
  }

  final rawRules = rawConfig['rules'] is List
      ? [for (final item in rawConfig['rules'] as List) item.toString()]
      : const <String>[];
  nextConfig['rules'] = _rewriteRuleList(
    rawRules,
    outboundName: outboundName,
    ensureMatch: true,
  );

  final rawSubRules = rawConfig['sub-rules'];
  if (rawSubRules is Map) {
    nextConfig['sub-rules'] = {
      for (final entry in rawSubRules.entries)
        entry.key: entry.value is List
            ? _rewriteRuleList(
                [for (final item in entry.value as List) item.toString()],
                outboundName: outboundName,
                ensureMatch: false,
              )
            : entry.value,
    };
  }

  nextConfig['proxies'] = [
    ...rawProxies,
    <String, dynamic>{
      'name': outboundName,
      'type': 'direct',
      'ip-version': version.value,
    },
  ];

  return (
    config: nextConfig,
    outboundName: outboundName,
    rewrittenGroups: Set.unmodifiable(rewrittenGroups),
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

bool _isExpandableProxyType(Object? rawType) {
  final type = rawType?.toString().trim().toLowerCase() ?? '';
  return type != 'pass' && type != 'pass-rule';
}

String _allocateDirectOutboundName(
  String baseName,
  Map<String, dynamic> rawConfig,
) {
  final occupied = <String>{...proxyChainReservedNames};
  void addNamesFromList(Object? rawList) {
    if (rawList is! List) return;
    for (final item in rawList) {
      if (item is Map && item['name'] is String) {
        final name = (item['name'] as String).trim();
        if (name.isNotEmpty) occupied.add(name);
      }
    }
  }

  void addKeysFromMap(Object? rawMap) {
    if (rawMap is! Map) return;
    for (final key in rawMap.keys) {
      final name = key.toString().trim();
      if (name.isNotEmpty) occupied.add(name);
    }
  }

  addNamesFromList(rawConfig['proxies']);
  addNamesFromList(rawConfig['proxy-groups']);
  addKeysFromMap(rawConfig['sub-rules']);
  addKeysFromMap(rawConfig['proxy-providers']);

  var candidate = baseName;
  var suffix = 2;
  while (occupied.contains(candidate) ||
      isReservedOrDerivedProxyChainName(candidate)) {
    candidate = '${baseName}_$suffix';
    suffix++;
  }
  return candidate;
}

List<String> _rewriteRuleList(
  List<String> rules, {
  required String outboundName,
  required bool ensureMatch,
}) {
  final output = <String>[];
  var hasMatch = false;
  for (final rawRule in rules) {
    final parsed = parseRawRuleFields(rawRule);
    if (parsed == null) {
      output.add(rawRule);
      continue;
    }
    if (parsed.isMatch) {
      hasMatch = true;
    }
    if (parsed.isSubRule || parsed.target != directOutbound) {
      output.add(rawRule);
      continue;
    }
    output.add(parsed.rebuildWithTarget(outboundName));
  }
  if (ensureMatch && !hasMatch) {
    output.add('MATCH,$outboundName');
  }
  return output;
}

Map<String, dynamic> _rewriteProxyGroup(
  Map<String, dynamic> group, {
  required String outboundName,
  required String excludePattern,
  required List<String> originalProxyNames,
  required Set<String> rewrittenGroups,
}) {
  final groupName = group['name']?.toString().trim() ?? '';
  final isGlobal = groupName == 'GLOBAL';
  final includeAll = group['include-all'] == true;
  final includeAllProxies = group['include-all-proxies'] == true;
  final needsProxyExclusion = !isGlobal && (includeAll || includeAllProxies);

  final rawProxies = group['proxies'];
  final hasDirectMember =
      rawProxies is List &&
      rawProxies.any((item) => item.toString().trim() == directOutbound);

  if (group['empty-fallback']?.toString().trim() == directOutbound) {
    group['empty-fallback'] = outboundName;
  }

  if (rawProxies is! List || !hasDirectMember) {
    if (needsProxyExclusion) {
      group['exclude-filter'] = mergeExcludeFilter(
        group['exclude-filter'],
        excludePattern,
      );
    }
    return group;
  }

  if (needsProxyExclusion) {
    // groupbase.go applies exclude-filter to explicit proxies too, so a hybrid
    // group expands AllProxies instead of appending an exclude-filter that
    // would drop the rewritten outbound.
    final expanded = _expandAllProxies(
      originalProxyNames,
      filter: group['filter'],
    );
    if (expanded == null) {
      return group;
    }
    final nextProxies = <String>[];
    final seen = <String>{};
    void addUnique(String name) {
      if (name.isNotEmpty && seen.add(name)) {
        nextProxies.add(name);
      }
    }

    for (final item in rawProxies) {
      final member = item.toString().trim();
      addUnique(member == directOutbound ? outboundName : member);
    }
    for (final name in expanded) {
      addUnique(name);
    }
    group['proxies'] = nextProxies;
    if (includeAll) {
      group['include-all'] = false;
      group['include-all-providers'] = true;
    }
    if (includeAllProxies) {
      group['include-all-proxies'] = false;
    }
  } else {
    final nextProxies = <String>[];
    final seen = <String>{};
    for (final item in rawProxies) {
      final rawMember = item.toString();
      final member = rawMember.trim() == directOutbound
          ? outboundName
          : rawMember;
      if (member == outboundName) {
        if (seen.add(outboundName)) {
          nextProxies.add(outboundName);
        }
      } else {
        nextProxies.add(rawMember);
      }
    }
    group['proxies'] = nextProxies;
  }

  if (groupName.isNotEmpty) {
    rewrittenGroups.add(groupName);
  }
  return group;
}

List<String>? _expandAllProxies(
  List<String> originalProxyNames, {
  Object? filter,
}) {
  if (filter is! String || filter.trim().isEmpty) {
    return originalProxyNames;
  }
  final patterns = <RegExp>[];
  for (final rawBranch in filter.split('`')) {
    final compiled = _compileFilterPattern(rawBranch);
    if (compiled == null) {
      return null;
    }
    patterns.add(compiled);
  }
  return [
    for (final name in originalProxyNames)
      if (patterns.any((pattern) => pattern.hasMatch(name))) name,
  ];
}

final _leadingFlagsPattern = RegExp(r'^\(\?([ims]+)\)');

RegExp? _compileFilterPattern(String rawPattern) {
  var pattern = rawPattern;
  var caseSensitive = true;
  var multiLine = false;
  var dotAll = false;
  while (true) {
    final flagMatch = _leadingFlagsPattern.firstMatch(pattern);
    if (flagMatch == null) {
      break;
    }
    final flags = flagMatch.group(1)!;
    if (flags.contains('i')) caseSensitive = false;
    if (flags.contains('m')) multiLine = true;
    if (flags.contains('s')) dotAll = true;
    pattern = pattern.substring(flagMatch.end);
  }
  try {
    return RegExp(
      pattern,
      caseSensitive: caseSensitive,
      multiLine: multiLine,
      dotAll: dotAll,
    );
  } on FormatException {
    return null;
  }
}
