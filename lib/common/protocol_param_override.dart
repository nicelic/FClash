import 'dart:convert';

import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

const _maxRateMbPerSec = 100000;
const _maxWindowMb = 4096;
const _maxStreams = 1000000;
const _maxCwnd = 1000000;
const _maxKeepAliveMillis = 86400000;

const udpOverrideProtocols = <String>{
  'ss',
  'ssr',
  'socks5',
  'vmess',
  'vless',
  'trojan',
  'snell',
  'anytls',
  'mieru',
  'naive',
  'trusttunnel',
  'gost-relay',
  'wireguard',
  'masque',
  'tailscale',
  'zerotier',
  'easytier',
};

const udpOverTcpOverrideProtocols = <String>{'ss', 'naive'};

const smuxOverrideExcludedProtocols = <String>{
  'direct',
  'dns',
  'reject',
  'rematch',
};

const smuxProtocolOptions = <String>['smux', 'yamux', 'h2mux'];

enum ProtocolParamValueKind {
  rateMbPerSec,
  windowMb,
  positiveInt,
  nonNegativeInt,
}

enum ProtocolParamInputError {
  invalidNumber,
  integerOnly,
  negativeNotAllowed,
  outOfRange,
  initialExceedsMax,
  tooSmallRoundedToZero,
}

class ProtocolParamFieldSpec {
  final String key;
  final ProtocolParamValueKind kind;
  final int maxValue;
  final int? defaultHint;
  final bool isHalfWidth;

  const ProtocolParamFieldSpec({
    required this.key,
    required this.kind,
    required this.maxValue,
    this.defaultHint,
    this.isHalfWidth = false,
  });
}

class ProtocolParamParseResult {
  final String? normalizedInput;
  final String? yamlValue;
  final BigInt? numericValue;
  final ProtocolParamInputError? error;

  const ProtocolParamParseResult({
    this.normalizedInput,
    this.yamlValue,
    this.numericValue,
    this.error,
  });

  bool get isValid => error == null;
}

typedef NodeOverrideApplyRequest = ({
  Map<String, dynamic> rawConfig,
  List<ProtocolParamOverride> protocolOverrides,
  OutboundOverride outboundOverride,
});

typedef NodeOverrideApplyResult = ({
  Map<String, dynamic> config,
  int matched,
  int modified,
});

typedef OutboundOverrideTargetCounts = ({int udp, int udpOverTcp, int smux});

typedef ProviderCacheCountRequest = ({
  String providersDirPath,
  Map<String, dynamic> rawConfig,
});

typedef ProviderCacheCountResult = ({
  Map<ProtocolParamType, int> counts,
  int uncachedCount,
});

