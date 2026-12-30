import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

Map<String, Group> buildGroupMap(List<Group> groups) {
  final map = <String, Group>{};
  for (final group in groups) {
    map.putIfAbsent(group.name, () => group);
  }
  return map;
}

List<Group> computeSort({
  required List<Group> groups,
  required ProxiesSortType sortType,
  required DelayMap delayMap,
  required Map<String, String> selectedMap,
  required String defaultTestUrl,
  bool overrideTestUrl = false,
  Map<String, Group>? groupByName,
}) {
  final lookup = sortType == ProxiesSortType.delay
      ? (groupByName ?? buildGroupMap(groups))
      : null;
  final realStates = sortType == ProxiesSortType.delay
      ? <String, SelectedProxyState>{}
      : null;

  List<Proxy> sortOfDelay({
    required List<Proxy> proxies,
    required String testUrl,
  }) {
    final delayStates = {
      for (final proxy in proxies)
        proxy.name: computeProxyDelayState(
          proxyName: proxy.name,
          testUrl: testUrl,
          groups: groups,
          selectedMap: selectedMap,
          delayMap: delayMap,
          overrideTestUrl: overrideTestUrl,
          groupByName: lookup,
          realStates: realStates,
        ),
    };
    return List.of(proxies)
      ..sort((a, b) => delayStates[a.name]!.compareTo(delayStates[b.name]!));
  }

  List<Proxy> sortOfName(List<Proxy> proxies) {
    return List.of(proxies)..sort((a, b) => a.name.compareTo(b.name));
  }

  return groups.map((group) {
    final proxies = group.all;
    final newProxies = switch (sortType) {
      ProxiesSortType.none => proxies,
      ProxiesSortType.delay => sortOfDelay(
        proxies: proxies,
        testUrl: overrideTestUrl
            ? defaultTestUrl
            : group.testUrl.takeFirstValid([defaultTestUrl]),
      ),
      ProxiesSortType.name => sortOfName(proxies),
    };
    return group.copyWith(all: newProxies);
  }).toList();
}

/// Built-in adapters whose delay probe always fails, so a timeout says nothing.
const unprobeableProxyTypes = {
  'Reject',
  'RejectDrop',
  'Pass',
  'PassRule',
  'Rematch',
  'Compatible',
  'Dns',
};

List<Group> computeHideTimeout({
  required List<Group> groups,
  required List<Group> allGroups,
  required DelayMap delayMap,
  required Map<String, String> selectedMap,
  required String defaultTestUrl,
  bool overrideTestUrl = false,
  Map<String, Group>? groupByName,
}) {
  final lookup = groupByName ?? buildGroupMap(allGroups);
  final realStates = <String, SelectedProxyState>{};
  final proxyTypes = {
    for (final group in allGroups)
      for (final proxy in group.all) proxy.name: proxy.type,
  };
  return groups.map((group) {
    final groupTestUrl = overrideTestUrl
        ? defaultTestUrl
        : group.testUrl.takeFirstValid([defaultTestUrl]);
    final groupWithNow = lookup[group.name] ?? group;
    final selectedName = groupWithNow.getCurrentSelectedName(
      selectedMap[group.name] ?? '',
    );
    final visible = group.all.where((proxy) {
      if (proxy.name == selectedName) {
        return true;
      }
      final state = realStates.putIfAbsent(
        proxy.name,
        () => computeRealSelectedProxyState(
          proxy.name,
          groups: allGroups,
          selectedMap: selectedMap,
          groupByName: lookup,
        ),
      );
      if (unprobeableProxyTypes.contains(proxyTypes[state.proxyName])) {
        return true;
      }
      final testUrl = overrideTestUrl
          ? defaultTestUrl
          : state.testUrl.takeFirstValid([groupTestUrl]);
      final delay = delayMap[testUrl]?[state.proxyName];
      return delay == null || delay > 0;
    }).toList();
    return group.copyWith(all: visible.isEmpty ? group.all : visible);
  }).toList();
}

SelectedProxyState getRealSelectedProxyState(
  SelectedProxyState state, {
  required List<Group> groups,
  required Map<String, String> selectedMap,
  Map<String, Group>? groupByName,
}) {
  if (state.proxyName.isEmpty) return state;
  final lookup = groupByName ?? buildGroupMap(groups);
  var proxyName = state.proxyName;
  var testUrl = state.testUrl;
  Set<String>? visited;
  while (true) {
    final group = lookup[proxyName];
    if (group == null) {
      return SelectedProxyState(
        proxyName: proxyName,
        testUrl: testUrl,
        group: true,
      );
    }
    visited ??= <String>{};
    if (!visited.add(proxyName)) {
      return SelectedProxyState(
        proxyName: proxyName,
        testUrl: testUrl,
        group: true,
      );
    }
    final currentSelectedName = group.getCurrentSelectedName(
      selectedMap[proxyName] ?? '',
    );
    if (currentSelectedName.isEmpty) {
      return SelectedProxyState(
        proxyName: proxyName,
        testUrl: testUrl,
        group: true,
      );
    }
    proxyName = currentSelectedName;
    testUrl = group.testUrl;
  }
}

SelectedProxyState computeRealSelectedProxyState(
  String proxyName, {
  required List<Group> groups,
  required Map<String, String> selectedMap,
  Map<String, Group>? groupByName,
}) {
  return getRealSelectedProxyState(
    SelectedProxyState(proxyName: proxyName),
    groups: groups,
    selectedMap: selectedMap,
    groupByName: groupByName,
  );
}

String delayTestKey(String testUrl, String proxyName) {
  return '$testUrl\u0000$proxyName';
}

DelayState computeProxyDelayState({
  required String proxyName,
  required String testUrl,
  required List<Group> groups,
  required Map<String, String> selectedMap,
  required DelayMap delayMap,
  bool overrideTestUrl = false,
  Map<String, Group>? groupByName,
  Map<String, SelectedProxyState>? realStates,
}) {
  final state = realStates != null
      ? realStates.putIfAbsent(
          proxyName,
          () => computeRealSelectedProxyState(
            proxyName,
            groups: groups,
            selectedMap: selectedMap,
            groupByName: groupByName,
          ),
        )
      : computeRealSelectedProxyState(
          proxyName,
          groups: groups,
          selectedMap: selectedMap,
          groupByName: groupByName,
        );
  final currentDelayMap =
      delayMap[overrideTestUrl
          ? testUrl
          : state.testUrl.takeFirstValid([testUrl])] ??
      const {};
  final delay = currentDelayMap[state.proxyName];
  return DelayState(delay: delay ?? 0, group: state.group);
}
