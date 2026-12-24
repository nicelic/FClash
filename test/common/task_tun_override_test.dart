import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _overrides = ProfileOverrides(
  tun: ProfileTun(disableIcmpForwarding: true, excludeInterface: ['docker0']),
  tunOverrideKeys: {
    TunOverrideKey.disableIcmpForwarding,
    TunOverrideKey.excludeInterface,
  },
);

Future<YamlMap> _tunOf({
  required Map<String, dynamic> rawConfig,
  ProfileOverrides overrides = _overrides,
}) async {
  final result = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 1,
      rawConfig: rawConfig,
      realPatchConfig: const PatchClashConfig(tun: Tun(mtu: 1400)),
      overrides: overrides,
      appendSystemDns: false,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'FlClash-Test',
    ),
  );
  final config = loadYaml(result.yaml) as YamlMap;
  return config['tun'] as YamlMap;
}

void main() {
  test(
    'ignores profile TUN overrides and writes application settings',
    () async {
      final tun = await _tunOf(rawConfig: {});

      expect(tun['dns-mode'], 'hijack');
      expect(tun['dns-hijack'], ['0.0.0.0:53', '[::]:53']);
      expect(tun['auto-route'], true);
      expect(tun['strict-route'], true);
      expect(tun['disable-icmp-forwarding'], isFalse);
      expect(tun['exclude-interface'], isNull);
      expect(tun['mtu'], 1400);
    },
  );

  test('replaces the complete profile TUN section', () async {
    final tun = await _tunOf(
      rawConfig: {
        'tun': {
          'exclude-interface': ['eth1'],
          'include-uid': [1000],
          'dns-hijack': ['8.8.8.8:53'],
          'auto-route': false,
        },
      },
    );

    expect(tun['exclude-interface'], isNull);
    expect(tun['include-uid'], isNull);
    expect(tun['dns-hijack'], ['0.0.0.0:53', '[::]:53']);
    expect(tun['auto-route'], true);
  });

  test(
    'does not inherit a profile TUN section without override keys',
    () async {
      final tun = await _tunOf(
        rawConfig: {
          'tun': {
            'exclude-interface': ['eth1'],
          },
        },
        overrides: const ProfileOverrides(
          tun: ProfileTun(disableIcmpForwarding: true),
        ),
      );

      expect(tun['exclude-interface'], isNull);
      expect(tun['disable-icmp-forwarding'], isFalse);
    },
  );
}
