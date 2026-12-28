import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

const _bytesPerMiB = 1048576;
const _maxRateMbPerSec = 100000;
const _maxWindowMb = 4096;
const _maxStreams = 1000000;
const _maxCwnd = 1000000;
const _maxKeepAliveMillis = 86400000;
const _derivedChainPrefix = '__fc_chain__';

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

final _decimalPattern = RegExp(r'^\d+(?:\.\d+)?$');
final _integerPattern = RegExp(r'^\d+$');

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

String _formatTenths(BigInt tenths) {
  final whole = tenths ~/ BigInt.from(10);
  final fraction = (tenths % BigInt.from(10)).toInt();
  return fraction == 0 ? '$whole' : '$whole.$fraction';
}

bool _isAllZeroDecimal(String trimmed) {
  for (var i = 0; i < trimmed.length; i++) {
    final code = trimmed.codeUnitAt(i);
    if (code != 0x30 && code != 0x2E) {
      return false;
    }
  }
  return true;
}

ProtocolParamParseResult parseProtocolParamField(
  ProtocolParamFieldSpec spec,
  String raw,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const ProtocolParamParseResult();
  }
  if (trimmed.startsWith('-')) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.negativeNotAllowed,
    );
  }
  return switch (spec.kind) {
    ProtocolParamValueKind.rateMbPerSec => _parseRateMbPerSec(spec, trimmed),
    ProtocolParamValueKind.windowMb => _parseWindowMb(spec, trimmed),
    ProtocolParamValueKind.positiveInt ||
    ProtocolParamValueKind.nonNegativeInt => _parseInteger(spec, trimmed),
  };
}

BigInt? _parseRoundedTenths(String trimmed) {
  if (!_decimalPattern.hasMatch(trimmed)) {
    return null;
  }
  final dotIndex = trimmed.indexOf('.');
  if (dotIndex == -1) {
    return BigInt.parse(trimmed) * BigInt.from(10);
  }
  final whole = BigInt.parse(trimmed.substring(0, dotIndex));
  final frac = trimmed.substring(dotIndex + 1);
  final firstDigit = frac.isNotEmpty ? int.parse(frac[0]) : 0;
  final secondDigit = frac.length >= 2 ? int.parse(frac[1]) : 0;
  return whole * BigInt.from(10) +
      BigInt.from(firstDigit) +
      (secondDigit >= 5 ? BigInt.one : BigInt.zero);
}

ProtocolParamParseResult _parseRateMbPerSec(
  ProtocolParamFieldSpec spec,
  String trimmed,
) {
  final tenths = _parseRoundedTenths(trimmed);
  if (tenths == null) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.invalidNumber,
    );
  }
  if (_isAllZeroDecimal(trimmed)) {
    return const ProtocolParamParseResult();
  }
  if (tenths == BigInt.zero) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.tooSmallRoundedToZero,
    );
  }
  if (tenths > BigInt.from(spec.maxValue) * BigInt.from(10)) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.outOfRange,
    );
  }
  final mbps = (tenths * BigInt.from(8) + BigInt.from(5)) ~/ BigInt.from(10);
  return ProtocolParamParseResult(
    normalizedInput: _formatTenths(tenths),
    yamlValue: '$mbps Mbps',
    numericValue: mbps,
  );
}

ProtocolParamParseResult _parseWindowMb(
  ProtocolParamFieldSpec spec,
  String trimmed,
) {
  final tenths = _parseRoundedTenths(trimmed);
  if (tenths == null) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.invalidNumber,
    );
  }
  if (_isAllZeroDecimal(trimmed)) {
    return const ProtocolParamParseResult();
  }
  if (tenths == BigInt.zero) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.tooSmallRoundedToZero,
    );
  }
  if (tenths > BigInt.from(spec.maxValue) * BigInt.from(10)) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.outOfRange,
    );
  }
  final bytes =
      (tenths * BigInt.from(_bytesPerMiB) + BigInt.from(5)) ~/ BigInt.from(10);
  return ProtocolParamParseResult(
    normalizedInput: _formatTenths(tenths),
    yamlValue: '$bytes',
    numericValue: bytes,
  );
}

