import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/direct_ip_version.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/direct_outbound.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/route_state.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class _MockCore extends Mock implements CoreHandlerInterface {}

OutboundIpResult _answer(
  String url, {
  String ip = '2.2.2.2',
  String cc = 'US',
}) => OutboundIpResult(
  url: url,
  body: 'ip=$ip\nloc=$cc\n',
  chains: const ['HK-01'],
  coreEpoch: 1,
  picksVersion: 1,
);

void main() {
  setUpAll(() => registerFallbackValue(const OutboundIpParams(timeout: 0)));

  late _MockCore core;

  setUp(() => core = _MockCore());

  ProviderContainer build({bool proxied = true}) {
    final container = ProviderContainer(
      overrides: [
        routeTrackerProvider.overrideWithBuild(
          (_, _) => RouteState(
            coreEpoch: 1,
            picksVersion: 1,
            hostEpoch: 1,
            proxied: proxied,
            synced: true,
            live: true,
          ),
        ),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(outboundIpProbeProvider, (_, _) {});
    return container;
  }

  Future<OutboundIpParams> asked() async {
    await pumpEventQueue();
    return verify(() => core.outboundIp(captureAny())).captured.single
        as OutboundIpParams;
  }

  test(
    'requests a single proxy source with 3s timeout and seals result',
    () async {
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params =
            invocation.positionalArguments.single as OutboundIpParams;
        return _answer(params.urls.single);
      });
      final container = build();

      container.read(outboundIpProbeProvider.notifier).watch(routedOutbound);

      final params = await asked();
      expect(params.proxyName, isEmpty);
      expect(params.urls, [outboundIpProxySources.first]);
      expect(params.timeout, outboundIpSingleTimeoutDuration.inMilliseconds);
      final entry = container
          .read(outboundIpProbeProvider)
          .entryOf(routedOutbound);
      expect(entry.phase, ProbePhase.fresh);
      expect(entry.value?.open().ip, '2.2.2.2');
      expect(entry.value?.toString(), isNot(contains('2.2.2.2')));
    },
  );

  test(
    'pins direct outbound and uses direct pool while proxy is off',
    () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => const OutboundIpResult(
          url: 'https://myip.ipip.net',
          body: '当前 IP：203.0.113.10  来自于：中国 江苏 南京  电信',
          chains: ['DIRECT'],
          coreEpoch: 1,
          picksVersion: 1,
        ),
      );
      final container = build(proxied: false);

      container.read(outboundIpProbeProvider.notifier).watch(routedOutbound);

      final params = await asked();
      expect(params.proxyName, directOutbound);
      expect(params.urls, [outboundIpDirectSources.first]);
    },
  );

  test(
    'pins injected direct outbound when active direct policy is set',
    () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => const OutboundIpResult(
          url: 'https://myip.ipip.net',
          body: '当前 IP：203.0.113.11  来自于：中国 江苏 南京  电信',
          chains: ['DIRECT-V4-PREFER'],
          coreEpoch: 1,
          picksVersion: 1,
        ),
      );
      final container = build(proxied: false);
      container
          .read(activeDirectOutboundProvider.notifier)
          .setSnapshot(
            const ActiveDirectOutboundSnapshot(
              profileId: 1,
              outboundName: 'DIRECT-V4-PREFER',
            ),
          );

      container.read(outboundIpProbeProvider.notifier).watch(routedOutbound);

      final params = await asked();
      expect(params.proxyName, 'DIRECT-V4-PREFER');
      expect(params.urls, [outboundIpDirectSources.first]);
    },
  );

  test(
    'advances sequentially across sources and keeps value on silent failure',
    () async {
      final sentUrls = <String>[];
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params =
            invocation.positionalArguments.single as OutboundIpParams;
        final url = params.urls.single;
        sentUrls.add(url);
        if (url == outboundIpProxySources[0]) {
          return const OutboundIpResult(
            url: 'https://www.cloudflare.com/cdn-cgi/trace',
            body: 'ip=203.0.113.1\nloc=SG\n',
            chains: ['HK-01'],
            coreEpoch: 1,
            picksVersion: 1,
          );
        }
        return const OutboundIpResult(
          error: 'timeout',
          coreEpoch: 1,
          picksVersion: 1,
        );
      });
      final container = build();
      final probe = container.read(outboundIpProbeProvider.notifier);

      probe.watch(routedOutbound);
      await pumpEventQueue();
      expect(sentUrls, [outboundIpProxySources[0]]);

      probe.refresh([routedOutbound], keepValueOnFailure: true);
      await pumpEventQueue();

      final entry = container
          .read(outboundIpProbeProvider)
          .entryOf(routedOutbound);
      expect(entry.phase, ProbePhase.fresh);
      expect(entry.value?.open().ip, '203.0.113.1');
      expect(sentUrls.length, 7);
      expect(sentUrls[1], outboundIpProxySources[1]);
    },
  );

  test(
    'moves to the next source when IP or country code is hidden or missing',
    () async {
      final sentUrls = <String>[];
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params =
            invocation.positionalArguments.single as OutboundIpParams;
        final url = params.urls.single;
        sentUrls.add(url);
        if (url == outboundIpProxySources[0]) {
          return OutboundIpResult(
            url: url,
            body: 'ip=0.0.0.0\nloc=SG\n',
            chains: const ['HK-01'],
            coreEpoch: 1,
            picksVersion: 1,
          );
        }
        if (url == outboundIpProxySources[1]) {
          return OutboundIpResult(
            url: url,
            body: '{"ip":"203.0.113.5","country_code":"XX"}',
            chains: const ['HK-01'],
            coreEpoch: 1,
            picksVersion: 1,
          );
        }
        return OutboundIpResult(
          url: url,
          body: '{"ip":"203.0.113.6","country_code":"TW","success":true}',
          chains: const ['HK-01'],
          coreEpoch: 1,
          picksVersion: 1,
        );
      });
      final container = build();
      final probe = container.read(outboundIpProbeProvider.notifier);

      probe.watch(routedOutbound);
      await pumpEventQueue();

      expect(sentUrls, [
        outboundIpProxySources[0],
        outboundIpProxySources[1],
        outboundIpProxySources[2],
      ]);
      final entry = container
          .read(outboundIpProbeProvider)
          .entryOf(routedOutbound);
      expect(entry.phase, ProbePhase.fresh);
      expect(entry.value?.open().ip, '203.0.113.6');
      expect(entry.value?.open().countryCode, 'TW');
    },
  );

  test('triggers quality digest flag only when IP actually changes', () {
    final container = build();
    final probe = container.read(outboundIpProbeProvider.notifier);
    final first = SealedOutboundIp.seal(
      OutboundIpSnapshot(ip: '203.0.113.1', countryCode: 'SG'),
    );
    final sameIpNewCountry = SealedOutboundIp.seal(
      OutboundIpSnapshot(ip: '203.0.113.1', countryCode: 'TW'),
    );
    final nextIp = SealedOutboundIp.seal(
      OutboundIpSnapshot(ip: '198.51.100.2', countryCode: 'TW'),
    );

    expect(probe.markQualityTriggeredIfChanged(first), isTrue);
    expect(probe.markQualityTriggeredIfChanged(sameIpNewCountry), isFalse);
    expect(probe.markQualityTriggeredIfChanged(nextIp), isTrue);
  });

  test('the routed answer fills in the node it left through', () async {
    when(() => core.outboundIp(any())).thenAnswer(
      (_) async => const OutboundIpResult(
        url: 'https://www.cloudflare.com/cdn-cgi/trace',
        body: 'ip=2.2.2.2\nloc=US\n',
        chains: ['HK-01', 'Proxy'],
        coreEpoch: 1,
        picksVersion: 1,
      ),
    );
    final container = build();
    final probe = container.read(outboundIpProbeProvider.notifier);

    probe.watch(routedOutbound);
    await pumpEventQueue();
    probe.watch('HK-01');
    await pumpEventQueue();

    verify(() => core.outboundIp(any())).called(1);
    final entry = container.read(outboundIpProbeProvider).entryOf('HK-01');
    expect(entry.phase, ProbePhase.fresh);
    expect(entry.value?.open().ip, '2.2.2.2');
  });

  test('a Core error is a failure until it is retried', () async {
    when(() => core.outboundIp(any())).thenAnswer(
      (_) async => const OutboundIpResult(
        error: 'timeout',
        coreEpoch: 1,
        picksVersion: 1,
      ),
    );
    final container = build();
    final probe = container.read(outboundIpProbeProvider.notifier);

    probe.watch(routedOutbound);
    await pumpEventQueue();

    expect(
      container.read(outboundIpProbeProvider).entryOf(routedOutbound).phase,
      ProbePhase.failed,
    );
    verify(() => core.outboundIp(any())).called(6);

    probe.retry(routedOutbound);
    await pumpEventQueue();

    verify(() => core.outboundIp(any())).called(6);
  });
}
