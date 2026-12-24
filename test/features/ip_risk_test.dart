import 'dart:io';

import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseIpRiskReport', () {
    test('reads risk details, grouped checks, and note', () {
      const html = '''
        <div>Fraud Score: 42</div>
        <script>{"risk":"medium"}</script>
        <div class="panel_body">
          We have no visibility into the web traffic directly from this IP address,
          so we use the overall risk from <b>Example ISP</b>.
          We see medium levels of fraud on this network, some of which is proxied.
          This IP address is operated by <b>Example ISP</b> whose web traffic we also consider to present a potentially <b>medium</b> risk.
          It is owned by <b>Example Owner</b> whose web traffic we consider to present a potentially <b>high</b> risk.
          It is operating an anonymizing VPN, which could be proxying traffic.
          There is potentially a high risk that this IP is abusive.
        </div>
        <table>
          <tr><th>Hostname</th><td>host.example.com</td></tr>
          <tr><th>Country Name</th><td>Singapore</td></tr>
          <tr><th>Country Code</th><td>SG</td></tr>
          <tr><th>State / Province</th><td>Central Singapore</td></tr>
          <tr><th>City</th><td>Singapore</td></tr>
          <tr><th>ASN</th><td>64500</td></tr>
          <tr><th>ISP Name</th><td>Example ISP</td></tr>
          <tr><th>Organization Name</th><td>Example LLC</td></tr>
          <th class="title">Datacenter</th>
          <tr><th>Datacenter</th><td>Unknown</td></tr>
          <th class="title">External Blacklists</th>
          <tr><th>Firehol</th><td>Yes</td></tr>
          <tr><th>IP2ProxyLite</th><td>No</td></tr>
          <th class="title">Proxies</th>
          <tr><th>Anonymous VPN</th><td>Yes</td></tr>
          <tr><th>Tor Exit Node</th><td>No</td></tr>
          <tr><th>Server</th><td>Yes</td></tr>
        </table>
      ''';

      final report = parseIpRiskReport('0.0.0.0', gzip.encode(html.codeUnits));

      expect(report, isNotNull);
      expect(report!.score, 42);
      expect(report.displayScore, 42);
      expect(report.level, IpRiskLevel.medium);
      expect(report.hostname, 'host.example.com');
      expect(report.isp, 'Example ISP');
      expect(report.country, 'Singapore');
      expect(report.countryCode, 'SG');
      expect(report.region, 'Central Singapore');
      expect(report.city, 'Singapore');
      expect(report.asn, 'AS64500');
      expect(report.organization, 'Example LLC');
      expect(report.isHomeBroadband, isFalse);
      expect(report.checksFor(IpRiskGroup.datacenter).single.hit, isTrue);
      expect(report.checksFor(IpRiskGroup.blacklist).first.hit, isTrue);
      expect(report.checksFor(IpRiskGroup.proxy).first.hit, isTrue);
      expect(report.note?.direct, isFalse);
      expect(report.note?.isp, 'Example ISP');
      expect(report.note?.amount, IpRiskAmount.medium);
      expect(report.note?.share, IpRiskShare.some);
      expect(report.note?.operatorLevel, IpRiskLevel.medium);
      expect(report.note?.ownerName, 'Example Owner');
      expect(report.note?.ownerLevel, IpRiskLevel.high);
      expect(report.note?.connection, IpRiskConnection.vpn);
      expect(report.note?.warning, IpRiskLevel.high);

      final roundTrip = IpRiskReport.fromJson(report.toJson());
      expect(roundTrip.ip, report.ip);
      expect(roundTrip.score, report.score);
      expect(roundTrip.hostname, report.hostname);
      expect(roundTrip.note?.connection, IpRiskConnection.vpn);
      expect(roundTrip.note?.ownerName, 'Example Owner');
    });

    test('keeps zero score for clean home broadband and normalizes others', () {
      const cleanHtml = '''
        <div>Fraud Score: 0</div>
        <script>{"risk":"low"}</script>
        <div class="panel_body">where we have visibility, we apply risk scores. It is a commercial server.</div>
        <table>
          <th class="title">Datacenter</th>
          <tr><th>Datacenter</th><td>No</td></tr>
          <th class="title">Residential Proxy</th>
          <tr><th>Residential Proxy</th><td>No</td></tr>
        </table>
      ''';
      final clean = parseIpRiskReport('0.0.0.0', cleanHtml.codeUnits)!;
      expect(clean.isHomeBroadband, isTrue);
      expect(clean.score, 0);
      expect(clean.displayScore, 0);
      expect(clean.note?.direct, isTrue);
      expect(clean.note?.connection, IpRiskConnection.server);

      const nonHomeHtml = '''
        <div>Fraud Score: 0</div>
        <script>{"risk":"low"}</script>
        <table>
          <th class="title">Proxies</th>
          <tr><th>Anonymous VPN</th><td>No</td></tr>
        </table>
      ''';
      final nonHome = parseIpRiskReport('1.1.1.1', nonHomeHtml.codeUnits)!;
      expect(nonHome.isHomeBroadband, isFalse);
      expect(nonHome.score, 1);
      expect(nonHome.displayScore, 1);
    });

    test('rejects a response without a fraud score', () {
      expect(parseIpRiskReport('1.1.1.1', '<html></html>'.codeUnits), isNull);
    });
  });
}