ProtocolParamParseResult _parseInteger(
  ProtocolParamFieldSpec spec,
  String trimmed,
) {
  if (!_integerPattern.hasMatch(trimmed)) {
    final isDecimal = _decimalPattern.hasMatch(trimmed);
    return ProtocolParamParseResult(
      error: isDecimal
          ? ProtocolParamInputError.integerOnly
          : ProtocolParamInputError.invalidNumber,
    );
  }
  final value = BigInt.parse(trimmed);
  // Intentional: blank and 0 both leave the field omitted and untouched.
  if (value == BigInt.zero) {
    return const ProtocolParamParseResult();
  }
  if (value > BigInt.from(spec.maxValue)) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.outOfRange,
    );
  }
  return ProtocolParamParseResult(
    normalizedInput: '$value',
    yamlValue: '$value',
    numericValue: value,
  );
}

({
  Map<String, String> normalizedValues,
  Map<String, ProtocolParamInputError> fieldErrors,
})
validateProtocolParamInputs(
  ProtocolParamType protocol,
  Map<String, String> rawInputs,
) {
  final normalized = <String, String>{};
  final parsedNumeric = <String, BigInt>{};
  final errors = <String, ProtocolParamInputError>{};
  for (final spec in fieldsForProtocol(protocol)) {
    final result = parseProtocolParamField(spec, rawInputs[spec.key] ?? '');
    if (result.error != null) {
      errors[spec.key] = result.error!;
      continue;
    }
    if (result.normalizedInput != null) {
      normalized[spec.key] = result.normalizedInput!;
    }
    if (result.numericValue != null) {
      parsedNumeric[spec.key] = result.numericValue!;
    }
  }
  if (protocol == ProtocolParamType.hysteria2) {
    _validateWindowPair(
      errors,
      parsedNumeric,
      initialKey: 'initial-stream-receive-window',
      maxKey: 'max-stream-receive-window',
    );
    _validateWindowPair(
      errors,
      parsedNumeric,
      initialKey: 'initial-connection-receive-window',
      maxKey: 'max-connection-receive-window',
    );
  }
  return (normalizedValues: normalized, fieldErrors: errors);
}

void _validateWindowPair(
  Map<String, ProtocolParamInputError> errors,
  Map<String, BigInt> parsedNumeric, {
  required String initialKey,
  required String maxKey,
}) {
  if (errors.containsKey(initialKey) || errors.containsKey(maxKey)) {
    return;
  }
  final initial = parsedNumeric[initialKey];
  final max = parsedNumeric[maxKey];
  if (initial != null && max != null && initial > max) {
    errors[initialKey] = ProtocolParamInputError.initialExceedsMax;
  }
}

