part of '../state.dart';

/// An empty [url] is a local provider, saved with [content].
typedef ImportedProvider = ({
  String label,
  String url,
  String ageSecretKey,
  String content,
});

typedef ProviderSource = ({String url, String ageSecretKey});

typedef CustomImportApp = ({
  Set<String> profileLabels,
  Map<ProviderSource, String> profileSources,
  Set<String> ruleProviderLabels,
  Map<ProviderSource, String> ruleProviderSources,
  List<Map<String, dynamic>> proxies,
  Set<String> groupNames,
});

enum CustomImportIssue { unreadable, ruleType, entry }

final class CustomImportException implements Exception {
  final CustomImportIssue issue;
  final String item;
  final String detail;

  const CustomImportException(this.issue, {this.item = '', this.detail = ''});

  @override
  String toString() => 'CustomImportException(${issue.name}, $item, $detail)';
}

/// What a config brings to a custom profile, its names moved off the app's:
/// a provider whose source the app has is used under the app's label, a proxy
/// the app holds unchanged under the app's name, one keeping an app proxy's
/// name, server and credentials as that proxy, and any other name the app
/// already uses takes a free one, with every reference to it following.
/// A name the config repeats keeps its references on its first holder.
///
/// Groups and rules carry id 0, since snowflake ids made on another isolate
/// can repeat the UI isolate's.
class CustomProfileImport {
  final List<ImportedProvider> proxyProviders;
  final List<ImportedProvider> ruleProviders;
  final List<Map<String, dynamic>> proxies;
  final Map<String, String> dialers;
  final List<ProxyGroup> proxyGroups;
  final List<Rule> rules;
  final ProfileOverrides overrides;

  const CustomProfileImport({
    required this.proxyProviders,
    required this.ruleProviders,
    required this.proxies,
    required this.dialers,
    required this.proxyGroups,
    required this.rules,
    required this.overrides,
  });
}

CustomProfileImport readCustomProfileImport(
  ({Uint8List bytes, CustomImportApp app}) input,
) {
  final app = input.app;
  final appState = <String, Object?>{
    'profileLabels': app.profileLabels.toList(),
    'profileSources': [
      for (final entry in app.profileSources.entries)
        [
          {'url': entry.key.url, 'ageSecretKey': entry.key.ageSecretKey},
          entry.value,
        ],
    ],
    'ruleProviderLabels': app.ruleProviderLabels.toList(),
    'ruleProviderSources': [
      for (final entry in app.ruleProviderSources.entries)
        [
          {'url': entry.key.url, 'ageSecretKey': entry.key.ageSecretKey},
          entry.value,
        ],
    ],
    'proxies': toYamlJsonValue(app.proxies),
    'groupNames': app.groupNames.toList(),
  };
  final String raw;
  try {
    raw = readCustomProfileImportJsonSync(
      yamlBytes: input.bytes,
      appStateJson: json.encode(appState),
    );
  } catch (error) {
    throw _decodeImportError(error);
  }
  final decoded = json.decode(raw) as Map<String, Object?>;
  return CustomProfileImport(
    proxyProviders: _decodeProviders(decoded['proxyProviders']),
    ruleProviders: _decodeProviders(decoded['ruleProviders']),
    proxies: [
      for (final item in decoded['proxies'] as List<Object?>? ?? const [])
        if (item is Map) Map<String, dynamic>.from(item),
    ],
    dialers: {
      for (final entry
          in (decoded['dialers'] as Map<Object?, Object?>? ?? const {}).entries)
        entry.key.toString(): entry.value.toString(),
    },
    proxyGroups: [
      for (final item in decoded['proxyGroups'] as List<Object?>? ?? const [])
        if (item is Map) _decodeGroup(Map<String, Object?>.from(item)),
    ],
    rules: [
      for (final item in decoded['rules'] as List<Object?>? ?? const [])
        Rule.parse(item.toString(), id: 0),
    ],
    overrides: _decodeOverrides(decoded),
  );
}

