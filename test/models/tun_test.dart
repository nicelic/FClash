import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

Set<String> _keysOf(String path, String struct, String tag) {
  final source = File(path).readAsStringSync();
  final body = RegExp(
    'type $struct struct {([^}]*)}',
  ).firstMatch(source)!.group(1)!;
  return {
    for (final line in body.split('\n'))
      if (!line.trim().startsWith('//'))
        for (final match in RegExp('$tag:"([^",]+)').allMatches(line))
          match.group(1)!,
  };
}

void main() {
  final tunKeys = const Tun().toJson().keys.toSet();

  test('every Tun key is a key of the core TUN section', () {
    expect(
      _keysOf('core/Clash.Meta/config/config.go', 'RawTun', 'yaml'),
      containsAll(tunKeys),
    );
  });

  test('a saved zero MTU or empty congestion control reads as the default', () {
    final tun = Tun.fromJson({'mtu': 0, 'congestion-controller': ''});

    expect(tun.mtu, defaultTunMtu);
    expect(tun.congestionController, defaultCongestionController);
    expect(tun.dnsMode, TunDnsMode.hijack);
    expect(tun.dnsHijack, forcedTunDnsHijack);
    expect(tun.autoRoute, isTrue);
    expect(tun.autoDetectInterface, isTrue);
    expect(tun.strictRoute, isTrue);
  });

  test('a saved MTU outside the supported range is clamped', () {
    expect(Tun.fromJson({'mtu': 70000}).mtu, maxTunMtu);
    expect(Tun.fromJson({'mtu': 576}).mtu, minTunMtu);
    expect(Tun.fromJson({'mtu': 1500}).mtu, 1500);
  });

  test('the core keeps the route list and gets private ranges excluded', () {
    final tun = const Tun(
      routeAddress: ['1.0.0.0/8'],
      routeExcludeAddress: ['1.1.1.0/24'],
    ).getRealTun(bypassPrivateRoute: true);

    expect(tun.autoRoute, isTrue);
    expect(tun.routeAddress, ['1.0.0.0/8']);
    expect(tun.routeExcludeAddress, ['1.1.1.0/24', ...privateRouteAddress]);
  });

  test('an explicit auto-route value is preserved', () {
    final tun = const Tun(
      autoRoute: false,
    ).getRealTun(bypassPrivateRoute: false);

    expect(Tun.fromJson({'auto-route': false}).autoRoute, isFalse);
    expect(tun.autoRoute, isFalse);
  });

  test(
    'Android disables native route controls while keeping desktop policy',
    () {
      const tun = Tun(
        autoRoute: true,
        autoDetectInterface: true,
        strictRoute: true,
      );

      final effective = tun.effectiveForPlatform(
        isAndroid: true,
        isLinux: false,
      );

      expect(effective.autoRoute, isFalse);
      expect(effective.autoDetectInterface, isFalse);
      expect(effective.strictRoute, isFalse);
    },
  );

  test('Android keeps DNS hijacking available when auto-route is false', () {
    const tun = Tun(autoRoute: false, dnsMode: TunDnsMode.hijack);

    final effective = tun.effectiveForPlatform(isAndroid: true, isLinux: false);

    expect(effective.dnsMode, TunDnsMode.hijack);
    expect(effective.dnsHijack, forcedTunDnsHijack);
    expect(effective.autoRedirect, isFalse);
  });

  test('Linux leaves auto-redirect disabled by default', () {
    const tun = Tun(autoRoute: true, dnsMode: TunDnsMode.hijack);

    final effective = tun.effectiveForPlatform(isAndroid: false, isLinux: true);

    expect(effective.autoRedirect, isFalse);
  });

  test('default Tun serializes disable-icmp-forwarding as false', () {
    final json = const Tun().toJson();

    expect(json.containsKey('disable-icmp-forwarding'), isTrue);
    expect(json['disable-icmp-forwarding'], isFalse);
  });

  test('unsupported congestion-controller falls back to default', () {
    final tun = Tun.fromJson({'congestion-controller': 'westwood'});

    expect(tun.congestionController, defaultCongestionController);
  });

  test('a config update patches every Tun key on desktop', () {
    final schemaKeys = _keysOf('core/protocol.go', 'tunSchema', 'json');
    expect(schemaKeys, containsAll(tunKeys));
    expect(
      schemaKeys,
      containsAll([
        'dns-mode',
        'dns-hijack',
        'auto-route',
        'auto-detect-interface',
        'auto-redirect',
        'disable-icmp-forwarding',
        'strict-route',
      ]),
    );
  });
}
