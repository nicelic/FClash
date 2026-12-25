import 'package:fl_clash/common/input_limits.dart';
import 'package:fl_clash/common/proxy_chain.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/models/proxy_chain.dart';
import 'package:flutter/foundation.dart';

const profileGroupLabelPrefix = '分组-';

const _excludedSubProxyTypes = {
  'direct',
  'reject',
  'reject-drop',
  'pass',
  'compatible',
};

const _excludedSubProxyNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const _memberTagLength = 6;

String groupMemberTag(int memberId) {
  final encoded = memberId.abs().toRadixString(36);
  if (encoded.length <= _memberTagLength) {
    return encoded;
  }
  return encoded.substring(encoded.length - _memberTagLength);
}

String formatGroupProfileLabel(String name, {String fallback = ''}) {
  var trimmed = name.trim();
  while (trimmed.startsWith(profileGroupLabelPrefix)) {
    trimmed = trimmed.substring(profileGroupLabelPrefix.length).trimLeft();
  }
  final base = trimmed.isNotEmpty ? trimmed : fallback.trim();
  final combined = '$profileGroupLabelPrefix$base';
  return combined.take(TextInputLimits.name);
}

bool isExcludedGroupSubProxy(Map<String, dynamic> proxy) {
  final type = proxy['type'];
  if (type is String && _excludedSubProxyTypes.contains(type.toLowerCase())) {
    return true;
  }
  final name = proxy['name'];
  if (name is String) {
    final trimmed = name.trim();
    if (_excludedSubProxyNames.contains(trimmed) ||
        trimmed.startsWith(proxyChainDerivedPrefix)) {
      return true;
    }
  }
  return false;
}

bool _hasNonEmptyList(Object? value) => value is List && value.isNotEmpty;

bool _hasNonEmptyString(Object? value) =>
    value is String && value.trim().isNotEmpty;

bool _shouldInjectSubNodes(Map<String, dynamic> group) {
  if (group['hidden'] == true || group['name'] == 'GLOBAL') {
    return false;
  }
  if (group['include-all'] == true ||
      group['include-all-proxies'] == true ||
      group['include-all-providers'] == true ||
      _hasNonEmptyList(group['use']) ||
      _hasNonEmptyString(group['filter']) ||
      _hasNonEmptyString(group['exclude-filter'])) {
    return false;
  }
  final rawMembers = group['proxies'];
  if (rawMembers is List &&
      rawMembers.isNotEmpty &&
      rawMembers.every(
        (item) => proxyChainReservedNames.contains(item.toString().trim()),
      )) {
    return false;
  }
  return true;
}

typedef GroupLinkInput = ({String url, String ageSecretKey});

typedef MergeProfileGroupRequest = ({
  Map<String, dynamic> mainConfig,
  List<Map<String, dynamic>?> subConfigs,
  List<String>? subTags,
});

Future<Map<String, dynamic>> mergeProfileGroupConfigsTask(
  MergeProfileGroupRequest request,
) {
  return compute(_mergeProfileGroupConfigsTask, request);
}

Map<String, dynamic> _mergeProfileGroupConfigsTask(
  MergeProfileGroupRequest request,
) {
  return mergeProfileGroupConfigs(
    mainConfig: request.mainConfig,
    subConfigs: request.subConfigs,
    subTags: request.subTags,
  );
}

Map<String, dynamic> mergeProfileGroupConfigs({
  required Map<String, dynamic> mainConfig,
  required List<Map<String, dynamic>?> subConfigs,
  List<String>? subTags,
}) {
  final merged = Map<String, dynamic>.from(mainConfig);
  final takenNames = <String>{};
  final mergedProxies = <Map<String, dynamic>>[];

  final rawMainProxies = mainConfig['proxies'];
  if (rawMainProxies is List) {
    for (final entry in rawMainProxies) {
      if (entry is! Map) continue;
      final proxy = Map<String, dynamic>.from(entry);
      final name = proxy['name'];
      if (name is String && name.trim().isNotEmpty) {
        takenNames.add(name.trim());
      }
      mergedProxies.add(proxy);
    }
  }

  final rawMainGroups = mainConfig['proxy-groups'];
  if (rawMainGroups is List) {
    for (final entry in rawMainGroups) {
      if (entry is! Map) continue;
      final name = entry['name'];
      if (name is String && name.trim().isNotEmpty) {
        takenNames.add(name.trim());
      }
    }
  }

  final addedSubProxyNames = <String>[];
  for (var i = 0; i < subConfigs.length; i++) {
    final subConfig = subConfigs[i];
    if (subConfig == null) continue;
    final tag = subTags != null && i < subTags.length && subTags[i].isNotEmpty
        ? subTags[i]
        : '${i + 1}';
    final rawSubProxies = subConfig['proxies'];
    if (rawSubProxies is! List) continue;

    final keptEntries =
        <({Map<String, dynamic> map, String rawName, String name})>[];
    final renameMap = <String, String>{};
    for (final entry in rawSubProxies) {
      if (entry is! Map) continue;
      final proxy = Map<String, dynamic>.from(entry);
      if (isExcludedGroupSubProxy(proxy)) continue;
      final rawName = proxy['name'];
      if (rawName is! String) continue;
      final trimmedName = rawName.trim();
      if (trimmedName.isEmpty) continue;
      final uniqueName = _allocateSubProxyName(trimmedName, tag, takenNames);
      if (uniqueName != trimmedName) {
        renameMap.putIfAbsent(trimmedName, () => uniqueName);
      }
      keptEntries.add((map: proxy, rawName: trimmedName, name: uniqueName));
    }

    for (final item in keptEntries) {
      final proxy = item.map..['name'] = item.name;
      final dialer = proxy['dialer-proxy'];
      if (dialer is String) {
        final trimmedDialer = dialer.trim();
        if (renameMap.containsKey(trimmedDialer)) {
          proxy['dialer-proxy'] = renameMap[trimmedDialer];
        }
      }
      mergedProxies.add(proxy);
      addedSubProxyNames.add(item.name);
    }
  }

  merged['proxies'] = mergedProxies;

  if (rawMainGroups is List && addedSubProxyNames.isNotEmpty) {
    final updatedGroups = <Map<String, dynamic>>[];
    for (final entry in rawMainGroups) {
      if (entry is! Map) continue;
      final group = Map<String, dynamic>.from(entry);
      if (_shouldInjectSubNodes(group)) {
        final rawMembers = group['proxies'];
        final proxies = rawMembers is List
            ? [for (final item in rawMembers) item.toString()]
            : <String>[];
        final seen = proxies.toSet();
        for (final name in addedSubProxyNames) {
          if (seen.add(name)) {
            proxies.add(name);
          }
        }
        group['proxies'] = proxies;
      }
      updatedGroups.add(group);
    }
    merged['proxy-groups'] = updatedGroups;
  }

  return merged;
}

String _allocateSubProxyName(
  String rawName,
  String tag,
  Set<String> takenNames,
) {
  if (takenNames.add(rawName)) {
    return rawName;
  }
  final tagged = '$rawName-$tag';
  if (takenNames.add(tagged)) {
    return tagged;
  }
  var fallback = 2;
  while (!takenNames.add('$tagged-$fallback')) {
    fallback++;
  }
  return '$tagged-$fallback';
}
