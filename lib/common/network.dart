import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

typedef WindowsNetworkSnapshotReader =
    WindowsNetworkSnapshot? Function(Iterable<int> interfaceIndices);

typedef LinuxOperStatesReader = Map<String, bool> Function(Iterable<String>);

typedef DefaultRoutesReader = Future<List<DefaultRouteCandidate>> Function();

typedef AndroidNetworksLoader = Future<List<LocalNetworkInterface>?> Function();

class LocalNetworkAddress {
  const LocalNetworkAddress({required this.address, required this.type});

  final String address;
  final InternetAddressType type;
}

class LocalNetworkInterface {
  const LocalNetworkInterface({
    required this.name,
    required this.addresses,
    this.index,
    this.hasDefaultRoute,
    this.transportRank = 0,
    this.validated = false,
    this.hasInternet = false,
  });

  final String name;
  final List<LocalNetworkAddress> addresses;
  final int? index;
  final bool? hasDefaultRoute;
  final int transportRank;
  final bool validated;
  final bool hasInternet;
}

class DefaultRouteCandidate {
  const DefaultRouteCandidate({
    required this.metric,
    this.interfaceIndex,
    this.interfaceName,
    this.nextHop,
  });

  final int metric;
  final int? interfaceIndex;
  final String? interfaceName;
  final String? nextHop;
}

class WindowsNetworkSnapshot {
  const WindowsNetworkSnapshot({
    required this.defaultRoutes,
    required this.operStatusByIndex,
    required this.activeAddressesByIndex,
  });

  final List<DefaultRouteCandidate> defaultRoutes;
  final Map<int, int> operStatusByIndex;
  final Map<int, Set<String>>? activeAddressesByIndex;
}

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);

@visibleForTesting
WindowsNetworkSnapshotReader readWindowsNetworkSnapshot = (interfaceIndices) =>
    Platform.isWindows ? _readWindowsNetworkSnapshot(interfaceIndices) : null;

@visibleForTesting
LinuxOperStatesReader readLinuxOperStates = (names) =>
    Platform.isLinux ? _readLinuxOperStates(names) : const {};

@visibleForTesting
DefaultRoutesReader readDefaultRoutes = _readDefaultRoutes;

const _noError = 0;
const _errorInsufficientBuffer = 122;
const _mibIpForwardRowSize = 56;
const _mibIpRouteTypeInvalid = 2;
const _mibIpAddrRowSize = 24;
const _mibIpAddrDisconnected = 0x0008;
const _mibIpAddrDeleted = 0x0040;
const _mibIpAddrTransient = 0x0080;
const _mibIpAddrInvalidMask =
    _mibIpAddrDisconnected | _mibIpAddrDeleted | _mibIpAddrTransient;
const _mibIfRowSize = 860;
const _mibIfRowIndexOffset = 512;
const _mibIfRowOperStatusOffset = 544;
const _ifOperStatusConnected = 4;
const _ifOperStatusOperational = 5;
const _routeCommandTimeout = Duration(seconds: 2);

final _virtualTunPattern = RegExp(
  r'^(u?tun\d+|wintun\d*)$',
  caseSensitive: false,
);

final _virtualInterfacePattern = RegExp(
  r'^(vethernet|vmnet\d*|vboxnet\d*|docker\d*|veth|br-|virbr\d*|'
  r'tailscale\d*|zerotier|zt[a-z0-9]+|wg\d*|tap(\d+|-|$)|ppp\d*|'
  r'dummy\d*|awdl\d*|llw\d*|bridge\d*|anpi\d*|gif\d*|stf\d*|xhc\d*|'
  r'p2p\d*|ap\d*)|'
  r'(vmware|virtualbox|hamachi|radmin|bluetooth|蓝牙|'
  r'本地连接\*|local area connection\*)',
  caseSensitive: false,
);

final _lanInterfacePattern = RegExp(
  r'^(wlan|wi-fi|ethernet|以太网|eth\d*|en\d+|enp|eno|ens|wl|'
  r'本地连接( \d+)?$|local area connection( \d+)?$)',
  caseSensitive: false,
);

final _linuxDevPattern = RegExp(r'\bdev\s+(\S+)');
final _linuxViaPattern = RegExp(r'\bvia\s+(\S+)');
final _linuxMetricPattern = RegExp(r'\bmetric\s+(\d+)');
final _whitespacePattern = RegExp(r'\s+');

