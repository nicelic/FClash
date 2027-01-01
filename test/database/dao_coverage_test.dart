import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database database;

  setUp(() {
    database = Database.memory();
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'profiles DAO round-trips fields, ordering, filenames, and setAll',
    () async {
      final first = Profile(
        id: 1,
        label: 'First',
        currentGroupName: 'Selector',
        url: 'https://first.example',
        lastUpdateDate: DateTime(2026, 1, 2),
        autoUpdateDuration: const Duration(hours: 6),
        subscriptionInfo: const SubscriptionInfo(
          upload: 1,
          download: 2,
          total: 3,
          expire: 4,
        ),
        autoUpdate: false,
        selectedMap: const {'Selector': 'Proxy'},
        unfoldSet: const {'Selector'},
        type: ProfileType.url,
        extendType: ExtendType.script,
        scriptId: 7,
        order: 1,
      );
      const second = Profile(
        id: 2,
        label: 'Second',
        autoUpdateDuration: Duration.zero,
        order: 0,
      );

      await database.profilesDao.putAll([first, second]);

      final profiles = await database.profilesDao.query().get();
      expect(profiles.map((profile) => profile.id), [2, 1]);
      expect(profiles.last, first);
      expect(await database.profilesDao.fileNames().get(), [
        '2.yaml',
        '1.yaml',
      ]);
      expect(await database.profiles.count.getSingle(), 2);

      final replacement = first.copyWith(label: 'Replaced', order: 0);
      await database.profilesDao.setAll([replacement]);

      expect(await database.profilesDao.query().get(), [replacement]);
      await database.profiles.removeById(1);
      expect(await database.profiles.count.getSingle(), 0);
    },
  );

  test('scripts, providers, icon sets, and icon records round-trip', () async {
    final script = Script(
      id: 1,
      label: 'Script',
      lastUpdateTime: DateTime(2026),
      url: 'https://example.com/a.js',
      order: 0,
    );
    await database.scriptsDao.put(script);
    expect(await database.scriptsDao.get(1).getSingleOrNull(), script);
    expect(await database.scriptsDao.fileNames().get(), ['1.js']);
    await database.scriptsDao.del(1);
    expect(await database.scriptsDao.ids().get(), isEmpty);

    const provider = ClashProvider(
      id: 2,
      label: 'Rules',
      url: 'https://example.com/rules.yaml',
      behavior: RuleProviderBehavior.domain,
      format: RuleProviderFormat.mrs,
      order: 0,
    );
    await database.clashProvidersDao.put(provider);
    expect(await database.clashProvidersDao.query().get(), [provider]);
    expect(await database.clashProvidersDao.fileNames().get(), [
      provider.fileName,
    ]);
    await database.clashProvidersDao.del(2);
    expect(await database.clashProvidersDao.query().get(), isEmpty);

    final iconSet = IconSet(
      id: 3,
      name: 'Icons',
      url: 'https://example.com/icons.json',
      icons: const [IconSetIcon(name: 'a.png', url: 'https://x.test/a.png')],
      lastUpdateTime: DateTime(2026),
      order: 0,
    );
    await database.iconSetsDao.put(iconSet);
    expect(await database.iconSetsDao.query().get(), [iconSet]);
    await database.iconSetsDao.del(3);
    expect(await database.iconSetsDao.query().get(), isEmpty);

    await database.iconRecordsDao.put('https://x.test/icon.png');
    expect(
      await database.iconRecordsDao.get('https://x.test/icon.png'),
      isNotNull,
    );
    expect(await database.iconRecordsDao.query('icon.png'), hasLength(1));
    await database.iconRecordsDao.del('https://x.test/icon.png');
    expect(await database.iconRecordsDao.query(''), isEmpty);
  });

  test(
    'rules, groups, custom proxies, dialers, chains, and overrides',
    () async {
      const profile = Profile(
        id: 1,
        type: ProfileType.custom,
        label: 'Custom',
        autoUpdateDuration: Duration.zero,
      );
      await database.profilesDao.put(profile);

      const rule = Rule(
        id: 10,
        profileId: 1,
        ruleAction: RuleAction.RULE_SET,
        ruleProvider: 'ads',
        ruleTarget: 'REJECT',
        order: 'a',
      );
      await database.rulesDao.putRule(rule, profileId: 1);
      await database.rulesDao.putDisabled(1, 10);
      expect(await database.rulesDao.queryDisabledRuleIds(1).get(), [10]);
      expect(await database.rulesDao.profileIdsUsingRuleProvider('ads'), {1});
      expect(
        await database.rulesDao.renameRuleProvider(
          [1],
          oldName: 'ads',
          newName: 'ads_v2',
        ),
        1,
      );
      await database.rulesDao.delDisabled(1, 10);
      expect(await database.rulesDao.queryAddedRules(1).get(), hasLength(1));
      await database.rulesDao.renameRuleTarget(
        1,
        oldName: 'REJECT',
        newName: 'DIRECT',
      );
      expect(await database.rulesDao.targetsNaming({'DIRECT'}), {
        1: {'DIRECT'},
      });

      const group = ProxyGroup(
        id: 20,
        profileId: 1,
        name: 'Select',
        type: GroupType.Selector,
        proxies: ['DIRECT'],
        use: ['provA'],
        order: 'a',
      );
      await database.proxyGroupsDao.put(group, profileId: 1);
      expect(await database.proxyGroupsDao.count(1).getSingle(), 1);
      expect(await database.proxyGroupsDao.names().get(), ['Select']);
      expect(await database.proxyGroupsDao.profileIdsUsing('provA'), {1});
      await database.proxyGroupsDao.renameUse(
        [1],
        oldName: 'provA',
        newName: 'provB',
      );
      expect((await database.proxyGroupsDao.query(1).get()).single.use, [
        'provB',
      ]);

      const proxy = CustomProxy(
        id: 30,
        definition: {'name': 'node-a', 'type': 'ss'},
        order: 'a',
        emptyOptions: {ProxyField.sni},
      );
      await database.customProxiesDao.put(proxy);
      await database.proxyDialersDao.set(1, 30, 'Select');
      expect(await database.proxyDialersDao.targetsNaming({'Select'}), {
        1: {'Select'},
      });
      await database.proxyDialersDao.renameTarget(
        1,
        oldName: 'Select',
        newName: 'Auto',
      );
      expect(
        (await database.proxyDialersDao.query(1).get()).single.target,
        'Auto',
      );

      const chain = ProxyChain(
        id: 40,
        profileId: 1,
        name: 'Chain',
        relayNodes: ['A'],
        extraRelayHops: [
          ['B'],
        ],
        landingNodes: ['C'],
        strategy: ProxyChainStrategy.urlTest,
        testUrl: 'https://example.com/204',
        interval: 300,
        timeout: 5000,
        maxFailedTimes: 3,
        lazy: true,
        tolerance: 50,
        expectedStatus: '204',
        order: 0,
      );
      await database.proxyChainsDao.put(chain);
      expect(await database.proxyChainsDao.queryAll().get(), [chain]);

      const override = ProtocolParamOverride(
        id: 50,
        profileId: 1,
        protocol: ProtocolParamType.hysteria2,
        values: {'alpn': 'h2'},
        fastOpen: true,
        zeroRtt: false,
        disableMtuDiscovery: false,
        order: 0,
      );
      await database.protocolParamOverridesDao.put(override);
      expect(await database.protocolParamOverridesDao.queryAll().get(), [
        override,
      ]);

      await database.restore(
        [profile],
        const [],
        const [],
        const [],
        const [],
        isOverride: true,
      );
      expect(await database.proxyChainsDao.queryAll().get(), isEmpty);
      await database.deleteProfile(1);
      expect(await database.profiles.count.getSingle(), 0);
    },
  );
}
