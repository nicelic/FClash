import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

part 'task_files.dart';
part 'task_migration.dart';

Future<T> decodeJSONTask<T>(String data) {
  return Future.value(json.decode(data) as T);
}

Future<String> encodeJSONTask<T>(T data) {
  return Future.value(json.encode(data));
}

Future<String> encodeYamlTask<T>(T data) {
  return Future.value(yaml.encode(data));
}

Future<String> encodeMD5Task(String data) {
  return Future.value(md5HexSync(input: data));
}

/// Throws [FormatException] when the file is not UTF-8.
Future<String?> readTextFileTask(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    return null;
  }
  return utf8.decode(await file.readAsBytes());
}

Future<List<Group>> toGroupsTask(ComputeGroupsState data) {
  return Future.value(buildGroupsSync(data));
}

@visibleForTesting
Future<List<Group>> buildGroups(ComputeGroupsState state) async {
  return buildGroupsSync(state);
}

List<Group> buildGroupsSync(ComputeGroupsState state) {
  final proxiesData = state.proxiesData;
  final all = proxiesData.all;
  final sortType = state.sortType;
  final delayMap = state.delayMap;
  final selectedMap = state.selectedMap;
  final defaultTestUrl = state.defaultTestUrl;
  final proxies = proxiesData.proxies;
  if (proxies.isEmpty) return [];
  final groups = <Group>[];
  for (final groupName in all) {
    final raw = proxies[groupName];
    if (raw is! Map) continue;
    final rawType = raw['type'];
    if (rawType is! String || !GroupTypeExtension.valueList.contains(rawType)) {
      continue;
    }
    final memberNames = raw['all'];
    final members = memberNames is List
        ? <Proxy>[
            for (final memberName in memberNames)
              if (proxies[memberName] case final Map member)
                Proxy.fromJson(
                  member is Map<String, dynamic>
                      ? member
                      : Map<String, dynamic>.from(member),
                ),
          ]
        : const <Proxy>[];
    groups.add(
      Group(
        type: GroupType.parse(rawType),
        all: members,
        now: raw['now'] as String?,
        hidden: raw['hidden'] as bool?,
        testUrl: raw['testUrl'] as String?,
        icon: raw['icon'] as String? ?? '',
        name: raw['name'] as String,
      ),
    );
  }
  return computeSort(
    groups: groups,
    sortType: sortType,
    delayMap: delayMap,
    selectedMap: selectedMap,
    defaultTestUrl: defaultTestUrl,
    overrideTestUrl: state.overrideTestUrl,
  );
}

Future<ClashConfig> clashConfigTask(Map<String, dynamic> data) {
  return Future.value(buildClashConfig(data));
}

@visibleForTesting
ClashConfig buildClashConfig(Map<String, dynamic> configMap) {
  final clashConfig = ClashConfig.fromJson(configMap);
  final proxyTypeMap = <String, String>{};
  for (final proxy in clashConfig.proxies) {
    proxyTypeMap[proxy.name] = proxy.type;
  }
  for (final proxyGroup in clashConfig.proxyGroups) {
    proxyTypeMap[proxyGroup.name] = proxyGroup.type.value;
  }
  return clashConfig.copyWith(proxyTypeMap: proxyTypeMap);
}

Future<({String yaml, String md5})> makeRealProfileTask(
  MakeRealProfileState data,
) async {
  final result = await _makeRealProfileWithAccessTask(data);
  return (yaml: result.yaml, md5: result.md5);
}

Future<
  ({
    String yaml,
    String md5,
    ProxyFallbackResolution accessResolution,
    bool hasProxyAccessEntries,
    List<String> accessCandidates,
    String? accessAutoGroup,
    List<ProxyChainConflict> chainConflicts,
    ActiveDirectOutboundSnapshot? directOutbound,
  })
>
makeRealProfileWithAccessTask(MakeRealProfileState data) {
  return _makeRealProfileWithAccessTask(data);
}

Future<
  ({
    String yaml,
    String md5,
    ProxyFallbackResolution accessResolution,
    bool hasProxyAccessEntries,
    List<String> accessCandidates,
    String? accessAutoGroup,
    List<ProxyChainConflict> chainConflicts,
    ActiveDirectOutboundSnapshot? directOutbound,
  })