const protocolParamFieldSpecs =
    <ProtocolParamType, List<ProtocolParamFieldSpec>>{
      ProtocolParamType.hysteria: [
        ProtocolParamFieldSpec(
          key: 'up',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'down',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'recv-window-conn',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
        ProtocolParamFieldSpec(
          key: 'recv-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
      ],
      ProtocolParamType.hysteria2: [
        ProtocolParamFieldSpec(
          key: 'up',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'down',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'initial-stream-receive-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
        ProtocolParamFieldSpec(
          key: 'max-stream-receive-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
        ProtocolParamFieldSpec(
          key: 'initial-connection-receive-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
        ProtocolParamFieldSpec(
          key: 'max-connection-receive-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
        ),
      ],
      ProtocolParamType.shadowquic: [
        ProtocolParamFieldSpec(
          key: 'up',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'down',
          kind: ProtocolParamValueKind.rateMbPerSec,
          maxValue: _maxRateMbPerSec,
          isHalfWidth: true,
        ),
        ProtocolParamFieldSpec(
          key: 'max-open-streams',
          kind: ProtocolParamValueKind.positiveInt,
          maxValue: _maxStreams,
          defaultHint: 1024,
        ),
        ProtocolParamFieldSpec(
          key: 'recv-window-conn',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
          defaultHint: 0,
        ),
        ProtocolParamFieldSpec(
          key: 'recv-window',
          kind: ProtocolParamValueKind.windowMb,
          maxValue: _maxWindowMb,
          defaultHint: 0,
        ),
        ProtocolParamFieldSpec(
          key: 'cwnd',
          kind: ProtocolParamValueKind.positiveInt,
          maxValue: _maxCwnd,
          defaultHint: 32,
        ),
        ProtocolParamFieldSpec(
          key: 'keep-alive-interval',
          kind: ProtocolParamValueKind.nonNegativeInt,
          maxValue: _maxKeepAliveMillis,
          defaultHint: 10000,
        ),
      ],
    };

List<ProtocolParamFieldSpec> fieldsForProtocol(ProtocolParamType protocol) =>
    protocolParamFieldSpecs[protocol] ?? const [];

/// Matches mihomo's DefaultKeyReplacer (`_` -> `-`) and case-insensitive lookup.
String normalizeProtocolYamlKey(String raw) =>
    raw.trim().toLowerCase().replaceAll('_', '-');

ProtocolParamParseResult parseProtocolParamField(
  ProtocolParamFieldSpec spec,
  String raw,
) {
  final protocol = _protocolForSpec(spec);
  final encoded = parseProtocolParamFieldJsonSync(
    protocol: protocol.yamlValue,
    fieldKey: spec.key,
    raw: raw,
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final rawErr = map['error'] as String?;
  final rawNum = map['numericValue'];
  return ProtocolParamParseResult(
    normalizedInput: map['normalizedInput'] as String?,
    yamlValue: map['yamlValue'] as String?,
    numericValue: rawNum == null ? null : BigInt.parse(rawNum.toString()),
    error: rawErr == null
        ? null
        : ProtocolParamInputError.values.byName(rawErr),
  );
}

ProtocolParamType _protocolForSpec(ProtocolParamFieldSpec spec) {
  for (final entry in protocolParamFieldSpecs.entries) {
    if (entry.value.any((item) => item.key == spec.key)) {
      return entry.key;
    }
  }
  return ProtocolParamType.hysteria;
}

({
  Map<String, String> normalizedValues,
  Map<String, ProtocolParamInputError> fieldErrors,
})
validateProtocolParamInputs(
  ProtocolParamType protocol,
  Map<String, String> rawInputs,
) {
  final encoded = validateProtocolParamInputsJsonSync(
    protocol: protocol.yamlValue,
    rawInputsJson: json.encode(rawInputs),
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final normRaw = map['normalizedValues'] as Map<Object?, Object?>? ?? const {};
  final errRaw = map['fieldErrors'] as Map<Object?, Object?>? ?? const {};
  return (
    normalizedValues: {
      for (final entry in normRaw.entries)
        entry.key.toString(): entry.value.toString(),
    },
    fieldErrors: {
      for (final entry in errRaw.entries)
        entry.key.toString(): ProtocolParamInputError.values.byName(
          entry.value.toString(),
        ),
    },
  );
}

OutboundOverride normalizeOutboundOverride(OutboundOverride override) {
  final rawProtocol = override.smux.protocol?.trim().toLowerCase();
  final protocol =
      rawProtocol != null && smuxProtocolOptions.contains(rawProtocol)
      ? rawProtocol
      : null;
  int? positiveOrNull(int? value) => value != null && value > 0 ? value : null;
  return override.copyWith(
    smux: override.smux.copyWith(
      protocol: protocol,
      maxConnections: positiveOrNull(override.smux.maxConnections),
      minStreams: positiveOrNull(override.smux.minStreams),
      maxStreams: positiveOrNull(override.smux.maxStreams),
    ),
  );
}

Map<String, Object>? buildSmuxOverrideMap(SmuxOverride smux) {
  if (!smux.enabled) {
    return null;
  }
  final rawProtocol = smux.protocol?.trim().toLowerCase();
  return <String, Object>{
    'enabled': true,
    if (rawProtocol != null && smuxProtocolOptions.contains(rawProtocol))
      'protocol': rawProtocol,
    if (smux.maxConnections != null && smux.maxConnections! > 0)
      'max-connections': smux.maxConnections!,
    if (smux.minStreams != null && smux.minStreams! > 0)
      'min-streams': smux.minStreams!,
    if (smux.maxStreams != null && smux.maxStreams! > 0)
      'max-streams': smux.maxStreams!,
    'statistic': smux.statistic,
    'only-tcp': smux.onlyTcp,
  };
}

Map<String, String> buildProtocolYamlEntries(ProtocolParamOverride rule) {
  final entries = <String, String>{};
  for (final spec in fieldsForProtocol(rule.protocol)) {
    final raw = rule.values[spec.key];
    if (raw == null || raw.trim().isEmpty) {
      continue;
    }
    final result = parseProtocolParamField(spec, raw);
    if (result.isValid && result.yamlValue != null) {
      entries[spec.key] = result.yamlValue!;
    }
  }
  switch (rule.protocol) {
    case ProtocolParamType.hysteria:
      entries['fast-open'] = rule.fastOpen ? 'true' : 'false';
    case ProtocolParamType.hysteria2:
      break;
    case ProtocolParamType.shadowquic:
      entries['zero-rtt'] = rule.zeroRtt ? 'true' : 'false';
      entries['disable-mtu-discovery'] = rule.disableMtuDiscovery
          ? 'true'
          : 'false';
  }
  return entries;
}

int countActiveProtocolParamItems(ProtocolParamOverride rule) {
  var count = 0;
  for (final spec in fieldsForProtocol(rule.protocol)) {
    final value = rule.values[spec.key];
    if (value != null &&
        value.trim().isNotEmpty &&
        parseProtocolParamField(spec, value).yamlValue != null) {
      count++;
    }
  }
  return switch (rule.protocol) {
    ProtocolParamType.hysteria => count + 1,
    ProtocolParamType.hysteria2 => count,
    ProtocolParamType.shadowquic => count + 2,
  };
}

List<String> buildProtocolOverrideExprs(List<ProtocolParamOverride> overrides) {
  if (overrides.isEmpty) {
    return const [];
  }
  return buildAllNodeOverrideExprs(protocolOverrides: overrides);
}

List<String> buildOutboundOverrideExprs(OutboundOverride outbound) {
  return buildAllNodeOverrideExprs(outboundOverride: outbound);
}

List<String> buildAllNodeOverrideExprs({
  List<ProtocolParamOverride> protocolOverrides = const [],
  OutboundOverride outboundOverride = const OutboundOverride(),
}) {
  return buildAllNodeOverrideExprsJsonSync(
    protocolOverridesJson: json.encode([
      for (final item in protocolOverrides) item.toJson(),
    ]),
    outboundOverrideJson: json.encode(outboundOverride.toJson()),
  );
}

Map<String, dynamic> applyNodeOverridesToProvidersMap(
  Map<String, dynamic> rawProviders, {
  List<ProtocolParamOverride> protocolOverrides = const [],
  OutboundOverride outboundOverride = const OutboundOverride(),
}) {
  if (rawProviders.isEmpty) {
    return rawProviders;
  }
  final exprs = buildAllNodeOverrideExprs(
    protocolOverrides: protocolOverrides,
    outboundOverride: outboundOverride,
  );
  if (exprs.isEmpty) {
    return rawProviders;
  }
  final nextProviders = <String, dynamic>{};
  for (final entry in rawProviders.entries) {
    final name = entry.key;
    final value = entry.value;
    if (value is! Map) {
      nextProviders[name] = value;
      continue;
    }
    final nextProvider = _toStringKeyMap(value);
    final overrideKey = _findMapKeyNormalized(nextProvider, 'override');
    final rawOverride = overrideKey == null ? null : nextProvider[overrideKey];
    final nextOverride = rawOverride is Map
        ? _toStringKeyMap(rawOverride)
        : <String, dynamic>{};
    final exprKey = _findMapKeyNormalized(nextOverride, 'override-expr');
    final existing = exprKey == null ? null : nextOverride[exprKey];
    final merged = <String>[];
    if (existing is List) {
      for (final item in existing) {
        if (item != null) {
          merged.add(item.toString());
        }
      }
    } else if (existing is String && existing.trim().isNotEmpty) {
      merged.add(existing);
    }
    merged.addAll(exprs);
    if (exprKey != null && exprKey != 'override-expr') {
      nextOverride.remove(exprKey);
    }
    nextOverride['override-expr'] = merged;
    if (overrideKey != null && overrideKey != 'override') {
      nextProvider.remove(overrideKey);
    }
    nextProvider['override'] = nextOverride;
    nextProviders[name] = nextProvider;
  }
  return nextProviders;
}

/// Applies protocol and outbound overrides to a runtime config map without
/// mutating [rawConfig] or touching on-disk YAML.
Future<NodeOverrideApplyResult> applyNodeOverridesToConfigTask(
  NodeOverrideApplyRequest request,
) {
  return Future.value(
    applyNodeOverridesToConfig(
      request.rawConfig,
      protocolOverrides: request.protocolOverrides,
      outboundOverride: request.outboundOverride,
    ),
  );
}

NodeOverrideApplyResult applyNodeOverridesToConfig(
  Map<String, dynamic> rawConfig, {
  List<ProtocolParamOverride> protocolOverrides = const [],
  OutboundOverride outboundOverride = const OutboundOverride(),
}) {
  if (rawConfig.isEmpty ||
      (protocolOverrides.isEmpty && !outboundOverride.isActive)) {
    return (config: rawConfig, matched: 0, modified: 0);
  }
  final encoded = applyNodeOverridesJsonSync(
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
    protocolOverridesJson: json.encode([
      for (final item in protocolOverrides) item.toJson(),
    ]),
    outboundOverrideJson: json.encode(outboundOverride.toJson()),
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  final config = Map<String, dynamic>.from(
    map['config'] as Map<Object?, Object?>? ?? const {},
  );
  return (
    config: config,
    matched: (map['matched'] as num?)?.toInt() ?? 0,
    modified: (map['modified'] as num?)?.toInt() ?? 0,
  );
}

Map<String, dynamic> _toStringKeyMap(Map<dynamic, dynamic> raw) {
  return <String, dynamic>{
    for (final entry in raw.entries) entry.key.toString(): entry.value,
  };
}

String? findProtocolMapKeyNormalized(
  Map<dynamic, dynamic> map,
  String canonical,
) => _findMapKeyNormalized(map, canonical);

bool hasNonInlineProxyProviders(Map<String, dynamic> rawConfig) {
  final providersKey = _findMapKeyNormalized(rawConfig, 'proxy-providers');
  final rawProviders = providersKey == null ? null : rawConfig[providersKey];
  if (rawProviders is! Map) {
    return false;
  }
  return rawProviders.values.any((value) {
    if (value is! Map) {
      return false;
    }
    final typeKey = _findMapKeyNormalized(value, 'type');
    final type = typeKey == null
        ? ''
        : value[typeKey]?.toString().trim().toLowerCase() ?? '';
    return type != 'inline';
  });
}

String? _findMapKeyNormalized(Map<dynamic, dynamic> map, String canonical) {
  for (final key in map.keys) {
    if (normalizeProtocolYamlKey(key.toString()) == canonical) {
      return key.toString();
    }
  }
  return null;
}

OutboundOverrideTargetCounts countOutboundOverrideTargets(
  Map<String, dynamic> rawConfig,
) {
  final encoded = countOutboundOverrideTargetsJsonSync(
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  return (
    udp: (map['udp'] as num?)?.toInt() ?? 0,
    udpOverTcp: (map['udpOverTcp'] as num?)?.toInt() ?? 0,
    smux: (map['smux'] as num?)?.toInt() ?? 0,
  );
}

Map<ProtocolParamType, int> countProxiesByProtocol(
  Map<String, dynamic> rawConfig,
) {
  final encoded = countProxiesByProtocolJsonSync(
    rawConfigJson: json.encode(toYamlJsonValue(rawConfig)),
  );
  final map = json.decode(encoded) as Map<String, Object?>;
  return {
    for (final protocol in ProtocolParamType.values)
      protocol: (map[protocol.yamlValue] as num?)?.toInt() ?? 0,
  };
}

Future<ProviderCacheCountResult> countProxiesInProviderCachesTask(
  ProviderCacheCountRequest request,
) async {
  final counts = <ProtocolParamType, int>{
    for (final protocol in ProtocolParamType.values) protocol: 0,
  };
  final byYaml = {
    for (final protocol in ProtocolParamType.values)
      protocol.yamlValue: protocol,
  };
  final providersKey = _findMapKeyNormalized(
    request.rawConfig,
    'proxy-providers',
  );
  final rawProviders = providersKey == null
      ? null
      : request.rawConfig[providersKey];
  if (rawProviders is! Map || rawProviders.isEmpty) {
    return (counts: counts, uncachedCount: 0);
  }
  final entries = <({String name, String url, String? rawPath})>[];
  for (final entry in rawProviders.entries) {
    final name = entry.key.toString();
    final value = entry.value;
    if (value is! Map) {
      continue;
    }
    final typeKey = _findMapKeyNormalized(value, 'type');
    final providerType = typeKey == null
        ? ''
        : value[typeKey]?.toString().trim().toLowerCase() ?? '';
    if (providerType == 'inline') {
      continue;
    }
    final urlKey = _findMapKeyNormalized(value, 'url');
    final url = urlKey == null ? '' : value[urlKey]?.toString().trim() ?? '';
    final pathKey = _findMapKeyNormalized(value, 'path');
    final rawPath = pathKey == null ? null : value[pathKey]?.toString().trim();
    entries.add((name: name, url: url, rawPath: rawPath));
  }
  if (entries.isEmpty) {
    return (counts: counts, uncachedCount: 0);
  }
  final result = RustProfileFfi.instance.countProviderCaches(
    providersDirPath: request.providersDirPath,
    providers: entries,
  );
  for (final entry in result.counts.entries) {
    final protocol = byYaml[entry.key];
    if (protocol != null) {
      counts[protocol] = (counts[protocol] ?? 0) + entry.value;
    }
  }
  return (counts: counts, uncachedCount: result.uncachedCount);
}

bool hasHysteriaSingleStreamWindow(ProtocolParamOverride rule) {
  if (rule.protocol != ProtocolParamType.hysteria) {
    return false;
  }
  final connSpec = fieldsForProtocol(
    rule.protocol,
  ).firstWhere((spec) => spec.key == 'recv-window-conn');
  final totalSpec = fieldsForProtocol(
    rule.protocol,
  ).firstWhere((spec) => spec.key == 'recv-window');
  final conn = parseProtocolParamField(
    connSpec,
    rule.values['recv-window-conn'] ?? '',
  );
  final total = parseProtocolParamField(
    totalSpec,
    rule.values['recv-window'] ?? '',
  );
  return conn.isValid &&
      conn.yamlValue != null &&
      (!total.isValid || total.yamlValue == null);
}
