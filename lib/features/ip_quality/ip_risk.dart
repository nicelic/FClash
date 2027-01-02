import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/providers/bounded_keep_alive.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rust_api/rust_api.dart';

enum IpRiskLevel { low, medium, high, veryHigh }

enum IpRiskGroup { datacenter, blacklist, proxy }

enum IpRiskAmount { low, medium, high }

enum IpRiskShare { little, some, almostAll }

enum IpRiskConnection { server, vpn, publicProxy, tor, webProxy }

class IpRiskCheck {
  const IpRiskCheck({
    required this.group,
    required this.name,
    required this.hit,
  });

  final IpRiskGroup group;
  final String name;
  final bool? hit;

  IpRiskCheck copyWith({IpRiskGroup? group, String? name, bool? hit}) {
    return IpRiskCheck(
      group: group ?? this.group,
      name: name ?? this.name,
      hit: hit ?? this.hit,
    );
  }

  factory IpRiskCheck.fromJson(Map<String, dynamic> json) {
    return IpRiskCheck(
      group: IpRiskGroup.values.firstWhere(
        (item) => item.name == json['group'],
        orElse: () => IpRiskGroup.proxy,
      ),
      name: json['name']?.toString() ?? '',
      hit: json['hit'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    'group': group.name,
    'name': name,
    'hit': hit,
  };
}

class IpRiskNote {
  const IpRiskNote({
    this.direct,
    this.isp = '',
    this.amount,
    this.share,
    this.operatorName = '',
    this.operatorLevel,
    this.ownerName = '',
    this.ownerLevel,
    this.connection,
    this.warning,
  });

  final bool? direct;
  final String isp;
  final IpRiskAmount? amount;
  final IpRiskShare? share;
  final String operatorName;
  final IpRiskLevel? operatorLevel;
  final String ownerName;
  final IpRiskLevel? ownerLevel;
  final IpRiskConnection? connection;
  final IpRiskLevel? warning;

  factory IpRiskNote.fromJson(Map<String, dynamic> json) {
    return IpRiskNote(
      direct: json['direct'] as bool?,
      isp: json['isp']?.toString() ?? '',
      amount: _enumByName(IpRiskAmount.values, json['amount']),
      share: _enumByName(IpRiskShare.values, json['share']),
      operatorName: json['operatorName']?.toString() ?? '',
      operatorLevel: _enumByName(IpRiskLevel.values, json['operatorLevel']),
      ownerName: json['ownerName']?.toString() ?? '',
      ownerLevel: _enumByName(IpRiskLevel.values, json['ownerLevel']),
      connection: _enumByName(IpRiskConnection.values, json['connection']),
      warning: _enumByName(IpRiskLevel.values, json['warning']),
    );
  }

  Map<String, dynamic> toJson() => {
    if (direct != null) 'direct': direct,
    'isp': isp,
    if (amount != null) 'amount': amount!.name,
    if (share != null) 'share': share!.name,
    'operatorName': operatorName,
    if (operatorLevel != null) 'operatorLevel': operatorLevel!.name,
    'ownerName': ownerName,
    if (ownerLevel != null) 'ownerLevel': ownerLevel!.name,
    if (connection != null) 'connection': connection!.name,
    if (warning != null) 'warning': warning!.name,
  };
}

class IpRiskReport {
  const IpRiskReport({
    required this.ip,
    required this.score,
    required this.level,
    required this.country,
    required this.countryCode,
    required this.region,
    required this.city,
    required this.asn,
    required this.organization,
    required this.checks,
    this.hostname = '',
    this.isp = '',
    this.note,
  });

  final String ip;
  final int score;
  final IpRiskLevel level;
  final String hostname;
  final String country;
  final String countryCode;
  final String region;
  final String city;
  final String asn;
  final String isp;
  final String organization;
  final List<IpRiskCheck> checks;
  final IpRiskNote? note;

  bool get isRisky => level != IpRiskLevel.low;

  bool get isHomeBroadband =>
      checks.isNotEmpty &&
      checks.any((check) => check.group == IpRiskGroup.datacenter) &&
      checks.every((check) => check.hit != true);

  int get displayScore => !isHomeBroadband && score == 0 ? 1 : score;

  IpRiskReport get normalized => !isHomeBroadband && score == 0
      ? IpRiskReport(
          ip: ip,
          score: 1,
          level: level,
          hostname: hostname,
          country: country,
          countryCode: countryCode,
          region: region,
          city: city,
          asn: asn,
          isp: isp,
          organization: organization,
          checks: checks,
          note: note,
        )
      : this;

  List<IpRiskCheck> checksFor(IpRiskGroup group) {
    return checks.where((check) => check.group == group).toList();
  }

  factory IpRiskReport.fromJson(Map<String, dynamic> json) {
    final checksRaw = json['checks'];
    final noteRaw = json['note'];
    return IpRiskReport(
      ip: json['ip']?.toString() ?? '',
      score: (json['score'] as num?)?.toInt().clamp(0, 100) ?? 0,
      level: _enumByName(IpRiskLevel.values, json['level']) ?? IpRiskLevel.low,
      hostname: json['hostname']?.toString() ?? '',
      country: json['country']?.toString() ?? '',
      countryCode: json['countryCode']?.toString() ?? '',
      region: json['region']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      asn: json['asn']?.toString() ?? '',
      isp: json['isp']?.toString() ?? '',
      organization: json['organization']?.toString() ?? '',
      checks: [
        if (checksRaw is List)
          for (final item in checksRaw)
            if (item is Map<String, dynamic>) IpRiskCheck.fromJson(item),
      ],
      note: noteRaw is Map<String, dynamic>
          ? IpRiskNote.fromJson(noteRaw)
          : null,
    ).normalized;
  }

  Map<String, dynamic> toJson() => {
    'ip': ip,
    'score': score,
    'level': level.name,
    'hostname': hostname,
    'country': country,
    'countryCode': countryCode,
    'region': region,
    'city': city,
    'asn': asn,
    'isp': isp,
    'organization': organization,
    'checks': [for (final check in checks) check.toJson()],
    if (note != null) 'note': note!.toJson(),
  };
}

T? _enumByName<T extends Enum>(List<T> values, Object? name) {
  if (name is! String) {
    return null;
  }
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return null;
}

Future<IpRiskReport> fetchIpRisk(
  String ip, {
  bool force = false,
  CancelSignal? cancelSignal,
  HttpTransport? transport,
  IpCacheStore? cache,
}) async {
  final store = cache ?? ipCacheStore;
  if (!force) {
    final cached = await store.readRiskJson(ip);
    if (cached != null) {
      try {
        return IpRiskReport.fromJson(cached);
      } catch (error) {
        debugPrint('Cached IP risk report invalid for $ip: $error');
      }
    }
  }
  const timeout = Duration(seconds: 10);
  final uri = Uri.parse(
    'https://scamalytics.com/ip/${Uri.encodeComponent(ip)}',
  );
  final state = request.syncRoutedState(uri);
  final client = transport ?? request.transport;
  final response = await client.send(
    HttpRequestOptions(
      method: 'GET',
      uri: uri,
      timeout: timeout,
      connectTimeout: timeout,
      routed: state.routed,
      insecure: state.insecure,
      cancelSignal: cancelSignal,
    ),
  );
  final bytes = response.data;
  if (response.statusCode != HttpStatus.ok || bytes == null) {
    throw const HttpException('ip risk request failed');
  }
  final risk = parseIpRiskReport(ip, bytes);
  if (risk == null) {
    throw const FormatException('ip risk response was not recognized');
  }
  await store.writeRiskJson(ip, risk.toJson());
  return risk;
}

final _ipRiskKeepAlive = BoundedKeepAliveCache<String>(100);

void clearIpRiskKeepAlive() {
  _ipRiskKeepAlive.clear();
}

final ipRiskProvider = FutureProvider.autoDispose.family<IpRiskReport, String>((
  ref,
  ip,
) async {
  final cancelSignal = CancelSignal();
  ref.onDispose(cancelSignal.cancel);
  final risk = await fetchIpRisk(ip, cancelSignal: cancelSignal);
  if (!ref.mounted) {
    return risk;
  }
  final close = ref.keepAlive().close;
  _ipRiskKeepAlive.retain(ip, close);
  ref.onDispose(() => _ipRiskKeepAlive.release(ip, close));
  return risk;
});

IpRiskReport? parseIpRiskReport(String ip, List<int> data) {
  final bytes = data is Uint8List ? data : Uint8List.fromList(data);
  final raw = RustUtilsFfi.instance.parseIpRisk(bytes);
  if (raw == null) {
    return null;
  }
  final region = raw['region']?.toString() ?? '';
  final rawCountryCode = raw['countryCode']?.toString() ?? '';
  final rawCountryName = raw['countryName']?.toString();
  final countryCode = normalizeCountryCode(
    rawCountryCode,
    rawCountryName,
    region,
  );
  final country = normalizeCountry(rawCountryName, countryCode, region) ?? '';
  final checksRaw = raw['checks'];
  final noteRaw = raw['note'];
  return IpRiskReport(
    ip: ip,
    score: (raw['score'] as num?)?.toInt().clamp(0, 100) ?? 0,
    level: _enumByName(IpRiskLevel.values, raw['level']) ?? IpRiskLevel.low,
    hostname: raw['hostname']?.toString() ?? '',
    country: country,
    countryCode: countryCode,
    region: region,
    city: raw['city']?.toString() ?? '',
    asn: raw['asn']?.toString() ?? '',
    isp: raw['isp']?.toString() ?? '',
    organization: raw['organization']?.toString() ?? '',
    checks: [
      if (checksRaw is List)
        for (final item in checksRaw)
          if (item is Map<String, dynamic>) IpRiskCheck.fromJson(item),
    ],
    note: noteRaw is Map<String, dynamic> ? IpRiskNote.fromJson(noteRaw) : null,
  ).normalized;
}
