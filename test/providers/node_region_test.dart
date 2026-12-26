import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_profiles.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _FakeNodeRegionCacheStore extends NodeRegionCacheStore {
  _FakeNodeRegionCacheStore({Map<String, NodeRegionEntry>? initial})
    : _initial = initial ?? <String, NodeRegionEntry>{};

  final Map<String, NodeRegionEntry> _initial;
  final List<Map<String, NodeRegionEntry>> saved = [];

  @override
  Future<LinkedHashMap<String, NodeRegionEntry>> load() async {
    return LinkedHashMap<String, NodeRegionEntry>.of(_initial);
  }

  @override
  Future<void> save(Map<String, NodeRegionEntry> snapshot) async {
    saved.add(snapshot);
  }
}

class _DelayedNodeRegionCacheStore extends NodeRegionCacheStore {
  _DelayedNodeRegionCacheStore(this.initial, this.gate);

  final LinkedHashMap<String, NodeRegionEntry> initial;
  final Completer<void> gate;
  final List<Map<String, NodeRegionEntry>> saved = [];

  @override
  Future<LinkedHashMap<String, NodeRegionEntry>> load() async {
    await gate.future;
    return LinkedHashMap<String, NodeRegionEntry>.of(initial);
  }

  @override
  Future<void> save(Map<String, NodeRegionEntry> snapshot) async {
    saved.add(snapshot);
  }
}

OutboundIpResult _traceResult(String url, String ip, String loc) =>
    OutboundIpResult(url: url, body: 'ip=$ip\nloc=$loc\n');

