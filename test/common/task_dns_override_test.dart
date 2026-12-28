import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _profileDns = <String, dynamic>{
  'enable': true,
  'listen': '0.0.0.0:53',
  'nameserver': ['9.9.9.9'],
  'fallback-filter': {
    'geoip': false,
    'domain': ['keep.me'],
  },
};

const _dns = Dns(
  listen: ':1053',
  ipv6: true,
  nameserver: ['1.1.1.1'],
  fallbackFilter: FallbackFilter(geoip: true),
);

const _keys = {
  DnsOverrideKey.nameserver,
  DnsOverrideKey.fallbackFilterGeoip,
  DnsOverrideKey.ipv6,
};

Future<YamlMap> _configOf({
  required Map<String, dynamic> rawConfig,
  PatchClashConfig patchConfig = const PatchClashConfig(),
  Dns dns = _dns,
  Set<DnsOverrideKey> keys = _keys,
  bool keepEmpty = false,
}) async {
  final result = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 1,
      rawConfig: rawConfig,
      realPatchConfig: patchConfig,
      overrides: ProfileOverrides(dns: dns, dnsOverrideKeys: keys),
      keepEmptyDnsOverrides: keepEmpty,
      appendSystemDns: false,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'FlClash-Test',
    ),
  );
  return loadYaml(result.yaml) as YamlMap;
}

Future<YamlMap> _dnsOf({
  required Map<String, dynamic> rawConfig,
  PatchClashConfig patchConfig = const PatchClashConfig(),
  Dns dns = _dns,
  Set<DnsOverrideKey> keys = _keys,
  bool keepEmpty = false,
}) async {
  final config = await _configOf(
    rawConfig: rawConfig,
    patchConfig: patchConfig,
    dns: dns,
    keys: keys,
    keepEmpty: keepEmpty,
  );
  return config['dns'] as YamlMap;
}

void main() {
  test('overrides only the selected DNS keys of an enabled profile', () async {
    final dns = await _dnsOf(rawConfig: {'dns': _profileDns});

    expect(dns['nameserver'], ['1.1.1.1']);
    expect(dns['ipv6'], true);
    expect(dns['listen'], '0.0.0.0:53');
    expect(dns['fallback-filter'], {
      'geoip': true,
      'domain': ['keep.me'],
    });
  });

  test('leaves an enabled profile alone without picked keys', () async {
    final dns = await _dnsOf(rawConfig: {'dns': _profileDns}, keys: {});

    expect(dns['nameserver'], ['9.9.9.9']);
    expect(dns.containsKey('ipv6'), isFalse);
    expect(dns['fallback-filter'], {
      'geoip': false,
      'domain': ['keep.me'],
    });
  });

  test(
    'fills the minimal defaults plus overrides for a profile without DNS',
    () async {
      final dns = await _dnsOf(rawConfig: {});

      expect(dns, {
        'enable': true,
        'enhanced-mode': 'fake-ip',
        'nameserver': ['1.1.1.1'],
        'ipv6': true,
        'fallback-filter': {'geoip': true},
      });
    },
  );

  test('a key picked without a value writes nothing', () async {
    final dns = await _dnsOf(
      rawConfig: {'dns': _profileDns},
      dns: const Dns(nameserver: [], listen: ''),
      keys: {DnsOverrideKey.nameserver, DnsOverrideKey.listen},
    );

    expect(dns['nameserver'], ['9.9.9.9']);
    expect(dns['listen'], '0.0.0.0:53');
  });

  test('an app entry emptied over a subscription replaces its value, save '
      'nameserver', () async {
    final dns = await _dnsOf(
      rawConfig: {'dns': _profileDns},
      dns: const Dns(
        nameserver: [],
        listen: '',
        fallbackFilter: FallbackFilter(domain: []),
      ),
      keys: {
        DnsOverrideKey.nameserver,
        DnsOverrideKey.listen,
        DnsOverrideKey.fallbackFilterDomain,
      },
      keepEmpty: true,
    );

    expect(dns['nameserver'], ['9.9.9.9']);
    expect(dns['listen'], '');
    expect(dns['fallback-filter'], {'geoip': false, 'domain': []});
  });

  test('core ipv6 tri-state leaves config untouched when unset', () async {
    final absent = await _configOf(
      rawConfig: {},
      patchConfig: const PatchClashConfig(ipv6: null),
      keys: {},
    );
    expect(absent.containsKey('ipv6'), isFalse);

    final kept = await _configOf(
      rawConfig: {'ipv6': false},
      patchConfig: const PatchClashConfig(ipv6: null),
      keys: {},
    );
    expect(kept['ipv6'], isFalse);

    final forcedOn = await _configOf(
      rawConfig: {'ipv6': false},
      patchConfig: const PatchClashConfig(ipv6: true),
      keys: {},
    );
    expect(forcedOn['ipv6'], isTrue);

    final forcedOff = await _configOf(
      rawConfig: {'ipv6': true},
      patchConfig: const PatchClashConfig(ipv6: false),
      keys: {},
    );
    expect(forcedOff['ipv6'], isFalse);
  });

  test(
    'dns-ipv6 injects when DNS override omits ipv6 and yields when present',
    () async {
      final kept = await _dnsOf(
        rawConfig: {
          'dns': {..._profileDns, 'ipv6': true},
        },
        patchConfig: const PatchClashConfig(dnsIpv6: null),
        keys: {DnsOverrideKey.nameserver},
      );
      expect(kept['ipv6'], isTrue);
      expect(kept['nameserver'], ['1.1.1.1']);

      final forcedOff = await _dnsOf(
        rawConfig: {
          'dns': {..._profileDns, 'ipv6': true},
        },
        patchConfig: const PatchClashConfig(dnsIpv6: false),
        keys: {DnsOverrideKey.nameserver},
      );
      expect(forcedOff['ipv6'], isFalse);
      expect(forcedOff['nameserver'], ['1.1.1.1']);

      final forcedOnNoDns = await _dnsOf(
        rawConfig: {},
        patchConfig: const PatchClashConfig(dnsIpv6: true),
        keys: {},
      );
      expect(forcedOnNoDns['enable'], isTrue);
      expect(forcedOnNoDns['ipv6'], isTrue);

      final overriddenFalse = await _dnsOf(
        rawConfig: {
          'dns': {..._profileDns, 'ipv6': true},
        },
        patchConfig: const PatchClashConfig(dnsIpv6: true),
        dns: const Dns(ipv6: false),
        keys: {DnsOverrideKey.ipv6},
        keepEmpty: true,
      );
      expect(overriddenFalse['ipv6'], isFalse);

      final overriddenTrue = await _dnsOf(
        rawConfig: {
          'dns': {..._profileDns, 'ipv6': false},
        },
        patchConfig: const PatchClashConfig(dnsIpv6: false),
        dns: const Dns(ipv6: true),
        keys: {DnsOverrideKey.ipv6},
      );
      expect(overriddenTrue['ipv6'], isTrue);
    },
  );
}
