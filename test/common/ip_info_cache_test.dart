import 'dart:io';

import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IP helpers', () {
    test('normalizes wrapped IPv6 and host:port strings', () {
      expect(normalizeIpInput(' [2001:db8::1]:443 '), '2001:db8::1');
      expect(normalizeIpInput('0.0.0.0:8080'), '0.0.0.0');
      expect(normalizeIpInput('0.0.0.0'), '0.0.0.0');
    });

    test('classifies public, private, and TUN addresses', () {
      expect(classifyIp('1.1.1.1'), IpCategory.public);
      expect(classifyIp('192.168.1.10'), IpCategory.lan);
      expect(classifyIp('10.0.0.5'), IpCategory.lan);
      expect(classifyIp('127.0.0.1'), IpCategory.lan);
      expect(classifyIp('198.18.0.1'), IpCategory.tun);
      expect(classifyIp('198.51.100.2'), IpCategory.tun);
      expect(classifyIp('fdfe:dcba:9876::1'), IpCategory.tun);
      expect(classifyIp('fc00::1'), IpCategory.lan);
    });

    test('normalizes country code and country name', () {
      expect(normalizeCountryCode('CN', '中国', '台湾'), 'TW');
      expect(normalizeCountryCode('CN', '中国', '香港'), 'HK');
      expect(normalizeCountry('Taiwan', 'TW', null), 'Taiwan (China)');
      expect(normalizeCountry('中国', 'TW', '台湾省'), '台湾 (中国)');
      expect(normalizeCountryCode('sg', 'Singapore', null), 'SG');
    });

    test('parses ip-api response and computes display labels', () {
      final detail = IpDetail.fromIpApiJson({
        'status': 'success',
        'query': '0.0.0.0',
        'countryCode': 'SG',
        'country': 'Singapore',
        'regionName': 'Central Singapore',
        'city': 'Singapore',
        'isp': 'Example ISP',
        'org': 'Example LLC',
        'as': 'AS64500 Example LLC',
      });
      expect(detail.ip, '0.0.0.0');
      expect(detail.asn, 'AS64500');
      expect(detail.locationLabel, 'Singapore');
      expect(detail.operatorLabel, 'AS64500 Example LLC');

      final roundTrip = IpDetail.fromJson(detail.toJson());
      expect(roundTrip.ip, detail.ip);
      expect(roundTrip.province, 'Central Singapore');
      expect(roundTrip.isp, 'Example ISP');

      expect(
        () => IpDetail.fromIpApiJson({'status': 'fail', 'message': 'bad'}),
        throwsFormatException,
      );
    });
  });

  group('IpCacheStore', () {
    test('persists, expires, evicts, and deletes entries safely', () async {
      final dir = await Directory.systemTemp.createTemp('ip_cache_test_');
      addTearDown(() async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      });

      var now = DateTime(2026, 1, 1, 12);
      final store = IpCacheStore(
        directoryLoader: () async => dir,
        now: () => now,
        ttl: const Duration(hours: 2),
        maxEntries: 2,
      );

      final detail1 = IpDetail(
        ip: '1.1.1.1',
        countryCode: 'US',
        country: 'United States',
      );
      await store.writeDetail(detail1, isZh: false);
      await store.writeRiskJson('1.1.1.1', {'score': 10});

      final reloaded = IpCacheStore(
        directoryLoader: () async => dir,
        now: () => now,
        ttl: const Duration(hours: 2),
        maxEntries: 2,
      );
      expect(
        (await reloaded.readDetail('1.1.1.1', isZh: false))?.ip,
        '1.1.1.1',
      );
      expect((await reloaded.readRiskJson('1.1.1.1'))?['score'], 10);

      now = now.add(const Duration(minutes: 1));
      await reloaded.writeDetail(
        IpDetail(ip: '8.8.8.8', countryCode: 'US'),
        isZh: false,
      );
      expect(await reloaded.readDetail('1.1.1.1', isZh: false), isNull);
      expect(
        (await reloaded.readDetail('8.8.8.8', isZh: false))?.ip,
        '8.8.8.8',
      );

      await reloaded.deleteDetail('8.8.8.8');
      await reloaded.deleteRisk('1.1.1.1');
      expect(await reloaded.readDetail('8.8.8.8', isZh: false), isNull);
      expect(await reloaded.readRiskJson('1.1.1.1'), isNull);

      await reloaded.writeDetail(detail1, isZh: true);
      now = now.add(const Duration(hours: 3));
      expect(await reloaded.readDetail('1.1.1.1', isZh: true), isNull);
    });
  });
}
