import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _sampleConfig() {
  return {
    'proxies': [
      {
        'name': 'relay-a',
        'type': 'ss',
        'server': 'a.example',
        'port': 443,
        'udp': true,
      },
      {
        'name': 'relay-b',
        'type': 'ss',
        'server': 'b.example',
        'port': 443,
        'udp': false,
      },
      {
        'name': 'exit-1',
        'type': 'socks5',
        'server': 'e1.example',
        'port': 1080,
        'udp': true,
      },
      {
        'name': 'exit-2',
        'type': 'hysteria2',
        'server': 'e2.example',
        'port': 443,
        'udp': true,
      },
    ],
    'proxy-groups': [
      {
        'name': '节点选择',
        'type': 'select',
        'proxies': ['自动选择', 'relay-a'],
      },
      {
        'name': '自动选择',
        'type': 'url-test',
        'proxies': ['relay-a', 'relay-b'],
      },
      {
        'name': '故障转移',
        'type': 'fallback',
        'proxies': ['relay-a', 'relay-b'],
      },
      {
        'name': '负载均衡',
        'type': 'load-balance',
        'proxies': ['relay-a', 'relay-b'],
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
        'name': '隐藏组',
        'type': 'select',
        'hidden': true,
        'proxies': ['relay-a'],
      },
      {
        'name': '全节点组',
        'type': 'select',
        'include-all-proxies': true,
        'exclude-filter': '广告',
      },
      {
        'name': 'GLOBAL',
        'type': 'select',
        'proxies': ['节点选择'],
      },
    ],
  };
}