OutboundOverride normalizeOutboundOverride(OutboundOverride override) {
  final rawProtocol = override.smux.protocol?.trim().toLowerCase();
  final protocol =
      rawProtocol != null && smuxProtocolOptions.contains(rawProtocol)
      ? rawProtocol
      : null;
  int? positiveOrNull(int? value) =>
      value != null && value > 0 ? value : null;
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

Map<String, Object> _buildProtocolTypedEntries(ProtocolParamOverride rule) {
  final entries = <String, Object>{};
  for (final spec in fieldsForProtocol(rule.protocol)) {
    final raw = rule.values[spec.key];
    if (raw == null || raw.trim().isEmpty) {
      continue;
    }
    final result = parseProtocolParamField(spec, raw);
    if (!result.isValid || result.yamlValue == null) {
      continue;
    }
    entries[spec.key] = spec.kind == ProtocolParamValueKind.rateMbPerSec
        ? result.yamlValue!
        : result.numericValue!.toInt();
  }
  switch (rule.protocol) {
    case ProtocolParamType.hysteria:
      entries['fast-open'] = rule.fastOpen;
    case ProtocolParamType.hysteria2:
      break;
    case ProtocolParamType.shadowquic:
      entries['zero-rtt'] = rule.zeroRtt;
      entries['disable-mtu-discovery'] = rule.disableMtuDiscovery;
  }
  return entries;
}

Map<String, int> _buildHysteriaSpeedMbps(ProtocolParamOverride rule) {
  final result = <String, int>{};
  for (final key in const ['up', 'down']) {
    final spec = fieldsForProtocol(
      rule.protocol,
    ).firstWhere((item) => item.key == key);
    final raw = rule.values[key];
    if (raw == null || raw.trim().isEmpty) {
      continue;
    }
    final parsed = parseProtocolParamField(spec, raw);
    if (parsed.isValid && parsed.numericValue != null) {
      result[key] = parsed.numericValue!.toInt();
    }
  }
  return result;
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
  final exprs = <String>[];
  for (final rule in overrides) {
    final typed = _buildProtocolTypedEntries(rule);
    if (typed.isEmpty) {
      continue;
    }
    final proto = rule.protocol.yamlValue;
    final match = '((.type // "") | tostring | downcase) == "$proto"';
    for (final MapEntry(:key, :value) in typed.entries) {
      final literal = _encodeOverrideExprLiteral(value);
      final snake = key.replaceAll('-', '_');
      if (snake != key) {
        exprs.add(
          '(select($match and has("$snake")) | .["$snake"]) = $literal',
        );
      }
      exprs.add('(select($match) | .["$key"]) = $literal');
    }
    if (rule.protocol == ProtocolParamType.hysteria) {
      final speeds = _buildHysteriaSpeedMbps(rule);
      for (final key in const ['up', 'down']) {
        final mbps = speeds[key];
        if (mbps == null) {
          continue;
        }
        final speedKey = '$key-speed';
        final speedSnake = '${key}_speed';
        exprs.add(
          '(select($match and has("$speedSnake")) | .["$speedSnake"]) = $mbps',
        );
        exprs.add(
          '(select($match and has("$speedKey")) | .["$speedKey"]) = $mbps',
        );
      }
    }
  }
  return exprs;
}

List<String> buildOutboundOverrideExprs(OutboundOverride outbound) {
  final normalized = normalizeOutboundOverride(outbound);
  final exprs = <String>[];
  const typeExpr = '((.type // "") | tostring | downcase)';

  if (normalized.udp != null) {
    final match = udpOverrideProtocols
        .map((proto) => '$typeExpr == "$proto"')
        .join(' or ');
    final literal = _encodeOverrideExprLiteral(normalized.udp!);
    exprs.add('(select($match) | .["udp"]) = $literal');
  }

  if (normalized.udpOverTcp != null) {
    final match = udpOverTcpOverrideProtocols
        .map((proto) => '$typeExpr == "$proto"')
        .join(' or ');
    final literal = _encodeOverrideExprLiteral(normalized.udpOverTcp!);
    exprs.add(
      '(select(($match) and has("udp_over_tcp")) | .["udp_over_tcp"]) = $literal',
    );
    exprs.add('(select($match) | .["udp-over-tcp"]) = $literal');
  }

  final smuxMap = buildSmuxOverrideMap(normalized.smux);
  if (smuxMap != null) {
    final exclusions = smuxOverrideExcludedProtocols
        .map((proto) => '$typeExpr != "$proto"')
        .join(' and ');
    final match = '$typeExpr != "" and $exclusions';
    for (final MapEntry(:key, :value) in smuxMap.entries) {
      final literal = _encodeOverrideExprLiteral(value);
      final snake = key.replaceAll('-', '_');
      if (snake != key) {
        exprs.add(
          '(select(($match) and ((.smux // {}) | has("$snake"))) | .smux.$snake) = $literal',
        );
      }
      exprs.add('(select($match) | .smux.$key) = $literal');
    }
  }

  return exprs;
}

List<String> buildAllNodeOverrideExprs({
  List<ProtocolParamOverride> protocolOverrides = const [],
  OutboundOverride outboundOverride = const OutboundOverride(),
}) {
  return [
    ...buildProtocolOverrideExprs(protocolOverrides),
    ...buildOutboundOverrideExprs(outboundOverride),
  ];
}

String _encodeOverrideExprLiteral(Object value) {
  return switch (value) {
    final String s => json.encode(s),
    final bool b => b ? 'true' : 'false',
    _ => '$value',
  };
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
  return compute(_applyNodeOverridesToConfigEntry, request);
}

NodeOverrideApplyResult _applyNodeOverridesToConfigEntry(
  NodeOverrideApplyRequest request,
) {
  return applyNodeOverridesToConfig(
    request.rawConfig,
    protocolOverrides: request.protocolOverrides,
    outboundOverride: request.outboundOverride,
  );
}

NodeOverrideApplyResult applyNodeOverridesToConfig(
  Map<String, dynamic> rawConfig, {
  List<ProtocolParamOverride> protocolOverrides = const [],
  OutboundOverride outboundOverride = const OutboundOverride(),
}) {
  final normalizedOutbound = normalizeOutboundOverride(outboundOverride);
  final protocolEntriesByType = <String, Map<String, Object>>{};
  final hysteriaSpeedByType = <String, Map<String, int>>{};
  for (final rule in protocolOverrides) {
    final typed = _buildProtocolTypedEntries(rule);
    if (typed.isEmpty) {
      continue;
    }
    final key = rule.protocol.yamlValue;
    protocolEntriesByType[key] = typed;
    if (rule.protocol == ProtocolParamType.hysteria) {
      hysteriaSpeedByType[key] = _buildHysteriaSpeedMbps(rule);
    }
  }
  final smuxMap = buildSmuxOverrideMap(normalizedOutbound.smux);
  final hasAnyOverride =
      protocolEntriesByType.isNotEmpty || normalizedOutbound.isActive;
  if (!hasAnyOverride || rawConfig.isEmpty) {
    return (config: rawConfig, matched: 0, modified: 0);
  }

  final nextConfig = Map<String, dynamic>.from(rawConfig);
  var matched = 0;
  var modified = 0;

  final proxiesKey = _findMapKeyNormalized(nextConfig, 'proxies');
  if (proxiesKey != null && nextConfig[proxiesKey] is List) {
    final res = _applyNodeOverridesToProxyList(
      nextConfig[proxiesKey] as List,
      protocolEntriesByType: protocolEntriesByType,
      hysteriaSpeedByType: hysteriaSpeedByType,
      outbound: normalizedOutbound,
      smuxMap: smuxMap,
    );
    nextConfig[proxiesKey] = res.proxies;
    matched += res.matched;
    modified += res.modified;
  }

  final providersKey = _findMapKeyNormalized(nextConfig, 'proxy-providers');
  final rawProviders = providersKey == null ? null : nextConfig[providersKey];
  if (providersKey != null && rawProviders is Map && rawProviders.isNotEmpty) {
    final patchedProviders = <String, dynamic>{};
    for (final entry in rawProviders.entries) {
      final name = entry.key.toString();
      final value = entry.value;
      if (value is! Map) {
        patchedProviders[name] = value;
        continue;
      }
      final nextProvider = _toStringKeyMap(value);
      final typeKey = _findMapKeyNormalized(nextProvider, 'type');
      final type = typeKey == null
          ? ''
          : nextProvider[typeKey]?.toString().trim().toLowerCase() ?? '';
      if (type == 'inline') {
        final payloadKey = _findMapKeyNormalized(nextProvider, 'payload');
        if (payloadKey != null && nextProvider[payloadKey] is List) {
          final res = _applyNodeOverridesToProxyList(
            nextProvider[payloadKey] as List,
            protocolEntriesByType: protocolEntriesByType,
            hysteriaSpeedByType: hysteriaSpeedByType,
            outbound: normalizedOutbound,
            smuxMap: smuxMap,
          );
          nextProvider[payloadKey] = res.proxies;
          matched += res.matched;
          modified += res.modified;
        }
      }
      patchedProviders[name] = nextProvider;
    }
    nextConfig[providersKey] = applyNodeOverridesToProvidersMap(
      patchedProviders,
      protocolOverrides: protocolOverrides,
      outboundOverride: normalizedOutbound,
    );
  }

  return (config: nextConfig, matched: matched, modified: modified);
}

({List<dynamic> proxies, int matched, int modified})
_applyNodeOverridesToProxyList(
  List<dynamic> rawProxies, {
  required Map<String, Map<String, Object>> protocolEntriesByType,
  required Map<String, Map<String, int>> hysteriaSpeedByType,
  required OutboundOverride outbound,
  required Map<String, Object>? smuxMap,
}) {
  var matched = 0;
  var modified = 0;
  final nextProxies = <dynamic>[];
  for (final item in rawProxies) {
    if (item is! Map) {
      nextProxies.add(item);
      continue;
    }
    final map = _toStringKeyMap(item);
    final nameKey = _findMapKeyNormalized(map, 'name');
    final rawName = nameKey == null ? null : map[nameKey];
    if (rawName is String && rawName.trim().startsWith(_derivedChainPrefix)) {
      nextProxies.add(map);
      continue;
    }
    final typeKey = _findMapKeyNormalized(map, 'type');
    final rawType = typeKey == null ? null : map[typeKey];
    final type = rawType?.toString().trim().toLowerCase() ?? '';
    if (type.isEmpty) {
      nextProxies.add(map);
      continue;
    }

    final scalarDesired = <String, Object>{};
    final protocolEntries = protocolEntriesByType[type];
    if (protocolEntries != null) {
      scalarDesired.addAll(protocolEntries);
      if (type == ProtocolParamType.hysteria.yamlValue) {
        final speeds = hysteriaSpeedByType[type];
        if (speeds != null) {
          if (speeds['up'] != null &&
              _findMapKeyNormalized(map, 'up-speed') != null) {
            scalarDesired['up-speed'] = speeds['up']!;
          }
          if (speeds['down'] != null &&
              _findMapKeyNormalized(map, 'down-speed') != null) {
            scalarDesired['down-speed'] = speeds['down']!;
          }
        }
      }
    }
    if (outbound.udp != null && udpOverrideProtocols.contains(type)) {
      scalarDesired['udp'] = outbound.udp!;
    }
    if (outbound.udpOverTcp != null &&
        udpOverTcpOverrideProtocols.contains(type)) {
      scalarDesired['udp-over-tcp'] = outbound.udpOverTcp!;
    }
    final applySmux =
        smuxMap != null && !smuxOverrideExcludedProtocols.contains(type);

    if (scalarDesired.isEmpty && !applySmux) {
      nextProxies.add(map);
      continue;
    }
    matched++;
    final applied = _applyDesiredToMap(
      map,
      scalars: scalarDesired,
      smux: applySmux ? smuxMap : null,
    );
    if (applied.changed) {
      modified++;
    }
    nextProxies.add(applied.map);
  }
  return (proxies: nextProxies, matched: matched, modified: modified);
}

({Map<String, dynamic> map, bool changed}) _applyDesiredToMap(
  Map<String, dynamic> source, {
  required Map<String, Object> scalars,
  required Map<String, Object>? smux,
}) {
  final next = Map<String, dynamic>.from(source);
  var changed = false;
  for (final MapEntry(:key, :value) in scalars.entries) {
    final matchingKeys = [
      for (final existingKey in next.keys)
        if (normalizeProtocolYamlKey(existingKey) == key) existingKey,
    ];
    if (matchingKeys.isEmpty) {
      next[key] = value;
      changed = true;
      continue;
    }
    for (final existingKey in matchingKeys) {
      if (next[existingKey] != value) {
        next[existingKey] = value;
        changed = true;
      }
    }
  }
  if (smux != null) {
    final matchingSmuxKeys = [
      for (final existingKey in next.keys)
        if (normalizeProtocolYamlKey(existingKey) == 'smux') existingKey,
    ];
    if (matchingSmuxKeys.isEmpty) {
      next['smux'] = Map<String, dynamic>.from(smux);
      changed = true;
    } else {
      for (final existingKey in matchingSmuxKeys) {
        final existing = next[existingKey];
        if (existing is Map) {
          final merged = _shallowMergeMap(_toStringKeyMap(existing), smux);
          if (merged.changed) {
            next[existingKey] = merged.map;
            changed = true;
          }
        } else {
          next[existingKey] = Map<String, dynamic>.from(smux);
          changed = true;
        }
      }
    }
  }
  return (map: next, changed: changed);
}

({Map<String, dynamic> map, bool changed}) _shallowMergeMap(
  Map<String, dynamic> existing,
  Map<String, Object> desired,
) {
  final next = Map<String, dynamic>.from(existing);
  var changed = false;
  for (final MapEntry(:key, :value) in desired.entries) {
    final matchingKeys = [
      for (final existingKey in next.keys)
        if (normalizeProtocolYamlKey(existingKey) == key) existingKey,
    ];
    if (matchingKeys.isEmpty) {
      next[key] = value;
      changed = true;
      continue;
    }
    for (final existingKey in matchingKeys) {
      if (next[existingKey] != value) {
        next[existingKey] = value;
        changed = true;
      }
    }
  }
  return (map: next, changed: changed);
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
  var udp = 0;
  var udpOverTcp = 0;
  var smux = 0;
  void scan(dynamic rawProxies) {
    if (rawProxies is! List) {
      return;
    }
    for (final entry in rawProxies) {
      if (entry is! Map) {
        continue;
      }
      final nameKey = _findMapKeyNormalized(entry, 'name');
      final name = nameKey == null ? null : entry[nameKey];
      if (name is String && name.trim().startsWith(_derivedChainPrefix)) {
        continue;
      }
      final typeKey = _findMapKeyNormalized(entry, 'type');
      final rawType = typeKey == null ? null : entry[typeKey];
      if (rawType is! String) {
        continue;
      }
      final type = rawType.trim().toLowerCase();
      if (type.isEmpty) {
        continue;
      }
      if (udpOverrideProtocols.contains(type)) {
        udp++;
      }
      if (udpOverTcpOverrideProtocols.contains(type)) {
        udpOverTcp++;
      }
      if (!smuxOverrideExcludedProtocols.contains(type)) {
        smux++;
      }
    }
  }

  final proxiesKey = _findMapKeyNormalized(rawConfig, 'proxies');
  if (proxiesKey != null) {
    scan(rawConfig[proxiesKey]);
  }
  final providersKey = _findMapKeyNormalized(rawConfig, 'proxy-providers');
  final rawProviders = providersKey == null ? null : rawConfig[providersKey];
  if (rawProviders is Map) {
    for (final value in rawProviders.values) {
      if (value is! Map) {
        continue;
      }
      final typeKey = _findMapKeyNormalized(value, 'type');
      final providerType = typeKey == null
          ? ''
          : value[typeKey]?.toString().trim().toLowerCase() ?? '';
      if (providerType == 'inline') {
        final payloadKey = _findMapKeyNormalized(value, 'payload');
        if (payloadKey != null) {
          scan(value[payloadKey]);
        }
      }
    }
  }
  return (udp: udp, udpOverTcp: udpOverTcp, smux: smux);
}

void _countProxyList(
  dynamic rawProxies,
  Map<String, ProtocolParamType> byYaml,
  Map<ProtocolParamType, int> counts,
) {
  if (rawProxies is! List) {
    return;
  }
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final nameKey = _findMapKeyNormalized(entry, 'name');
    final name = nameKey == null ? null : entry[nameKey];
    if (name is String && name.trim().startsWith(_derivedChainPrefix)) {
      continue;
    }
    final typeKey = _findMapKeyNormalized(entry, 'type');
    final rawType = typeKey == null ? null : entry[typeKey];
    if (rawType is! String) {
      continue;
    }
    final protocol = byYaml[rawType.trim().toLowerCase()];
    if (protocol != null) {
      counts[protocol] = (counts[protocol] ?? 0) + 1;
    }
  }
}