bool isSelfTunInterface(String name, {String device = ''}) {
  final normalized = name.trim().toLowerCase();
  if (normalized.isEmpty) {
    return false;
  }
  final targetDevice = device.trim().toLowerCase();
  return (targetDevice.isNotEmpty && normalized == targetDevice) ||
      normalized == 'flclash' ||
      normalized == 'meta' ||
      _virtualTunPattern.hasMatch(normalized);
}

Future<List<NetworkInterface>> listAvailableNetworkInterfaces({
  bool includeLoopback = false,
  Set<String> excludeNames = const {},
}) async {
  final interfaces = await listNetworkInterfaces(
    includeLoopback: includeLoopback,
  );
  if (excludeNames.isEmpty) {
    return interfaces;
  }
  final excluded = {for (final name in excludeNames) name.toLowerCase()};
  return [
    for (final item in interfaces)
      if (!excluded.contains(item.name.toLowerCase())) item,
  ];
}

extension NetworkInterfaceExt on NetworkInterface {
  bool get isWifi {
    final nameLowCase = name.toLowerCase();
    if (nameLowCase.contains('wlan') ||
        nameLowCase.contains('wi-fi') ||
        nameLowCase == 'en0' ||
        nameLowCase == 'eth0') {
      return true;
    }

    return false;
  }

  bool get includesIPv4 {
    return addresses.any((addr) => addr.isIPv4);
  }
}

extension InternetAddressExt on InternetAddress {
  bool get isIPv4 {
    return type == InternetAddressType.IPv4;
  }
}

Future<String?> getLocalIpAddress({
  String tunDevice = '',
  AndroidNetworksLoader? androidNetworksLoader,
}) async {
  if (androidNetworksLoader != null) {
    final androidNetworks = await androidNetworksLoader();
    if (androidNetworks != null) {
      return selectLocalIpAddress(androidNetworks, tunDevice: tunDevice);
    }
  }
  final interfaces = await listNetworkInterfaces(includeLoopback: false);
  final snapshots = [
    for (final item in interfaces)
      LocalNetworkInterface(
        name: item.name,
        index: item.index,
        addresses: [
          for (final addr in item.addresses)
            LocalNetworkAddress(address: addr.address, type: addr.type),
        ],
      ),
  ];
  final windowsSnapshot = readWindowsNetworkSnapshot([
    for (final item in snapshots)
      if (item.index != null && item.index! > 0) item.index!,
  ]);
  final linuxOperStates = windowsSnapshot == null
      ? readLinuxOperStates([for (final item in snapshots) item.name])
      : null;
  final defaultRoutes = windowsSnapshot != null
      ? windowsSnapshot.defaultRoutes
      : await readDefaultRoutes();
  return selectLocalIpAddress(
    snapshots,
    tunDevice: tunDevice,
    defaultRoutes: defaultRoutes,
    operStatusByIndex: windowsSnapshot?.operStatusByIndex,
    activeAddressesByIndex: windowsSnapshot?.activeAddressesByIndex,
    operUpByName: linuxOperStates,
  );
}

@visibleForTesting
List<LocalNetworkInterface> parseAndroidActiveNetworks(List<Object?> raw) {
  final networks = <LocalNetworkInterface>[];
  for (final item in raw) {
    if (item is! Map) {
      continue;
    }
    final rawName = item['name'];
    final name = rawName is String ? rawName : '';
    final addresses = <LocalNetworkAddress>[
      for (final ip in _readStringList(item['ipv4']))
        LocalNetworkAddress(address: ip, type: InternetAddressType.IPv4),
      for (final ip in _readStringList(item['ipv6']))
        LocalNetworkAddress(address: ip, type: InternetAddressType.IPv6),
    ];
    final rawTransport = item['transportRank'];
    final transportRank = rawTransport is int ? rawTransport : 4;
    networks.add(
      LocalNetworkInterface(
        name: name,
        addresses: addresses,
        hasDefaultRoute: item['hasDefaultRoute'] == true,
        transportRank: transportRank,
        validated: item['validated'] == true,
        hasInternet: item['hasInternet'] == true,
      ),
    );
  }
  return networks;
}

List<String> _readStringList(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  return [for (final item in raw) if (item is String) item];
}

