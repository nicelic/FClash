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

final _decimalPattern = RegExp(r'^\d+(?:\.\d+)?$');
final _integerPattern = RegExp(r'^\d+$');
final _safeBareKey = RegExp(r'^[A-Za-z0-9_-]+$');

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

typedef ProtocolParamPatchResult = ({
  String yaml,
  int matchedProxies,
  int modifiedProxies,
});

typedef ProtocolParamPatchRequest = ({
  String yaml,
  List<ProtocolParamOverride> overrides,
});

typedef ProviderCacheCountRequest = ({
  String providersDirPath,
  Map<String, dynamic> rawConfig,
});

typedef ProviderCacheCountResult = ({
  Map<ProtocolParamType, int> counts,
  int uncachedCount,
});

typedef _TextEdit = ({int start, int end, int priority, String replacement});

typedef _YamlEntry = ({YamlNode? key, YamlNode value});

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
  // Intentional: protocol switches are always emitted once a rule exists.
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

Map<String, String> _buildHysteriaSpeedMbps(ProtocolParamOverride rule) {
  final result = <String, String>{};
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
      result[key] = '${parsed.numericValue}';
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

String _encodeOverrideExprLiteral(Object value) {
  return switch (value) {
    final String s => json.encode(s),
    final bool b => b ? 'true' : 'false',
    _ => '$value',
  };
}

/// Appends override-expr rules so remote/file providers enforce overrides on
/// every core refresh without polling.
Map<String, dynamic> applyProtocolParamOverridesToProviders(
  Map<String, dynamic> rawConfig,
  List<ProtocolParamOverride> overrides,
) {
  final exprs = buildProtocolOverrideExprs(overrides);
  if (exprs.isEmpty) {
    return rawConfig;
  }
  final providersKey = _findMapKeyNormalized(rawConfig, 'proxy-providers');
  if (providersKey == null) {
    return rawConfig;
  }
  final rawProviders = rawConfig[providersKey];
  if (rawProviders is! Map || rawProviders.isEmpty) {
    return rawConfig;
  }
  final nextProviders = <String, dynamic>{};
  for (final entry in rawProviders.entries) {
    final name = entry.key.toString();
    final value = entry.value;
    if (value is! Map) {
      nextProviders[name] = value;
      continue;
    }
    final nextProvider = Map<String, dynamic>.from(value);
    final overrideKey = _findMapKeyNormalized(nextProvider, 'override');
    final rawOverride = overrideKey == null ? null : nextProvider[overrideKey];
    final nextOverride = rawOverride is Map
        ? Map<String, dynamic>.from(rawOverride)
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
  final nextConfig = Map<String, dynamic>.from(rawConfig);
  nextConfig[providersKey] = nextProviders;
  return nextConfig;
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
    final name = entry['name'];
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

Future<ProtocolParamPatchResult> patchYamlProtocolParamsTask(
  ProtocolParamPatchRequest request,
) {
  return compute(_patchYamlProtocolParamsEntry, request);
}

ProtocolParamPatchResult _patchYamlProtocolParamsEntry(
  ProtocolParamPatchRequest request,
) {
  return patchYamlProtocolParams(request.yaml, request.overrides);
}

Future<ProtocolParamPatchResult?> tryPatchYamlProtocolParamsTask(
  ProtocolParamPatchRequest request,
) {
  return compute(_tryPatchYamlProtocolParamsEntry, request);
}

ProtocolParamPatchResult? _tryPatchYamlProtocolParamsEntry(
  ProtocolParamPatchRequest request,
) {
  try {
    return patchYamlProtocolParams(request.yaml, request.overrides);
  } on YamlException {
    return null;
  }
}

ProtocolParamPatchResult patchYamlProtocolParams(
  String yamlContent,
  List<ProtocolParamOverride> overrides,
) {
  if (overrides.isEmpty || yamlContent.isEmpty) {
    return (yaml: yamlContent, matchedProxies: 0, modifiedProxies: 0);
  }
  final entriesByProtocol = <String, Map<String, String>>{};
  final hysteriaSpeedByProtocol = <String, Map<String, String>>{};
  for (final rule in overrides) {
    final entries = buildProtocolYamlEntries(rule);
    if (entries.isEmpty) {
      continue;
    }
    final key = rule.protocol.yamlValue;
    entriesByProtocol[key] = entries;
    if (rule.protocol == ProtocolParamType.hysteria) {
      hysteriaSpeedByProtocol[key] = _buildHysteriaSpeedMbps(rule);
    }
  }
  if (entriesByProtocol.isEmpty) {
    return (yaml: yamlContent, matchedProxies: 0, modifiedProxies: 0);
  }

  final document = loadYamlDocument(yamlContent);
  final root = document.contents;
  if (root is! YamlMap) {
    return (yaml: yamlContent, matchedProxies: 0, modifiedProxies: 0);
  }

  final eol = yamlContent.contains('\r\n') ? '\r\n' : '\n';
  final edits = <_TextEdit>[];
  var matchedProxies = 0;
  var modifiedProxies = 0;
  final seenMaps = Set<YamlMap>.identity();

  final proxiesEntry = _findDirectEntry(root, 'proxies');
  if (proxiesEntry != null && proxiesEntry.value is YamlList) {
    final res = _collectProxyListEdits(
      yamlContent: yamlContent,
      ownerEntry: proxiesEntry,
      ownerSpanStart: root.span.start.offset,
      ownerSpanEnd: root.span.end.offset,
      ownerIsFlow: root.style == CollectionStyle.FLOW,
      entriesByProtocol: entriesByProtocol,
      hysteriaSpeedByProtocol: hysteriaSpeedByProtocol,
      eol: eol,
      edits: edits,
      seenMaps: seenMaps,
    );
    matchedProxies += res.matched;
    modifiedProxies += res.modified;
  }

  final providersEntry = _findDirectEntry(root, 'proxy-providers');
  if (providersEntry != null && providersEntry.value is YamlMap) {
    final providersMap = providersEntry.value as YamlMap;
    for (final providerRaw in providersMap.nodes.entries) {
      final providerNode = providerRaw.value;
      if (providerNode is! YamlMap) {
        continue;
      }
      final typeNode = _findDirectValueNode(providerNode, 'type');
      final typeStr = typeNode is YamlScalar
          ? typeNode.value?.toString().trim().toLowerCase() ?? ''
          : '';
      if (typeStr != 'inline') {
        continue;
      }
      final payloadEntry = _findDirectEntry(providerNode, 'payload');
      if (payloadEntry == null || payloadEntry.value is! YamlList) {
        continue;
      }
      final res = _collectProxyListEdits(
        yamlContent: yamlContent,
        ownerEntry: payloadEntry,
        ownerSpanStart: providerNode.span.start.offset,
        ownerSpanEnd: providerNode.span.end.offset,
        ownerIsFlow: providerNode.style == CollectionStyle.FLOW,
        entriesByProtocol: entriesByProtocol,
        hysteriaSpeedByProtocol: hysteriaSpeedByProtocol,
        eol: eol,
        edits: edits,
        seenMaps: seenMaps,
      );
      matchedProxies += res.matched;
      modifiedProxies += res.modified;
    }
  }

  if (edits.isEmpty) {
    return (
      yaml: yamlContent,
      matchedProxies: matchedProxies,
      modifiedProxies: 0,
    );
  }

  edits.sort((a, b) {
    final startCmp = b.start.compareTo(a.start);
    if (startCmp != 0) {
      return startCmp;
    }
    final endCmp = b.end.compareTo(a.end);
    return endCmp != 0 ? endCmp : a.priority.compareTo(b.priority);
  });

  var result = yamlContent;
  var lastAppliedStart = result.length + 1;
  _TextEdit? lastAppliedEdit;
  for (final edit in edits) {
    if (edit.start < 0 || edit.end > result.length || edit.end < edit.start) {
      continue;
    }
    // Guard against duplicate or overlapping alias spans corrupting YAML text.
    if (edit.end > lastAppliedStart) {
      continue;
    }
    if (lastAppliedEdit != null &&
        edit.start == lastAppliedEdit.start &&
        edit.end == lastAppliedEdit.end &&
        edit.replacement == lastAppliedEdit.replacement) {
      continue;
    }
    result =
        '${result.substring(0, edit.start)}'
        '${edit.replacement}'
        '${result.substring(edit.end)}';
    lastAppliedStart = edit.start;
    lastAppliedEdit = edit;
  }
  return (
    yaml: result,
    matchedProxies: matchedProxies,
    modifiedProxies: modifiedProxies,
  );
}

({int matched, int modified}) _collectProxyListEdits({
  required String yamlContent,
  required _YamlEntry ownerEntry,
  required int ownerSpanStart,
  required int ownerSpanEnd,
  required bool ownerIsFlow,
  required Map<String, Map<String, String>> entriesByProtocol,
  required Map<String, Map<String, String>> hysteriaSpeedByProtocol,
  required String eol,
  required List<_TextEdit> edits,
  required Set<YamlMap> seenMaps,
}) {
  final proxiesNode = ownerEntry.value as YamlList;
  if (proxiesNode.nodes.isEmpty) {
    return (matched: 0, modified: 0);
  }
  final keyEnd = ownerEntry.key?.span.end.offset ?? ownerSpanStart;
  final listStart = proxiesNode.span.start.offset;
  final listEnd = proxiesNode.span.end.offset;
  final listIsAlias = listStart < keyEnd || listEnd > ownerSpanEnd;

  if (listIsAlias) {
    final materialized = <dynamic>[];
    var matched = 0;
    var modified = 0;
    for (final item in proxiesNode.nodes) {
      final plain = _yamlNodeToPlain(item);
      if (plain is! Map<String, dynamic> || item is! YamlMap) {
        materialized.add(plain);
        continue;
      }
      final desired = _desiredEntriesForProxy(
        item,
        entriesByProtocol,
        hysteriaSpeedByProtocol,
      );
      if (desired == null) {
        materialized.add(plain);
        continue;
      }
      matched++;
      final applied = _applyDesiredToPlainMap(plain, desired);
      if (applied.changed) {
        modified++;
      }
      materialized.add(applied.map);
    }
    if (modified == 0) {
      return (matched: matched, modified: 0);
    }
    final aliasSpan = _findAliasTokenAfterColon(
      yamlContent,
      keyEnd,
      ownerSpanEnd,
      inFlow: ownerIsFlow,
    );
    if (aliasSpan == null) {
      return (matched: matched, modified: 0);
    }
    edits.add((
      start: aliasSpan.start,
      end: aliasSpan.end,
      priority: 2,
      replacement: _encodeYamlFlowValue(materialized),
    ));
    return (matched: matched, modified: modified);
  }

  var matched = 0;
  var modified = 0;
  var seqCursor = listStart.clamp(0, yamlContent.length);
  final isFlowList = proxiesNode.style == CollectionStyle.FLOW;

  for (final item in proxiesNode.nodes) {
    if (item is! YamlMap) {
      if (item.span.end.offset >= listStart &&
          item.span.end.offset <= listEnd) {
        if (item.span.end.offset > seqCursor) {
          seqCursor = item.span.end.offset;
        }
      }
      continue;
    }
    final itemStart = item.span.start.offset;
    final itemEnd = item.span.end.offset;
    final isNodeAlias =
        !seenMaps.add(item) || itemStart < listStart || itemEnd > listEnd;

    if (isNodeAlias) {
      final aliasSpan = _findNextSequenceAliasToken(
        yamlContent,
        seqCursor,
        listEnd.clamp(0, yamlContent.length),
        isFlowList: isFlowList,
      );
      if (aliasSpan != null) {
        seqCursor = aliasSpan.end;
      }
      final desired = _desiredEntriesForProxy(
        item,
        entriesByProtocol,
        hysteriaSpeedByProtocol,
      );
      if (desired == null) {
        continue;
      }
      matched++;
      if (aliasSpan == null) {
        continue;
      }
      final plain = _yamlNodeToPlain(item);
      if (plain is! Map<String, dynamic>) {
        continue;
      }
      final applied = _applyDesiredToPlainMap(plain, desired);
      if (applied.changed) {
        edits.add((
          start: aliasSpan.start,
          end: aliasSpan.end,
          priority: 2,
          replacement: _encodeYamlFlowValue(applied.map),
        ));
        modified++;
      }
      continue;
    }

    if (itemEnd > seqCursor) {
      seqCursor = itemEnd;
    }
    final desired = _desiredEntriesForProxy(
      item,
      entriesByProtocol,
      hysteriaSpeedByProtocol,
    );
    if (desired == null) {
      continue;
    }
    matched++;
    final toInsert = <String, String>{};
    var nodeChanged = false;
    for (final MapEntry(:key, :value) in desired.entries) {
      final existingEntries = _findDirectEntries(item, key);
      if (existingEntries.isEmpty) {
        toInsert[key] = value;
        continue;
      }
      for (final existingEntry in existingEntries) {
        final edit = _buildValueReplacementEdit(
          yamlContent: yamlContent,
          entry: existingEntry,
          itemStart: itemStart,
          itemEnd: itemEnd,
          inFlowMap: item.style == CollectionStyle.FLOW,
          value: value,
        );
        if (edit != null) {
          edits.add(edit);
          nodeChanged = true;
        }
      }
    }

    if (toInsert.isNotEmpty) {
      final insertEdit = item.style == CollectionStyle.FLOW
          ? _buildFlowInsertEdit(yamlContent, item, toInsert)
          : _buildBlockInsertEdit(yamlContent, item, toInsert, eol);
      if (insertEdit != null) {
        edits.add(insertEdit);
        nodeChanged = true;
      }
    }

    if (nodeChanged) {
      modified++;
    }
  }
  return (matched: matched, modified: modified);
}

Map<String, String>? _desiredEntriesForProxy(
  YamlMap item,
  Map<String, Map<String, String>> entriesByProtocol,
  Map<String, Map<String, String>> hysteriaSpeedByProtocol,
) {
  final nameNode = _findDirectValueNode(item, 'name');
  if (nameNode is YamlScalar &&
      nameNode.value is String &&
      nameNode.value.toString().trim().startsWith(_derivedChainPrefix)) {
    return null;
  }
  final type = _resolveProxyType(item, <YamlMap>{});
  final baseEntries = type == null ? null : entriesByProtocol[type];
  if (type == null || baseEntries == null) {
    return null;
  }
  final desired = Map<String, String>.from(baseEntries);
  if (type == ProtocolParamType.hysteria.yamlValue) {
    final speeds = hysteriaSpeedByProtocol[type];
    if (speeds != null) {
      if (speeds['up'] != null && _hasEffectiveKey(item, 'up-speed')) {
        desired['up-speed'] = speeds['up']!;
      }
      if (speeds['down'] != null && _hasEffectiveKey(item, 'down-speed')) {
        desired['down-speed'] = speeds['down']!;
      }
    }
  }
  return desired;
}

({Map<String, dynamic> map, bool changed}) _applyDesiredToPlainMap(
  Map<String, dynamic> plain,
  Map<String, String> desired,
) {
  final next = Map<String, dynamic>.from(plain);
  var changed = false;
  for (final MapEntry(:key, :value) in desired.entries) {
    final parsed = _parsePlainOverrideScalar(value);
    final matchingKeys = [
      for (final existingKey in next.keys)
        if (normalizeProtocolYamlKey(existingKey.toString()) == key)
          existingKey,
    ];
    if (matchingKeys.isEmpty) {
      next[key] = parsed;
      changed = true;
      continue;
    }
    for (final existingKey in matchingKeys) {
      if (next[existingKey] != parsed) {
        next[existingKey] = parsed;
        changed = true;
      }
    }
  }
  return (map: next, changed: changed);
}

dynamic _parsePlainOverrideScalar(String value) {
  if (value == 'true') {
    return true;
  }
  if (value == 'false') {
    return false;
  }
  return int.tryParse(value) ?? value;
}

_TextEdit? _buildValueReplacementEdit({
  required String yamlContent,
  required _YamlEntry entry,
  required int itemStart,
  required int itemEnd,
  required bool inFlowMap,
  required String value,
}) {
  final keyNode = entry.key;
  final keyEnd = keyNode?.span.end.offset ?? itemStart;
  final existing = entry.value;
  var start = existing.span.start.offset;
  var end = existing.span.end.offset;

  final isKeyInside =
      keyNode != null &&
      keyNode.span.start.offset >= itemStart &&
      keyEnd <= itemEnd;
  final isValueAlias =
      start < itemStart || end > itemEnd || (isKeyInside && start < keyEnd);

  if (isValueAlias && isKeyInside) {
    final aliasSpan = _findAliasTokenAfterColon(
      yamlContent,
      keyEnd,
      itemEnd,
      inFlow: inFlowMap,
    );
    if (aliasSpan == null) {
      return null;
    }
    return (
      start: aliasSpan.start,
      end: aliasSpan.end,
      priority: 1,
      replacement: value,
    );
  }
  if (isValueAlias) {
    return null;
  }

  if (existing is YamlScalar && existing.value == null && start == end) {
    final colon = yamlContent.indexOf(':', keyEnd);
    if (colon != -1 && colon <= itemEnd) {
      start = colon + 1;
      end = colon + 1;
    }
  } else if (existing is YamlScalar &&
      (existing.style == ScalarStyle.LITERAL ||
          existing.style == ScalarStyle.FOLDED)) {
    while (end > start) {
      final ch = yamlContent.codeUnitAt(end - 1);
      if (ch == 0x0A || ch == 0x0D) {
        end--;
      } else {
        break;
      }
    }
  }

  final currentText = yamlContent.substring(start, end);
  if (existing is YamlScalar &&
      existing.style == ScalarStyle.PLAIN &&
      currentText == value) {
    return null;
  }
  return (
    start: start,
    end: end,
    priority: 1,
    replacement: _formatScalarReplacement(yamlContent, start, end, value),
  );
}

List<_YamlEntry> _findDirectEntries(YamlMap map, String canonicalKey) {
  final matches = <_YamlEntry>[];
  for (final entry in map.nodes.entries) {
    final rawKey = entry.key;
    final keyValue = rawKey is YamlNode ? rawKey.value : rawKey;
    if (keyValue != null &&
        normalizeProtocolYamlKey(keyValue.toString()) == canonicalKey) {
      matches.add((
        key: rawKey is YamlNode ? rawKey : null,
        value: entry.value,
      ));
    }
  }
  return matches;
}

_YamlEntry? _findDirectEntry(YamlMap map, String canonicalKey) {
  final matches = _findDirectEntries(map, canonicalKey);
  return matches.isEmpty ? null : matches.first;
}

YamlNode? _findDirectValueNode(YamlMap map, String canonicalKey) {
  return _findDirectEntry(map, canonicalKey)?.value;
}

bool _hasEffectiveKey(
  YamlMap map,
  String canonicalKey, [
  Set<YamlMap>? visited,
]) {
  final seen = visited ?? Set<YamlMap>.identity();
  if (!seen.add(map)) {
    return false;
  }
  if (_findDirectEntries(map, canonicalKey).isNotEmpty) {
    return true;
  }
  final merged = _findDirectValueNode(map, '<<');
  if (merged is YamlMap) {
    return _hasEffectiveKey(merged, canonicalKey, seen);
  }
  if (merged is YamlList) {
    for (final item in merged.nodes) {
      if (item is YamlMap && _hasEffectiveKey(item, canonicalKey, seen)) {
        return true;
      }
    }
  }
  return false;
}

String? _resolveProxyType(YamlMap map, Set<YamlMap> visited) {
  if (!visited.add(map)) {
    return null;
  }
  final direct = _findDirectValueNode(map, 'type');
  if (direct is YamlScalar && direct.value != null) {
    final normalized = direct.value.toString().trim().toLowerCase();
    if (normalized.isNotEmpty) {
      return normalized;
    }
  }
  final merged = _findDirectValueNode(map, '<<');
  if (merged is YamlMap) {
    return _resolveProxyType(merged, visited);
  }
  if (merged is YamlList) {
    for (final item in merged.nodes) {
      if (item is YamlMap) {
        final resolved = _resolveProxyType(item, visited);
        if (resolved != null) {
          return resolved;
        }
      }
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

String _encodeYamlFlowValue(dynamic value) {
  if (value == null) {
    return 'null';
  }
  if (value is bool || value is num) {
    return '$value';
  }
  if (value is String) {
    return json.encode(value);
  }
  if (value is List) {
    return '[${value.map(_encodeYamlFlowValue).join(', ')}]';
  }
  if (value is Map) {
    final pairs = <String>[];
    for (final entry in value.entries) {
      final key = _encodeYamlFlowKey(entry.key.toString());
      final encoded = _encodeYamlFlowValue(entry.value);
      pairs.add('$key: $encoded');
    }
    return '{${pairs.join(', ')}}';
  }
  return json.encode(value.toString());
}

String _encodeYamlFlowKey(String key) {
  return _safeBareKey.hasMatch(key) ? key : json.encode(key);
}

({int start, int end})? _findAliasTokenAfterColon(
  String source,
  int keyEnd,
  int limit, {
  required bool inFlow,
}) {
  final clampedLimit = limit.clamp(0, source.length);
  final colon = source.indexOf(':', keyEnd.clamp(0, clampedLimit));
  if (colon == -1 || colon >= clampedLimit) {
    return null;
  }
  var i = colon + 1;
  while (i < clampedLimit) {
    final ch = source.codeUnitAt(i);
    if (ch == 0x20 || ch == 0x09) {
      i++;
    } else {
      break;
    }
  }
  if (i >= clampedLimit || source.codeUnitAt(i) != 0x2A) {
    return null;
  }
  final start = i;
  i++;
  while (i < clampedLimit) {
    final ch = source.codeUnitAt(i);
    final isEnd =
        ch == 0x20 ||
        ch == 0x09 ||
        ch == 0x0A ||
        ch == 0x0D ||
        ch == 0x23 ||
        (inFlow && (ch == 0x2C || ch == 0x7D || ch == 0x5D));
    if (isEnd) {
      break;
    }
    i++;
  }
  return i > start + 1 ? (start: start, end: i) : null;
}

({int start, int end})? _findNextSequenceAliasToken(
  String source,
  int start,
  int limit, {
  required bool isFlowList,
}) {
  final clampedLimit = limit.clamp(0, source.length);
  var i = start.clamp(0, clampedLimit);
  var inComment = false;
  var inSingle = false;
  var inDouble = false;
  var escaped = false;
  while (i < clampedLimit) {
    final ch = source.codeUnitAt(i);
    if (inComment) {
      if (ch == 0x0A || ch == 0x0D) {
        inComment = false;
      }
      i++;
      continue;
    }
    if (inSingle) {
      if (ch == 0x27) {
        if (i + 1 < clampedLimit && source.codeUnitAt(i + 1) == 0x27) {
          i += 2;
          continue;
        }
        inSingle = false;
      }
      i++;
      continue;
    }
    if (inDouble) {
      if (escaped) {
        escaped = false;
      } else if (ch == 0x5C) {
        escaped = true;
      } else if (ch == 0x22) {
        inDouble = false;
      }
      i++;
      continue;
    }
    if (ch == 0x23) {
      inComment = true;
      i++;
      continue;
    }
    if (ch == 0x27) {
      inSingle = true;
      i++;
      continue;
    }
    if (ch == 0x22) {
      inDouble = true;
      i++;
      continue;
    }
    if (ch == 0x2A) {
      final tokenStart = i;
      var j = i + 1;
      while (j < clampedLimit) {
        final next = source.codeUnitAt(j);
        final isEnd =
            next == 0x20 ||
            next == 0x09 ||
            next == 0x0A ||
            next == 0x0D ||
            next == 0x23 ||
            (isFlowList && (next == 0x2C || next == 0x5D || next == 0x7D));
        if (isEnd) {
          break;
        }
        j++;
      }
      if (j > tokenStart + 1) {
        return (start: tokenStart, end: j);
      }
    }
    i++;
  }
  return null;
}

String _formatScalarReplacement(
  String source,
  int start,
  int end,
  String value,
) {
  final needsLeadingSpace =
      start == end && start > 0 && source.codeUnitAt(start - 1) == 0x3A;
  final needsTrailingSpace =
      end < source.length && source.codeUnitAt(end) == 0x23;
  final prefix = needsLeadingSpace ? ' ' : '';
  final suffix = needsTrailingSpace ? ' ' : '';
  return '$prefix$value$suffix';
}

_TextEdit? _buildBlockInsertEdit(
  String source,
  YamlMap map,
  Map<String, String> toInsert,
  String eol,
) {
  if (map.nodes.isEmpty) {
    return null;
  }
  final firstKey = map.nodes.keys.first;
  final indentCount = firstKey is YamlNode ? firstKey.span.start.column : 2;
  final indent = ' ' * indentCount;
  final block = [
    for (final entry in toInsert.entries) '$indent${entry.key}: ${entry.value}',
  ].join(eol);

  var insertPos = map.span.start.offset;
  final mapEnd = map.span.end.offset;
  for (final entry in map.nodes.entries) {
    final rawKey = entry.key;
    if (rawKey is YamlNode &&
        rawKey.span.end.offset <= mapEnd &&
        rawKey.span.end.offset > insertPos) {
      insertPos = rawKey.span.end.offset;
    }
    if (entry.value.span.end.offset <= mapEnd &&
        entry.value.span.end.offset > insertPos) {
      insertPos = entry.value.span.end.offset;
    }
  }
  insertPos = insertPos.clamp(0, source.length);
  final alreadyAtLineStart =
      insertPos > 0 &&
      (source.codeUnitAt(insertPos - 1) == 0x0A ||
          source.codeUnitAt(insertPos - 1) == 0x0D);
  if (!alreadyAtLineStart) {
    while (insertPos < source.length &&
        source.codeUnitAt(insertPos) != 0x0A &&
        source.codeUnitAt(insertPos) != 0x0D) {
      insertPos++;
    }
    if (insertPos >= source.length) {
      return (
        start: source.length,
        end: source.length,
        priority: 0,
        replacement: '$eol$block',
      );
    }
    if (source.codeUnitAt(insertPos) == 0x0D &&
        insertPos + 1 < source.length &&
        source.codeUnitAt(insertPos + 1) == 0x0A) {
      insertPos += 2;
    } else {
      insertPos += 1;
    }
  }
  return (
    start: insertPos,
    end: insertPos,
    priority: 0,
    replacement: '$block$eol',
  );
}

_TextEdit? _buildFlowInsertEdit(
  String source,
  YamlMap map,
  Map<String, String> toInsert,
) {
  final endOffset = map.span.end.offset.clamp(0, source.length);
  final closeBrace = source.lastIndexOf('}', endOffset - 1);
  if (closeBrace < map.span.start.offset) {
    return null;
  }
  var needsComma = false;
  if (map.nodes.isNotEmpty) {
    var lastEntryEnd = map.span.start.offset;
    for (final entry in map.nodes.entries) {
      final rawKey = entry.key;
      if (rawKey is YamlNode &&
          rawKey.span.end.offset <= closeBrace &&
          rawKey.span.end.offset > lastEntryEnd) {
        lastEntryEnd = rawKey.span.end.offset;
      }
      if (entry.value.span.end.offset <= closeBrace &&
          entry.value.span.end.offset > lastEntryEnd) {
        lastEntryEnd = entry.value.span.end.offset;
      }
    }
    needsComma = !_hasCommaOutsideComments(source, lastEntryEnd, closeBrace);
  }
  final pairs = [
    for (final entry in toInsert.entries) '${entry.key}: ${entry.value}',
  ].join(', ');
  final separator = needsComma ? ', ' : '';
  return (
    start: closeBrace,
    end: closeBrace,
    priority: 0,
    replacement: '$separator$pairs',
  );
}

bool _hasCommaOutsideComments(String source, int start, int limit) {
  var inComment = false;
  for (var i = start; i < limit; i++) {
    final ch = source.codeUnitAt(i);
    if (inComment) {
      if (ch == 0x0A || ch == 0x0D) {
        inComment = false;
      }
      continue;
    }
    if (ch == 0x23) {
      inComment = true;
    } else if (ch == 0x2C) {
      return true;
    }
  }
  return false;
}