void main() {
  group('canSetProxyChainSideCounts', () {
    test(
      'allows unlimited single side and caps dual multi-select at 10x10',
      () {
        expect(
          canSetProxyChainSideCounts(relayCount: 50, landingCount: 1),
          true,
        );
        expect(
          canSetProxyChainSideCounts(relayCount: 1, landingCount: 50),
          true,
        );
        expect(
          canSetProxyChainSideCounts(relayCount: 10, landingCount: 10),
          true,
        );
        expect(
          canSetProxyChainSideCounts(relayCount: 11, landingCount: 2),
          false,
        );
        expect(
          canSetProxyChainSideCounts(relayCount: 2, landingCount: 11),
          false,
        );
      },
    );
  });

  group('applyProxyChainsToConfig', () {
    test('single relay and single landing omits auto URL health check', () {
      final result = applyProxyChainsToConfig(_sampleConfig(), [
        const ProxyChain(
          id: 1,
          profileId: 10,
          name: '链式A',
          relayNodes: ['relay-a'],
          landingNodes: ['exit-1'],
        ),
      ]);
      final groups = (result['proxy-groups'] as List)
          .cast<Map<String, dynamic>>();
      final chainGroup = groups.firstWhere((g) => g['name'] == '链式A');
      expect(chainGroup['type'], 'select');
      expect(chainGroup.containsKey('url'), false);
      expect(chainGroup.containsKey('interval'), false);
      final derivedNames = (chainGroup['proxies'] as List).cast<String>();
      expect(derivedNames, hasLength(1));

      final proxies = (result['proxies'] as List).cast<Map<String, dynamic>>();
      final derived = proxies.firstWhere(
        (p) => p['name'] == derivedNames.first,
      );
      expect(derived['dialer-proxy'], 'relay-a');
      expect(derived['server'], 'e1.example');
    });

    test(
      'multi-node chain enables checks and skips auto and reserved groups',
      () {
        final applied = applyProxyChainsWithMetadata(_sampleConfig(), [
          const ProxyChain(
            id: 1,
            profileId: 10,
            name: '链式A',
            relayNodes: ['relay-a', 'relay-b'],
            landingNodes: ['exit-1', 'exit-2'],
            strategy: ProxyChainStrategy.urlTest,
            testUrl: 'https://cp.cloudflare.com/generate_204',
            interval: 5,
            timeout: 500,
            maxFailedTimes: 1,
            lazy: false,
            tolerance: 80,
            expectedStatus: '204',
          ),
          const ProxyChain(
            id: 2,
            profileId: 10,
            name: '链式B',
            relayNodes: ['relay-a'],
            landingNodes: ['exit-1'],
          ),
        ]);
        expect(applied.generatedGroupNames, {'链式A', '链式B'});
        final groups = (applied.config['proxy-groups'] as List)
            .cast<Map<String, dynamic>>();
        final chainA = groups.firstWhere((g) => g['name'] == '链式A');
        expect(chainA['type'], 'url-test');
        expect(chainA['url'], 'https://cp.cloudflare.com/generate_204');
        expect(chainA['interval'], 5);
        expect(chainA['timeout'], 500);
        expect(chainA['max-failed-times'], 1);
        expect(chainA['lazy'], false);
        expect(chainA['tolerance'], 80);
        expect(chainA['expected-status'], '204');
        expect(chainA['empty-fallback'], 'REJECT');
        expect(chainA.containsKey('disable-udp'), false);
        expect((chainA['proxies'] as List), hasLength(4));

        final proxies = (applied.config['proxies'] as List)
            .cast<Map<String, dynamic>>();
        final derivedA = [
          for (final name in (chainA['proxies'] as List).cast<String>())
            proxies.firstWhere((p) => p['name'] == name),
        ];
        expect(derivedA.map((p) => p['server']), [
          'e1.example',
          'e1.example',
          'e2.example',
          'e2.example',
        ]);
        expect(derivedA.map((p) => p['dialer-proxy']), [
          'relay-a',
          'relay-b',
          'relay-a',
          'relay-b',
        ]);

        final selectGroup = groups.firstWhere((g) => g['name'] == '节点选择');
        expect(selectGroup['proxies'], ['自动选择', 'relay-a', '链式A', '链式B']);
        expect(groups.firstWhere((g) => g['name'] == '全球直连')['proxies'], [
          'DIRECT',
        ]);
        expect(groups.firstWhere((g) => g['name'] == '全球拦截')['proxies'], [
          'REJECT',
        ]);
        expect(groups.firstWhere((g) => g['name'] == '自动选择')['proxies'], [
          'relay-a',
          'relay-b',
        ]);
        expect(groups.firstWhere((g) => g['name'] == '故障转移')['proxies'], [
          'relay-a',
          'relay-b',
        ]);
        expect(groups.firstWhere((g) => g['name'] == '负载均衡')['proxies'], [
          'relay-a',
          'relay-b',
        ]);
        expect(groups.firstWhere((g) => g['name'] == '隐藏组')['proxies'], [
          'relay-a',
        ]);
        expect(groups.firstWhere((g) => g['name'] == 'GLOBAL')['proxies'], [
          '节点选择',
        ]);

        final includeAllGroup = groups.firstWhere((g) => g['name'] == '全节点组');
        expect(includeAllGroup['exclude-filter'], '广告`^__fc_chain__');
        expect(includeAllGroup['proxies'], ['链式A', '链式B']);
      },
    );

    test('caps dual multi-select at 10x10 and reports name conflicts', () {
      final raw = {
        'proxies': [
          for (var i = 0; i < 12; i++)
            {'name': 'r$i', 'type': 'ss', 'server': 'r$i.example', 'port': 443},
          for (var i = 0; i < 12; i++)
            {'name': 'l$i', 'type': 'ss', 'server': 'l$i.example', 'port': 443},
        ],
        'proxy-groups': [
          {
            'name': 'dup',
            'type': 'select',
            'proxies': ['r0'],
          },
        ],
      };
      final conflictResult = applyProxyChainsWithMetadata(raw, [
        ProxyChain(
          id: 9,
          profileId: 1,
          name: 'dup',
          relayNodes: [for (var i = 0; i < 12; i++) 'r$i'],
          landingNodes: [for (var i = 0; i < 12; i++) 'l$i'],
        ),
      ]);
      expect(conflictResult.generatedGroupNames, isEmpty);
      expect(conflictResult.conflicts.map((c) => c.reason), [
        ProxyChainConflictReason.conflictsWithGroup,
      ]);
      final groups = (conflictResult.config['proxy-groups'] as List)
          .cast<Map<String, dynamic>>();
      expect(groups.any((g) => g['name'] == 'dup (2)'), isFalse);

      final limitResult = applyProxyChainsWithMetadata(raw, [
        ProxyChain(
          id: 10,
          profileId: 1,
          name: 'too-big',
          relayNodes: [for (var i = 0; i < 12; i++) 'r$i'],
          landingNodes: [for (var i = 0; i < 12; i++) 'l$i'],
        ),
      ]);
      expect(limitResult.generatedGroupNames, isEmpty);
      expect(limitResult.conflicts.map((c) => c.reason), [
        ProxyChainConflictReason.sideCountLimit,
      ]);
    });

    test('trims proxy and group names and keeps references valid', () {
      final raw = {
        'proxies': [
          {
            'name': ' relay-a \r\n',
            'type': 'ss',
            'server': 'a.example',
            'port': 443,
          },
          {
            'name': '  exit-1\n',
            'type': 'socks5',
            'server': 'e1.example',
            'port': 1080,
          },
        ],
        'proxy-groups': [
          {
            'name': ' Main Group ',
            'type': 'select',
            'proxies': [' relay-a \r\n'],
          },
        ],
        'rules': ['DOMAIN,example.com, Main Group ,no-resolve'],
      };
      final applied = applyProxyChainsWithMetadata(raw, const [
        ProxyChain(
          id: 3,
          profileId: 1,
          name: 'ChainTrim',
          relayNodes: [' relay-a '],
          landingNodes: ['exit-1\r\n'],
        ),
      ]);
      expect(applied.conflicts, isEmpty);
      final proxies = (applied.config['proxies'] as List)
          .cast<Map<String, dynamic>>();
      expect(proxies[0]['name'], 'relay-a');
      expect(proxies[1]['name'], 'exit-1');
      final derived = proxies.last;
      expect(derived['dialer-proxy'], 'relay-a');
      expect(
        formatProxyChainDisplayName(derived['name'] as String),
        'exit-1 <- relay-a',
      );
      final groups = (applied.config['proxy-groups'] as List)
          .cast<Map<String, dynamic>>();
      expect(groups.first['name'], 'Main Group');
      expect(groups.first['proxies'], ['relay-a', 'ChainTrim']);
      expect(applied.config['rules'], [
        'DOMAIN,example.com,Main Group,no-resolve',
      ]);
    });

    test('supports multi-hop chains and blocks relay group cycles', () {
      final raw = {
        'proxies': [
          {'name': 'p1', 'type': 'ss', 'server': '1.example', 'port': 443},
          {'name': 'p2', 'type': 'ss', 'server': '2.example', 'port': 443},
          {'name': 'p3', 'type': 'ss', 'server': '3.example', 'port': 443},
        ],
        'proxy-groups': [
          {
            'name': 'EntryGroup',
            'type': 'select',
            'proxies': ['p1'],
          },
          {
            'name': 'OuterGroup',
            'type': 'select',
            'proxies': ['EntryGroup'],
          },
        ],
      };
      final applied = applyProxyChainsWithMetadata(raw, const [
        ProxyChain(
          id: 7,
          profileId: 1,
          name: 'TriHop',
          relayNodes: ['EntryGroup'],
          extraRelayHops: [
            ['p2'],
          ],
          landingNodes: ['p3'],
        ),
      ]);
      expect(applied.conflicts, isEmpty);
      final groups = (applied.config['proxy-groups'] as List)
          .cast<Map<String, dynamic>>();
      // EntryGroup is the relay hop so TriHop must not be injected back into it.
      expect(groups.firstWhere((g) => g['name'] == 'EntryGroup')['proxies'], [
        'p1',
      ]);
      expect(groups.firstWhere((g) => g['name'] == 'OuterGroup')['proxies'], [
        'EntryGroup',
        'TriHop',
      ]);
      final tri = groups.firstWhere((g) => g['name'] == 'TriHop');
      expect(tri['type'], 'select');
      final proxies = (applied.config['proxies'] as List)
          .cast<Map<String, dynamic>>();
      final exitName = (tri['proxies'] as List).single as String;
      final exitNode = proxies.firstWhere((p) => p['name'] == exitName);
      final midName = exitNode['dialer-proxy'] as String;
      final midNode = proxies.firstWhere((p) => p['name'] == midName);
      expect(midNode['dialer-proxy'], 'EntryGroup');
      expect(formatProxyChainDisplayName(midName), 'p2 <- EntryGroup');
      expect(formatProxyChainDisplayName(exitName), 'p3 <- p2 <- EntryGroup');
    });

    test('prunes stale derived selections without index drift', () {
      const profile = Profile(
        id: 1,
        label: 'P',
        autoUpdateDuration: Duration.zero,
        selectedMap: {
          'ChainA': '${proxyChainDerivedPrefix}5_exit-1 <- relay-a',
          'Other': 'DIRECT',
        },
      );
      final switchedToAuto = pruneStaleProxyChainSelections(
        profile,
        chainId: 5,
        chainName: 'ChainA',
        validDerivedNames: const {
          '${proxyChainDerivedPrefix}5_exit-1 <- relay-a',
          '${proxyChainDerivedPrefix}5_exit-2 <- relay-a',
        },
        isSelectGroup: false,
      );
      expect(switchedToAuto.selectedMap, {'Other': 'DIRECT'});

      final editedSingle = pruneStaleProxyChainSelections(
        profile,
        chainId: 5,
        chainName: 'ChainA',
        validDerivedNames: const {
          '${proxyChainDerivedPrefix}5_exit-2 <- relay-a',
        },
        isSelectGroup: true,
      );
      expect(editedSingle.selectedMap, {'Other': 'DIRECT'});
    });

    test('validates multi-hop bounds, groups, and derived conflicts', () {
      final raw = {
        'proxies': [
          {
            'name': '${proxyChainDerivedPrefix}99_x',
            'type': 'ss',
            'server': 'x',
            'port': 443,
          },
          {'name': 'r1', 'type': 'ss', 'server': 'r1', 'port': 443},
          {'name': 'l1', 'type': 'ss', 'server': 'l1', 'port': 443},
        ],
        'proxy-groups': [
          {
            'name': 'G1',
            'type': 'select',
            'proxies': ['r1'],
          },
        ],
      };
      expect(
        extractAllRawProxyNames(raw),
        contains('${proxyChainDerivedPrefix}99_x'),
      );
      expect(
        validateProxyChainFields(
          const ProxyChain(
            id: 1,
            profileId: 1,
            name: 'BadGroupHop',
            relayNodes: ['r1'],
            extraRelayHops: [
              ['G1'],
            ],
            landingNodes: ['l1'],
          ),
          existingChainNames: const {},
          rawProxyAllNames: extractAllRawProxyNames(raw),
          rawGroupNames: extractRawGroupNames(raw),
        ),
        ProxyChainValidationError.groupNotAllowedInHop,
      );
      expect(canSetProxyChainHopCounts(const [5, 5, 4]), isTrue);
      expect(canSetProxyChainHopCounts(const [5, 5, 5]), isFalse);
      expect(estimateProxyChainDerivedProxyCount(const [2, 2, 2]), 12);
      final comboLimitRaw = {
        'proxies': [
          for (var i = 0; i < 5; i++)
            {'name': 'a$i', 'type': 'ss', 'server': 'a$i', 'port': 443},
          for (var i = 0; i < 5; i++)
            {'name': 'b$i', 'type': 'ss', 'server': 'b$i', 'port': 443},
          for (var i = 0; i < 5; i++)
            {'name': 'c$i', 'type': 'ss', 'server': 'c$i', 'port': 443},
        ],
        'proxy-groups': <Map<String, dynamic>>[],
      };
      final comboLimitResult = applyProxyChainsWithMetadata(comboLimitRaw, [
        ProxyChain(
          id: 11,
          profileId: 1,
          name: 'TooManyCombos',
          relayNodes: [for (var i = 0; i < 5; i++) 'a$i'],
          extraRelayHops: [
            [for (var i = 0; i < 5; i++) 'b$i'],
          ],
          landingNodes: [for (var i = 0; i < 5; i++) 'c$i'],
        ),
      ]);
      expect(comboLimitResult.conflicts.map((c) => c.reason), [
        ProxyChainConflictReason.combinationLimit,
      ]);
    });
  });

  group('reconcileProxyChains', () {
    test('skips cleanup when subscription has no proxies', () {
      const chain = ProxyChain(
        id: 1,
        profileId: 1,
        name: '链式A',
        relayNodes: ['relay-a'],
        landingNodes: ['exit-1'],
      );
      final result = reconcileProxyChains(
        chains: const [chain],
        availableProxyNames: const {},
      );
      expect(result.skippedEmptySubscription, true);
      expect(result.keptChains, [chain]);
      expect(result.removedChains, isEmpty);
    });

    test('prunes missing nodes and removes chains whose side hits zero', () {
      const keep = ProxyChain(
        id: 1,
        profileId: 1,
        name: '链式A',
        relayNodes: ['relay-a', 'relay-b'],
        landingNodes: ['exit-1'],
      );
      const drop = ProxyChain(
        id: 2,
        profileId: 1,
        name: '链式B',
        relayNodes: ['relay-b'],
        landingNodes: ['exit-1'],
      );
      final result = reconcileProxyChains(
        chains: const [keep, drop],
        availableProxyNames: const {'relay-a', 'exit-1'},
      );
      expect(result.keptChains, hasLength(1));
      expect(result.keptChains.single.relayNodes, ['relay-a']);
      expect(result.keptChains.single.usesAutoCheck, false);
      expect(result.removedChains.map((c) => c.name), ['链式B']);
      expect(result.removedNodesByChain['链式A'], ['relay-b']);
    });
  });

  group('profile cleanup and display helpers', () {
    test('cleans removed chain and renames chain across profile fields', () {
      const profile = Profile(
        id: 1,
        label: 'SQ',
        autoUpdateDuration: Duration.zero,
        currentGroupName: '链式A',
        selectedMap: {'节点选择': '链式A', '链式A': 'node-1', '全球直连': 'DIRECT'},
        unfoldSet: {'链式A', '节点选择'},
      );
      final renamed = renameProxyChainInProfile(
        profile,
        oldName: '链式A',
        newName: '链式A2',
      );
      expect(renamed.currentGroupName, '链式A2');
      expect(renamed.selectedMap, {
        '节点选择': '链式A2',
        '链式A2': 'node-1',
        '全球直连': 'DIRECT',
      });
      expect(renamed.unfoldSet, {'链式A2', '节点选择'});

      final cleaned = cleanRemovedProxyChainsFromProfile(renamed, {'链式A2'});
      expect(cleaned.currentGroupName, isNull);
      expect(cleaned.selectedMap, {'全球直连': 'DIRECT'});
      expect(cleaned.unfoldSet, {'节点选择'});

      const withRefs = Profile(
        id: 2,
        label: 'SQ2',
        autoUpdateDuration: Duration.zero,
        currentGroupName: '__fc_chain__9_0_0_r1 <- l1',
        matchTarget: '链式B',
        proxyFallbackGroup: '链式B',
        selectedMap: {
          'Selector': '__fc_chain__9_0_0_r1 <- l1',
          '__fc_chain__9_0_0_r1 <- l1': 'DIRECT',
          'Keep': 'DIRECT',
        },
        unfoldSet: {'__fc_chain__9_0_0_r1 <- l1', 'Keep'},
      );
      final renamedRefs = renameProxyChainInProfile(
        withRefs,
        oldName: '链式B',
        newName: '链式B2',
      );
      expect(renamedRefs.matchTarget, '链式B2');
      expect(renamedRefs.proxyFallbackGroup, '链式B2');
      final cleanedRefs = cleanRemovedProxyChainsFromProfile(
        renamedRefs,
        const {'链式B2'},
        removedChainIds: const {9},
      );
      expect(cleanedRefs.currentGroupName, isNull);
      expect(cleanedRefs.matchTarget, isNull);
      expect(cleanedRefs.proxyFallbackGroup, isNull);
      expect(cleanedRefs.selectedMap, {'Keep': 'DIRECT'});
      expect(cleanedRefs.unfoldSet, {'Keep'});
    });

    test('strips hash and collision suffix from derived display name', () {
      expect(
        formatProxyChainDisplayName(
          '${proxyChainDerivedPrefix}7_exit-1 <- relay-a [h:12ab34cd] (2)',
        ),
        'exit-1 <- relay-a',
      );
      expect(
        formatProxyChainDisplayName(
          '${proxyChainDerivedPrefix}7_hop_mid <- r1 (3)',
        ),
        'mid <- r1',
      );
    });

    test('resolves per-profile defaults and preserves unrestricted values', () {
      final resolved = resolveProxyChainDefaults(
        null,
        'https://cp.cloudflare.com/generate_204',
      );
      expect(resolved.strategy, ProxyChainStrategy.fallback);
      expect(resolved.testUrl, 'https://cp.cloudflare.com/generate_204');
      expect(resolved.interval, proxyChainDefaultIntervalSeconds);
      expect(resolved.timeout, proxyChainDefaultTimeoutMillis);
      expect(resolved.maxFailedTimes, proxyChainDefaultMaxFailedTimes);
      expect(resolved.lazy, isFalse);
      expect(resolved.expectedStatus, isEmpty);

      final custom = resolved.copyWith(
        strategy: ProxyChainStrategy.urlTest,
        interval: 1,
        timeout: 90000,
        maxFailedTimes: 1,
        tolerance: 50000,
        expectedStatus: '200,204/301-302',
      );
      expect(
        validateProxyChainTestSettings(
          testUrl: custom.testUrl,
          expectedStatus: custom.expectedStatus,
          interval: custom.interval,
          timeout: custom.timeout,
          maxFailedTimes: custom.maxFailedTimes,
          tolerance: custom.tolerance,
          strategy: custom.strategy,
        ),
        isNull,
      );
      const chain = ProxyChain(
        id: 1,
        profileId: 1,
        name: 'C',
        relayNodes: ['r1', 'r2'],
        landingNodes: ['l1'],
      );
      final updated = custom.applyToChain(
        chain,
        fallbackTestUrl: defaultTestUrl,
      );
      expect(
        custom.matchesChain(updated, fallbackTestUrl: defaultTestUrl),
        true,
      );
      expect(
        custom.matchesChain(chain, fallbackTestUrl: defaultTestUrl),
        false,
      );
      final encoded = jsonEncode(
        const Profile(
          id: 9,
          label: 'P9',
          autoUpdateDuration: Duration.zero,
        ).copyWith(proxyChainDefaults: custom).toJson(),
      );
      final decoded = Profile.fromJson(
        Map<String, Object?>.from(jsonDecode(encoded) as Map),
      );
      expect(decoded.proxyChainDefaults, custom);
    });
  });

  group('validation helpers and suspicious shrink guard', () {
    test('rejects reserved and derived chain names', () {
      expect(isReservedOrDerivedProxyChainName('DIRECT'), isTrue);
      expect(isReservedOrDerivedProxyChainName(' GLOBAL '), isTrue);
      expect(
        isReservedOrDerivedProxyChainName('${proxyChainDerivedPrefix}x'),
        isTrue,
      );
      expect(isReservedOrDerivedProxyChainName('MyChain'), isFalse);
    });

    test('validates testUrl, expectedStatus, and bounded ints', () {
      expect(isValidProxyChainTestUrl(''), isTrue);
      expect(
        isValidProxyChainTestUrl('https://cp.cloudflare.com/generate_204'),
        isTrue,
      );
      expect(isValidProxyChainTestUrl('ftp://example.com'), isFalse);
      expect(isValidProxyChainTestUrl('not-a-url'), isFalse);

      expect(isValidProxyChainExpectedStatus(''), isTrue);
      expect(isValidProxyChainExpectedStatus('204'), isTrue);
      expect(isValidProxyChainExpectedStatus('200-299/301/302-304'), isTrue);
      expect(isValidProxyChainExpectedStatus('200,204'), isTrue);
      expect(isValidProxyChainExpectedStatus('99'), isFalse);
      expect(isValidProxyChainExpectedStatus('300-200'), isFalse);
      expect(isValidProxyChainExpectedStatus('abc'), isFalse);

      expect(parseNonNegativeInt(' 30 '), 30);
      expect(parseNonNegativeInt('0'), 0);
      expect(parseNonNegativeInt('-1'), isNull);
      expect(parseNonNegativeInt('bad'), isNull);
    });

    test('skips wiping all chains on tiny unrelated notice subscription', () {
      const chain = ProxyChain(
        id: 1,
        profileId: 1,
        name: '链式A',
        relayNodes: ['relay-a'],
        landingNodes: ['exit-1'],
      );
      final result = reconcileProxyChains(
        chains: const [chain],
        availableProxyNames: const {'剩余流量: 0GB', '官网: example.com'},
      );
      expect(result.skippedEmptySubscription, isFalse);
      expect(result.skippedSuspiciousShrink, isTrue);
      expect(result.isSkipped, isTrue);
      expect(result.availableNodeCount, 2);
      expect(result.keptChains, [chain]);
      expect(result.removedChains, isEmpty);

      final forced = reconcileProxyChains(
        chains: const [chain],
        availableProxyNames: const {'new-a', 'new-b'},
        allowTinyReplace: true,
      );
      expect(forced.skippedSuspiciousShrink, isFalse);
      expect(forced.removedChains, [chain]);
    });
  });
}