Map<ProtocolParamType, int> countProxiesByProtocol(
  Map<String, dynamic> rawConfig,
) {
  final counts = <ProtocolParamType, int>{
    for (final protocol in ProtocolParamType.values) protocol: 0,
  };
  final byYaml = {
    for (final protocol in ProtocolParamType.values)
      protocol.yamlValue: protocol,
  };
  final proxiesKey = _findMapKeyNormalized(rawConfig, 'proxies');
  if (proxiesKey != null) {
    _countProxyList(rawConfig[proxiesKey], byYaml, counts);
  }
  final providersKey = _findMapKeyNormalized(rawConfig, 'proxy-providers');
  final rawProviders = providersKey == null ? null : rawConfig[providersKey];
  if (rawProviders is Map) {
    for (final value in rawProviders.values) {
      if (value is! Map) {
        continue;
      }
      final typeKey = _findMapKeyNormalized(value, 'type');
      final providerType = typeKey == null
          ? ''
          : value[typeKey]?.toString().trim().toLowerCase() ?? '';
      if (providerType == 'inline') {
        final payloadKey = _findMapKeyNormalized(value, 'payload');
        if (payloadKey != null) {
          _countProxyList(value[payloadKey], byYaml, counts);
        }
      }
    }
  }
  return counts;
}

