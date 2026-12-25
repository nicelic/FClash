import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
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

String _formatTenths(BigInt tenths) {
  final whole = tenths ~/ BigInt.from(10);
  final fraction = (tenths % BigInt.from(10)).toInt();
  return fraction == 0 ? '$whole' : '$whole.$fraction';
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
    ProtocolParamValueKind.positiveInt => _parseInteger(
      spec,
      trimmed,
      zeroMeansUnset: true,
    ),
    ProtocolParamValueKind.nonNegativeInt => _parseInteger(
      spec,
      trimmed,
      zeroMeansUnset: false,
    ),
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
  if (tenths == BigInt.zero) {
    return const ProtocolParamParseResult();
  }
  if (tenths > BigInt.from(spec.maxValue) * BigInt.from(10)) {
    return const ProtocolParamParseResult(
      error: ProtocolParamInputError.outOfRange,
    );
  }
  final mbps = (tenths * BigInt.from(8) + BigInt.from(5)) ~/ BigInt.from(10);
  if (mbps == BigInt.zero) {
    return const ProtocolParamParseResult();
  }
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
  String trimmed, {
  required bool zeroMeansUnset,
}) {
  if (!_integerPattern.hasMatch(trimmed)) {
    final isDecimal = _decimalPattern.hasMatch(trimmed);
    return ProtocolParamParseResult(
      error: isDecimal
          ? ProtocolParamInputError.integerOnly
          : ProtocolParamInputError.invalidNumber,
    );
  }
  final value = BigInt.parse(trimmed);
  if (zeroMeansUnset && value == BigInt.zero) {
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
  if (initial != null && max != null && max > BigInt.zero && initial > max) {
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
    if (value != null && value.trim().isNotEmpty) {
      count++;
    }
  }
  return switch (rule.protocol) {
    ProtocolParamType.hysteria => count + 1,
    ProtocolParamType.hysteria2 => count,
    ProtocolParamType.shadowquic => count + 2,
  };
}

Map<ProtocolParamType, int> countProxiesByProtocol(
  Map<String, dynamic> rawConfig,
) {
  final counts = <ProtocolParamType, int>{
    for (final protocol in ProtocolParamType.values) protocol: 0,
  };
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return counts;
  }
  final byYaml = {
    for (final protocol in ProtocolParamType.values)
      protocol.yamlValue: protocol,
  };
  for (final entry in rawProxies) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name'];
    if (name is String && name.trim().startsWith(_derivedChainPrefix)) {
      continue;
    }
    final rawType = entry['type'];
    if (rawType is! String) {
      continue;
    }
    final protocol = byYaml[rawType.trim().toLowerCase()];
    if (protocol != null) {
      counts[protocol] = (counts[protocol] ?? 0) + 1;
    }
  }
  return counts;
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
  final proxiesNode = _findDirectValueNode(root, 'proxies');
  if (proxiesNode is! YamlList || proxiesNode.nodes.isEmpty) {
    return (yaml: yamlContent, matchedProxies: 0, modifiedProxies: 0);
  }

  final eol = yamlContent.contains('\r\n') ? '\r\n' : '\n';
  final edits = <({int start, int end, int priority, String replacement})>[];
  var matchedProxies = 0;
  var modifiedProxies = 0;

  for (final item in proxiesNode.nodes) {
    if (item is! YamlMap) {
      continue;
    }
    final type = _resolveProxyType(item, <YamlMap>{});
    final baseEntries = type == null ? null : entriesByProtocol[type];
    if (type == null || baseEntries == null) {
      continue;
    }
    matchedProxies++;
    final desired = Map<String, String>.from(baseEntries);
    if (type == ProtocolParamType.hysteria.yamlValue) {
      final speeds = hysteriaSpeedByProtocol[type];
      if (speeds != null) {
        if (speeds['up'] != null &&
            _findDirectValueNode(item, 'up-speed') != null) {
          desired['up-speed'] = speeds['up']!;
        }
        if (speeds['down'] != null &&
            _findDirectValueNode(item, 'down-speed') != null) {
          desired['down-speed'] = speeds['down']!;
        }
      }
    }

    final toInsert = <String, String>{};
    var nodeChanged = false;
    for (final MapEntry(:key, :value) in desired.entries) {
      final existingEntry = _findDirectEntry(item, key);
      if (existingEntry == null) {
        toInsert[key] = value;
        continue;
      }
      final existing = existingEntry.value;
      var start = existing.span.start.offset;
      var end = existing.span.end.offset;
      if (existing is YamlScalar && existing.value == null && start == end) {
        final keyEnd = existingEntry.key?.span.end.offset ?? start;
        final colon = yamlContent.indexOf(':', keyEnd);
        if (colon != -1) {
          start = colon + 1;
          end = colon + 1;
        }
      }
      final currentText = yamlContent.substring(start, end);
      if (existing is YamlScalar &&
          existing.style == ScalarStyle.PLAIN &&
          currentText == value) {
        continue;
      }
      edits.add((
        start: start,
        end: end,
        priority: 1,
        replacement: _formatScalarReplacement(yamlContent, start, end, value),
      ));
      nodeChanged = true;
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
      modifiedProxies++;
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
  for (final edit in edits) {
    result =
        '${result.substring(0, edit.start)}'
        '${edit.replacement}'
        '${result.substring(edit.end)}';
  }
  return (
    yaml: result,
    matchedProxies: matchedProxies,
    modifiedProxies: modifiedProxies,
  );
}

({YamlNode? key, YamlNode value})? _findDirectEntry(YamlMap map, String key) {
  for (final entry in map.nodes.entries) {
    final rawKey = entry.key;
    final keyValue = rawKey is YamlNode ? rawKey.value : rawKey;
    if (keyValue?.toString() == key) {
      return (key: rawKey is YamlNode ? rawKey : null, value: entry.value);
    }
  }
  return null;
}

YamlNode? _findDirectValueNode(YamlMap map, String key) {
  return _findDirectEntry(map, key)?.value;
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

({int start, int end, int priority, String replacement})? _buildBlockInsertEdit(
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
  for (final entry in map.nodes.entries) {
    final rawKey = entry.key;
    if (rawKey is YamlNode && rawKey.span.end.offset > insertPos) {
      insertPos = rawKey.span.end.offset;
    }
    if (entry.value.span.end.offset > insertPos) {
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

({int start, int end, int priority, String replacement})? _buildFlowInsertEdit(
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
      if (rawKey is YamlNode && rawKey.span.end.offset > lastEntryEnd) {
        lastEntryEnd = rawKey.span.end.offset;
      }
      if (entry.value.span.end.offset > lastEntryEnd) {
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