OutboundIpResult _countryIsResult(String ip, String country) =>
    OutboundIpResult(
      url: nodeRegionSources[1],
      body: '{"ip":"$ip","country":"$country"}',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockCoreHandlerInterface core;

  setUpAll(() {
    registerFallbackValue(const OutboundIpParams(timeout: 6000));
  });

  setUp(() => core = _MockCoreHandlerInterface());

  ProviderContainer buildContainer({
    Profile? profile,
    NodeRegionCacheStore? store,
    DateTime Function()? clock,
    bool initialized = true,
  }) {
    final activeProfile =
        profile ?? const Profile(id: 1, autoUpdateDuration: Duration.zero);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        profilesProvider.overrideWith(() => TestProfiles([activeProfile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => activeProfile.id),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        initProvider.overrideWithBuild((_, _) => initialized),
        nodeRegionCacheStoreProvider.overrideWithValue(
          store ?? _FakeNodeRegionCacheStore(),
        ),
        if (clock != null) nodeRegionClockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('normalizeRegionCode', () {
    test('accepts alpha-2 codes and rejects unknown or invalid values', () {
      expect(normalizeRegionCode('sg'), 'SG');
      expect(normalizeRegionCode('HKG'), 'HK');
      expect(normalizeRegionCode('XX'), isNull);
      expect(normalizeRegionCode('ZZ'), isNull);
      expect(normalizeRegionCode('T1'), isNull);
      expect(normalizeRegionCode(''), isNull);
      expect(normalizeRegionCode(null), isNull);
    });
  });

  group('mergeNodeIps', () {
    test('deduplicates canonical IPv6/v4-mapped forms and caps at 20', () {
      final existing = [
        '2001:0DB8::1',
        '1.1.1.1',
        for (var i = 1; i <= 25; i++) '203.0.113.$i',
      ];
      final merged = mergeNodeIps(existing, [
        '2001:db8::1',
        '::ffff:1.1.1.1',
        '8.8.8.8',
      ]);

      expect(merged, hasLength(nodeRegionMaxIps));
      expect(merged.take(3), ['2001:db8::1', '::ffff:1.1.1.1', '8.8.8.8']);
    });
  });

  group('NodeRegionCacheStore', () {
    test('persists entries, reads legacy strings, and evicts oldest', () async {
      final dir = await Directory.systemTemp.createTemp('node_region_test_');
      addTearDown(() async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      });
      final store = NodeRegionCacheStore(
        directoryLoader: () async => dir,
        maxEntries: 3,
      );

      final file = File(
        '${dir.path}${Platform.pathSeparator}node_region_cache.json',
      );
      await file.writeAsString(
        '{"1\\u0000A":"hk",'
        '"1\\u0000B":{"code":"JP","ips":["1.1.1.1","127.0.0.1"]}}',
      );
      final legacyLoaded = await store.load();
      expect(legacyLoaded, {
        nodeRegionKey(1, 'A'): NodeRegionEntry(countryCode: 'HK'),
        nodeRegionKey(1, 'B'): NodeRegionEntry(
          countryCode: 'JP',
          ips: const ['1.1.1.1'],
        ),
      });

      await store.save({
        nodeRegionKey(1, 'A'): NodeRegionEntry(countryCode: 'HK'),
        nodeRegionKey(1, 'B'): NodeRegionEntry(
          countryCode: 'JP',
          ips: const ['1.1.1.1'],
        ),
        nodeRegionKey(1, 'C'): NodeRegionEntry(
          countryCode: 'SG',
          ips: const ['8.8.8.8', '2001:db8::1'],
        ),
        nodeRegionKey(1, 'D'): NodeRegionEntry(countryCode: 'US'),
        'bad-key': NodeRegionEntry(countryCode: 'US'),
        nodeRegionKey(1, 'E'): NodeRegionEntry(countryCode: 'XX'),
      });

      final loaded = await store.load();
      expect(loaded, {
        nodeRegionKey(1, 'B'): NodeRegionEntry(
          countryCode: 'JP',
          ips: const ['1.1.1.1'],
        ),
        nodeRegionKey(1, 'C'): NodeRegionEntry(
          countryCode: 'SG',
          ips: const ['8.8.8.8', '2001:db8::1'],
        ),
        nodeRegionKey(1, 'D'): NodeRegionEntry(countryCode: 'US'),
      });
    });

    test('returns empty map when cache file is corrupt', () async {
      final dir = await Directory.systemTemp.createTemp('node_region_bad_');
      addTearDown(() async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      });
      final file = File(
        '${dir.path}${Platform.pathSeparator}node_region_cache.json',
      );
      await file.writeAsString('{broken');
      final store = NodeRegionCacheStore(directoryLoader: () async => dir);

      expect(await store.load(), isEmpty);
    });
  });

  group('NodeRegionStore', () {
    test('probes dual-stack IPv4 and IPv6 and falls back for geo', () async {
      final requestedUrls = <List<String>>[];
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params = invocation.positionalArguments.first as OutboundIpParams;
        requestedUrls.add(params.urls);
        final url = params.urls.single;
        if (params.proxyName == 'dual-stack') {
          if (url == nodeRegionIpv4Sources.first) {
            return _traceResult(url, '1.2.3.4', 'SG');
          }
          if (url == nodeRegionIpv6Sources.first) {
            return _traceResult(url, '2001:db8::1', 'SG');
          }
        }
        if (params.proxyName == 'ip-only-fallback') {
          if (url == nodeRegionIpv4Sources.first) {
            return const OutboundIpResult(error: 'failed');
          }
          if (url == nodeRegionIpv4Sources[1]) {
            return OutboundIpResult(url: url, body: '5.6.7.8\n');
          }
          if (url == nodeRegionIpv6Sources.first) {
            return const OutboundIpResult(error: 'timeout');
          }
          if (url == nodeRegionSources.first) {
            return const OutboundIpResult(error: 'failed');
          }
          if (url == nodeRegionSources[1]) {
            return _countryIsResult('5.6.7.8', 'jp');
          }
        }
        return const OutboundIpResult(error: 'timeout');
      });

      final container = buildContainer();
      container
          .read(nodeRegionProvider.notifier)
          .enqueue(
            profileId: 1,
            targets: const [
              (name: 'dual-stack', type: 'Shadowsocks'),
              (name: 'ip-only-fallback', type: 'Hysteria2'),
              (name: 'reject-node', type: 'Reject'),
            ],
          );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 100),
      );

      expect(requestedUrls.every((urls) => urls.length == 1), isTrue);
      final state = container.read(nodeRegionProvider);
      expect(
        state[nodeRegionKey(1, 'dual-stack')],
        NodeRegionEntry(
          countryCode: 'SG',
          ips: const ['1.2.3.4', '2001:db8::1'],
        ),
      );
      expect(
        state[nodeRegionKey(1, 'ip-only-fallback')],
        NodeRegionEntry(countryCode: 'JP', ips: const ['5.6.7.8']),
      );
      expect(state[nodeRegionKey(1, 'reject-node')], isNull);
    });

    test('applies cooldown for rapid repeated enqueue calls', () async {
      var now = DateTime(2026, 12, 27, 1);
      var v4Calls = 0;
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params = invocation.positionalArguments.first as OutboundIpParams;
        final url = params.urls.single;
        if (url == nodeRegionIpv4Sources.first) {
          v4Calls++;
          return _traceResult(url, '1.2.3.$v4Calls', 'SG');
        }
        return const OutboundIpResult(error: 'timeout');
      });

      final container = buildContainer(clock: () => now);
      final notifier = container.read(nodeRegionProvider.notifier);

      notifier.enqueue(
        profileId: 1,
        targets: const [(name: 'node-cool', type: 'Shadowsocks')],
      );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 80),
      );
      expect(v4Calls, 1);

      now = now.add(const Duration(seconds: 20));
      notifier.enqueue(
        profileId: 1,
        targets: const [(name: 'node-cool', type: 'Shadowsocks')],
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(v4Calls, 1);

      now = now.add(const Duration(seconds: 41));
      notifier.enqueue(
        profileId: 1,
        targets: const [(name: 'node-cool', type: 'Shadowsocks')],
      );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 80),
      );
      expect(v4Calls, 2);
      expect(
        container.read(nodeRegionProvider)[nodeRegionKey(1, 'node-cool')]?.ips,
        ['1.2.3.2', '1.2.3.1'],
      );
    });

    test('keeps existing flag and IPs when a subsequent probe fails', () async {
      final initial = LinkedHashMap<String, NodeRegionEntry>.of({
        nodeRegionKey(1, 'chain-hk'): NodeRegionEntry(
          countryCode: 'HK',
          ips: const ['9.9.9.9'],
        ),
      });
      when(
        () => core.outboundIp(any()),
      ).thenAnswer((_) async => const OutboundIpResult(error: 'timeout'));
      final container = buildContainer(
        store: _FakeNodeRegionCacheStore(initial: initial),
      );
      final subscription = container.listen(
        nodeRegionProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      container
          .read(nodeRegionProvider.notifier)
          .enqueue(
            profileId: 1,
            targets: const [(name: 'chain-hk', type: 'Fallback')],
          );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 80),
      );

      expect(
        container.read(nodeRegionProvider)[nodeRegionKey(1, 'chain-hk')],
        NodeRegionEntry(countryCode: 'HK', ips: const ['9.9.9.9']),
      );
    });

    test('caps concurrent probes at maxConcurrentNodeRegionProbes', () async {
      var active = 0;
      var peak = 0;
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        active++;
        if (active > peak) {
          peak = active;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        active--;
        final params = invocation.positionalArguments.first as OutboundIpParams;
        final url = params.urls.single;
        if (url == nodeRegionIpv4Sources.first) {
          return _traceResult(url, '1.1.1.1', 'SG');
        }
        return _traceResult(url, '2001:db8::1', 'SG');
      });
      final container = buildContainer();

      container
          .read(nodeRegionProvider.notifier)
          .enqueue(
            profileId: 1,
            targets: [
              for (var i = 0; i < 12; i++)
                (name: 'node-$i', type: 'ShadowQuic'),
              (name: 'node-0', type: 'ShadowQuic'),
            ],
          );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 260),
      );

      expect(peak, lessThanOrEqualTo(maxConcurrentNodeRegionProbes));
      expect(container.read(nodeRegionProvider), hasLength(12));
    });

    test('drops stale results after switching profiles', () async {
      final release = Completer<OutboundIpResult?>();
      when(() => core.outboundIp(any())).thenAnswer((_) => release.future);
      final container = buildContainer();

      container
          .read(nodeRegionProvider.notifier)
          .enqueue(profileId: 1, targets: const [(name: 'HK-01', type: 'ss')]);
      container.read(currentProfileIdProvider.notifier).value = 2;
      release.complete(
        _traceResult(nodeRegionIpv4Sources.first, '1.1.1.1', 'HK'),
      );
      await Future<void>.delayed(
        renderThrottleDuration + const Duration(milliseconds: 80),
      );

      expect(container.read(nodeRegionProvider), isEmpty);
    });

    test('stops queued probes when core becomes unavailable', () async {
      var calls = 0;
      when(() => core.outboundIp(any())).thenAnswer((_) async {
        calls++;
        throw const CoreMethodException(
          code: 'transport_disconnected',
          message: 'gone',
        );
      });
      final container = buildContainer();

      container
          .read(nodeRegionProvider.notifier)
          .enqueue(
            profileId: 1,
            targets: [
              for (var i = 0; i < 10; i++) (name: 'node-$i', type: 'ss'),
            ],
          );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(calls, lessThanOrEqualTo(maxConcurrentNodeRegionProbes));
    });

    test(
      'removes deleted profile entries even before disk load finishes',
      () async {
        final gate = Completer<void>();
        final store = _DelayedNodeRegionCacheStore(
          LinkedHashMap<String, NodeRegionEntry>.of({
            nodeRegionKey(1, 'A'): NodeRegionEntry(countryCode: 'HK'),
            nodeRegionKey(2, 'B'): NodeRegionEntry(countryCode: 'US'),
          }),
          gate,
        );
        final container = buildContainer(store: store);

        container.read(nodeRegionProvider.notifier).removeProfile(1);
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(container.read(nodeRegionProvider), {
          nodeRegionKey(2, 'B'): NodeRegionEntry(countryCode: 'US'),
        });
      },
    );

    test(
      'links reachable delay results for both group and leaf cards',
      () async {
        const testUrl = 'http://delay.test';
        when(() => core.asyncTestDelay(testUrl, 'leaf-sg')).thenAnswer(
          (_) async => const Delay(name: 'leaf-sg', url: testUrl, value: 42),
        );
        when(() => core.asyncTestDelay(testUrl, 'dead-hk')).thenAnswer(
          (_) async => const Delay(name: 'dead-hk', url: testUrl, value: -1),
        );
        when(() => core.outboundIp(any())).thenAnswer((invocation) async {
          final params =
              invocation.positionalArguments.first as OutboundIpParams;
          final url = params.urls.single;
          if (url == nodeRegionIpv4Sources.first) {
            return _traceResult(
              url,
              params.proxyName == 'auto-group' ? '2.2.2.2' : '1.1.1.1',
              params.proxyName == 'auto-group' ? 'TW' : 'SG',
            );
          }
          return const OutboundIpResult(error: 'timeout');
        });

        final container = buildContainer(
          profile: const Profile(
            id: 1,
            autoUpdateDuration: Duration.zero,
            selectedMap: {'auto-group': 'leaf-sg'},
          ),
        );
        container.read(appSettingProvider.notifier).value =
            const AppSettingProps(testUrl: testUrl);
        container.read(groupsProvider.notifier).value = const [
          Group(
            type: GroupType.Selector,
            name: 'Proxy',
            all: [
              Proxy(name: 'auto-group', type: 'URLTest'),
              Proxy(name: 'leaf-sg', type: 'ShadowQuic'),
              Proxy(name: 'dead-hk', type: 'Hysteria2'),
            ],
          ),
          Group(
            type: GroupType.URLTest,
            name: 'auto-group',
            now: 'leaf-sg',
            all: [Proxy(name: 'leaf-sg', type: 'ShadowQuic')],
          ),
        ];

        await container
            .read(proxiesActionProvider.notifier)
            .delayTestPageGroup('Proxy');
        await Future<void>.delayed(
          renderThrottleDuration + const Duration(milliseconds: 80),
        );

        final regions = container.read(nodeRegionProvider);
        expect(
          regions[nodeRegionKey(1, 'auto-group')],
          NodeRegionEntry(countryCode: 'TW', ips: const ['2.2.2.2']),
        );
        expect(
          regions[nodeRegionKey(1, 'leaf-sg')],
          NodeRegionEntry(countryCode: 'SG', ips: const ['1.1.1.1']),
        );
        expect(regions[nodeRegionKey(1, 'dead-hk')], isNull);
      },
    );

    test(
      'triggers auto delay test once when a newly imported profile is ready',
      () async {
        const testUrl = 'http://delay.test';
        when(() => core.asyncTestDelay(testUrl, 'HK-01')).thenAnswer(
          (_) async => const Delay(name: 'HK-01', url: testUrl, value: 30),
        );
        when(() => core.outboundIp(any())).thenAnswer((invocation) async {
          final params =
              invocation.positionalArguments.first as OutboundIpParams;
          final url = params.urls.single;
          if (url == nodeRegionIpv4Sources.first) {
            return _traceResult(url, '1.1.1.1', 'HK');
          }
          return const OutboundIpResult(error: 'timeout');
        });
        final container = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            profilesProvider.overrideWith(TestProfiles.new),
            currentProfileIdProvider.overrideWithBuild((_, _) => null),
            coreStatusProvider.overrideWithBuild(
              (_, _) => CoreStatus.connected,
            ),
            initProvider.overrideWithBuild((_, _) => true),
            nodeRegionCacheStoreProvider.overrideWithValue(
              _FakeNodeRegionCacheStore(),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(appSettingProvider.notifier).value =
            const AppSettingProps(testUrl: testUrl);
        container.read(groupsProvider.notifier).value = const [
          Group(
            type: GroupType.Selector,
            name: 'Proxy',
            hidden: false,
            all: [Proxy(name: 'HK-01', type: 'ss')],
          ),
        ];
        final imported = Profile.normal(
          label: 'Sub',
          url: 'https://example.com',
        );
        container.read(profilesActionProvider.notifier).putProfile(imported);

        container
            .read(proxiesActionProvider.notifier)
            .consumePendingAutoDelayTest(imported.id);
        await Future<void>.delayed(
          renderThrottleDuration + const Duration(milliseconds: 80),
        );
        container
            .read(proxiesActionProvider.notifier)
            .consumePendingAutoDelayTest(imported.id);

        verify(() => core.asyncTestDelay(testUrl, 'HK-01')).called(1);
        expect(
          container.read(nodeRegionProvider)[nodeRegionKey(
            imported.id,
            'HK-01',
          )],
          NodeRegionEntry(countryCode: 'HK', ips: const ['1.1.1.1']),
        );
      },
    );
  });
}
