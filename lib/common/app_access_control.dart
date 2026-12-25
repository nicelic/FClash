import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const defaultForceProxySubRuleName = 'flclash_force_proxy';

const _knownStandardRuleActions = {
  'DOMAIN',
  'DOMAIN-SUFFIX',
  'DOMAIN-KEYWORD',
  'DOMAIN-WILDCARD',
  'GEOSITE',
  'IP-CIDR',
  'IP-CIDR6',
  'IP-SUFFIX',
  'IP-ASN',
  'GEOIP',
  'SRC-GEOIP',
  'SRC-IP-ASN',
  'SRC-IP-CIDR',
  'SRC-IP-SUFFIX',
  'DST-PORT',
  'SRC-PORT',
  'IN-PORT',
  'IN-TYPE',
  'IN-USER',
  'IN-NAME',
  'REMATCH-NAME',
  'PROCESS-PATH',
  'PROCESS-PATH-WILDCARD',
  'PROCESS-NAME',
  'PROCESS-NAME-WILDCARD',
  'UID',
  'NETWORK',
  'DSCP',
  'RULE-SET',
};

const _commaPayloadRuleActions = {
  'AND',
  'OR',
  'NOT',
  'SUB-RULE',
  'DOMAIN-REGEX',
  'PROCESS-NAME-REGEX',
  'PROCESS-PATH-REGEX',
};

const _privateDomainSuffixes = [
  'localhost',
  'local',
  'lan',
  'home.arpa',
  'localdomain',
];

final _privateRuleSetToken = RegExp(r'(^|[-_./])(private|lan|local)($|[-_./])');

final _ipv4PrivateRanges = <(int, int)>[
  (_ipv4ToInt(0, 0, 0, 0), 8),
  (_ipv4ToInt(10, 0, 0, 0), 8),
  (_ipv4ToInt(100, 64, 0, 0), 10),
  (_ipv4ToInt(127, 0, 0, 0), 8),
  (_ipv4ToInt(169, 254, 0, 0), 16),
  (_ipv4ToInt(172, 16, 0, 0), 12),
  (_ipv4ToInt(192, 168, 0, 0), 16),
  (_ipv4ToInt(224, 0, 0, 0), 4),
];

enum _RuleTargetKind { direct, reject, pass, global, mixed, proxy, unknown }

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
}

class BuiltAppAccessRules {
  final List<String> prependRules;
  final Map<String, List<String>> subRules;
  final ProxyFallbackResolution resolution;
  final bool hasProxyEntries;

