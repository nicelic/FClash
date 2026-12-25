import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

Map<String, dynamic> _proxy(
  String name, {
  String type = 'ss',
  String? dialerProxy,
}) {
  return {
    'name': name,
    'type': type,
    'server': 'example.com',
    'port': 443,
    'dialer-proxy': ?dialerProxy,
  };
}

void main() {
  group('formatGroupProfileLabel', () {
    test('prepends prefix without duplicating existing prefix', () {
      expect(formatGroupProfileLabel('SQ'), '分组-SQ');
      expect(formatGroupProfileLabel('分组-SQ'), '分组-SQ');
      expect(formatGroupProfileLabel('分组-分组-SQ'), '分组-SQ');
      expect(
        formatGroupProfileLabel('  ', fallback: 'example.com'),
        '分组-example.com',
      );
    });

    test('caps combined label length to TextInputLimits.name', () {
      final longName = 'a' * 100;
      expect(formatGroupProfileLabel(longName).length, TextInputLimits.name);
      expect(
        formatGroupProfileLabel(longName).startsWith(profileGroupLabelPrefix),
        isTrue,
      );
    });
  });

  group('isExcludedGroupSubProxy', () {
    test(
      'excludes direct, reject, pass, compatible types and reserved names',
      () {
        expect(isExcludedGroupSubProxy(_proxy('直连', type: 'direct')), isTrue);
        expect(isExcludedGroupSubProxy(_proxy('拒绝', type: 'REJECT')), isTrue);
        expect(
          isExcludedGroupSubProxy(_proxy('drop', type: 'reject-drop')),
          isTrue,
        );
        expect(isExcludedGroupSubProxy(_proxy('pass', type: 'PASS')), isTrue);
        expect(
          isExcludedGroupSubProxy(_proxy('compat', type: 'compatible')),
          isTrue,
        );
        expect(isExcludedGroupSubProxy(_proxy('DIRECT', type: 'ss')), isTrue);
        expect(
          isExcludedGroupSubProxy(_proxy('REJECT', type: 'vmess')),
          isTrue,
        );
        expect(
          isExcludedGroupSubProxy(_proxy('PASS-RULE', type: 'trojan')),
          isTrue,
        );
        expect(isExcludedGroupSubProxy(_proxy('GLOBAL', type: 'ss')), isTrue);
        expect(
          isExcludedGroupSubProxy(
            _proxy('${proxyChainDerivedPrefix}1_0_0_a', type: 'ss'),
          ),
          isTrue,
        );
        expect(
          isExcludedGroupSubProxy(_proxy('HK-1', type: 'hysteria2')),
          isFalse,
        );
      },
    );
  });

  group('mergeProfileGroupConfigs', () {
    test(
      'preserves block order, intra-block order, and filters sub pseudo nodes',
      () {
        final main = <String, dynamic>{
          'proxies': [
            _proxy('main-1'),
            _proxy('main-direct', type: 'direct'),
            _proxy('main-2'),
          ],
          'proxy-groups': [
            {
              'name': '节点选择',
              'type': 'select',
              'proxies': ['自动选择', 'main-1', 'main-2'],
            },
            {
              'name': '自动选择',
              'type': 'url-test',
              'proxies': ['main-1', 'main-2'],
            },
            {
              'name': '全球直连',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
            {
              'name': '全球拦截',
              'type': 'select',
              'proxies': ['REJECT'],
            },
            {
              'name': 'provider-only',
              'type': 'select',
              'use': ['sub-provider'],
            },
          ],
        };
        final sub1 = <String, dynamic>{
          'proxies': [
            _proxy('s1-1'),
            _proxy('skip-direct', type: 'direct'),
            _proxy('s1-2'),
          ],
        };
        final sub2 = <String, dynamic>{
          'proxies': [
            _proxy('REJECT', type: 'ss'),
            _proxy('s2-1'),
            _proxy('skip-reject', type: 'reject'),
            _proxy('s2-2'),
          ],
        };

        final merged = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [sub1, sub2],
        );

        final proxyNames = [
          for (final p in merged['proxies'] as List) (p as Map)['name'],
        ];
        expect(proxyNames, [
          'main-1',
          'main-direct',
          'main-2',
          's1-1',
          's1-2',
          's2-1',
          's2-2',
        ]);

        final groups = merged['proxy-groups'] as List;
        expect((groups[0] as Map)['proxies'], [
          '自动选择',
          'main-1',
          'main-2',
          's1-1',
          's1-2',
          's2-1',
          's2-2',
        ]);
        expect((groups[1] as Map)['proxies'], [
          'main-1',
          'main-2',
          's1-1',
          's1-2',
          's2-1',
          's2-2',
        ]);
        expect((groups[2] as Map)['proxies'], ['DIRECT']);
        expect((groups[3] as Map)['proxies'], ['REJECT']);
        expect((groups[4] as Map)['use'], ['sub-provider']);
        expect((groups[4] as Map).containsKey('proxies'), isFalse);
      },
    );

    test('skips hidden, GLOBAL, filtered, and include-all groups', () {
        final main = <String, dynamic>{
          'proxies': [_proxy('m1')],
          'proxy-groups': [
            {
              'name': 'hidden-grp',
              'type': 'select',
              'hidden': true,
              'proxies': ['m1'],
            },
            {
              'name': 'GLOBAL',
              'type': 'select',
              'proxies': ['m1'],
            },
            {
              'name': 'filtered-grp',
              'type': 'url-test',
              'filter': 'HK',
              'proxies': ['m1'],
            },
            {
              'name': 'include-all-grp',
              'type': 'select',
              'include-all-proxies': true,
            },
          ],
        };
        final merged = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [
            {
              'proxies': [_proxy('s1')],
            },
          ],
        );
        final groups = merged['proxy-groups'] as List;
        expect((groups[0] as Map)['proxies'], ['m1']);
        expect((groups[1] as Map)['proxies'], ['m1']);
        expect((groups[2] as Map)['proxies'], ['m1']);
        expect((groups[3] as Map).containsKey('proxies'), isFalse);
      },
    );

    test(
      'uses stable subTags so removing an earlier member keeps later names',
      () {
        final main = <String, dynamic>{
          'proxies': [_proxy('香港')],
        };
        final sub1 = <String, dynamic>{
          'proxies': [_proxy('香港')],
        };
        final sub2 = <String, dynamic>{
          'proxies': [
            _proxy('香港'),
            _proxy('出口', dialerProxy: '香港'),
          ],
        };
        final tag1 = groupMemberTag(1001);
        final tag2 = groupMemberTag(1002);

        final withBoth = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [sub1, sub2],
          subTags: [tag1, tag2],
        );
        final withoutFirst = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [sub2],
          subTags: [tag2],
        );

        final bothProxies = (withBoth['proxies'] as List)
            .cast<Map<String, dynamic>>();
        final afterProxies = (withoutFirst['proxies'] as List)
            .cast<Map<String, dynamic>>();
        expect(afterProxies.map((p) => p['name']).toList(), [
          '香港',
          '香港-$tag2',
          '出口',
        ]);
        expect(
          bothProxies.firstWhere((p) => p['name'] == '出口')['dialer-proxy'],
          '香港-$tag2',
        );
        expect(
          afterProxies.firstWhere((p) => p['name'] == '出口')['dialer-proxy'],
          '香港-$tag2',
        );
      },
    );

    test(
      'renames duplicates with 1-based sub-config index, skipping earlier indices',
      () {
        final main = <String, dynamic>{
          'proxies': [_proxy('香港'), _proxy('香港-3')],
          'proxy-groups': [
            {
              'name': '节点选择',
              'type': 'select',
              'proxies': ['香港', '香港-3'],
            },
          ],
        };
        final sub1 = <String, dynamic>{
          'proxies': [_proxy('日本')],
        };
        final sub3 = <String, dynamic>{
          'proxies': [
            _proxy('香港'),
            _proxy('日本'),
            _proxy('香港'),
            _proxy('出口', dialerProxy: '香港'),
          ],
        };

        final merged = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [sub1, null, sub3],
        );

        final proxies = [
          for (final p in merged['proxies'] as List)
            Map<String, dynamic>.from(p as Map),
        ];
        expect(proxies.map((p) => p['name']).toList(), [
          '香港',
          '香港-3',
          '日本',
          '香港-3-2',
          '日本-3',
          '香港-3-3',
          '出口',
        ]);
        expect(proxies.last['dialer-proxy'], '香港-3-2');
      },
    );

    test('keeps sub index aligned when earlier subConfig slot is null', () {
      final main = <String, dynamic>{
        'proxies': [_proxy('香港')],
      };
      final merged = mergeProfileGroupConfigs(
        mainConfig: main,
        subConfigs: [
          null,
          null,
          {
            'proxies': [_proxy('香港')],
          },
        ],
      );

      final names = [
        for (final p in merged['proxies'] as List) (p as Map)['name'],
      ];
      expect(names, ['香港', '香港-3']);
      expect(merged.containsKey('proxy-groups'), isFalse);
    });

    test(
      'places chained proxies after main and secondary blocks using existing applyProxyChainsToConfig',
      () {
        final main = <String, dynamic>{
          'proxies': [_proxy('m1')],
          'proxy-groups': [
            {
              'name': '节点选择',
              'type': 'select',
              'proxies': ['m1'],
            },
          ],
        };
        final merged = mergeProfileGroupConfigs(
          mainConfig: main,
          subConfigs: [
            {
              'proxies': [_proxy('s1')],
            },
            {
              'proxies': [_proxy('s2')],
            },
          ],
        );
        final withChain = applyProxyChainsToConfig(merged, [
          const ProxyChain(
            id: 10,
            profileId: 1,
            name: '链式1',
            relayNodes: ['m1'],
            landingNodes: ['s2'],
          ),
        ]);
        final groupMembers =
            ((withChain['proxy-groups'] as List).first as Map)['proxies']
                as List;
        expect(groupMembers, ['m1', 's1', 's2', '链式1']);
      },
    );
  });

  group('ProfileGroupMember & ProfileExtension', () {
    test(
      'orders failed remote members strictly by member list order and ignores local kinds',
      () {
        const profile = Profile(
          id: 1,
          type: ProfileType.group,
          label: '分组-测试',
          autoUpdateDuration: defaultUpdateDuration,
          groupMembers: [
            ProfileGroupMember(
              id: 100,
              kind: GroupMemberKind.url,
              url: 'https://main.example/sub',
              lastError: 'timeout',
            ),
            ProfileGroupMember(
              id: 101,
              kind: GroupMemberKind.file,
              label: 'local.yaml',
              lastError: 'ignored',
            ),
            ProfileGroupMember(
              id: 102,
              kind: GroupMemberKind.shareLink,
              url: 'vmess://abc',
              lastError: 'ignored',
            ),
            ProfileGroupMember(
              id: 103,
              kind: GroupMemberKind.url,
              url: 'https://sub2.example/sub',
            ),
            ProfileGroupMember(
              id: 104,
              kind: GroupMemberKind.url,
              url: 'https://sub3.example/sub',
              lastError: '502',
            ),
          ],
        );

        final failed = profile.groupFailedMembers;
        expect(failed.map((e) => e.index).toList(), [0, 4]);
        expect(failed.map((e) => e.member.url).toList(), [
          'https://main.example/sub',
          'https://sub3.example/sub',
        ]);
        expect(profile.realAutoUpdate, isTrue);
        expect(profile.hasRemoteGroupMembers, isTrue);
      },
    );

    test(
      'BackupEntries and shakeOrphanFiles handle group member cache directories',
      () {
        final temp = Directory.systemTemp.createTempSync('fc_group_test_');
        addTearDown(() => temp.deleteSync(recursive: true));

        final membersRoot = Directory(join(temp.path, 'group_members'))
          ..createSync(recursive: true);
        final liveDir = Directory(join(membersRoot.path, '1'))..createSync();
        File(join(liveDir.path, '11.yaml')).writeAsStringSync('keep');
        File(join(liveDir.path, '88.yaml')).writeAsStringSync('drop');
        Directory(join(membersRoot.path, '99')).createSync();

        final orphans = shakeOrphanFiles(
          profileIds: const [1],
          scriptIds: const [],
          providerFileNames: const [],
          liveGroupMemberIds: const {
            1: {11},
          },
          profilesDirPath: join(temp.path, 'missing'),
          groupMembersDirPath: membersRoot.path,
          providersDirPath: join(temp.path, 'missing'),
          providerCacheDirPath: join(temp.path, 'missing'),
          scriptsDirPath: join(temp.path, 'missing'),
        );
        expect(orphans.map(basename), unorderedEquals(['99', '88.yaml']));

        final entries = BackupEntries.of(
          profileIds: const [1],
          scriptIds: const [],
          providers: const [],
          groupProfiles: const [
            Profile(
              id: 1,
              type: ProfileType.group,
              label: '分组-Test',
              autoUpdateDuration: defaultUpdateDuration,
              groupMembers: [
                ProfileGroupMember(
                  id: 11,
                  kind: GroupMemberKind.url,
                  url: 'https://a.example',
                ),
                ProfileGroupMember(
                  id: 12,
                  kind: GroupMemberKind.file,
                  label: 'b.yaml',
                ),
              ],
            ),
          ],
        );
        expect(
          entries,
          containsAll([
            'profiles/1.yaml',
            'profiles/group_members/1/11.yaml',
            'profiles/group_members/1/12.yaml',
          ]),
        );
      },
    );
  });
}