@visibleForTesting
String selectLocalIpAddress(
  List<LocalNetworkInterface> interfaces, {
  String tunDevice = '',
  List<DefaultRouteCandidate> defaultRoutes = const [],
  Map<int, int>? operStatusByIndex,
  Map<int, Set<String>>? activeAddressesByIndex,
  Map<String, bool>? operUpByName,
}) {
  _LocalIpCandidate? best;
  for (var order = 0; order < interfaces.length; order++) {
    final iface = interfaces[order];
    if (isSelfTunInterface(iface.name, device: tunDevice)) {
      continue;
    }
    final index = iface.index;
    final operStatus = index == null ? null : operStatusByIndex?[index];
    if (operStatus != null && !_isWindowsOperStatusUp(operStatus)) {
      continue;
    }
    final operUp = operUpByName?[iface.name];
    if (operUp == false) {
      continue;
    }
    final filterActiveIPv4 = index != null && activeAddressesByIndex != null;
    final bestAddress = _pickBestAddress(
      iface.addresses,
      activeIPv4s: filterActiveIPv4 ? activeAddressesByIndex[index] : null,
      filterActiveIPv4: filterActiveIPv4,
    );
    if (bestAddress == null) {
      continue;
    }
    final route = _matchBestRoute(iface, defaultRoutes);
    final hasRoute = iface.hasDefaultRoute ?? route != null;
    final candidate = _LocalIpCandidate(
      address: bestAddress.address,
      transportRank: iface.transportRank,
      routeRank: hasRoute ? 0 : 1,
      virtualRank: _virtualInterfacePattern.hasMatch(iface.name) ? 1 : 0,
      routeMetric: route?.metric ?? 0,
      hopRank: route?.nextHop != null ? 0 : 1,
      validatedRank: iface.validated ? 0 : 1,
      internetRank: iface.hasInternet ? 0 : 1,
      addressRank: bestAddress.rank,
      lanNameRank: _lanInterfacePattern.hasMatch(iface.name) ? 0 : 1,
      order: order,
    );
    if (best == null || _compareCandidates(candidate, best) < 0) {
      best = candidate;
    }
  }
  return best?.address ?? '';
}

class _RankedAddress {
  const _RankedAddress(this.address, this.rank);

  final String address;
  final int rank;
}

class _LocalIpCandidate {
  const _LocalIpCandidate({
    required this.address,
    required this.transportRank,
    required this.routeRank,
    required this.virtualRank,
    required this.routeMetric,
    required this.hopRank,
    required this.validatedRank,
    required this.internetRank,
    required this.addressRank,
    required this.lanNameRank,
    required this.order,
  });

  final String address;
  final int transportRank;
  final int routeRank;
  final int virtualRank;
  final int routeMetric;
  final int hopRank;
  final int validatedRank;
  final int internetRank;
  final int addressRank;
  final int lanNameRank;
  final int order;
}

int _compareCandidates(_LocalIpCandidate a, _LocalIpCandidate b) {
  final byTransport = a.transportRank.compareTo(b.transportRank);
  if (byTransport != 0) {
    return byTransport;
  }
  final byRoute = a.routeRank.compareTo(b.routeRank);
  if (byRoute != 0) {
    return byRoute;
  }
  final byVirtual = a.virtualRank.compareTo(b.virtualRank);
  if (byVirtual != 0) {
    return byVirtual;
  }
  if (a.routeRank == 0) {
    final byMetric = a.routeMetric.compareTo(b.routeMetric);
    if (byMetric != 0) {
      return byMetric;
    }
    final byHop = a.hopRank.compareTo(b.hopRank);
    if (byHop != 0) {
      return byHop;
    }
  }
  final byValidated = a.validatedRank.compareTo(b.validatedRank);
  if (byValidated != 0) {
    return byValidated;
  }
  final byInternet = a.internetRank.compareTo(b.internetRank);
  if (byInternet != 0) {
    return byInternet;
  }
  final byAddress = a.addressRank.compareTo(b.addressRank);
  if (byAddress != 0) {
    return byAddress;
  }
  final byLanName = a.lanNameRank.compareTo(b.lanNameRank);
  if (byLanName != 0) {
    return byLanName;
  }
  return a.order.compareTo(b.order);
}

DefaultRouteCandidate? _matchBestRoute(
  LocalNetworkInterface iface,
  List<DefaultRouteCandidate> routes,
) {
  final nameLower = iface.name.toLowerCase();
  DefaultRouteCandidate? best;
  for (final route in routes) {
    final matchesIndex =
        route.interfaceIndex != null && route.interfaceIndex == iface.index;
    final matchesName =
        route.interfaceName != null &&
        route.interfaceName!.toLowerCase() == nameLower;
    if (!matchesIndex && !matchesName) {
      continue;
    }
    if (best == null || _compareRoutes(route, best) < 0) {
      best = route;
    }
  }
  return best;
}