>
_makeRealProfileWithAccessTask(MakeRealProfileState data) async {
  final patch = data.realPatchConfig;
  final overrides = data.overrides;
  final request = <String, Object?>{
    'rawConfig': toYamlJsonValue(data.rawConfig),
    'profilesPath': data.profilesPath,
    'profileId': data.profileId,
    'isAndroid': Platform.isAndroid,
    'safeMode': data.safeMode,
    'externalController': data.safeMode || patch.secret.isEmpty
        ? ''
        : patch.externalController.value,
    'secret': patch.secret,
    'interfaceNameMode': patch.interfaceNameMode.name,
    'interfaceName': patch.interfaceName,
    'tcpConcurrent': patch.tcpConcurrent,
    'unifiedDelay': patch.unifiedDelay,
    'ipv6': patch.ipv6,
    'logLevel': patch.logLevel.name,
    'keepAliveInterval': patch.keepAliveInterval,
    'keepAliveIdle': patch.keepAliveIdle,
    'disableKeepAlive': patch.disableKeepAlive,
    'routingMark': patch.routingMark,
    'mixedPort': patch.mixedPort,
    'port': patch.port,
    'socksPort': patch.socksPort,
    'redirPort': patch.redirPort,
    'tproxyPort': patch.tproxyPort,
    'findProcessMode': patch.findProcessMode.name,
    'allowLan': patch.allowLan,
    'authentication': data.authentication,
    'mode': patch.mode.name,
    'tun': patch.tun.effective.toJson(),
    'geodataLoader': patch.geodataLoader.name,
    'geoAutoUpdate': patch.geoAutoUpdate,
    'geoUpdateInterval': patch.geoUpdateInterval,
    'geoXUrl': patch.geoXUrl.raw,
    'globalUa': patch.globalUa ?? data.defaultUA,
    'hosts': patch.hosts,
    'dnsIpv6': patch.dnsIpv6,
    'dnsHasIpv6Override': overrides.dnsOverrideKeys.contains(
      DnsOverrideKey.ipv6,
    ),
    'baselineDnsOverride': baselineDns.overrideJson(baselineDnsOverrideKeys),
    'dnsOverride': overrides.dns.overrideJson(
      overrides.dnsOverrideKeys,
      keepEmpty: data.keepEmptyDnsOverrides,
    ),
    'ntpOverride': overrides.ntp.overrideJson(overrides.ntpOverrideKeys),
    'snifferOverride': overrides.sniffer.overrideJson(
      overrides.snifferOverrideKeys,
    ),
    'appendSystemDns': data.appendSystemDns,
    'injectedProxyProviders': toYamlJsonValue(data.injectedProxyProviders),
    'injectedRuleProviders': toYamlJsonValue(data.injectedRuleProviders),
    'rulesOverride': [for (final item in data.rules) item.rawValue],
    'addedRules': [
      for (final item in data.addedRules)
        {'rawValue': item.rawValue, 'ruleTarget': item.ruleTarget},
    ],
    'matchTarget': data.matchTarget,
    'proxyGroupsOverride': [
      for (final item in data.proxyGroups) item.definition,
    ],
    'proxyChains': [for (final chain in data.proxyChains) chain.toJson()],
    'testUrlOverride': data.testUrlOverride,
    'appAccessControlConfig': data.appAccessControlConfig.toJson(),
    'accessControlPlatformKey': data.accessControlPlatformKey,
    'proxyFallbackGroup': data.proxyFallbackGroup,
    'directIpVersion': patch.directIpVersion?.name,
  };
  final raw = await makeRealProfileJson(requestJson: json.encode(request));
  final decoded = json.decode(raw) as Map<String, Object?>;
  final resolutionJson = decoded['accessResolution']! as Map<String, Object?>;
  final rawConflicts =
      decoded['chainConflicts'] as List<Object?>? ?? const <Object?>[];
  final rawDirect = decoded['directOutbound'] as Map<String, Object?>?;
  return (
    yaml: decoded['yaml']! as String,
    md5: decoded['md5']! as String,
    accessResolution: ProxyFallbackResolution(
      group: resolutionJson['group'] as String?,
      source: ProxyFallbackSource.values.byName(
        resolutionJson['source']! as String,
      ),
      previousManualGroup: resolutionJson['previousManualGroup'] as String?,
    ),
    hasProxyAccessEntries: decoded['hasProxyAccessEntries'] as bool? ?? false,
    accessCandidates: [
      for (final item
          in decoded['accessCandidates'] as List<Object?>? ?? const [])
        item! as String,
    ],
    accessAutoGroup: decoded['accessAutoGroup'] as String?,
    chainConflicts: [
      for (final item in rawConflicts)
        if (item is Map<String, Object?>)
          ProxyChainConflict(
            chainId: (item['chainId']! as num).toInt(),
            chainName: item['chainName']! as String,
            reason: ProxyChainConflictReason.values.byName(
              item['reason']! as String,
            ),
            detail: item['detail'] as String?,
          ),
    ],
    directOutbound: rawDirect == null
        ? null
        : ActiveDirectOutboundSnapshot(
            profileId: (rawDirect['profileId']! as num).toInt(),
            outboundName: rawDirect['outboundName']! as String,
            rewrittenGroups: {
              for (final item
                  in rawDirect['rewrittenGroups'] as List<Object?>? ?? const [])
                item! as String,
            },
          ),
  );
}
