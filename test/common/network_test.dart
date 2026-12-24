import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/network.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAddress implements InterfaceAddress {
  _FakeAddress(this.address, this.type);

  @override
  final String address;

  @override
  final InternetAddressType type;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeInterface implements NetworkInterface {
  _FakeInterface(this.name, this.addresses, {this.index = 0});

  @override
  final String name;

  @override
  final List<InterfaceAddress> addresses;

  @override
  final int index;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InterfaceAddress _v4(String address) =>
    _FakeAddress(address, InternetAddressType.IPv4);

InterfaceAddress _v6(String address) =>
    _FakeAddress(address, InternetAddressType.IPv6);

Uint8List _buildIpForwardTable(
  List<
    ({
      List<int> dest,
      List<int> mask,
      List<int> nextHop,
      int ifIndex,
      int type,
      int metric,
    })
  >
  rows,
) {
  final data = ByteData(4 + rows.length * 56);
  data.setUint32(0, rows.length, Endian.little);
  for (var i = 0; i < rows.length; i++) {
    final base = 4 + i * 56;
    final row = rows[i];
    for (var j = 0; j < 4; j++) {
      data.setUint8(base + j, row.dest[j]);
      data.setUint8(base + 4 + j, row.mask[j]);
      data.setUint8(base + 12 + j, row.nextHop[j]);
    }
    data.setUint32(base + 16, row.ifIndex, Endian.little);
    data.setUint32(base + 20, row.type, Endian.little);
    data.setUint32(base + 36, row.metric, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List _buildIpAddrTable(
  List<({List<int> ip, int ifIndex, int type})> rows,
) {
  final data = ByteData(4 + rows.length * 24);
  data.setUint32(0, rows.length, Endian.little);
  for (var i = 0; i < rows.length; i++) {
    final base = 4 + i * 24;
    final row = rows[i];
    for (var j = 0; j < 4; j++) {
      data.setUint8(base + j, row.ip[j]);
    }
    data.setUint32(base + 4, row.ifIndex, Endian.little);
    data.setUint16(base + 22, row.type, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  final defaultWindowsReader = readWindowsNetworkSnapshot;
  final defaultLinuxOperStatesReader = readLinuxOperStates;
  final defaultRoutesReader = readDefaultRoutes;

  tearDown(() {
    listNetworkInterfaces = ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);
    readWindowsNetworkSnapshot = defaultWindowsReader;
    readLinuxOperStates = defaultLinuxOperStatesReader;
    readDefaultRoutes = defaultRoutesReader;
  });

  void listing(List<NetworkInterface> interfaces) {
    listNetworkInterfaces = ({bool includeLoopback = false}) async =>
        interfaces;
    readWindowsNetworkSnapshot = (_) => null;
    readLinuxOperStates = (_) => const {};
    readDefaultRoutes = () async => const [];
  }

  group('isWifi', () {
    test('recognises the usual wireless interface names', () {
      for (final name in ['wlan0', 'Wi-Fi', 'WLAN1', 'en0', 'eth0', 'ETH0']) {
        expect(_FakeInterface(name, const []).isWifi, isTrue, reason: name);
      }
    });

    test('does not match an unrelated or suffixed interface', () {
      for (final name in ['en1', 'eth1', 'utun3', 'lo0', '']) {
        expect(_FakeInterface(name, const []).isWifi, isFalse, reason: name);
      }
    });
  });

  test('includesIPv4 only counts IPv4 addresses', () {
    expect(_FakeInterface('en1', [_v4('10.0.0.2')]).includesIPv4, isTrue);
    expect(_FakeInterface('en1', [_v6('fe80::1')]).includesIPv4, isFalse);
    expect(_FakeInterface('en1', const []).includesIPv4, isFalse);
  });

  test('isIPv4 reads the address type', () {
    expect(_v4('10.0.0.2').isIPv4, isTrue);
    expect(_v6('fe80::1').isIPv4, isFalse);
  });

  group('getLocalIpAddress', () {
    test(
      'selects connected Windows Ethernet over disconnected WLAN and TUN',
      () async {
        listNetworkInterfaces = ({bool includeLoopback = false}) async => [
          _FakeInterface('FlClash', [_v4('198.18.0.1')], index: 5),
          _FakeInterface('WLAN', [_v4('192.168.50.35')], index: 7),
          _FakeInterface('以太网', [_v4('192.168.1.20')], index: 3),
        ];
        readWindowsNetworkSnapshot = (_) => const WindowsNetworkSnapshot(
          defaultRoutes: [
            DefaultRouteCandidate(
              interfaceIndex: 5,
              metric: 0,
              nextHop: '198.18.0.2',
            ),
            DefaultRouteCandidate(
              interfaceIndex: 3,
              metric: 25,
              nextHop: '192.168.1.1',
            ),
            DefaultRouteCandidate(
              interfaceIndex: 7,
              metric: 55,
              nextHop: '192.168.50.1',
            ),
          ],
          operStatusByIndex: {5: 5, 3: 5, 7: 2},
          activeAddressesByIndex: {
            5: {'198.18.0.1'},
            3: {'192.168.1.20'},
          },
        );
        readLinuxOperStates = (_) => const {};
        readDefaultRoutes = () async => const [];

        expect(await getLocalIpAddress(), '192.168.1.20');
      },
    );

    test(
      'prefers lower default route metric when Ethernet and WLAN are both up',
      () async {
        listNetworkInterfaces = ({bool includeLoopback = false}) async => [
          _FakeInterface('WLAN', [_v4('192.168.50.35')], index: 7),
          _FakeInterface('以太网', [_v4('192.168.1.20')], index: 3),
        ];
        readWindowsNetworkSnapshot = (_) => const WindowsNetworkSnapshot(
          defaultRoutes: [
            DefaultRouteCandidate(
              interfaceIndex: 3,
              metric: 25,
              nextHop: '192.168.1.1',
            ),
            DefaultRouteCandidate(
              interfaceIndex: 7,
              metric: 55,
              nextHop: '192.168.50.1',
            ),
          ],
          operStatusByIndex: {3: 5, 7: 5},
          activeAddressesByIndex: {
            3: {'192.168.1.20'},
            7: {'192.168.50.35'},
          },
        );
        expect(await getLocalIpAddress(), '192.168.1.20');

        readWindowsNetworkSnapshot = (_) => const WindowsNetworkSnapshot(
          defaultRoutes: [
            DefaultRouteCandidate(
              interfaceIndex: 7,
              metric: 20,
              nextHop: '192.168.50.1',
            ),
            DefaultRouteCandidate(
              interfaceIndex: 3,
              metric: 50,
              nextHop: '192.168.1.1',
            ),
          ],
          operStatusByIndex: {3: 5, 7: 5},
          activeAddressesByIndex: {
            3: {'192.168.1.20'},
            7: {'192.168.50.35'},
          },
        );
        expect(await getLocalIpAddress(), '192.168.50.35');
      },
    );

    test('uses Linux operstate and default route metric', () async {
      listNetworkInterfaces = ({bool includeLoopback = false}) async => [
        _FakeInterface('wlan0', [_v4('192.168.50.35')]),
        _FakeInterface('enp3s0', [_v4('192.168.1.20')]),
        _FakeInterface('docker0', [_v4('172.17.0.1')]),
      ];
      readWindowsNetworkSnapshot = (_) => null;
      readLinuxOperStates = (_) => const {'wlan0': false, 'enp3s0': true};
      readDefaultRoutes = () async => const [
        DefaultRouteCandidate(
          interfaceName: 'wlan0',
          metric: 50,
          nextHop: '192.168.50.1',
        ),
        DefaultRouteCandidate(
          interfaceName: 'enp3s0',
          metric: 100,
          nextHop: '192.168.1.1',
        ),
      ];

      expect(await getLocalIpAddress(), '192.168.1.20');
    });

    test(
      'excludes self and custom TUN interfaces and link-local IPs',
      () async {
        listing([
          _FakeInterface('CustomTun', [_v4('198.18.0.1')]),
          _FakeInterface('utun0', [_v4('10.9.0.1')]),
          _FakeInterface('本地连接* 11', [_v4('169.254.33.134')]),
          _FakeInterface('wlan0', [_v6('fe80::1')]),
        ]);

        expect(await getLocalIpAddress(tunDevice: 'CustomTun'), '');
      },
    );

    test('prefers physical LAN IPv4 over virtual bridges and IPv6', () async {
      listing([
        _FakeInterface('vEthernet (WSL)', [_v4('172.24.0.1')]),
        _FakeInterface('anpi0', [_v4('192.168.50.1')]),
        _FakeInterface('以太网', [_v6('fe80::1'), _v4('192.168.1.20')]),
      ]);

      expect(await getLocalIpAddress(), '192.168.1.20');
    });

    test('uses Android active networks when provided', () async {
      final networks = parseAndroidActiveNetworks([
        {
          'name': 'rmnet_data0',
          'hasDefaultRoute': true,
          'hasInternet': true,
          'validated': true,
          'transportRank': 3,
          'ipv4': ['100.64.5.2'],
          'ipv6': ['2409:8a6a::2'],
        },
        {
          'name': 'wlan0',
          'hasDefaultRoute': false,
          'hasInternet': false,
          'validated': false,
          'transportRank': 1,
          'ipv4': ['192.168.1.20'],
          'ipv6': ['fe80::1'],
        },
      ]);

      expect(
        await getLocalIpAddress(androidNetworksLoader: () async => networks),
        '192.168.1.20',
      );
      expect(
        await getLocalIpAddress(androidNetworksLoader: () async => const []),
        '',
      );
    });

    test(
      'falls back to Dart interfaces when Android probe returns null',
      () async {
        listing([
          _FakeInterface('wlan0', [_v4('192.168.1.20')]),
        ]);

        expect(
          await getLocalIpAddress(androidNetworksLoader: () async => null),
          '192.168.1.20',
        );
      },
    );

    test('returns an empty string when nothing is listed', () async {
      listing([]);

      expect(await getLocalIpAddress(), '');
    });

    test('never asks for the loopback interface', () async {
      bool? asked;
      listNetworkInterfaces = ({bool includeLoopback = false}) async {
        asked = includeLoopback;
        return [];
      };
      readWindowsNetworkSnapshot = (_) => null;
      readLinuxOperStates = (_) => const {};
      readDefaultRoutes = () async => const [];

      await getLocalIpAddress();

      expect(asked, isFalse);
    });
  });

  group('route and address table parsers', () {
    test('parses Windows IP forward table default routes', () {
      final bytes = _buildIpForwardTable([
        (
          dest: [0, 0, 0, 0],
          mask: [0, 0, 0, 0],
          nextHop: [192, 168, 1, 1],
          ifIndex: 3,
          type: 4,
          metric: 25,
        ),
        (
          dest: [192, 168, 1, 0],
          mask: [255, 255, 255, 0],
          nextHop: [0, 0, 0, 0],
          ifIndex: 3,
          type: 3,
          metric: 281,
        ),
        (
          dest: [0, 0, 0, 0],
          mask: [0, 0, 0, 0],
          nextHop: [192, 168, 50, 1],
          ifIndex: 7,
          type: 2,
          metric: 55,
        ),
      ]);

      final routes = parseWindowsIpForwardTable(bytes);

      expect(routes, hasLength(1));
      expect(routes.single.interfaceIndex, 3);
      expect(routes.single.metric, 25);
      expect(routes.single.nextHop, '192.168.1.1');
    });

    test('filters disconnected, deleted, and transient Windows IP rows', () {
      final bytes = _buildIpAddrTable([
        (ip: [192, 168, 1, 20], ifIndex: 3, type: 0x0005),
        (ip: [192, 168, 50, 35], ifIndex: 7, type: 0x000c),
        (ip: [192, 168, 2, 1], ifIndex: 8, type: 0x0040),
        (ip: [192, 168, 3, 1], ifIndex: 9, type: 0x0080),
      ]);

      final addresses = parseWindowsIpAddrTable(bytes);

      expect(addresses, {
        3: {'192.168.1.20'},
      });
    });

    test('parses Linux /proc/net/route default entries', () {
      final expectedGateway = Endian.host == Endian.little
          ? '0101A8C0'
          : 'C0A80101';
      final routes = parseLinuxProcNetRoute(
        'Iface Destination Gateway Flags RefCnt Use Metric Mask MTU Win IRTT\n'
        'eth0 00000000 $expectedGateway 0003 0 0 100 00000000 0 0 0\n'
        'wlan0 00000000 $expectedGateway 0002 0 0 50 00000000 0 0 0\n'
        'eth0 0001A8C0 00000000 0001 0 0 100 00FFFFFF 0 0 0\n',
      );

      expect(routes, hasLength(1));
      expect(routes.single.interfaceName, 'eth0');
      expect(routes.single.metric, 100);
      expect(routes.single.nextHop, '192.168.1.1');
    });

    test('parses Linux ip route show default output', () {
      final routes = parseLinuxDefaultRoutes(
        'default via 192.168.1.1 dev enp3s0 proto dhcp metric 100\n'
        'default dev tun0 scope link metric 50\n'
        '192.168.1.0/24 dev enp3s0 proto kernel scope link\n',
      );

      expect(routes, hasLength(2));
      expect(routes[0].interfaceName, 'enp3s0');
      expect(routes[0].metric, 100);
      expect(routes[0].nextHop, '192.168.1.1');
      expect(routes[1].interfaceName, 'tun0');
      expect(routes[1].nextHop, isNull);
    });

    test('parses macOS netstat default routes preferring global default', () {
      final routes = parseMacOsDefaultRoutes(
        'Routing tables\n'
        'Internet:\n'
        'Destination        Gateway            Flags   Netif Expire\n'
        'default            192.168.50.1       UGScIg  en0\n'
        'default            192.168.1.1        UGScg   en5   120\n'
        'default            link#20            UCSIg   utun4\n',
      );

      expect(routes, hasLength(3));
      expect(routes[1].interfaceName, 'en5');
      expect(routes[1].metric, lessThan(routes[0].metric));
      expect(routes[1].nextHop, '192.168.1.1');
      expect(routes[2].nextHop, isNull);
    });
  });

  group('network interface filtering', () {
    test('detects self TUN interface names', () {
      for (final name in [
        'FlClash',
        'flclash',
        'Meta',
        'tun0',
        'utun4',
        'Wintun',
        'CustomTun',
      ]) {
        expect(
          isSelfTunInterface(name, device: 'CustomTun'),
          isTrue,
          reason: name,
        );
      }
      for (final name in ['eth0', 'wlan0', 'en0', 'Ethernet', '']) {
        expect(
          isSelfTunInterface(name, device: 'CustomTun'),
          isFalse,
          reason: name,
        );
      }
    });

    test('excludes requested interface names case-insensitively', () async {
      listing([
        _FakeInterface('FlClash', [_v4('198.18.0.1')]),
        _FakeInterface('eth0', [_v4('192.168.1.2')]),
      ]);

      final result = await listAvailableNetworkInterfaces(
        excludeNames: {'flclash'},
      );

      expect(result.map((item) => item.name), ['eth0']);
    });
  });
}
