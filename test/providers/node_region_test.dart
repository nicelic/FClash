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
  _FakeNodeRegionCacheStore({Map<String, String>? initial})
    : _initial = initial ?? <String, String>{};

  final Map<String, String> _initial;
  final List<Map<String, String>> saved = [];

  @override
  Future<LinkedHashMap<String, String>> load() async {
    return LinkedHashMap<String, String>.of(_initial);
  }

  @override
  Future<void> save(Map<String, String> snapshot) async {
    saved.add(snapshot);
  }
}

class _DelayedNodeRegionCacheStore extends NodeRegionCacheStore {
  _DelayedNodeRegionCacheStore(this.initial, this.gate);

  final LinkedHashMap<String, String> initial;
  final Completer<void> gate;
  final List<Map<String, String>> saved = [];

  @override
  Future<LinkedHashMap<String, String>> load() async {
    await gate.future;
    return LinkedHashMap<String, String>.of(initial);
  }

  @override
  Future<void> save(Map<String, String> snapshot) async {
    saved.add(snapshot);
  }
}

OutboundIpResult _traceResult(String loc) => OutboundIpResult(
  url: nodeRegionSources.first,
  body: 'ip=1.1.1.1\nloc=$loc\n',
);

OutboundIpResult _countryIsResult(String country) => OutboundIpResult(
  url: nodeRegionSources[1],
  body: '{"ip":"1.1.1.1","country":"$country"}',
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

  group('NodeRegionCacheStore', () {
    test('persists valid entries and evicts oldest past maxEntries', () async {
      final dir = await Directory.systemTemp.createTemp('node_region_test_');
      addTearDown(() async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      });
      final store = NodeRegionCacheStore(
        directoryLoader: () async => dir,
        maxEntries: 2,
      );

      await store.save({
        nodeRegionKey(1, 'A'): 'HK',
        nodeRegionKey(1, 'B'): 'JP',
        nodeRegionKey(1, 'C'): 'SG',
        'bad-key': 'US',
        nodeRegionKey(1, 'D'): 'XX',
      });

      final loaded = await store.load();
      expect(loaded, {
        nodeRegionKey(1, 'B'): 'JP',
        nodeRegionKey(1, 'C'): 'SG',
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
    test(
      'uses one URL per call and falls back only on non-timeout failure',
      () async {
        final requestedUrls = <List<String>>[];
        when(() => core.outboundIp(any())).thenAnswer((invocation) async {
          final params =
              invocation.positionalArguments.first as OutboundIpParams;
          requestedUrls.add(params.urls);
          if (params.proxyName == 'node-fallback') {
            if (params.urls.single == nodeRegionSources.first) {
              return const OutboundIpResult(error: 'failed');
            }
            return _countryIsResult('jp');
          }
          return const OutboundIpResult(error: 'timeout');
        });

        final container = buildContainer();
        container
            .read(nodeRegionProvider.notifier)
            .enqueue(
              profileId: 1,
              targets: const [
                (name: 'node-fallback', type: 'Shadowsocks'),
                (name: 'node-timeout', type: 'Hysteria2'),
                (name: 'reject-node', type: 'Reject'),
              ],
            );
        await Future<void>.delayed(
          renderThrottleDuration + const Duration(milliseconds: 80),
        );

        expect(
          requestedUrls,
          unorderedEquals([
            [nodeRegionSources.first],
            [nodeRegionSources.first],
            [nodeRegionSources[1]],
          ]),
        );
        expect(
          container.read(nodeRegionProvider)[nodeRegionKey(1, 'node-fallback')],
          'JP',
        );
        expect(
          container.read(nodeRegionProvider)[nodeRegionKey(1, 'node-timeout')],
          isNull,
        );
      },
    );

    test('keeps existing flag when a subsequent probe fails', () async {
      final initial = LinkedHashMap<String, String>.of({
        nodeRegionKey(1, 'chain-hk'): 'HK',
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
      expect(
        container.read(nodeRegionProvider)[nodeRegionKey(1, 'chain-hk')],
        'HK',
      );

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
        'HK',
      );
    });

    test('caps concurrent probes at maxConcurrentNodeRegionProbes', () async {
      var active = 0;
      var peak = 0;
      when(() => core.outboundIp(any())).thenAnswer((_) async {
        active++;
        if (active > peak) {
          peak = active;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        active--;
        return _traceResult('SG');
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
        renderThrottleDuration + const Duration(milliseconds: 180),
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
      release.complete(_traceResult('HK'));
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
          LinkedHashMap<String, String>.of({
            nodeRegionKey(1, 'A'): 'HK',
            nodeRegionKey(2, 'B'): 'US',
          }),
          gate,
        );
        final container = buildContainer(store: store);

        container.read(nodeRegionProvider.notifier).removeProfile(1);
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(container.read(nodeRegionProvider), {
          nodeRegionKey(2, 'B'): 'US',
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
          return _traceResult(params.proxyName == 'auto-group' ? 'TW' : 'SG');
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
        expect(regions[nodeRegionKey(1, 'auto-group')], 'TW');
        expect(regions[nodeRegionKey(1, 'leaf-sg')], 'SG');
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
        when(
          () => core.outboundIp(any()),
        ).thenAnswer((_) async => _traceResult('HK'));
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
          'HK',
        );
      },
    );
  });
}