int _compareRoutes(DefaultRouteCandidate a, DefaultRouteCandidate b) {
  final byMetric = a.metric.compareTo(b.metric);
  if (byMetric != 0) {
    return byMetric;
  }
  final aHop = a.nextHop != null ? 0 : 1;
  final bHop = b.nextHop != null ? 0 : 1;
  return aHop.compareTo(bHop);
}

_RankedAddress? _pickBestAddress(
  List<LocalNetworkAddress> addresses, {
  required Set<String>? activeIPv4s,
  required bool filterActiveIPv4,
}) {
  _RankedAddress? best;
  for (final entry in addresses) {
    if (entry.type == InternetAddressType.IPv4) {
      if (filterActiveIPv4 &&
          (activeIPv4s == null || !activeIPv4s.contains(entry.address))) {
        continue;
      }
      final rank = _rankIPv4(entry.address);
      if (rank == null) {
        continue;
      }
      if (best == null || rank < best.rank) {
        best = _RankedAddress(entry.address, rank);
      }
      continue;
    }
    if (entry.type == InternetAddressType.IPv6) {
      if (!_isUsableIPv6(entry.address)) {
        continue;
      }
      if (best == null || 4 < best.rank) {
        best = _RankedAddress(entry.address, 4);
      }
    }
  }
  return best;
}

int? _rankIPv4(String address) {
  final octets = _parseIPv4(address);
  if (octets == null) {
    return null;
  }
  final a = octets[0];
  final b = octets[1];
  if (a == 0 || a == 127 || (a == 169 && b == 254)) {
    return null;
  }
  if (a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168)) {
    return 0;
  }
  if (a == 100 && b >= 64 && b <= 127) {
    return 2;
  }
  if (a == 198 && (b == 18 || b == 19)) {
    return 3;
  }
  return 1;
}

List<int>? _parseIPv4(String address) {
  final parts = address.split('.');
  if (parts.length != 4) {
    return null;
  }
  final octets = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) {
      return null;
    }
    octets.add(value);
  }
  return octets;
}

bool _isUsableIPv6(String address) {
  final raw = address.split('%').first.toLowerCase();
  if (raw.isEmpty ||
      raw == '::' ||
      raw == '::1' ||
      raw == '0:0:0:0:0:0:0:0' ||
      raw == '0:0:0:0:0:0:0:1') {
    return false;
  }
  final firstGroup = raw.split(':').first;
  final firstHextet = firstGroup.isEmpty
      ? 0
      : int.tryParse(firstGroup, radix: 16);
  if (firstHextet != null && (firstHextet & 0xffc0) == 0xfe80) {
    return false;
  }
  return true;
}

bool _isWindowsOperStatusUp(int status) {
  return status == _ifOperStatusConnected ||
      status == _ifOperStatusOperational;
}

@visibleForTesting
List<DefaultRouteCandidate> parseWindowsIpForwardTable(Uint8List bytes) {
  if (bytes.lengthInBytes < 4) {
    return const [];
  }
  final data = ByteData.sublistView(bytes);
  final count = data.getUint32(0, Endian.little);
  if (count > (bytes.lengthInBytes - 4) ~/ _mibIpForwardRowSize) {
    return const [];
  }
  final routes = <DefaultRouteCandidate>[];
  for (var i = 0; i < count; i++) {
    final base = 4 + i * _mibIpForwardRowSize;
    if (data.getUint32(base, Endian.little) != 0 ||
        data.getUint32(base + 4, Endian.little) != 0) {
      continue;
    }
    if (data.getUint32(base + 20, Endian.little) == _mibIpRouteTypeInvalid) {
      continue;
    }
    final nextHop = _formatIPv4FromBytes(data, base + 12);
    routes.add(
      DefaultRouteCandidate(
        interfaceIndex: data.getUint32(base + 16, Endian.little),
        metric: data.getUint32(base + 36, Endian.little),
        nextHop: nextHop == '0.0.0.0' ? null : nextHop,
      ),
    );
  }
  return routes;
}