CustomImportException _decodeImportError(Object error) {
  final text = error.toString();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start >= 0 && end > start) {
    try {
      final map = json.decode(text.substring(start, end + 1));
      if (map is Map<String, Object?>) {
        final issueName = map['issue']?.toString();
        final issue = switch (issueName) {
          'ruleType' => CustomImportIssue.ruleType,
          'entry' => CustomImportIssue.entry,
          _ => CustomImportIssue.unreadable,
        };
        return CustomImportException(
          issue,
          item: map['item']?.toString() ?? '',
          detail: map['detail']?.toString() ?? '',
        );
      }
    } catch (_) {}
  }
  return CustomImportException(
    CustomImportIssue.unreadable,
    detail: compactError(error),
  );
}

List<ImportedProvider> _decodeProviders(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map)
        (
          label: item['label']?.toString() ?? '',
          url: item['url']?.toString() ?? '',
          ageSecretKey: item['ageSecretKey']?.toString() ?? '',
          content: item['content']?.toString() ?? '',
        ),
];

T _decodeEntry<T>(String item, T Function() decode) {
  try {
    return decode();
  } catch (error) {
    throw CustomImportException(
      CustomImportIssue.entry,
      item: item,
      detail: compactError(error),
    );
  }
}

ProxyGroup _decodeGroup(Map<String, Object?> jsonMap) {
  final imported = _decodeEntry(
    jsonMap['name']?.toString() ?? '',
    () => ProxyGroup.fromJson(jsonMap),
  );
  return imported.copyWith(usePosition: imported.effectiveUsePosition);
}

ProfileOverrides _decodeOverrides(Map<String, Object?> decoded) {
  final rawOptions =
      decoded['proxyProviderOptions'] as Map<Object?, Object?>? ?? const {};
  final proxyProviders = <String, ProxyProviderOptions>{
    for (final entry in rawOptions.entries)
      if (entry.value is Map)
        entry.key.toString(): _decodeEntry(
          entry.key.toString(),
          () => ProxyProviderOptions.fromJson(
            Map<String, Object?>.from(entry.value! as Map),
          ),
        ),
  };
  var overrides = ProfileOverrides(proxyProviders: proxyProviders);
  final dnsMap = decoded['dnsOverride'] as Map<Object?, Object?>?;
  if (dnsMap != null && dnsMap.isNotEmpty) {
    final result = _decodeEntry(
      'DNS',
      () => overrides.dns.applyOverrideYaml(yaml.encode(dnsMap)),
    );
    overrides = overrides.copyWith(
      dns: result.dns,
      dnsOverrideKeys: result.keys,
    );
  }
  final ntpMap = decoded['ntpOverride'] as Map<Object?, Object?>?;
  if (ntpMap != null && ntpMap.isNotEmpty) {
    final result = _decodeEntry(
      'NTP',
      () => overrides.ntp.applyOverrideYaml(yaml.encode(ntpMap)),
    );
    overrides = overrides.copyWith(
      ntp: result.ntp,
      ntpOverrideKeys: result.keys,
    );
  }
  final snifferMap = decoded['snifferOverride'] as Map<Object?, Object?>?;
  if (snifferMap != null && snifferMap.isNotEmpty) {
    final result = _decodeEntry(
      'Sniffer',
      () => overrides.sniffer.applyOverrideYaml(yaml.encode(snifferMap)),
    );
    overrides = overrides.copyWith(
      sniffer: result.sniffer,
      snifferOverrideKeys: result.keys,
    );
  }
  final tunMap = decoded['tunOverride'] as Map<Object?, Object?>?;
  if (tunMap != null && tunMap.isNotEmpty) {
    final known = Map<String, Object?>.from(tunMap);
    overrides = overrides.copyWith(
      tun: _decodeEntry('TUN', () => ProfileTun.fromJson(known)),
      tunOverrideKeys: {
        for (final key in TunOverrideKey.values)
          if (known.containsKey(key.path)) key,
      },
    );
  }
  final renamedNames = <String, String>{
    for (final entry
        in (decoded['renamedNames'] as Map<Object?, Object?>? ?? const {})
            .entries)
      entry.key.toString(): entry.value.toString(),
  };
  final renamedRuleSets = <String, String>{
    for (final entry
        in (decoded['renamedRuleSets'] as Map<Object?, Object?>? ?? const {})
            .entries)
      entry.key.toString(): entry.value.toString(),
  };
  return overrides
      .renamedProxies(renamedNames)
      .renamedRuleSets(renamedRuleSets);
}
