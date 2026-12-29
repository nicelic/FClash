import 'dart:convert';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCore extends Mock implements CoreHandlerInterface {}

void main() {
  setUpAll(() {
    registerFallbackValue(const ServiceCheckParams(timeout: 0));
    registerFallbackValue(const OutboundIpParams(timeout: 0));
  });

  late _MockCore core;
  late CoreController controller;

  setUp(() {
    core = _MockCore();
    controller = CoreController.scoped(core);
  });

  group('ServiceProbeStatus', () {
    test('maps every status the Core can report', () {
      for (final status in ServiceProbeStatus.values) {
        expect(ServiceProbeStatus.byId(status.id), status);
      }
    });

    test('an unknown status reads as a failure rather than throwing', () {
      expect(ServiceProbeStatus.byId('brand-new'), ServiceProbeStatus.failed);
    });
  });

  group('ServiceTarget', () {
    test('ids are unique', () {
      final ids = ServiceTarget.values.map((target) => target.id).toSet();
      expect(ids, hasLength(ServiceTarget.values.length));
    });

    test('resolves an id back to its target', () {
      expect(ServiceTarget.byId('disney-plus'), ServiceTarget.disneyPlus);
      expect(ServiceTarget.byId('nope'), isNull);
    });
  });

  group('orderServiceTargets', () {
    test('an empty order keeps the declared one', () {
      expect(orderServiceTargets(const []), ServiceTarget.values);
    });

    test('drops unknown and repeated ids and appends the missing', () {
      final ordered = orderServiceTargets(const [
        'netflix',
        'retired',
        'google',
        'netflix',
      ]);

      expect(ordered.take(2), [ServiceTarget.netflix, ServiceTarget.google]);
      expect(ordered.skip(2), [
        for (final target in ServiceTarget.values)
          if (target != ServiceTarget.netflix && target != ServiceTarget.google)
            target,
      ]);
    });
  });

  group('ServiceCheck.of', () {
    test('carries the region, node and check time across', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(
          name: 'netflix',
          status: 'originals-only',
          region: 'JP',
          delay: 87,
          chains: ['JP-02', 'auto'],
          checkedAt: 1700000000000,
          coreEpoch: 7,
          picksVersion: 42,
        ),
      );

      expect(check.status, ServiceProbeStatus.originalsOnly);
      expect(check.region, 'JP');
      expect(check.delay, 87);
      expect(check.node, 'JP-02');
      expect(check.chains, ['JP-02', 'auto']);
      expect(check.coreEpoch, 7);
      expect(check.picksVersion, 42);
      expect(
        check.checkedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );
    });

    test('drops the placeholders the Core sends for absent values', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(name: 'google', status: 'failed'),
      );

      expect(check.status, ServiceProbeStatus.failed);
      expect(check.delay, isNull);
      expect(check.region, isNull);
      expect(check.node, isNull);
      expect(check.checkedAt, isNull);
    });
  });

  group('checkServices', () {
    test(
      'asks the Core for the named targets and keys the answers back',
      () async {
        late ServiceCheckParams sent;
        when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
          sent = invocation.positionalArguments.single as ServiceCheckParams;
          return const [
            ServiceCheckItem(name: 'claude', status: 'available', delay: 40),
            ServiceCheckItem(name: 'gemini', status: 'unsupported-region'),
          ];
        });

        final checks = await checkServices(
          controller,
          proxyName: 'HK-01',
          targets: const [ServiceTarget.claude, ServiceTarget.gemini],
        );

        expect(sent.proxyName, 'HK-01');
        expect(sent.names, ['claude', 'gemini']);
        expect(sent.timeout, probeTimeoutDuration.inMilliseconds);
        expect(
          checks[ServiceTarget.claude]?.status,
          ServiceProbeStatus.available,
        );
        expect(
          checks[ServiceTarget.gemini]?.status,
          ServiceProbeStatus.unsupportedRegion,
        );
      },
    );

    test('an empty target list asks for every service', () async {
      late ServiceCheckParams sent;
      when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
        sent = invocation.positionalArguments.single as ServiceCheckParams;
        return const [];
      });

      await checkServices(controller);

      expect(sent.names, isEmpty);
      expect(sent.proxyName, isEmpty);
    });

    test('skips a name this build does not know', () async {
      when(() => core.serviceCheck(any())).thenAnswer(
        (_) async => const [
          ServiceCheckItem(name: 'someday-tv', status: 'available'),
          ServiceCheckItem(name: 'spotify', status: 'available'),
        ],
      );

      final checks = await checkServices(controller);

      expect(checks.keys, [ServiceTarget.spotify]);
    });
  });

  group('lookupSingleOutboundIp', () {
    test('exposes distinct proxy and direct source tables', () {
      expect(outboundIpProxySources, hasLength(12));
      expect(outboundIpProxySources.toSet(), hasLength(12));
      expect(outboundIpDirectSources.take(2).toList(), [
        'https://myip.ipip.net',
        'https://api.myip.la/en?json',
      ]);
      expect(outboundIpDirectSources.skip(2).toList(), outboundIpProxySources);
    });

    test('requests a single URL with the 3s timeout', () async {
      late OutboundIpParams sent;
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        sent = invocation.positionalArguments.single as OutboundIpParams;
        return const OutboundIpResult(
          url: 'https://www.cloudflare.com/cdn-cgi/trace',
          body: 'fl=1\nip=203.0.113.7\nloc=US\n',
        );
      });

      final ipInfo = parseOutboundIp(
        await lookupSingleOutboundIp(
          controller,
          'HK-01',
          'https://www.cloudflare.com/cdn-cgi/trace',
        ),
      );

      expect(sent.urls, ['https://www.cloudflare.com/cdn-cgi/trace']);
      expect(sent.proxyName, 'HK-01');
      expect(sent.timeout, outboundIpSingleTimeoutDuration.inMilliseconds);
      expect(ipInfo, const IpInfo(ip: '203.0.113.7', countryCode: 'US'));
    });

    test('parses added JSON and direct sources with country code and ASN', () {
      final freeIpApi = parseOutboundIpSnapshot(
        OutboundIpResult(
          url: 'https://free.freeipapi.com/api/json',
          body: jsonEncode({
            'ipAddress': '203.0.113.10',
            'countryCode': 'SG',
            'countryName': 'Singapore',
            'regionName': 'Central',
            'cityName': 'Singapore',
            'asn': '13335',
            'asnOrganization': 'Cloudflare',
          }),
        ),
      );
      expect(freeIpApi?.ip, '203.0.113.10');
      expect(freeIpApi?.countryCode, 'SG');
      expect(freeIpApi?.asn, 'AS13335');
      expect(freeIpApi?.asName, 'Cloudflare');

      final ifconfigCo = parseOutboundIpSnapshot(
        OutboundIpResult(
          url: 'https://ifconfig.co/json',
          body: jsonEncode({
            'ip': '198.51.100.8',
            'country_iso': 'DE',
            'country': 'Germany',
            'region_name': 'Bavaria',
            'city': 'Munich',
            'asn': 'AS24940',
            'asn_org': 'Hetzner',
          }),
        ),
      );
      expect(ifconfigCo?.countryCode, 'DE');
      expect(ifconfigCo?.asn, 'AS24940');
      expect(ifconfigCo?.asName, 'Hetzner');

      final myIpLa = parseOutboundIpSnapshot(
        OutboundIpResult(
          url: 'https://api.myip.la/en?json',
          body: jsonEncode({
            'ip': '192.0.2.9',
            'location': {
              'country_code': 'CN',
              'country_name': 'China',
              'province': 'Guangdong',
              'city': 'Shenzhen',
            },
          }),
        ),
      );
      expect(myIpLa?.countryCode, 'CN');
      expect(myIpLa?.province, 'Guangdong');
      expect(myIpLa?.city, 'Shenzhen');

      final ipip = parseOutboundIpSnapshot(
        const OutboundIpResult(
          url: 'https://myip.ipip.net',
          body: '当前 IP：203.0.113.99  来自于：中国 江苏 南京  电信',
        ),
      );
      expect(ipip?.ip, '203.0.113.99');
      expect(ipip?.countryCode, 'CN');
      expect(ipip?.city, '南京');
      expect(ipip?.isp, '电信');
    });

    test('gives up on errors, missing country code, or bad payloads', () async {
      final answers = <OutboundIpResult?>[
        const OutboundIpResult(error: 'timeout'),
        const OutboundIpResult(url: 'https://api.country.is'),
        const OutboundIpResult(url: 'https://api.country.is', body: 'garbage'),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '203.0.113.7', 'country': ''}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': 'not-an-ip', 'country': 'US'}),
        ),
        const OutboundIpResult(
          url: 'https://unknown.example',
          body: 'ip=1.2.3.4',
        ),
        null,
      ];
      when(
        () => core.outboundIp(any()),
      ).thenAnswer((_) async => answers.removeAt(0));

      for (var attempt = 0; attempt < 7; attempt++) {
        expect(
          parseOutboundIpSnapshot(
            await lookupSingleOutboundIp(
              controller,
              'HK-01',
              'https://api.country.is',
            ),
          ),
          isNull,
        );
      }
    });

    test('rejects hidden or placeholder IP and country code values', () {
      final cases = <OutboundIpResult>[
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '0.0.0.0', 'country': 'SG'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '127.0.0.1', 'country': 'SG'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '10.0.0.1', 'country': 'SG'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '***.***.***.***', 'country': 'SG'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '203.0.113.7', 'country': 'XX'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '203.0.113.7', 'country': 'ZZ'}),
        ),
        OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '203.0.113.7', 'country': 'EU'}),
        ),
        const OutboundIpResult(
          url: 'https://www.cloudflare.com/cdn-cgi/trace',
          body: 'ip=203.0.113.7\nloc=XX\n',
        ),
      ];
      for (final result in cases) {
        expect(parseOutboundIpSnapshot(result), isNull);
      }
    });

    test('rotates sequentially without blacklisting or cooldown', () {
      final rotator = OutboundIpRotator();
      final pool = ['a', 'b', 'c'];

      expect(rotator.orderedCandidates(pool, maxAttempts: 3), ['a', 'b', 'c']);
      rotator.advanceAfter('a', pool);
      expect(rotator.orderedCandidates(pool, maxAttempts: 3), ['b', 'c', 'a']);
      rotator.advanceAfter('b', pool);
      expect(rotator.orderedCandidates(pool, maxAttempts: 3), ['c', 'a', 'b']);
      rotator.advanceAfter('c', pool);
      expect(rotator.orderedCandidates(pool, maxAttempts: 3), ['a', 'b', 'c']);
    });
  });
}