@visibleForTesting
Map<int, Set<String>> parseWindowsIpAddrTable(Uint8List bytes) {
  if (bytes.lengthInBytes < 4) {
    return const {};
  }
  final data = ByteData.sublistView(bytes);
  final count = data.getUint32(0, Endian.little);
  if (count > (bytes.lengthInBytes - 4) ~/ _mibIpAddrRowSize) {
    return const {};
  }
  final addresses = <int, Set<String>>{};
  for (var i = 0; i < count; i++) {
    final base = 4 + i * _mibIpAddrRowSize;
    final type = data.getUint16(base + 22, Endian.little);
    if ((type & _mibIpAddrInvalidMask) != 0) {
      continue;
    }
    final index = data.getUint32(base + 4, Endian.little);
    final ip = _formatIPv4FromBytes(data, base);
    (addresses[index] ??= <String>{}).add(ip);
  }
  return addresses;
}

String _formatIPv4FromBytes(ByteData data, int offset) {
  return '${data.getUint8(offset)}.${data.getUint8(offset + 1)}.'
      '${data.getUint8(offset + 2)}.${data.getUint8(offset + 3)}';
}

@visibleForTesting
List<DefaultRouteCandidate> parseLinuxProcNetRoute(String content) {
  final routes = <DefaultRouteCandidate>[];
  final lines = content.split('\n');
  for (var i = 1; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final cols = trimmed.split(_whitespacePattern);
    if (cols.length < 8) {
      continue;
    }
    final device = cols[0];
    final destination = cols[1];
    final gatewayHex = cols[2];
    final flags = int.tryParse(cols[3], radix: 16);
    final metric = int.tryParse(cols[6]);
    final mask = cols[7];
    if (device.isEmpty ||
        destination != '00000000' ||
        mask != '00000000' ||
        flags == null ||
        (flags & 0x1) == 0 ||
        metric == null) {
      continue;
    }
    final nextHop = (flags & 0x2) != 0
        ? _parseProcRouteIPv4(gatewayHex)
        : null;
    routes.add(
      DefaultRouteCandidate(
        interfaceName: device,
        metric: metric,
        nextHop: nextHop,
      ),
    );
  }
  return routes;
}

String? _parseProcRouteIPv4(String hex) {
  if (hex.length != 8) {
    return null;
  }
  final value = int.tryParse(hex, radix: 16);
  if (value == null || value == 0) {
    return null;
  }
  final buffer = ByteData(4)..setUint32(0, value, Endian.host);
  return _formatIPv4FromBytes(buffer, 0);
}

@visibleForTesting
List<DefaultRouteCandidate> parseLinuxDefaultRoutes(String output) {
  final routes = <DefaultRouteCandidate>[];
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('default ')) {
      continue;
    }
    final device = _linuxDevPattern.firstMatch(trimmed)?.group(1);
    if (device == null || device.isEmpty) {
      continue;
    }
    final rawHop = _linuxViaPattern.firstMatch(trimmed)?.group(1);
    final nextHop = rawHop != null && _parseIPv4(rawHop) != null
        ? rawHop
        : null;
    final metricText = _linuxMetricPattern.firstMatch(trimmed)?.group(1);
    final metric = metricText == null ? 0 : int.parse(metricText);
    routes.add(
      DefaultRouteCandidate(
        interfaceName: device,
        metric: metric,
        nextHop: nextHop,
      ),
    );
  }
  return routes;
}

@visibleForTesting
List<DefaultRouteCandidate> parseMacOsDefaultRoutes(String output) {
  final routes = <DefaultRouteCandidate>[];
  var order = 0;
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('default')) {
      continue;
    }
    final cols = trimmed.split(_whitespacePattern);
    if (cols.length < 4 || cols[0] != 'default') {
      continue;
    }
    final nextHop = _parseIPv4(cols[1]) != null ? cols[1] : null;
    final flags = cols[2];
    final device = cols[3];
    if (device.isEmpty) {
      continue;
    }
    // Interface-scoped routes carry I and lose to global defaults.
    final metric = (flags.contains('I') ? 1000 : 0) + order++;
    routes.add(
      DefaultRouteCandidate(
        interfaceName: device,
        metric: metric,
        nextHop: nextHop,
      ),
    );
  }
  return routes;
}

