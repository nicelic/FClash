import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('seals and restores snapshot without leaking plaintext in toString', () {
    final original = OutboundIpSnapshot(
      ip: '203.0.113.7',
      countryCode: 'SG',
      country: 'Singapore',
      province: 'Central',
      city: 'Singapore',
      asn: 'AS142433',
      asName: 'Datawave',
      isp: 'Datawave ISP',
      sourceUrl: 'https://api.ip.sb/geoip',
    );
    final sealed = SealedOutboundIp.seal(original);

    expect(sealed.toString(), isNot(contains('203.0.113.7')));
    expect(sealed.toString(), isNot(contains('Datawave')));
    expect(sealed.sameIpAs('203.0.113.7'), isTrue);
    expect(sealed.sameIpAs('198.51.100.4'), isFalse);
    expect(sealed.open(), original);

    final sameIpDifferentMeta = SealedOutboundIp.seal(
      OutboundIpSnapshot(ip: '203.0.113.7', countryCode: 'TW'),
    );
    expect(sealed.sameIp(sameIpDifferentMeta), isTrue);
    expect(sealed, isNot(sameIpDifferentMeta));
  });

  test(
    'mergeFrom replaces location group on country change and preserves missing',
    () {
      final current = OutboundIpSnapshot(
        ip: '203.0.113.7',
        countryCode: 'SG',
        country: 'Singapore',
        province: 'Central',
        city: 'Singapore',
        asn: 'AS64500',
        asName: 'Example LLC',
        isp: 'Example ISP',
      );

      final countryChanged = current.mergeFrom(
        OutboundIpSnapshot(
          ip: '203.0.113.7',
          countryCode: 'TW',
          country: 'Taiwan',
          city: 'Taipei',
        ),
      );
      expect(countryChanged.countryCode, 'TW');
      expect(countryChanged.country, 'Taiwan (China)');
      expect(countryChanged.province, isNull);
      expect(countryChanged.city, 'Taipei');
      expect(countryChanged.asn, 'AS64500');
      expect(countryChanged.asName, 'Example LLC');

      final asnChanged = current.mergeFrom(
        OutboundIpSnapshot(
          ip: '203.0.113.7',
          countryCode: 'SG',
          asn: 'AS13335',
          asName: 'Cloudflare',
        ),
      );
      expect(asnChanged.countryCode, 'SG');
      expect(asnChanged.city, 'Singapore');
      expect(asnChanged.asn, 'AS13335');
      expect(asnChanged.asName, 'Cloudflare');
      expect(asnChanged.isp, isNull);

      final ipChanged = current.mergeFrom(
        OutboundIpSnapshot(ip: '198.51.100.4', countryCode: 'JP'),
      );
      expect(ipChanged.ip, '198.51.100.4');
      expect(ipChanged.countryCode, 'JP');
      expect(ipChanged.asn, isNull);
      expect(ipChanged.city, isNull);
    },
  );
}
