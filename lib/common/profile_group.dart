import 'package:fl_clash/common/input_limits.dart';
import 'package:fl_clash/common/string.dart';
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
};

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
  if (name is String && _excludedSubProxyNames.contains(name.trim())) {
    return true;
  }
  return false;
}

typedef GroupLinkInput = ({String url, String ageSecretKey});

typedef MergeProfileGroupRequest = ({
  Map<String, dynamic> mainConfig,
  List<Map<String, dynamic>?> subConfigs,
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
  );
}

Map<String, dynamic> mergeProfileGroupConfigs({
  required Map<String, dynamic> mainConfig,
  required List<Map<String, dynamic>?> subConfigs,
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
      if (name is String && name.isNotEmpty) {
        takenNames.add(name);
      }
      mergedProxies.add(proxy);
    }
  }

  final rawMainGroups = mainConfig['proxy-groups'];
  if (rawMainGroups is List) {
    for (final entry in rawMainGroups) {
      if (entry is! Map) continue;
      final name = entry['name'];
      if (name is String && name.isNotEmpty) {
        takenNames.add(name);
      }
    }
  }

  final addedSubProxyNames = <String>[];
  for (var i = 0; i < subConfigs.length; i++) {
    final subConfig = subConfigs[i];
    if (subConfig == null) continue;
    final subIndex = i + 1;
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
      if (rawName is! String || rawName.isEmpty) continue;
      final uniqueName = _allocateSubProxyName(rawName, subIndex, takenNames);
      if (uniqueName != rawName) {
        renameMap.putIfAbsent(rawName, () => uniqueName);
      }
      keptEntries.add((map: proxy, rawName: rawName, name: uniqueName));
    }

    for (final item in keptEntries) {
      final proxy = item.map..['name'] = item.name;
      final dialer = proxy['dialer-proxy'];
      if (dialer is String && renameMap.containsKey(dialer)) {
        proxy['dialer-proxy'] = renameMap[dialer];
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
      updatedGroups.add(group);
    }
    merged['proxy-groups'] = updatedGroups;
  }

  return merged;
}

String _allocateSubProxyName(
  String rawName,
  int subIndex,
  Set<String> takenNames,
) {
  if (takenNames.add(rawName)) {
    return rawName;
  }
  final indexed = '$rawName-$subIndex';
  if (takenNames.add(indexed)) {
    return indexed;
  }
  var fallback = 2;
  while (!takenNames.add('$indexed-$fallback')) {
    fallback++;
  }
  return '$indexed-$fallback';
}