Map<String, bool> _readLinuxOperStates(Iterable<String> names) {
  final states = <String, bool>{};
  for (final name in names.toSet()) {
    if (name.isEmpty || name.contains('/') || name.contains(r'\')) {
      continue;
    }
    try {
      final state = File('/sys/class/net/$name/operstate')
          .readAsStringSync()
          .trim()
          .toLowerCase();
      if (state.isNotEmpty) {
        states[name] =
            state != 'down' &&
            state != 'dormant' &&
            state != 'lowerlayerdown' &&
            state != 'notpresent';
      }
    } on Object {
      continue;
    }
  }
  return states;
}

Future<List<DefaultRouteCandidate>> _readDefaultRoutes() async {
  try {
    if (Platform.isLinux) {
      final procFile = File('/proc/net/route');
      if (procFile.existsSync()) {
        final routes = parseLinuxProcNetRoute(await procFile.readAsString());
        if (routes.isNotEmpty) {
          return routes;
        }
      }
      final executable = File('/sbin/ip').existsSync()
          ? '/sbin/ip'
          : File('/usr/sbin/ip').existsSync()
          ? '/usr/sbin/ip'
          : 'ip';
      final result = await Process.run(executable, [
        '-4',
        'route',
        'show',
        'default',
      ]).timeout(_routeCommandTimeout);
      if (result.exitCode != 0) {
        return const [];
      }
      return parseLinuxDefaultRoutes(result.stdout.toString());
    }
    if (Platform.isMacOS) {
      final executable = File('/usr/sbin/netstat').existsSync()
          ? '/usr/sbin/netstat'
          : 'netstat';
      final result = await Process.run(executable, [
        '-rn',
        '-f',
        'inet',
      ]).timeout(_routeCommandTimeout);
      if (result.exitCode != 0) {
        return const [];
      }
      return parseMacOsDefaultRoutes(result.stdout.toString());
    }
  } on Object {
    return const [];
  }
  return const [];
}

typedef _GetIpTableNative =
    Uint32 Function(Pointer<Uint8>, Pointer<Uint32>, Int32);
typedef _GetIpTable = int Function(Pointer<Uint8>, Pointer<Uint32>, int);
typedef _GetIfEntryNative = Uint32 Function(Pointer<Uint8>);
typedef _GetIfEntry = int Function(Pointer<Uint8>);

WindowsNetworkSnapshot? _readWindowsNetworkSnapshot(
  Iterable<int> interfaceIndices,
) {
  try {
    final iphlpapi = DynamicLibrary.open('iphlpapi.dll');
    final getIpForwardTable = iphlpapi
        .lookupFunction<_GetIpTableNative, _GetIpTable>('GetIpForwardTable');
    final getIpAddrTable = iphlpapi
        .lookupFunction<_GetIpTableNative, _GetIpTable>('GetIpAddrTable');
    final getIfEntry = iphlpapi
        .lookupFunction<_GetIfEntryNative, _GetIfEntry>('GetIfEntry');

    final forwardBytes = _readWindowsTable(getIpForwardTable);
    final addrBytes = _readWindowsTable(getIpAddrTable);
    final operStatusByIndex = <int, int>{};
    final row = calloc<Uint8>(_mibIfRowSize);
    try {
      final rowBytes = row.asTypedList(_mibIfRowSize);
      final rowData = ByteData.sublistView(rowBytes);
      for (final index in interfaceIndices.toSet()) {
        rowBytes.fillRange(0, _mibIfRowSize, 0);
        rowData.setUint32(_mibIfRowIndexOffset, index, Endian.little);
        if (getIfEntry(row) == _noError) {
          operStatusByIndex[index] = rowData.getUint32(
            _mibIfRowOperStatusOffset,
            Endian.little,
          );
        }
      }
    } finally {
      calloc.free(row);
    }

    return WindowsNetworkSnapshot(
      defaultRoutes: forwardBytes == null
          ? const []
          : parseWindowsIpForwardTable(forwardBytes),
      operStatusByIndex: operStatusByIndex,
      activeAddressesByIndex: addrBytes == null
          ? null
          : parseWindowsIpAddrTable(addrBytes),
    );
  } on Object {
    return null;
  }
}

Uint8List? _readWindowsTable(_GetIpTable reader) {
  final sizePtr = calloc<Uint32>();
  try {
    var status = reader(nullptr, sizePtr, 0);
    for (var attempt = 0; attempt < 3; attempt++) {
      if (status != _errorInsufficientBuffer) {
        return null;
      }
      final size = sizePtr.value;
      if (size < 4) {
        return null;
      }
      final buffer = calloc<Uint8>(size);
      try {
        status = reader(buffer, sizePtr, 0);
        if (status == _noError) {
          return Uint8List.fromList(buffer.asTypedList(size));
        }
      } finally {
        calloc.free(buffer);
      }
    }
    return null;
  } finally {
    calloc.free(sizePtr);
  }
}