  const BuiltAppAccessRules({
    required this.prependRules,
    required this.subRules,
    required this.resolution,
    required this.hasProxyEntries,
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
      return _basenameOf(processPath);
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

class _RawRuleFields {
  final String rawAction;
  final String upperAction;
  final String payload;
  final String target;
  final List<String> tail;
  final bool isMatch;
  final bool isSubRule;

  const _RawRuleFields({
    required this.rawAction,
    required this.upperAction,
    required this.payload,
    required this.target,
    required this.tail,
    required this.isMatch,
    required this.isSubRule,
  });

  String rebuildWithTarget(String nextTarget) {
    if (isMatch) {
      return '$rawAction,$nextTarget';
    }
    if (tail.isEmpty) {
      return '$rawAction,$payload,$nextTarget';
    }
    return '$rawAction,$payload,$nextTarget,${tail.join(',')}';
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
  final raw =
      matchType == AppAccessMatchType.processPath &&
          processPath.trim().isNotEmpty
      ? processPath.trim()
      : process.trim().isNotEmpty
      ? process.trim()
      : processPath.trim();
  if (raw.isEmpty) {
    return '';
  }
  return isWindows ? raw.toLowerCase() : raw;
}

String extractProcessBasename(String path) => _basenameOf(path);

String _basenameOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  if (index == -1 || index == normalized.length - 1) {
    return path;
  }
  return normalized.substring(index + 1);
}

int _ipv4ToInt(int a, int b, int c, int d) {
  return ((a & 0xff) << 24) |
      ((b & 0xff) << 16) |
      ((c & 0xff) << 8) |
      (d & 0xff);
}

bool _isPrivateIpv4Cidr(String cidr) {
  final slash = cidr.indexOf('/');
  final ipText = slash == -1 ? cidr : cidr.substring(0, slash);
  final prefixLen = slash == -1 ? 32 : int.tryParse(cidr.substring(slash + 1));
  if (prefixLen == null || prefixLen < 0 || prefixLen > 32) {
    return false;
  }
  final addr = InternetAddress.tryParse(ipText);
  if (addr == null || addr.type != InternetAddressType.IPv4) {
    return false;
  }
  final bytes = addr.rawAddress;
  final value = _ipv4ToInt(bytes[0], bytes[1], bytes[2], bytes[3]);
  for (final (network, maskBits) in _ipv4PrivateRanges) {
    if (prefixLen < maskBits) {
      continue;
    }
    final mask = maskBits == 0
        ? 0
        : (0xffffffff << (32 - maskBits)) & 0xffffffff;
    if ((value & mask) == (network & mask)) {
      return true;
    }
  }
  return false;
}

bool _isPrivateIpv6Cidr(String cidr) {
  final slash = cidr.indexOf('/');
  final ipText = slash == -1 ? cidr : cidr.substring(0, slash);
  final prefixLen = slash == -1 ? 128 : int.tryParse(cidr.substring(slash + 1));
  if (prefixLen == null || prefixLen < 0 || prefixLen > 128) {
    return false;
  }
  final addr = InternetAddress.tryParse(ipText);
  if (addr == null || addr.type != InternetAddressType.IPv6) {
    return false;
  }
  final bytes = addr.rawAddress;
  final isLoopback =
      prefixLen == 128 &&
      bytes.sublist(0, 15).every((b) => b == 0) &&
      bytes[15] == 1;
  if (isLoopback) return true;
  if (prefixLen >= 7 && (bytes[0] & 0xfe) == 0xfc) return true;
  if (prefixLen >= 10 && bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) {
    return true;
  }
  if (prefixLen >= 8 && bytes[0] == 0xff) return true;
  return false;
}

bool isPrivateDirectRule(String rawRule) {
  final parsed = _parseRawRuleFields(rawRule);
  if (parsed == null || parsed.isMatch) {
    return false;
  }
  final payload = parsed.payload.trim().toLowerCase();
  return switch (parsed.upperAction) {
    'GEOIP' => payload == 'private',
    'GEOSITE' => payload == 'private',
    'RULE-SET' => _privateRuleSetToken.hasMatch(payload),
    'DOMAIN' || 'DOMAIN-SUFFIX' || 'DOMAIN-FULL' => _privateDomainSuffixes.any(
      (suffix) => payload == suffix || payload.endsWith('.$suffix'),
    ),
    'IP-CIDR' => _isPrivateIpv4Cidr(payload),
    'IP-CIDR6' => _isPrivateIpv6Cidr(payload),
    _ => false,
  };
}

_RawRuleFields? _parseRawRuleFields(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final fields = trimmed.split(',').map((item) => item.trim()).toList();
  if (fields.length < 2) {
    return null;
  }
  final rawAction = fields.first;
  final upperAction = rawAction.toUpperCase();
  if (upperAction == 'MATCH') {
    final target = fields[1];
    if (target.isEmpty) return null;
    return _RawRuleFields(
      rawAction: rawAction,
      upperAction: upperAction,
      payload: '',
      target: target,
      tail: const [],
      isMatch: true,
      isSubRule: false,
    );
  }
  if (fields.length < 3) {
    return null;
  }
  if (_commaPayloadRuleActions.contains(upperAction)) {
    final target = fields.last;
    final payload = fields.sublist(1, fields.length - 1).join(',');
    if (target.isEmpty || payload.isEmpty) return null;
    return _RawRuleFields(
      rawAction: rawAction,
      upperAction: upperAction,
      payload: payload,
      target: target,
      tail: const [],
      isMatch: false,
      isSubRule: upperAction == 'SUB-RULE',
    );
  }
  if (!_knownStandardRuleActions.contains(upperAction)) {
    return null;
  }
  final payload = fields[1];
  final target = fields[2];
  if (target.isEmpty) return null;
  return _RawRuleFields(
    rawAction: rawAction,
    upperAction: upperAction,
    payload: payload,
    target: target,
    tail: fields.skip(3).toList(),
    isMatch: false,
    isSubRule: false,
  );
}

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
  final classifier = _TargetClassifier(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final seen = <String>{};
  final candidates = <String>[];
  for (final group in proxyGroupDefs) {
    final name = _trimmedString(group['name']);
    if (name.isEmpty || !seen.add(name)) continue;
    if (classifier.isUsableProxyTarget(name)) {
      candidates.add(name);
    }
  }
  for (final proxy in proxyNames) {
    final name = proxy.trim();
    if (name.isEmpty || !seen.add(name)) continue;
    if (classifier.isUsableProxyTarget(name)) {
      candidates.add(name);
    }
  }
  return candidates;
}

ProxyFallbackResolution resolveProxyFallbackGroup({
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  required List<String> rules,
  String? manualGroup,
  String? overrideMatchTarget,
}) {
  final classifier = _TargetClassifier(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final trimmedManual = manualGroup?.trim();
  if (trimmedManual != null && trimmedManual.isNotEmpty) {
    if (classifier.isUsableProxyTarget(trimmedManual)) {
      return ProxyFallbackResolution(
        group: trimmedManual,
        source: ProxyFallbackSource.manual,
      );
    }
    final autoGroup = _detectAutoFallbackGroup(
      classifier: classifier,
      proxyGroupDefs: proxyGroupDefs,
      proxyNames: proxyNames,
      rules: rules,
      overrideMatchTarget: overrideMatchTarget,
    );
    return ProxyFallbackResolution(
      group: autoGroup,
      source: autoGroup != null
          ? ProxyFallbackSource.autoReplaced
          : ProxyFallbackSource.none,
      previousManualGroup: trimmedManual,
    );
  }
  final autoGroup = _detectAutoFallbackGroup(
    classifier: classifier,
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
    rules: rules,
    overrideMatchTarget: overrideMatchTarget,
  );
  return ProxyFallbackResolution(
    group: autoGroup,
    source: autoGroup != null
        ? ProxyFallbackSource.auto
        : ProxyFallbackSource.none,
  );
}

String? _detectAutoFallbackGroup({
  required _TargetClassifier classifier,
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  required List<String> rules,
  String? overrideMatchTarget,
}) {
  final trimmedOverride = overrideMatchTarget?.trim();
  if (trimmedOverride != null &&
      trimmedOverride.isNotEmpty &&
      classifier.isUsableProxyTarget(trimmedOverride)) {
    return trimmedOverride;
  }

  for (var i = rules.length - 1; i >= 0; i--) {
    final parsed = _parseRawRuleFields(rules[i]);
    if (parsed == null || !parsed.isMatch) continue;
    if (classifier.isUsableProxyTarget(parsed.target)) {
      return parsed.target;
    }
    break;
  }

  final groupDefByName = <String, Map<String, dynamic>>{};
  for (final group in proxyGroupDefs) {
    final name = _trimmedString(group['name']);
    if (name.isNotEmpty) {
      groupDefByName.putIfAbsent(name, () => group);
    }
  }

  final ruleCounts = <String, int>{};
  for (final rule in rules) {
    final parsed = _parseRawRuleFields(rule);
    if (parsed == null || parsed.isMatch || parsed.isSubRule) continue;
    if (!classifier.isUsableProxyTarget(parsed.target)) continue;
    ruleCounts[parsed.target] = (ruleCounts[parsed.target] ?? 0) + 1;
  }
  if (ruleCounts.isNotEmpty) {
    final ranked = ruleCounts.entries.toList()
      ..sort((a, b) {
        final countCmp = b.value.compareTo(a.value);
        if (countCmp != 0) return countCmp;
        final scoreA = _scoreGroupCandidate(a.key, groupDefByName[a.key]);
        final scoreB = _scoreGroupCandidate(b.key, groupDefByName[b.key]);
        return scoreB.compareTo(scoreA);
      });
    final best = ranked.first;
    final bestIsGroup = groupDefByName.containsKey(best.key);
    if (bestIsGroup) {
      return best.key;
    }
  }

  final usableGroups = [
    for (final group in proxyGroupDefs)
      if (classifier.isUsableProxyTarget(_trimmedString(group['name']))) group,
  ];
  if (usableGroups.isNotEmpty) {
    usableGroups.sort((a, b) {
      final scoreA = _scoreGroupCandidate(_trimmedString(a['name']), a);
      final scoreB = _scoreGroupCandidate(_trimmedString(b['name']), b);
      return scoreB.compareTo(scoreA);
    });
    return _trimmedString(usableGroups.first['name']);
  }

  for (final name in proxyNames) {
    if (classifier.isUsableProxyTarget(name)) {
      return name;
    }
  }
  return null;
}

int _scoreGroupCandidate(String name, Map<String, dynamic>? def) {
  var score = 0;
  final type = def == null ? '' : _trimmedString(def['type']).toLowerCase();
  if (type == 'select') {
    score += 30;
  } else if (type == 'url-test' ||
      type == 'fallback' ||
      type == 'load-balance') {
    score += 10;
  }

  final lower = name.toLowerCase();
  if (name.contains('节点选择') || name.contains('代理选择')) {
    score += 40;
  }
  if (lower.contains('proxies') || lower.contains('proxy')) {
    score += 25;
  }
  if (lower.contains('select')) {
    score += 20;
  }
  if (name.contains('选择') || name.contains('节点') || name.contains('代理')) {
    score += 15;
  }
  if (lower.contains('main') ||
      lower.contains('default') ||
      lower.contains('outbound')) {
    score += 10;
  }

  for (final bad in const [
    '直连',
    'direct',
    '广告',
    '拦截',
    'adblock',
    'reject',
    '故障',
    '测速',
    '延迟',
    '自动',
    'auto',
  ]) {
    if (lower.contains(bad)) {
      score -= 35;
    }
  }
  return score;
}

class _TargetClassifier {
  final Map<String, Map<String, dynamic>> _groups = {};
  final Set<String> _proxies = {};
  final Map<String, _RuleTargetKind> _cache = {};

  _TargetClassifier({
    required List<Map<String, dynamic>> proxyGroupDefs,
    required List<String> proxyNames,
  }) {
    for (final group in proxyGroupDefs) {
      final name = _trimmedString(group['name']);
      if (name.isNotEmpty) {
        _groups.putIfAbsent(name, () => group);
      }
    }
    for (final name in proxyNames) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) {
        _proxies.add(trimmed);
      }
    }
  }

  bool isUsableProxyTarget(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final upper = trimmed.toUpperCase();
    if (RuleTarget.ruleTargets.contains(upper)) {
      return false;
    }
    if (!_groups.containsKey(trimmed) && !_proxies.contains(trimmed)) {
      return false;
    }
    final kind = classify(trimmed);
    return kind == _RuleTargetKind.proxy || kind == _RuleTargetKind.mixed;
  }

  _RuleTargetKind classify(String target, [Set<String>? visiting]) {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return _RuleTargetKind.unknown;
    final upper = trimmed.toUpperCase();
    switch (upper) {
      case 'DIRECT':
      case 'COMPATIBLE':
        return _RuleTargetKind.direct;
      case 'REJECT':
      case 'REJECT-DROP':
        return _RuleTargetKind.reject;
      case 'PASS':
      case 'PASS-RULE':
        return _RuleTargetKind.pass;
      case 'GLOBAL':
        return _RuleTargetKind.global;
    }
    final cached = _cache[trimmed];
    if (cached != null) return cached;

    final group = _groups[trimmed];
    if (group == null) {
      final kind = _proxies.contains(trimmed)
          ? _RuleTargetKind.proxy
          : _RuleTargetKind.unknown;
      _cache[trimmed] = kind;
      return kind;
    }

    final nextVisiting = visiting ?? <String>{};
    if (!nextVisiting.add(trimmed)) {
      return _RuleTargetKind.proxy;
    }

    final hasProviders =
        (group['use'] is List && (group['use'] as List).isNotEmpty) ||
        group['include-all'] == true ||
        group['include-all-proxies'] == true ||
        group['include-all-providers'] == true;
    final staticMembers = [
      if (group['proxies'] is List)
        for (final member in group['proxies'] as List)
          if (member != null && member.toString().trim().isNotEmpty)
            member.toString().trim(),
    ];

    final _RuleTargetKind result;
    if (hasProviders) {
      var hasStaticDirect = false;
      for (final member in staticMembers) {
        final memberKind = classify(member, nextVisiting);
        if (memberKind == _RuleTargetKind.direct ||
            memberKind == _RuleTargetKind.global ||
            memberKind == _RuleTargetKind.mixed) {
          hasStaticDirect = true;
          break;
        }
      }
      result = hasStaticDirect ? _RuleTargetKind.mixed : _RuleTargetKind.proxy;
    } else if (staticMembers.isEmpty) {
      result = _RuleTargetKind.mixed;
    } else {
      var allDirect = true;
      var allReject = true;
      var hasDirectOrGlobal = false;
      var hasProxy = false;
      for (final member in staticMembers) {
        final memberKind = classify(member, nextVisiting);
        if (memberKind != _RuleTargetKind.direct) allDirect = false;
        if (memberKind != _RuleTargetKind.reject) allReject = false;
        if (memberKind == _RuleTargetKind.direct ||
            memberKind == _RuleTargetKind.global ||
            memberKind == _RuleTargetKind.mixed) {
          hasDirectOrGlobal = true;
        }
        if (memberKind == _RuleTargetKind.proxy ||
            memberKind == _RuleTargetKind.mixed) {
          hasProxy = true;
        }
      }
      if (allDirect) {
        result = _RuleTargetKind.direct;
      } else if (allReject) {
        result = _RuleTargetKind.reject;
      } else if (hasDirectOrGlobal && hasProxy) {
        result = _RuleTargetKind.mixed;
      } else if (hasProxy) {
        result = _RuleTargetKind.proxy;
      } else {
        result = _RuleTargetKind.mixed;
      }
    }

    nextVisiting.remove(trimmed);
    _cache[trimmed] = result;
    return result;
  }
}

String _trimmedString(Object? value) => value is String ? value.trim() : '';

String _allocateSubRuleName(String base, Set<String> occupied) {
  if (occupied.add(base)) {
    return base;
  }
  var index = 1;
  while (true) {
    final candidate = '${base}_$index';
    if (occupied.add(candidate)) {
      return candidate;
    }
    index++;
  }
}

bool _hasBalancedParens(String value) {
  var depth = 0;
  for (final codeUnit in value.codeUnits) {
    if (codeUnit == 0x28) {
      depth++;
    } else if (codeUnit == 0x29) {
      depth--;
      if (depth < 0) return false;
    }
  }
  return depth == 0;
}

String _escapeRegexPattern(String input) {
  return input.replaceAllMapped(
    RegExp(r'[.*+?^${}()|[\]\\]'),
    (match) => '\\${match.group(0)}',
  );
}

String _buildProcessMatcherForTopLevel(AppAccessRule rule, String target) {
  final isPath =
      rule.matchType == AppAccessMatchType.processPath &&
      rule.processPath.trim().isNotEmpty;
  final value = isPath
      ? rule.processPath.trim()
      : rule.processName.trim().isNotEmpty
      ? rule.processName.trim()
      : rule.processPath.trim();
  if (value.isEmpty) {
    return '';
  }
  if (!value.contains(',')) {
    final action = isPath ? 'PROCESS-PATH' : 'PROCESS-NAME';
    return '$action,$value,$target';
  }
  final action = isPath ? 'PROCESS-PATH-REGEX' : 'PROCESS-NAME-REGEX';
  return '$action,^${_escapeRegexPattern(value)}\$,$target';
}

String _buildProcessSubRuleRule(AppAccessRule rule, String subRuleName) {
  final isPath =
      rule.matchType == AppAccessMatchType.processPath &&
      rule.processPath.trim().isNotEmpty;
  final value = isPath
      ? rule.processPath.trim()
      : rule.processName.trim().isNotEmpty
      ? rule.processName.trim()
      : rule.processPath.trim();
  if (value.isEmpty) {
    return '';
  }
  if (!value.contains(',') && _hasBalancedParens(value)) {
    final action = isPath ? 'PROCESS-PATH' : 'PROCESS-NAME';
    return 'SUB-RULE,($action,$value),$subRuleName';
  }
  // Unbalanced parentheses break mihomo's logic-rule parser, so match them via '.'.
  final safePattern = _escapeRegexPattern(
    value,
  ).replaceAll(r'\(', '.').replaceAll(r'\)', '.');
  final action = isPath ? 'PROCESS-PATH-REGEX' : 'PROCESS-NAME-REGEX';
  return 'SUB-RULE,($action,^$safePattern\$),$subRuleName';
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
  final resolution = resolveProxyFallbackGroup(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
    rules: effectiveRules,
    manualGroup: manualGroup,
    overrideMatchTarget: overrideMatchTarget,
  );
  final platformRules = config.rulesFor(platformKey);
  final hasProxyEntries = platformRules.any(
    (item) => item.action == AppAccessAction.proxy,
  );
  if (!config.enable || platformRules.isEmpty) {
    return BuiltAppAccessRules(
      prependRules: const [],
      subRules: const {},
      resolution: resolution,
      hasProxyEntries: hasProxyEntries,
    );
  }

  final rejectEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.reject) item,
  ];
  final directEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.direct) item,
  ];
  final proxyEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.proxy) item,
  ];

  final prepend = <String>[];
  for (final entry in rejectEntries) {
    final rule = _buildProcessMatcherForTopLevel(
      entry,
      RuleTarget.REJECT.value,
    );
    if (rule.isNotEmpty) prepend.add(rule);
  }
  for (final entry in directEntries) {
    final rule = _buildProcessMatcherForTopLevel(
      entry,
      RuleTarget.DIRECT.value,
    );
    if (rule.isNotEmpty) prepend.add(rule);
  }

  final generatedSubRules = <String, List<String>>{};
  final fallbackProxy = resolution.group;
  if (proxyEntries.isNotEmpty && fallbackProxy != null) {
    final classifier = _TargetClassifier(
      proxyGroupDefs: proxyGroupDefs,
      proxyNames: proxyNames,
    );
    final occupiedNames = <String>{...existingSubRules.keys};
    final clonedNameMap = <String, String>{};
    final rootSubRuleName = _allocateSubRuleName(
      defaultForceProxySubRuleName,
      occupiedNames,
    );

    List<String> rewriteRuleList(
      List<String> sourceRules, {
      required bool ensureMatch,
    }) {
      final out = <String>[];
      var hasMatch = false;
      for (final rawRule in sourceRules) {
        final parsed = _parseRawRuleFields(rawRule);
        if (parsed == null) {
          out.add(rawRule);
          continue;
        }
        if (parsed.isMatch) {
          hasMatch = true;
          final kind = classifier.classify(parsed.target);
          final shouldRewrite =
              kind == _RuleTargetKind.direct ||
              kind == _RuleTargetKind.global ||
              kind == _RuleTargetKind.unknown;
          out.add(
            shouldRewrite ? parsed.rebuildWithTarget(fallbackProxy) : rawRule,
          );
          continue;
        }
        if (parsed.isSubRule) {
          final originalSubName = parsed.target;
          final originalSubRules = existingSubRules[originalSubName];
          if (originalSubRules != null) {
            var clonedName = clonedNameMap[originalSubName];
            if (clonedName == null) {
              clonedName = _allocateSubRuleName(
                '${rootSubRuleName}__$originalSubName',
                occupiedNames,
              );
              clonedNameMap[originalSubName] = clonedName;
              generatedSubRules[clonedName] = const [];
              generatedSubRules[clonedName] = rewriteRuleList(
                originalSubRules,
                ensureMatch: false,
              );
            }
            out.add(parsed.rebuildWithTarget(clonedName));
          } else {
            out.add(rawRule);
          }
          continue;
        }
        final kind = classifier.classify(parsed.target);
        if (kind == _RuleTargetKind.direct || kind == _RuleTargetKind.global) {
          if (config.keepPrivateDirect &&
              kind == _RuleTargetKind.direct &&
              isPrivateDirectRule(rawRule)) {
            out.add(rawRule);
          } else {
            out.add(parsed.rebuildWithTarget(fallbackProxy));
          }
        } else {
          out.add(rawRule);
        }
      }
      if (ensureMatch && !hasMatch) {
        out.add('MATCH,$fallbackProxy');
      }
      return out;
    }

    generatedSubRules[rootSubRuleName] = rewriteRuleList(
      effectiveRules,
      ensureMatch: true,
    );
    for (final entry in proxyEntries) {
      final rule = _buildProcessSubRuleRule(entry, rootSubRuleName);
      if (rule.isNotEmpty) prepend.add(rule);
    }
  }

  return BuiltAppAccessRules(
    prependRules: prepend,
    subRules: generatedSubRules,
    resolution: resolution,
    hasProxyEntries: hasProxyEntries,
  );
}