Future<ProviderCacheCountResult> countProxiesInProviderCachesTask(
  ProviderCacheCountRequest request,
) {
  return compute(_countProxiesInProviderCachesEntry, request);
}

ProviderCacheCountResult _countProxiesInProviderCachesEntry(
  ProviderCacheCountRequest request,
) {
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
  var uncachedCount = 0;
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
    final pathKey = _findMapKeyNormalized(value, 'path');
    final rawPath = pathKey == null ? null : value[pathKey]?.toString().trim();
    final cacheFile = _resolveProviderCacheFile(
      request.providersDirPath,
      name,
      value,
      rawPath,
    );
    if (cacheFile == null || !cacheFile.existsSync()) {
      uncachedCount++;
      continue;
    }
    try {
      final text = utf8.decode(cacheFile.readAsBytesSync());
      final doc = loadYamlDocument(text).contents;
      if (doc is YamlMap) {
        final listNode = _findDirectValueNode(doc, 'proxies');
        if (listNode is YamlList) {
          final items = [
            for (final node in listNode.nodes) _yamlNodeToPlain(node),
          ];
          _countProxyList(items, byYaml, counts);
        }
      }
    } catch (_) {
      uncachedCount++;
    }
  }
  return (counts: counts, uncachedCount: uncachedCount);
}

