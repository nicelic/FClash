import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/yaml_writer.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

part 'task_files.dart';
part 'task_migration.dart';

Future<T> decodeJSONTask<T>(String data) async {
  return compute<String, T>(_decodeJSON, data);
}

Future<T> _decodeJSON<T>(String content) async {
  return json.decode(content);
}

Future<String> encodeJSONTask<T>(T data) async {
  return compute<T, String>(_encodeJSON, data);
}

Future<String> _encodeJSON<T>(T content) async {
  return json.encode(content);
}

Future<String> encodeYamlTask<T>(T data) {
  return Future.value(yaml.encode(data));
}

Future<String> encodeMD5Task(String data) async {
  return RustProfileFfi.instance.md5Hex(data);
}

/// Throws [FormatException] when the file is not UTF-8.
Future<String?> readTextFileTask(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    return null;
  }
  return utf8.decode(await file.readAsBytes());
}

Future<List<Group>> toGroupsTask(ComputeGroupsState data) async {
  return compute<ComputeGroupsState, List<Group>>(buildGroups, data);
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

Future<ClashConfig> clashConfigTask(Map<String, dynamic> data) async {
  return compute<Map<String, dynamic>, ClashConfig>(buildClashConfig, data);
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
  final result = await compute(_makeRealProfileWithAccessTask, data);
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
makeRealProfileWithAccessTask(MakeRealProfileState data) async {
  return compute(_makeRealProfileWithAccessTask, data);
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
  final rawConfig = Map.from(data.rawConfig);
  final realPatchConfig = data.realPatchConfig;
  final profilesPath = data.profilesPath;
  final profileId = data.profileId;
  final overrides = data.overrides;
  final addedRules = data.addedRules;
  final appendSystemDns = data.appendSystemDns;
  final defaultUA = data.defaultUA;
  final md5Cache = <String, String>{};
  String getProvidersFilePathInner(String type, String key) {
    return join(
      profilesPath,
      providersDirectoryName,
      profileId.toString(),
      type,
      md5Cache.putIfAbsent(key, key.toMd5),
    );
  }

  void confineProviders(String section, String type) {
    final providers = rawConfig[section];
    if (providers is! Map) {
      return;
    }
    for (final name in providers.keys) {
      final provider = providers[name];
      if (provider is! Map || provider['type'] == 'inline') {
        continue;
      }
      // Two providers may share a URL and differ only by header.
      final url = provider['url'];
      final hasUrl = url is String && url.isNotEmpty;
      final path = getProvidersFilePathInner(
        type,
        hasUrl ? '$name@$url' : '$section/$name',
      );
      if (hasUrl) {
        _migrateLegacyProviderFile(
          legacyPath: getProvidersFilePathInner(type, url),
          newPath: path,
        );
      }
      provider['path'] = path;
    }
  }

  rawConfig['external-controller'] =
      data.safeMode || realPatchConfig.secret.isEmpty
      ? ''
      : realPatchConfig.externalController.value;
  rawConfig['secret'] = realPatchConfig.secret;
  // mihomo serves the unix and pipe controllers without a secret, and the unix
  // one unlinks whatever sits at its path before opening it to everyone.
  rawConfig['external-controller-tls'] = '';
  rawConfig['external-controller-unix'] = '';
  rawConfig['external-controller-pipe'] = '';
  final iptables = rawConfig['iptables'];
  if (iptables is Map) {
    final inboundInterface = iptables['inbound-interface'];
    if (inboundInterface is String && inboundInterface.contains(' ')) {
      rawConfig['iptables'] = {'enable': false};
    }
  }
  rawConfig['external-ui'] = '';
  if (Platform.isAndroid) {
    rawConfig.remove('interface-name');
  } else {
    switch (realPatchConfig.interfaceNameMode) {
      case InterfaceNameMode.clear:
      case InterfaceNameMode.follow:
        rawConfig.remove('interface-name');
      case InterfaceNameMode.custom:
        rawConfig['interface-name'] = realPatchConfig.interfaceName;
    }
  }
  rawConfig['external-ui-url'] = '';
  rawConfig['tcp-concurrent'] = realPatchConfig.tcpConcurrent;
  rawConfig['unified-delay'] = realPatchConfig.unifiedDelay;
  final coreIpv6 = realPatchConfig.ipv6;
  if (coreIpv6 != null) {
    rawConfig['ipv6'] = coreIpv6;
  }
  rawConfig['log-level'] = realPatchConfig.logLevel.name;
  rawConfig['port'] = 0;
  rawConfig['socks-port'] = 0;
  rawConfig['keep-alive-interval'] = realPatchConfig.keepAliveInterval;
  rawConfig['keep-alive-idle'] = realPatchConfig.keepAliveIdle;
  rawConfig['disable-keep-alive'] = realPatchConfig.disableKeepAlive;
  rawConfig['routing-mark'] = realPatchConfig.routingMark;
  rawConfig['mixed-port'] = realPatchConfig.mixedPort;
  rawConfig['port'] = realPatchConfig.port;
  rawConfig['socks-port'] = realPatchConfig.socksPort;
  rawConfig['redir-port'] = realPatchConfig.redirPort;
  rawConfig['tproxy-port'] = realPatchConfig.tproxyPort;
  rawConfig['find-process-mode'] = realPatchConfig.findProcessMode.name;
  rawConfig['allow-lan'] = realPatchConfig.allowLan;
  // The app owns local inbound authentication; a profile-provided
  // skip-auth-prefixes could silently exempt loopback and defeat it.
  rawConfig['authentication'] = data.authentication;
  rawConfig['skip-auth-prefixes'] = [];
  rawConfig['mode'] = realPatchConfig.mode.name;
  // The application owns every TUN field. Profile and subscription TUN
  // sections, including profile overrides, must not reintroduce routing or
  // DNS settings after the application policy has been normalized.
  rawConfig['tun'] = realPatchConfig.tun.effective.toJson();
  rawConfig['geodata-loader'] = realPatchConfig.geodataLoader.name;
  rawConfig['geo-auto-update'] = realPatchConfig.geoAutoUpdate;
  rawConfig['geo-update-interval'] = realPatchConfig.geoUpdateInterval;
  final snifferOverride = overrides.sniffer.overrideJson(
    overrides.snifferOverrideKeys,
  );
  if (snifferOverride.isNotEmpty) {
    rawConfig['sniffer'] = mergeSnifferOverride(
      rawConfig['sniffer'] is Map
          ? Map<String, dynamic>.from(rawConfig['sniffer'] as Map)
          : <String, dynamic>{},
      snifferOverride,
    );
  }
  if (rawConfig['sniffer']?['sniff'] != null) {
    for (final value in (rawConfig['sniffer']?['sniff'] as Map).values) {
      if (value['ports'] != null && value['ports'] is List) {
        value['ports'] =
            value['ports']?.map((item) => item.toString()).toList() ?? [];
      }
    }
  }
  if (rawConfig['profile'] == null) {
    rawConfig['profile'] = {};
  }
  void injectUnconfinedProviders(
    String section,
    Map<String, dynamic> injected,
  ) {
    if (injected.isEmpty) {
      return;
    }
    final providers = rawConfig[section];
    rawConfig[section] = {
      ...injected,
      if (providers is Map) ...providers.cast<String, dynamic>(),
    };
  }

  confineProviders('proxy-providers', proxiesProviderDirectoryName);
  confineProviders('rule-providers', rulesProviderDirectoryName);
  injectUnconfinedProviders('proxy-providers', data.injectedProxyProviders);
  injectUnconfinedProviders('rule-providers', data.injectedRuleProviders);
  rawConfig['profile']['store-selected'] = false;
  rawConfig['geox-url'] = realPatchConfig.geoXUrl.raw;
  rawConfig['global-ua'] = realPatchConfig.globalUa ?? defaultUA;
  if (rawConfig['hosts'] == null) {
    rawConfig['hosts'] = {};
  }
  for (final host in realPatchConfig.hosts.entries) {
    rawConfig['hosts'][host.key] = host.value.splitByMultipleSeparators;
  }
  var rawDns = rawConfig['dns'] is Map
      ? Map<String, dynamic>.from(rawConfig['dns'] as Map)
      : <String, dynamic>{};
  final isEnableDns = rawDns['enable'] == true;
  const systemDns = 'system://';
  if (!isEnableDns) {
    rawDns = mergeDnsOverride(
      rawDns,
      baselineDns.overrideJson(baselineDnsOverrideKeys),
    );
  }
  final dnsIpv6 = realPatchConfig.dnsIpv6;
  if (!overrides.dnsOverrideKeys.contains(DnsOverrideKey.ipv6) &&
      dnsIpv6 != null) {
    rawDns['ipv6'] = dnsIpv6;
  }
  rawDns = mergeDnsOverride(
    rawDns,
    overrides.dns.overrideJson(
      overrides.dnsOverrideKeys,
      keepEmpty: data.keepEmptyDnsOverrides,
    ),
  );
  rawConfig['dns'] = rawDns;
  final ntpOverride = overrides.ntp.overrideJson(overrides.ntpOverrideKeys);
  if (ntpOverride.isNotEmpty) {
    final rawNtp = rawConfig['ntp'] is Map
        ? Map<String, dynamic>.from(rawConfig['ntp'] as Map)
        : <String, dynamic>{};
    rawConfig['ntp'] = {...rawNtp, ...ntpOverride};
  }
  if (appendSystemDns) {
    final List<String> nameserver = List<String>.from(
      rawConfig['dns']['nameserver'] ?? [],
    );
    if (!nameserver.contains(systemDns)) {
      rawConfig['dns']['nameserver'] = [...nameserver, systemDns];
    }
  }
  if (data.safeMode) {
    rawConfig['listeners'] = [];
    rawConfig['tunnels'] = [];
    rawConfig['ss-config'] = '';
    rawConfig['vmess-config'] = '';
    rawConfig['tuic-server'] = {'enable': false};
    rawConfig['iptables'] = {'enable': false};
    rawConfig['dns']['listen'] = '';
    final rawNtp = rawConfig['ntp'];
    if (rawNtp is Map) {
      rawConfig['ntp'] = {
        ...Map<String, dynamic>.from(rawNtp),
        NtpOverrideKey.writeToSystem.path: false,
      };
    }
  }
  List<String> rules = [];
  if (data.rules.isEmpty) {
    if (rawConfig['rules'] != null) {
      rules = List<String>.from(rawConfig['rules']);
    }
    if (addedRules.isNotEmpty) {
      final hasMatchPlaceholder = addedRules.any(
        (item) => item.ruleTarget?.toUpperCase() == 'MATCH',
      );
      String? replacementTarget = data.matchTarget?.trim();
      if (replacementTarget?.isEmpty == true) {
        replacementTarget = null;
      }

      if (hasMatchPlaceholder && replacementTarget == null) {
        for (int i = rules.length - 1; i >= 0; i--) {
          final parsed = Rule.parse(rules[i]);
          if (parsed.ruleAction == RuleAction.MATCH) {
            final target = parsed.ruleTarget;
            if (target != null && target.isNotEmpty) {
              replacementTarget = target;
              break;
            }
          }
        }
      }
      final List<String> finalAddedRules;

      if (replacementTarget?.isNotEmpty == true) {
        finalAddedRules = [];
        for (int i = 0; i < addedRules.length; i++) {
          final parsed = addedRules[i];
          if (parsed.ruleTarget?.toUpperCase() == 'MATCH') {
            finalAddedRules.add(
              parsed.copyWith(ruleTarget: replacementTarget).rawValue,
            );
          } else {
            finalAddedRules.add(addedRules[i].rawValue);
          }
        }
      } else {
        finalAddedRules = addedRules.map((e) => e.rawValue).toList();
      }
      rules = [...finalAddedRules, ...rules];
    }
  } else {
    rules = data.rules.map((item) => item.rawValue).toList();
  }
  if (data.proxyGroups.isNotEmpty) {
    rawConfig['proxy-groups'] = data.proxyGroups
        .map((item) => item.definition)
        .toList();
  }
  rawConfig['rules'] = rules;
  final normalizedRaw = normalizeConfigNames(
    Map<String, dynamic>.from(rawConfig),
  );
  // Run all current and future node parameter overrides and scripts before
  // chain expansion so derived proxies inherit every modified node field.
  final chainResult = data.proxyChains.isEmpty
      ? (
          config: normalizedRaw,
          generatedGroupNames: const <String>{},
          conflicts: const <ProxyChainConflict>[],
        )
      : applyProxyChainsWithMetadata(normalizedRaw, data.proxyChains);
  final nextConfig = chainResult.config;
  _applyTestUrlOverride(
    nextConfig,
    data.testUrlOverride,
    skipGroups: chainResult.generatedGroupNames,
  );
  final effectiveRules = nextConfig['rules'] is List
      ? [for (final item in nextConfig['rules'] as List) item.toString()]
      : <String>[];
  final existingSubRules = extractSubRules(nextConfig);
  final proxyGroupDefs = extractProxyGroupDefs(nextConfig);
  final proxyNames = extractProxyNames(nextConfig);
  final accessBuild = buildAppAccessControlRules(
    config: data.appAccessControlConfig,
    platformKey: data.accessControlPlatformKey,
    effectiveRules: effectiveRules,
    existingSubRules: existingSubRules,
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
    manualGroup: data.proxyFallbackGroup,
    overrideMatchTarget: data.matchTarget,
  );
  if (accessBuild.subRules.isNotEmpty) {
    nextConfig['sub-rules'] = {...existingSubRules, ...accessBuild.subRules};
  }
  if (accessBuild.prependRules.isNotEmpty) {
    nextConfig['rules'] = [...accessBuild.prependRules, ...effectiveRules];
  }
  final directResult = applyDirectIpVersion(
    nextConfig,
    realPatchConfig.directIpVersion,
  );
  final directOutbound = directResult.outboundName == null
      ? null
      : ActiveDirectOutboundSnapshot(
          profileId: profileId,
          outboundName: directResult.outboundName!,
          rewrittenGroups: directResult.rewrittenGroups,
        );
  final yamlResult = writeYamlWithMd5(directResult.config, sanitize: true);
  return (
    yaml: yamlResult.yaml,
    md5: yamlResult.md5,
    accessResolution: accessBuild.resolution,
    hasProxyAccessEntries: accessBuild.hasProxyEntries,
    accessCandidates: accessBuild.candidates,
    accessAutoGroup: accessBuild.autoFallbackGroup,
    chainConflicts: chainResult.conflicts,
    directOutbound: directOutbound,
  );
}

const _autoTestGroupTypes = {'url-test', 'fallback', 'load-balance'};

void _applyTestUrlOverride(
  Map<String, dynamic> config,
  String testUrl, {
  Set<String> skipGroups = const {},
}) {
  if (testUrl.isEmpty) {
    return;
  }
  final rawGroups = config['proxy-groups'];
  if (rawGroups is List) {
    config['proxy-groups'] = [
      for (final item in rawGroups)
        if (item is Map)
          _overrideGroupTestUrl(
            Map<String, dynamic>.from(item),
            testUrl,
            skipGroups: skipGroups,
          )
        else
          item,
    ];
  }
  final rawProviders = config['proxy-providers'];
  if (rawProviders is Map) {
    config['proxy-providers'] = {
      for (final entry in rawProviders.entries)
        entry.key: _overrideProviderEntry(entry.value, testUrl),
    };
  }
}

Map<String, dynamic> _overrideGroupTestUrl(
  Map<String, dynamic> group,
  String testUrl, {
  Set<String> skipGroups = const {},
}) {
  if (skipGroups.contains(group['name'])) {
    return group;
  }
  if (group.containsKey('url') || _autoTestGroupTypes.contains(group['type'])) {
    group['url'] = testUrl;
    group.remove('expected-status');
  }
  return group;
}

dynamic _overrideProviderEntry(dynamic entry, String testUrl) {
  if (entry is! Map) {
    return entry;
  }
  final healthCheck = entry['health-check'];
  if (healthCheck is! Map) {
    return entry;
  }
  if (healthCheck['enable'] != true && !healthCheck.containsKey('url')) {
    return entry;
  }
  final provider = Map<String, dynamic>.from(entry);
  final nextHealthCheck = Map<String, dynamic>.from(healthCheck)
    ..['url'] = testUrl
    ..remove('expected-status');
  provider['health-check'] = nextHealthCheck;
  return provider;
}


