import 'dart:io';

import 'package:flutter/foundation.dart';

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);

final _virtualTunPattern = RegExp(
  r'^(u?tun\d+|wintun\d*)$',
  caseSensitive: false,
);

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

Future<String?> getLocalIpAddress() async {
  final List<NetworkInterface> interfaces =
      await listNetworkInterfaces(includeLoopback: false)
        ..sort((a, b) {
          if (a.isWifi && !b.isWifi) return -1;
          if (!a.isWifi && b.isWifi) return 1;
          if (a.includesIPv4 && !b.includesIPv4) return -1;
          if (!a.includesIPv4 && b.includesIPv4) return 1;
          return 0;
        });
  for (final interface in interfaces) {
    final addresses = interface.addresses;
    if (addresses.isEmpty) {
      continue;
    }
    addresses.sort((a, b) {
      if (a.isIPv4 && !b.isIPv4) return -1;
      if (!a.isIPv4 && b.isIPv4) return 1;
      return 0;
    });
    return addresses.first.address;
  }
  return '';
}