File? _resolveProviderCacheFile(
  String providersDirPath,
  String name,
  Map<dynamic, dynamic> provider,
  String? rawPath,
) {
  final urlKey = _findMapKeyNormalized(provider, 'url');
  final url = urlKey == null ? '' : provider[urlKey]?.toString().trim() ?? '';
  final key = url.isNotEmpty ? '$name@$url' : 'proxy-providers/$name';
  final candidates = <String>[
    p.join(providersDirPath, md5.convert(utf8.encode(key)).toString()),
    if (url.isNotEmpty)
      p.join(providersDirPath, md5.convert(utf8.encode(url)).toString()),
    if (rawPath != null && rawPath.isNotEmpty && p.isAbsolute(rawPath)) rawPath,
  ];
  for (final candidate in candidates) {
    final file = File(candidate);
    if (file.existsSync()) {
      return file;
    }
  }
  return null;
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

YamlNode? _findDirectValueNode(YamlMap map, String canonicalKey) {
  for (final entry in map.nodes.entries) {
    final rawKey = entry.key;
    final keyValue = rawKey is YamlNode ? rawKey.value : rawKey;
    if (keyValue != null &&
        normalizeProtocolYamlKey(keyValue.toString()) == canonicalKey) {
      return entry.value;
    }
  }
  return null;
}

dynamic _yamlNodeToPlain(YamlNode node, [Set<YamlMap>? activeMerges]) {
  if (node is YamlScalar) {
    return node.value;
  }
  if (node is YamlList) {
    return [
      for (final item in node.nodes) _yamlNodeToPlain(item, activeMerges),
    ];
  }
  if (node is YamlMap) {
    final seen = activeMerges ?? Set<YamlMap>.identity();
    final result = <String, dynamic>{};
    if (seen.add(node)) {
      final merged = _findDirectValueNode(node, '<<');
      if (merged is YamlMap) {
        final base = _yamlNodeToPlain(merged, seen);
        if (base is Map<String, dynamic>) {
          result.addAll(base);
        }
      } else if (merged is YamlList) {
        for (final item in merged.nodes.reversed) {
          if (item is YamlMap) {
            final base = _yamlNodeToPlain(item, seen);
            if (base is Map<String, dynamic>) {
              result.addAll(base);
            }
          }
        }
      }
      seen.remove(node);
    }
    for (final entry in node.nodes.entries) {
      final rawKey = entry.key;
      final keyText = (rawKey is YamlNode ? rawKey.value : rawKey)?.toString();
      if (keyText == null || keyText == '<<') {
        continue;
      }
      result[keyText] = _yamlNodeToPlain(entry.value, seen);
    }
    return result;
  }
  return node.value;
}
