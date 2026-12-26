import 'package:fl_clash/providers/node_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseNodeServerMapFromYaml', () {
    test('parses IPv4, IPv6, domain, ports range, and portless nodes', () {
      const yaml = '''
base: &base
  type: ss
  port: 8443
proxies:
  - name: v4-node
    type: vless
    server: 1.1.1.1
    port: 443
  - name: v6-node
    type: trojan
    server: 2001:db8::1
    port: 443
  - name: domain-node
    <<: *base
    server: sg.example.com
  - name: hy2-ports
    type: hysteria2
    server: hk.example.com
    ports: 20000-50000
  - name: portless-node
    type: ss
    server: bare.example.com
  - name: wg-single-peer
    type: wireguard
    peers:
      - server: 203.0.113.10
        port: 51820
  - name: wg-multi-peer
    type: wireguard
    peers:
      - server: 203.0.113.10
        port: 51820
      - server: 203.0.113.11
        port: 51820
  - name: direct-node
    type: direct
proxy-groups:
  - name: auto-group
    type: url-test
    proxies:
      - v4-node
''';

      expect(parseNodeServerMapFromYaml(yaml), {
        'v4-node': '1.1.1.1:443',
        'v6-node': '[2001:db8::1]:443',
        'domain-node': 'sg.example.com:8443',
        'hy2-ports': 'hk.example.com:20000-50000',
        'portless-node': 'bare.example.com',
        'wg-single-peer': '203.0.113.10:51820',
      });
    });

    test('returns empty map when proxies section is absent', () {
      expect(parseNodeServerMapFromYaml('mode: rule\n'), isEmpty);
    });
  });
}
