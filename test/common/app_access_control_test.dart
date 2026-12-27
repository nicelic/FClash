import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  const baseGroups = <Map<String, dynamic>>[
    {
      'name': '节点选择',
      'type': 'select',
      'proxies': ['HK-1', 'JP-1', 'DIRECT'],
    },
    {
      'name': 'AI服务',
      'type': 'select',
      'proxies': ['US-1', 'JP-1'],
    },
    {
      'name': '国内直连',
      'type': 'select',
      'proxies': ['DIRECT'],
    },
    {
      'name': '广告拦截',
      'type': 'select',
      'proxies': ['REJECT'],
    },
    {
      'name': '混合国内组',
      'type': 'select',
      'proxies': ['DIRECT', 'HK-1'],
    },
  ];
  const baseProxies = ['HK-1', 'JP-1', 'US-1'];

  group('resolveProxyFallbackGroup', () {
    test('keeps valid manual selection locked even if MATCH differs', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
        rules: const ['DOMAIN-SUFFIX,openai.com,AI服务', 'MATCH,节点选择'],
        manualGroup: 'AI服务',
      );
      expect(res.group, 'AI服务');
      expect(res.source, ProxyFallbackSource.manual);
      expect(res.previousManualGroup, isNull);
    });

    test('auto replaces stale manual selection instead of failing', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
        rules: const ['MATCH,节点选择'],
        manualGroup: '旧节点选择',
      );
      expect(res.group, '节点选择');
      expect(res.source, ProxyFallbackSource.autoReplaced);
      expect(res.previousManualGroup, '旧节点选择');
    });

    test('handles MATCH,DIRECT whitelist profile via rule frequency', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
        rules: const [
          'DOMAIN-SUFFIX,google.com,节点选择',
          'DOMAIN-SUFFIX,youtube.com,节点选择',
          'DOMAIN-SUFFIX,openai.com,AI服务',
          'RULE-SET,geoip-cn,DIRECT,no-resolve',
          'MATCH,DIRECT',
        ],
      );
      expect(res.group, '节点选择');
      expect(res.source, ProxyFallbackSource.auto);
    });

    test('ignores pure direct/reject/GLOBAL groups in auto detection', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '直连选择',
            'type': 'select',
            'proxies': ['DIRECT'],
          },
          {
            'name': '广告选择',
            'type': 'select',
            'proxies': ['REJECT'],
          },
          {
            'name': 'ProxyMain',
            'type': 'select',
            'proxies': ['NodeA'],
          },
        ],
        proxyNames: const ['NodeA'],
        rules: const ['MATCH,DIRECT'],
        overrideMatchTarget: 'GLOBAL',
      );
      expect(res.group, 'ProxyMain');
      expect(res.source, ProxyFallbackSource.auto);
    });

    test('reports none when no usable proxy target exists', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '仅直连',
            'type': 'select',
            'proxies': ['DIRECT'],
          },
        ],
        proxyNames: const [],
        rules: const ['MATCH,DIRECT'],
        manualGroup: '已删除分组',
      );
      expect(res.group, isNull);
      expect(res.source, ProxyFallbackSource.none);
      expect(res.previousManualGroup, '已删除分组');
      expect(res.needsSelection, isTrue);
    });
  });

  group('buildAppAccessControlRules', () {
    test('orders REJECT, DIRECT, SUB-RULE and rewrites direct targets', () {
      const config = AppAccessControlConfig(
        enable: true,
        keepPrivateDirect: true,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(
              id: r'c:\program files (x86)\app\proxy.exe',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processPath,
              processName: 'proxy.exe',
              processPath: r'C:\Program Files (x86)\App\proxy.exe',
            ),
            AppAccessRule(
              id: r'c:\tools\direct.exe',
              action: AppAccessAction.direct,
              matchType: AppAccessMatchType.processPath,
              processName: 'direct.exe',
              processPath: r'C:\Tools\direct.exe',
            ),
            AppAccessRule(
              id: 'blocked.exe',
              action: AppAccessAction.reject,
              matchType: AppAccessMatchType.processName,
              processName: 'blocked.exe',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'windows',
        effectiveRules: const [
          'DOMAIN-SUFFIX,openai.com,AI服务',
          'RULE-SET,geoip-cn,DIRECT,no-resolve',
          'RULE-SET,geoip-private,DIRECT,no-resolve',
          'RULE-SET,geosite-private,DIRECT',
          'RULE-SET,geosite-cn,国内直连',
          'DOMAIN-SUFFIX,ads.example,广告拦截',
          'DOMAIN-SUFFIX,mix.example,混合国内组',
          'IP-CIDR,192.168.1.0/24,DIRECT,no-resolve',
          'MATCH,DIRECT',
        ],
        existingSubRules: const {},
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
      );

      expect(built.prependRules, [
        'PROCESS-NAME,blocked.exe,REJECT',
        r'PROCESS-PATH,C:\Tools\direct.exe,DIRECT',
        r'SUB-RULE,(PROCESS-PATH,C:\Program Files (x86)\App\proxy.exe),flclash_force_proxy',
      ]);
      expect(built.subRules['flclash_force_proxy'], [
        'DOMAIN-SUFFIX,openai.com,AI服务',
        'RULE-SET,geoip-cn,节点选择,no-resolve',
        'RULE-SET,geoip-private,DIRECT,no-resolve',
        'RULE-SET,geosite-private,DIRECT',
        'RULE-SET,geosite-cn,节点选择',
        'DOMAIN-SUFFIX,ads.example,广告拦截',
        'DOMAIN-SUFFIX,mix.example,混合国内组',
        'IP-CIDR,192.168.1.0/24,DIRECT,no-resolve',
        'MATCH,节点选择',
      ]);
    });

    test('rewrites private direct rules when keepPrivateDirect is false', () {
      const config = AppAccessControlConfig(
        enable: true,
        keepPrivateDirect: false,
        rulesByPlatform: {
          'android': [
            AppAccessRule(
              id: 'com.example.app',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processName,
              processName: 'com.example.app',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'android',
        effectiveRules: const [
          'GEOIP,private,DIRECT,no-resolve',
          'IP-CIDR,10.0.0.0/8,DIRECT',
          'IP-CIDR6,::1/128,DIRECT',
        ],
        existingSubRules: const {},
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
      );
      expect(built.subRules['flclash_force_proxy'], [
        'GEOIP,private,节点选择,no-resolve',
        'IP-CIDR,10.0.0.0/8,节点选择',
        'IP-CIDR6,::1/128,节点选择',
        'MATCH,节点选择',
      ]);
    });

    test('keeps REJECT and DIRECT active when no proxy group exists', () {
      const config = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'android': [
            AppAccessRule(
              id: 'com.example.block',
              action: AppAccessAction.reject,
              matchType: AppAccessMatchType.processName,
              processName: 'com.example.block',
            ),
            AppAccessRule(
              id: 'com.example.direct',
              action: AppAccessAction.direct,
              matchType: AppAccessMatchType.processName,
              processName: 'com.example.direct',
            ),
            AppAccessRule(
              id: 'com.example.proxy',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processName,
              processName: 'com.example.proxy',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'android',
        effectiveRules: const ['MATCH,DIRECT'],
        existingSubRules: const {},
        proxyGroupDefs: const [],
        proxyNames: const [],
      );
      expect(built.prependRules, [
        'PROCESS-NAME,com.example.block,REJECT',
        'PROCESS-NAME,com.example.direct,DIRECT',
      ]);
      expect(built.subRules, isEmpty);
      expect(built.resolution.needsSelection, isTrue);
    });

    test('clones nested SUB-RULE and avoids name collision', () {
      const config = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'linux': [
            AppAccessRule(
              id: '/usr/bin/curl',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processPath,
              processName: 'curl',
              processPath: '/usr/bin/curl',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'linux',
        effectiveRules: const ['SUB-RULE,(NETWORK,UDP),nested', 'MATCH,节点选择'],
        existingSubRules: const {
          'flclash_force_proxy': ['MATCH,DIRECT'],
          'nested': [
            'DOMAIN-SUFFIX,cn,DIRECT',
            'SUB-RULE,(NETWORK,TCP),nested',
          ],
        },
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
      );
      expect(built.prependRules, const [
        'SUB-RULE,(PROCESS-PATH,/usr/bin/curl),flclash_force_proxy_1',
      ]);
      expect(built.subRules['flclash_force_proxy_1'], const [
        'SUB-RULE,(NETWORK,UDP),flclash_force_proxy_1__nested',
        'MATCH,节点选择',
      ]);
      expect(built.subRules['flclash_force_proxy_1__nested'], const [
        'DOMAIN-SUFFIX,cn,节点选择',
        'SUB-RULE,(NETWORK,TCP),flclash_force_proxy_1__nested',
      ]);
    });

    test('escapes unbalanced parentheses inside SUB-RULE process matcher', () {
      const config = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(
              id: 'weird(app.exe',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processPath,
              processName: 'weird(app.exe',
              processPath: r'C:\Apps\weird(app.exe',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'windows',
        effectiveRules: const ['MATCH,节点选择'],
        existingSubRules: const {},
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
      );
      expect(
        built.prependRules.single,
        startsWith('SUB-RULE,(PROCESS-PATH-REGEX,'),
      );
      expect(built.prependRules.single, endsWith('),flclash_force_proxy'));
    });

    test(
      'makeRealProfileTask prepends rules even when custom rules override',
      () async {
        final result = await makeRealProfileTask(
          const MakeRealProfileState(
            profilesPath: '/tmp/profiles',
            profileId: 1,
            rawConfig: {
              'proxies': [
                {'name': 'HK-1', 'type': 'ss'},
              ],
              'proxy-groups': [
                {
                  'name': '节点选择',
                  'type': 'select',
                  'proxies': ['HK-1', 'DIRECT'],
                },
              ],
              'rules': ['MATCH,DIRECT'],
            },
            realPatchConfig: defaultClashConfig,
            appendSystemDns: false,
            proxyGroups: [],
            rules: [Rule(ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT')],
            addedRules: [],
            defaultUA: 'FlClash',
            appAccessControlConfig: AppAccessControlConfig(
              enable: true,
              rulesByPlatform: {
                'android': [
                  AppAccessRule(
                    id: 'com.example.reject',
                    action: AppAccessAction.reject,
                    matchType: AppAccessMatchType.processName,
                    processName: 'com.example.reject',
                  ),
                  AppAccessRule(
                    id: 'com.example.proxy',
                    action: AppAccessAction.proxy,
                    matchType: AppAccessMatchType.processName,
                    processName: 'com.example.proxy',
                  ),
                ],
              },
            ),
            accessControlPlatformKey: 'android',
          ),
        );
        final decoded = loadYaml(result.yaml) as YamlMap;
        final rules = (decoded['rules'] as YamlList).cast<String>().toList();
        expect(rules.take(2).toList(), [
          'PROCESS-NAME,com.example.reject,REJECT',
          'SUB-RULE,(PROCESS-NAME,com.example.proxy),flclash_force_proxy',
        ]);
        final subRules = decoded['sub-rules'] as YamlMap;
        expect(
          (subRules['flclash_force_proxy'] as YamlList).cast<String>().toList(),
          ['MATCH,节点选择'],
        );
      },
    );
  });

  group('helpers', () {
    test('mergeFromBackup keeps local rules for other platforms', () {
      const local = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'android': [
            AppAccessRule(id: 'com.local.app', action: AppAccessAction.reject),
          ],
        },
      );
      const backup = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(id: r'c:\app.exe', action: AppAccessAction.direct),
          ],
        },
      );
      final merged = local.mergeFromBackup(backup);
      expect(merged.rulesFor('android').map((e) => e.id), ['com.local.app']);
      expect(merged.rulesFor('windows').map((e) => e.id), [r'c:\app.exe']);
    });

    test('normalizeProcessKey folds case on Windows only', () {
      expect(
        normalizeProcessKey(
          process: 'Edge.EXE',
          processPath: r'C:\Program Files\Edge.EXE',
          isWindows: true,
        ),
        r'c:\program files\edge.exe',
      );
      expect(
        normalizeProcessKey(
          process: 'Curl',
          processPath: '/usr/bin/Curl',
          isWindows: false,
        ),
        '/usr/bin/Curl',
      );
    });

    test('isPrivateDirectRule detects private cidrs and rule sets', () {
      expect(isPrivateDirectRule('GEOIP,private,DIRECT,no-resolve'), isTrue);
      expect(
        isPrivateDirectRule('RULE-SET,geoip-private,DIRECT,no-resolve'),
        isTrue,
      );
      expect(isPrivateDirectRule('RULE-SET,geosite-private,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,local,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,local-lan,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,rfc1918,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,bogon,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,private-cdn,DIRECT'), isFalse);
      expect(isPrivateDirectRule('RULE-SET,local-dns,DIRECT'), isFalse);
      expect(isPrivateDirectRule('RULE-SET,my-private-pt,DIRECT'), isFalse);
      expect(isPrivateDirectRule('RULE-SET,local-media,DIRECT'), isFalse);
      expect(isPrivateDirectRule('IP-CIDR,192.168.10.0/24,DIRECT'), isTrue);
      expect(isPrivateDirectRule('IP-CIDR,255.255.255.255/32,DIRECT'), isTrue);
      expect(isPrivateDirectRule('IP-CIDR,1.1.1.1/32,DIRECT'), isFalse);
      expect(isPrivateDirectRule('IP-CIDR6,::/128,DIRECT'), isTrue);
      expect(isPrivateDirectRule('DOMAIN-SUFFIX,localhost,DIRECT'), isTrue);
      expect(isPrivateDirectRule('RULE-SET,geoip-cn,DIRECT'), isFalse);
    });

    test(
      'mergeFromBackup preserves local flags when current platform is absent',
      () {
        const local = AppAccessControlConfig(
          enable: true,
          keepPrivateDirect: false,
          rulesByPlatform: {
            'android': [
              AppAccessRule(id: 'com.local.app', action: AppAccessAction.proxy),
            ],
          },
        );
        const desktopBackup = AppAccessControlConfig(
          enable: false,
          keepPrivateDirect: true,
          rulesByPlatform: {
            'windows': [
              AppAccessRule(id: r'c:\app.exe', action: AppAccessAction.direct),
            ],
            'android': [],
          },
        );
        final merged = local.mergeFromBackup(
          desktopBackup,
          currentPlatformKey: 'android',
        );
        expect(merged.enable, isTrue);
        expect(merged.keepPrivateDirect, isFalse);
        expect(merged.rulesFor('android').map((e) => e.id), ['com.local.app']);
        expect(merged.rulesFor('windows').map((e) => e.id), [r'c:\app.exe']);
      },
    );

    test(
      'findMatchingRule matches processName rule when queried with path',
      () {
        const config = AppAccessControlConfig(
          enable: true,
          rulesByPlatform: {
            'windows': [
              AppAccessRule(
                id: 'msedge.exe',
                action: AppAccessAction.reject,
                matchType: AppAccessMatchType.processName,
                processName: 'msedge.exe',
              ),
            ],
          },
        );
        final matched = config.findMatchingRule(
          'windows',
          processName: 'MSEdge.EXE',
          processPath: r'C:\Program Files (x86)\Microsoft\Edge\msedge.exe',
          isWindows: true,
        );
        expect(matched?.id, 'msedge.exe');
        expect(matched?.action, AppAccessAction.reject);

        final withPathRule = config.withRule(
          'windows',
          const AppAccessRule(
            id: r'c:\program files (x86)\microsoft\edge\msedge.exe',
            action: AppAccessAction.proxy,
            matchType: AppAccessMatchType.processPath,
            processName: 'msedge.exe',
            processPath: r'C:\Program Files (x86)\Microsoft\Edge\msedge.exe',
          ),
        );
        final preferred = withPathRule.findMatchingRule(
          'windows',
          processName: 'msedge.exe',
          processPath: r'C:\Program Files (x86)\Microsoft\Edge\msedge.exe',
          isWindows: true,
        );
        expect(
          preferred?.id,
          r'c:\program files (x86)\microsoft\edge\msedge.exe',
        );
        expect(preferred?.action, AppAccessAction.proxy);
      },
    );
  });

  group('smart ZH/EN fallback detection', () {
    test('strips emoji, flags, brackets, and fullwidth characters', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '🎯 全球直连',
            'type': 'select',
            'proxies': ['DIRECT'],
          },
          {
            'name': '🛑 广告拦截',
            'type': 'select',
            'proxies': ['REJECT'],
          },
          {
            'name': '🇭🇰 香港节点',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': '💬 OpenAI / ChatGPT',
            'type': 'select',
            'proxies': ['US-1'],
          },
          {
            'name': '【🚀】Ｐｒｏｘｙ · Select',
            'type': 'select',
            'proxies': ['HK-1', 'US-1'],
          },
        ],
        proxyNames: const ['HK-1', 'US-1'],
        rules: const ['MATCH,DIRECT'],
      );
      expect(res.group, '【🚀】Ｐｒｏｘｙ · Select');
    });

    test('handles Traditional Chinese spaced group names', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '🐟 漏網之魚',
            'type': 'select',
            'proxies': ['🔰 節 點 選 擇', 'DIRECT'],
          },
          {
            'name': '♻️ 自動選擇',
            'type': 'url-test',
            'proxies': ['HK-1', 'JP-1'],
          },
          {
            'name': '🔰 節 點 選 擇',
            'type': 'select',
            'proxies': ['♻️ 自動選擇', 'HK-1', 'JP-1'],
          },
        ],
        proxyNames: const ['HK-1', 'JP-1'],
        rules: const ['MATCH,DIRECT'],
      );
      expect(res.group, '🔰 節 點 選 擇');
    });

    test('specialty or region groups with many rules cannot beat selector', () {
      final rules = <String>[
        for (var i = 0; i < 40; i++) 'DOMAIN-SUFFIX,tg$i.example,📲 电报消息',
        for (var i = 0; i < 35; i++) 'DOMAIN-SUFFIX,hk$i.example,🇭🇰 香港节点',
        'DOMAIN-SUFFIX,example.com,🚀 节点选择',
        'MATCH,DIRECT',
      ];
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '📲 电报消息',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': '🇭🇰 香港节点',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': '🚀 节点选择',
            'type': 'select',
            'proxies': ['HK-1', 'JP-1', 'DIRECT'],
          },
        ],
        proxyNames: const ['HK-1', 'JP-1'],
        rules: rules,
      );
      expect(res.group, '🚀 节点选择');
    });

    test('avoids word-boundary false positives in English group names', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': 'DomainRules',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': 'AddressList',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': 'Automotive',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': 'My-Proxy',
            'type': 'select',
            'proxies': ['HK-1', 'JP-1'],
          },
        ],
        proxyNames: const ['HK-1', 'JP-1'],
        rules: const ['MATCH,DIRECT'],
      );
      expect(res.group, 'My-Proxy');
    });

    test('avoids direct-first mixed MATCH group and rewrites MATCH rule', () {
      const groups = <Map<String, dynamic>>[
        {
          'name': '🐟 漏网之鱼',
          'type': 'select',
          'proxies': ['DIRECT', '🚀 节点选择'],
        },
        {
          'name': '🚀 节点选择',
          'type': 'select',
          'proxies': ['HK-1', 'JP-1'],
        },
        {
          'name': '特殊分流',
          'type': 'select',
          'proxies': ['DIRECT', 'REJECT'],
        },
        {'name': '空分组', 'type': 'select', 'proxies': <String>[]},
      ];
      expect(
        listUsableProxyFallbackCandidates(
          proxyGroupDefs: groups,
          proxyNames: const ['HK-1', 'JP-1'],
        ),
        isNot(anyOf(contains('特殊分流'), contains('空分组'))),
      );

      final built = buildAppAccessControlRules(
        config: const AppAccessControlConfig(
          enable: true,
          rulesByPlatform: {
            'windows': [
              AppAccessRule(
                id: 'app.exe',
                action: AppAccessAction.proxy,
                matchType: AppAccessMatchType.processName,
                processName: 'app.exe',
              ),
            ],
          },
        ),
        platformKey: 'windows',
        effectiveRules: const ['MATCH,🐟 漏网之鱼'],
        existingSubRules: const {},
        proxyGroupDefs: groups,
        proxyNames: const ['HK-1', 'JP-1'],
      );
      expect(built.resolution.group, '🚀 节点选择');
      expect(built.subRules['flclash_force_proxy'], ['MATCH,🚀 节点选择']);
    });

    test('prefers auto selector over single region when main is missing', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '🇭🇰 香港节点',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': '♻️ 自动选择',
            'type': 'url-test',
            'proxies': ['HK-1', 'JP-1'],
          },
        ],
        proxyNames: const ['HK-1', 'JP-1'],
        rules: const ['MATCH,DIRECT'],
      );
      expect(res.group, '♻️ 自动选择');
    });

    test('computes autoFallbackGroup even when manual lock is active', () {
      final built = buildAppAccessControlRules(
        config: const AppAccessControlConfig(enable: true),
        platformKey: 'windows',
        effectiveRules: const ['MATCH,DIRECT'],
        existingSubRules: const {},
        proxyGroupDefs: baseGroups,
        proxyNames: baseProxies,
        manualGroup: 'AI服务',
      );
      expect(built.resolution.group, 'AI服务');
      expect(built.resolution.source, ProxyFallbackSource.manual);
      expect(built.autoFallbackGroup, '节点选择');
      expect(built.candidates, containsAll(['节点选择', 'AI服务', '混合国内组']));
      expect(built.candidates, isNot(contains('国内直连')));
      expect(built.candidates, isNot(contains('广告拦截')));
    });

    test('does not penalize Home-Proxy or Main-Line or All-in-One', () {
      final res = resolveProxyFallbackGroup(
        proxyGroupDefs: const [
          {
            'name': '🇺🇸 US-Select',
            'type': 'select',
            'proxies': ['US-1'],
          },
          {
            'name': 'All-in-One',
            'type': 'select',
            'proxies': ['HK-1'],
          },
          {
            'name': 'Home-Proxy',
            'type': 'select',
            'proxies': ['HK-1', 'US-1'],
          },
        ],
        proxyNames: const ['HK-1', 'US-1'],
        rules: const ['MATCH,DIRECT'],
      );
      expect(res.group, 'Home-Proxy');
    });
  });

  group('pause and reset helpers', () {
    test('isEffective is true only when enabled and not paused', () {
      expect(
        const AppAccessControlConfig(enable: false, paused: false).isEffective,
        isFalse,
      );
      expect(
        const AppAccessControlConfig(enable: true, paused: false).isEffective,
        isTrue,
      );
      expect(
        const AppAccessControlConfig(enable: true, paused: true).isEffective,
        isFalse,
      );
      expect(
        const AppAccessControlConfig(enable: false, paused: true).isEffective,
        isFalse,
      );
    });

    test('buildAppAccessControlRules emits no rules when paused', () {
      const config = AppAccessControlConfig(
        enable: true,
        paused: true,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(
              id: r'c:\app.exe',
              action: AppAccessAction.reject,
              processName: 'app.exe',
              processPath: r'C:\app.exe',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'windows',
        effectiveRules: const ['MATCH,DIRECT'],
        existingSubRules: const {},
        proxyGroupDefs: const [],
        proxyNames: const [],
      );
      expect(built.prependRules, isEmpty);
      expect(built.subRules, isEmpty);
    });

    test('withoutRulesFor clears only the requested platform', () {
      const config = AppAccessControlConfig(
        enable: true,
        paused: true,
        keepPrivateDirect: false,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(id: r'c:\app.exe', action: AppAccessAction.reject),
          ],
          'android': [
            AppAccessRule(id: 'com.example.app', action: AppAccessAction.proxy),
          ],
        },
      );
      final reset = config.withoutRulesFor('windows');
      expect(reset.enable, isTrue);
      expect(reset.paused, isTrue);
      expect(reset.keepPrivateDirect, isFalse);
      expect(reset.rulesFor('windows'), isEmpty);
      expect(reset.rulesByPlatform.containsKey('windows'), isFalse);
      expect(reset.rulesFor('android').map((e) => e.id), ['com.example.app']);
    });

    test('mergeFromBackup syncs paused only when platform rules exist', () {
      const local = AppAccessControlConfig(
        enable: true,
        paused: true,
        rulesByPlatform: {
          'android': [
            AppAccessRule(id: 'com.local.app', action: AppAccessAction.proxy),
          ],
        },
      );
      const desktopBackup = AppAccessControlConfig(
        enable: true,
        paused: false,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(id: r'c:\app.exe', action: AppAccessAction.direct),
          ],
        },
      );
      final mergedWithoutCurrent = local.mergeFromBackup(
        desktopBackup,
        currentPlatformKey: 'android',
      );
      expect(mergedWithoutCurrent.paused, isTrue);
      final mergedWithCurrent = local.mergeFromBackup(
        desktopBackup,
        currentPlatformKey: 'windows',
      );
      expect(mergedWithCurrent.paused, isFalse);
    });

    test('safeFromJson defaults paused to false for legacy configs', () {
      final decoded = AppAccessControlConfig.safeFromJson({
        'enable': true,
        'keepPrivateDirect': false,
        'rulesByPlatform': {},
      });
      expect(decoded.enable, isTrue);
      expect(decoded.paused, isFalse);
      expect(decoded.keepPrivateDirect, isFalse);
    });

    test('processKeyForRuleMatching extracts basename for processName', () {
      expect(
        processKeyForRuleMatching(
          process: '',
          processPath: r'C:\Program Files\Demo\App.EXE',
          matchType: AppAccessMatchType.processName,
          isWindows: true,
        ),
        'app.exe',
      );
      expect(
        processKeyForRuleMatching(
          process: '',
          processPath: '/usr/bin/DemoApp',
          matchType: AppAccessMatchType.processName,
          isWindows: false,
        ),
        'DemoApp',
      );
      expect(
        processKeyForRuleMatching(
          process: 'app.exe',
          processPath: '',
          matchType: AppAccessMatchType.processPath,
          isWindows: true,
        ),
        'app.exe',
      );
    });

    test('effectiveAppAccessMatchType falls back on empty path', () {
      const noPathRule = AppAccessRule(
        id: 'curl.exe',
        action: AppAccessAction.reject,
        matchType: AppAccessMatchType.processPath,
        processName: 'curl.exe',
      );
      expect(
        effectiveAppAccessMatchType(noPathRule),
        AppAccessMatchType.processName,
      );
      expect(
        resolveAppAccessCloseTarget(noPathRule, isWindows: true),
        (
          matchType: AppAccessMatchType.processName,
          targetKey: 'curl.exe',
          isWindows: true,
        ),
      );
      expect(
        resolveAppAccessCloseTarget(
          const AppAccessRule(id: 'empty', action: AppAccessAction.reject),
          isWindows: true,
        ),
        isNull,
      );
    });

    test('buildAppAccessControlRules uses basename for processName', () {
      const config = AppAccessControlConfig(
        enable: true,
        rulesByPlatform: {
          'windows': [
            AppAccessRule(
              id: 'app.exe',
              action: AppAccessAction.reject,
              matchType: AppAccessMatchType.processName,
              processPath: r'C:\Tools\App.exe',
            ),
          ],
        },
      );
      final built = buildAppAccessControlRules(
        config: config,
        platformKey: 'windows',
        effectiveRules: const ['MATCH,DIRECT'],
        existingSubRules: const {},
        proxyGroupDefs: const [],
        proxyNames: const [],
      );
      expect(built.prependRules, ['PROCESS-NAME,App.exe,REJECT']);
    });

    test('selectMatchingConnectionIds deduplicates and skips empty ids', () {
      final now = DateTime.utc(2026);
      TrackerInfo conn(String id, {String process = '', String path = ''}) =>
          TrackerInfo(
            id: id,
            start: now,
            metadata: Metadata(process: process, processPath: path),
            chains: const ['DIRECT'],
            rule: 'MATCH',
            rulePayload: '',
          );
      final connections = [
        conn('', process: 'app.exe', path: r'C:\Tools\App.exe'),
        conn('c1', process: 'App.EXE', path: r'C:\Tools\App.EXE'),
        conn('c2', process: '', path: r'C:\Other\app.exe'),
        conn('c3', process: 'other.exe', path: r'C:\Other\other.exe'),
        conn('c4', process: '', path: r'C:\Tools\app.exe'),
      ];
      final targets = [
        resolveAppAccessCloseTarget(
          const AppAccessRule(
            id: r'c:\tools\app.exe',
            action: AppAccessAction.reject,
            matchType: AppAccessMatchType.processPath,
            processName: 'App.exe',
            processPath: r'C:\Tools\App.exe',
          ),
          isWindows: true,
        )!,
        resolveAppAccessCloseTarget(
          const AppAccessRule(
            id: 'app.exe',
            action: AppAccessAction.direct,
            matchType: AppAccessMatchType.processName,
            processName: 'app.exe',
          ),
          isWindows: true,
        )!,
      ];
      expect(
        selectMatchingConnectionIds(connections, targets),
        ['c1', 'c2', 'c4'],
      );
    });
  });
}
