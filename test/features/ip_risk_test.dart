import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseIpRiskReport', () {
    test('reads risk details and grouped checks', () {
      const html = '''
        <div>Fraud Score: 42</div>
        <script>{"risk":"medium"}</script>
        <table>
          <tr><th>Country Name</th><td>Singapore</td></tr>
          <tr><th>Country Code</th><td>SG</td></tr>
          <tr><th>State / Province</th><td>Central Singapore</td></tr>
          <tr><th>City</th><td>Singapore</td></tr>
          <tr><th>ASN</th><td>64500</td></tr>
          <tr><th>Organization Name</th><td>Example LLC</td></tr>
          <th class="title">External Blacklists</th>
          <tr><th>Firehol</th><td>Yes</td></tr>
          <tr><th>IP2ProxyLite</th><td>No</td></tr>
          <th class="title">Proxies</th>
          <tr><th>Anonymous VPN</th><td>Yes</td></tr>
          <tr><th>Tor Exit Node</th><td>No</td></tr>
        </table>
      ''';

      final report = parseIpRiskReport('0.0.0.0', html.codeUnits);

      expect(report, isNotNull);
      expect(report!.score, 42);
      expect(report.level, IpRiskLevel.medium);
      expect(report.country, 'Singapore');
      expect(report.countryCode, 'SG');
      expect(report.region, 'Central Singapore');
      expect(report.city, 'Singapore');
      expect(report.asn, 'AS64500');
      expect(report.organization, 'Example LLC');
      expect(
        report.checksFor(IpRiskGroup.blacklist).first.hit,
        isTrue,
      );
      expect(
        report.checksFor(IpRiskGroup.proxy).first.hit,
        isTrue,
      );
    });

    test('rejects a response without a fraud score', () {
      expect(parseIpRiskReport('1.1.1.1', '<html></html>'.codeUnits), isNull);
    });
  });
}
