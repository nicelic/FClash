import 'package:fl_clash/common/direct_ip_version.dart';
import 'package:fl_clash/common/rule_fields.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('parseRawRuleFields', () {
    test('parses standard, match, sub-rule, and comma payload rules', () {
      final standard = parseRawRuleFields('GEOIP,CN,DIRECT,no-resolve');
      expect(standard, isA<RawRuleFields>());
      expect(standard!.target, 'DIRECT');
      expect(
        standard.rebuildWithTarget('DIRECT-V4'),
        'GEOIP,CN,DIRECT-V4,no-resolve',
      );

      final match = parseRawRuleFields('MATCH,DIRECT');
      expect(match, isNotNull);
      expect(match!.isMatch, isTrue);
      expect(match.rebuildWithTarget('DIRECT-V4'), 'MATCH,DIRECT-V4');

      final subRule = parseRawRuleFields('SUB-RULE,(NETWORK,TCP),direct_sub');
      expect(subRule, isNotNull);
      expect(subRule!.isSubRule, isTrue);
      expect(subRule.target, 'direct_sub');

      final logic = parseRawRuleFields(
        'AND,((DOMAIN,DIRECT.example.com),(NETWORK,TCP)),DIRECT',
      );
      expect(logic, isNotNull);
      expect(logic!.target, 'DIRECT');
      expect(
        logic.rebuildWithTarget('DIRECT-V4'),
        'AND,((DOMAIN,DIRECT.example.com),(NETWORK,TCP)),DIRECT-V4',
      );

      final regex = parseRawRuleFields(r'DOMAIN-REGEX,^foo,DIRECT$,DIRECT');
      expect(regex, isNotNull);
      expect(
        regex!.rebuildWithTarget('DIRECT-V4'),
        r'DOMAIN-REGEX,^foo,DIRECT$,DIRECT-V4',
      );
    });
  });

  group('applyDirectIpVersion', () {
    test('returns raw config untouched when null or dual', () {
      final raw = <String, dynamic>{
        'proxies': [
          {'name': 'NodeA', 'type': 'ss'},
        ],
        'rules': ['DOMAIN,example.com,DIRECT'],
      };
      final unsetResult = applyDirectIpVersion(raw, null);
      expect(unsetResult.outboundName, isNull);
      expect(unsetResult.rewrittenGroups, isEmpty);
      expect(identical(unsetResult.config, raw), isTrue);

      final dualResult = applyDirectIpVersion(raw, IpVersion.dual);
      expect(dualResult.outboundName, isNull);
      expect(dualResult.rewrittenGroups, isEmpty);
      expect(identical(dualResult.config, raw), isTrue);
    });

    test('rewrites rules, sub-rules, and appends MATCH when missing', () {
      final raw = <String, dynamic>{
        'proxies': [
          {'name': 'NodeA', 'type': 'ss'},
        ],
        'rules': [
          'DOMAIN,DIRECT.example.com,NodeA',
          'DOMAIN-SUFFIX,cn,DIRECT',
          'GEOIP,CN,DIRECT,no-resolve',
          'IP-CIDR,10.0.0.0/8,DIRECT,src,no-resolve',
          'RULE-SET,direct-list,DIRECT',
          'AND,((DOMAIN,a.com),(NETWORK,TCP)),DIRECT',
          'SUB-RULE,(NETWORK,UDP),sub-direct',
          'DOMAIN,other.com,direct',
        ],
        'sub-rules': {
          'sub-direct': ['DOMAIN,inside.cn,DIRECT', 'DOMAIN,proxy.com,NodeA'],
        },
      };

      final result = applyDirectIpVersion(raw, IpVersion.ipv4Prefer);
      expect(result.outboundName, 'DIRECT-V4-PREFER');
      expect(result.config['rules'], [
        'DOMAIN,DIRECT.example.com,NodeA',
        'DOMAIN-SUFFIX,cn,DIRECT-V4-PREFER',
        'GEOIP,CN,DIRECT-V4-PREFER,no-resolve',
        'IP-CIDR,10.0.0.0/8,DIRECT-V4-PREFER,src,no-resolve',
        'RULE-SET,direct-list,DIRECT-V4-PREFER',
        'AND,((DOMAIN,a.com),(NETWORK,TCP)),DIRECT-V4-PREFER',
        'SUB-RULE,(NETWORK,UDP),sub-direct',
        'DOMAIN,other.com,direct',
        'MATCH,DIRECT-V4-PREFER',
      ]);
      expect((result.config['sub-rules'] as Map)['sub-direct'], [
        'DOMAIN,inside.cn,DIRECT-V4-PREFER',
        'DOMAIN,proxy.com,NodeA',
      ]);
      expect((result.config['proxies'] as List).last, {
        'name': 'DIRECT-V4-PREFER',
        'type': 'direct',
        'ip-version': 'ipv4-prefer',
      });
    });

    test(
      'handles name collisions across proxies, groups, sub-rules, providers',
      () {
        final raw = <String, dynamic>{
          'proxies': [
            {'name': 'DIRECT-V4', 'type': 'ss'},
          ],
          'proxy-groups': [
            {
              'name': 'DIRECT-V4_2',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
          ],
          'sub-rules': {'DIRECT-V4_3': <String>[]},
          'proxy-providers': {'DIRECT-V4_4': <String, dynamic>{}},
          'rules': ['MATCH,DIRECT'],
        };

        final result = applyDirectIpVersion(raw, IpVersion.ipv4);
        expect(result.outboundName, 'DIRECT-V4_5');
        expect(result.config['rules'], ['MATCH,DIRECT-V4_5']);
        expect(result.rewrittenGroups, {'DIRECT-V4_2'});
      },
    );

    test(
      'excludes injected outbound from include-all groups and expands hybrid groups',
      () {
        final raw = <String, dynamic>{
          'proxies': [
            {'name': 'HK-01', 'type': 'ss'},
            {'name': 'US-01', 'type': 'ss'},
            {'name': 'PassNode', 'type': 'pass'},
          ],
          'proxy-groups': [
            {
              'name': 'Auto',
              'type': 'url-test',
              'include-all': true,
              'exclude-filter': 'expired',
            },
            {
              'name': 'Hybrid',
              'type': 'select',
              'proxies': ['DIRECT'],
              'include-all': true,
              'filter': '(?i)(?s)hk',
            },
            {
              'name': 'Domestic',
              'type': 'select',
              'proxies': ['DIRECT', 'HK-01', 'DIRECT'],
              'empty-fallback': 'DIRECT',
            },
            {'name': 'GLOBAL', 'type': 'select', 'include-all': true},
          ],
          'rules': ['MATCH,Domestic'],
        };

        final result = applyDirectIpVersion(raw, IpVersion.ipv6Prefer);
        final name = result.outboundName!;
        final groups = (result.config['proxy-groups'] as List)
            .cast<Map<String, dynamic>>();

        expect(groups[0]['exclude-filter'], 'expired`^$name\$');
        expect(groups[1]['include-all'], isFalse);
        expect(groups[1]['include-all-providers'], isTrue);
        expect(groups[1]['proxies'], [name, 'HK-01']);
        expect(groups[1]['exclude-filter'], isNull);

        expect(groups[2]['proxies'], [name, 'HK-01']);
        expect(groups[2]['empty-fallback'], name);

        expect(groups[3]['exclude-filter'], isNull);
        expect(result.rewrittenGroups, {'Hybrid', 'Domestic'});
      },
    );

    test(
      'keeps hybrid group safe when filter regex cannot compile in Dart',
      () {
        final raw = <String, dynamic>{
          'proxies': [
            {'name': 'HK-01', 'type': 'ss'},
          ],
          'proxy-groups': [
            {
              'name': 'ComplexHybrid',
              'type': 'select',
              'proxies': ['DIRECT'],
              'include-all-proxies': true,
              'filter': '(?<unclosed',
            },
          ],
          'rules': ['MATCH,DIRECT'],
        };

        final result = applyDirectIpVersion(raw, IpVersion.ipv4);
        final group = (result.config['proxy-groups'] as List).single as Map;
        expect(group['proxies'], ['DIRECT']);
        expect(group['include-all-proxies'], isTrue);
        expect(result.rewrittenGroups, isEmpty);
      },
    );

    test('does not mutate input config or duplicate MATCH', () {
      final raw = <String, dynamic>{
        'proxies': [
          {'name': 'NodeA', 'type': 'ss'},
        ],
        'rules': ['MATCH,DIRECT'],
      };
      final result = applyDirectIpVersion(raw, IpVersion.ipv6);
      expect(raw['rules'], ['MATCH,DIRECT']);
      expect((raw['proxies'] as List), hasLength(1));
      expect(result.config['rules'], ['MATCH,DIRECT-V6']);
    });

    test('selectedMap translation is bidirectional and profile-scoped', () {
      const active = ActiveDirectOutboundSnapshot(
        profileId: 7,
        outboundName: 'DIRECT-V4-PREFER',
        rewrittenGroups: {'Domestic'},
      );
      final persisted = {'Domestic': 'DIRECT', 'GLOBAL': 'DIRECT'};

      expect(
        translateSelectedMapForDirectOutbound(persisted, active, profileId: 7),
        {'Domestic': 'DIRECT-V4-PREFER', 'GLOBAL': 'DIRECT'},
      );
      expect(
        translateSelectedMapForDirectOutbound(persisted, active, profileId: 8),
        persisted,
      );
      expect(
        canonicalizeDirectSelection(
          'Domestic',
          'DIRECT-V4-PREFER',
          active,
          profileId: 7,
        ),
        directOutbound,
      );
      expect(
        canonicalizeDirectSelection(
          'GLOBAL',
          'DIRECT-V4-PREFER',
          active,
          profileId: 7,
        ),
        'DIRECT-V4-PREFER',
      );
      expect(isDirectOutboundTarget('DIRECT-V4-PREFER', active), isTrue);
      expect(isDirectOutboundTarget(directOutbound, active), isTrue);
      expect(isDirectOutboundTarget('NodeA', active), isFalse);
    });
  });

  test(
    'makeRealProfileWithAccessTask applies directIpVersion after access rules',
    () async {
      final result = await makeRealProfileWithAccessTask(
        MakeRealProfileState(
          profilesPath: '/tmp/profiles',
          profileId: 3,
          rawConfig: {
            'proxies': [
              {'name': 'HK-01', 'type': 'ss', 'server': '1.2.3.4', 'port': 443},
            ],
            'proxy-groups': [
              {
                'name': 'Proxy',
                'type': 'select',
                'proxies': ['HK-01', 'DIRECT'],
              },
              {'name': 'Auto', 'type': 'url-test', 'include-all': true},
            ],
            'rules': ['GEOIP,CN,DIRECT', 'MATCH,Proxy'],
          },
          realPatchConfig: defaultClashConfig.copyWith(
            directIpVersion: IpVersion.ipv4Prefer,
          ),
          overrides: const ProfileOverrides(),
          appendSystemDns: false,
          proxyGroups: const [],
          rules: const [],
          addedRules: const [],
          defaultUA: 'FClash-Test',
          appAccessControlConfig: const AppAccessControlConfig(
            enable: true,
            rulesByPlatform: {
              'android': [
                AppAccessRule(
                  id: 'com.example.direct',
                  action: AppAccessAction.direct,
                  matchType: AppAccessMatchType.processName,
                  processName: 'com.example.direct',
                ),
              ],
            },
          ),
          accessControlPlatformKey: 'android',
        ),
      );

      final parsed = loadYaml(result.yaml) as YamlMap;
      final rules = (parsed['rules'] as YamlList).cast<String>();
      expect(result.directOutbound, isNotNull);
      expect(result.directOutbound!.profileId, 3);
      expect(result.directOutbound!.outboundName, 'DIRECT-V4-PREFER');
      expect(result.directOutbound!.rewrittenGroups, {'Proxy'});
      expect(
        rules.any(
          (rule) =>
              rule.contains('com.example.direct') &&
              rule.endsWith(',DIRECT-V4-PREFER'),
        ),
        isTrue,
      );
      expect(rules.contains('GEOIP,CN,DIRECT-V4-PREFER'), isTrue);
      expect(rules.contains('MATCH,Proxy'), isTrue);
      final groups = (parsed['proxy-groups'] as YamlList).cast<YamlMap>();
      final auto = groups.firstWhere((group) => group['name'] == 'Auto');
      expect(auto['exclude-filter'], '^DIRECT-V4-PREFER\$');
    },
  );
}
