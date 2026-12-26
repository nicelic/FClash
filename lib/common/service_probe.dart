import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

const directOutbound = 'DIRECT';
const routedOutbound = '';

/// [id] must match the checker name registered in core/service_check.go.
enum ServiceTarget {
  google('google', 'Google', 'google'),
  github('github', 'GitHub', 'github'),
  youtube('youtube', 'YouTube', 'youtube'),
  chatgpt('chatgpt', 'ChatGPT', 'openai'),
  claude('claude', 'Claude', 'claude'),
  gemini('gemini', 'Gemini', 'gemini'),
  netflix('netflix', 'Netflix', 'netflix'),
  disneyPlus('disney-plus', 'Disney+', 'disneyplus'),
  primeVideo('prime-video', 'Prime Video', 'primevideo'),
  spotify('spotify', 'Spotify', 'spotify'),
  tiktok('tiktok', 'TikTok', 'tiktok'),
  discord('discord', 'Discord', 'discord'),
  bilibili('bilibili', 'bilibili', 'bilibili');

  const ServiceTarget(this.id, this.label, this.icon);

  final String id;
  final String label;
  final String icon;

  static ServiceTarget? byId(String id) {
    for (final target in values) {
      if (target.id == id) return target;
    }
    return null;
  }
}

enum ServiceProbeStatus {
  available('available'),
  unavailable('unavailable'),
  restricted('restricted'),
  disallowedIsp('disallowed-isp'),
  blocked('blocked'),
  unsupportedRegion('unsupported-region'),
  originalsOnly('originals-only'),
  comingSoon('coming-soon'),
  timeout('timeout'),
  failed('failed');

  const ServiceProbeStatus(this.id);

  final String id;

  static ServiceProbeStatus byId(String id) {
    for (final status in values) {
      if (status.id == id) return status;
    }
    return ServiceProbeStatus.failed;
  }
}

List<ServiceTarget> orderServiceTargets(List<String> order) {
  return {
    for (final id in order) ?ServiceTarget.byId(id),
    ...ServiceTarget.values,
  }.toList();
}

class ServiceCheck {
  const ServiceCheck(
    this.status, {
    this.delay,
    this.chains = const [],
    this.region,
    this.checkedAt,
    this.coreEpoch = 0,
    this.picksVersion = 0,
  });

  factory ServiceCheck.of(ServiceCheckItem item) {
    return ServiceCheck(
      ServiceProbeStatus.byId(item.status),
      delay: item.delay > 0 ? item.delay : null,
      chains: item.chains,
      region: item.region.isEmpty ? null : item.region,
      checkedAt: item.checkedAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(item.checkedAt)
          : null,
      coreEpoch: item.coreEpoch,
      picksVersion: item.picksVersion,
    );
  }

  final ServiceProbeStatus status;
  final int? delay;
  final List<String> chains;
  final String? region;
  final DateTime? checkedAt;
  final int coreEpoch;
  final int picksVersion;

  String? get node => chains.firstOrNull;

  @override
  bool operator ==(Object other) =>
      other is ServiceCheck &&
      other.status == status &&
      other.delay == delay &&
      listEquals(other.chains, chains) &&
      other.region == region &&
      other.checkedAt == checkedAt &&
      other.coreEpoch == coreEpoch &&
      other.picksVersion == picksVersion;

  @override
  int get hashCode => Object.hash(
    status,
    delay,
    Object.hashAll(chains),
    region,
    checkedAt,
    coreEpoch,
    picksVersion,
  );

  @override
  String toString() =>
      'ServiceCheck(${status.id}, delay: $delay, node: $node, region: $region)';
}

/// An empty [proxyName] lets the Core route by its rules; an empty [targets]
/// checks every service.
Future<Map<ServiceTarget, ServiceCheck>> checkServices(
  CoreController core, {
  String proxyName = '',
  List<ServiceTarget> targets = const [],
  Duration timeout = probeTimeoutDuration,
}) async {
  final items = await core.serviceCheck(
    ServiceCheckParams(
      proxyName: proxyName,
      names: targets.map((target) => target.id).toList(),
      timeout: timeout.inMilliseconds,
    ),
  );
  return {
    for (final item in items)
      ?ServiceTarget.byId(item.name): ServiceCheck.of(item),
  };
}

typedef _SnapshotParser = OutboundIpSnapshot? Function(String body, String url);

const _unknownCountryCodes = {'XX', 'ZZ', 'AA', 'XA', 'XB', 'UN', 'EU', 'AP'};

final _countryCodeReg = RegExp(r'^[A-Z]{2}$');
final _asnSplitReg = RegExp(r'^(AS\d+)\s*(.*)$', caseSensitive: false);
final _digitsOnlyReg = RegExp(r'^\d+$');
final _ipipTextReg = RegExp(
  r'IP[：:]\s*([0-9a-fA-F.:]+).*?来自于[：:]\s*([^\r\n]+)',
);

String? _str(Object? value) {
  if (value is! String) {
    return null;
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  return value is Map<String, dynamic> ? value : const {};
}

String? _formatAsn(Object? value) {
  if (value is int && value > 0) {
    return 'AS$value';
  }
  final text = _str(value);
  if (text == null) {
    return null;
  }
  if (_digitsOnlyReg.hasMatch(text)) {
    return 'AS$text';
  }
  final match = _asnSplitReg.firstMatch(text);
  if (match != null) {
    return match.group(1)!.toUpperCase();
  }
  return text;
}

(String?, String?) _splitAsnAndName(Object? value) {
  final text = _str(value);
  if (text == null) {
    return (null, null);
  }
  final match = _asnSplitReg.firstMatch(text);
  if (match == null) {
    return (null, text);
  }
  final name = _str(match.group(2));
  return (match.group(1)!.toUpperCase(), name);
}

_SnapshotParser _jsonSnapshot(
  OutboundIpSnapshot? Function(Map<String, dynamic> json, String url) parse,
) {
  return (body, url) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    return parse(decoded, url);
  };
}

OutboundIpSnapshot? _parseCloudflareTrace(String body, String url) {
  final info = IpInfo.fromCloudflareTrace(body);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpSb(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromIpSbJson(json);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(json['country']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['asn_organization']) ?? _str(json['organization']),
    isp: _str(json['isp']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpInfoIo(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromIpInfoIoJson(json);
  final (asn, asName) = _splitAsnAndName(json['org']);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    province: _str(json['region']),
    city: _str(json['city']),
    asn: asn,
    asName: asName,
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpWhoIs(Map<String, dynamic> json, String url) {
  if (json['success'] == false) {
    return null;
  }
  final info = IpInfo.fromIpWhoIsJson(json);
  final connection = _map(json['connection']);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(json['country']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(connection['asn']),
    asName: _str(connection['org']),
    isp: _str(connection['isp']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpApi(Map<String, dynamic> json, String url) {
  final status = _str(json['status']);
  if (status != null && status != 'success') {
    return null;
  }
  final info = IpInfo.fromIpAPIJson(json);
  final (asn, asName) = _splitAsnAndName(json['as']);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(json['country']),
    province: _str(json['regionName']),
    city: _str(json['city']),
    asn: asn,
    asName: _str(json['org']) ?? asName,
    isp: _str(json['isp']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseGeoJs(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromGeoJsJson(json);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(json['country']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['organization_name']) ?? _str(json['organization']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseCountryIs(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromCountryIsJson(json);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpQuery(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromIpQueryJson(json);
  final location = _map(json['location']);
  final isp = _map(json['isp']);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(location['country']),
    province: _str(location['state']),
    city: _str(location['city']),
    asn: _formatAsn(isp['asn']),
    asName: _str(isp['org']),
    isp: _str(isp['isp']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIdentMe(Map<String, dynamic> json, String url) {
  final info = IpInfo.fromIdentMeJson(json);
  return OutboundIpSnapshot(
    ip: info.ip,
    countryCode: info.countryCode,
    country: _str(json['country']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['aso']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseFreeIpApi(Map<String, dynamic> json, String url) {
  final ip = _str(json['ipAddress']);
  final countryCode = _str(json['countryCode']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['countryName']),
    province: _str(json['regionName']),
    city: _str(json['cityName']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['asnOrganization']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIp2Location(Map<String, dynamic> json, String url) {
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country_name']),
    province: _str(json['region_name']),
    city: _str(json['city_name']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['as']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpApiCo(Map<String, dynamic> json, String url) {
  if (json['error'] == true) {
    return null;
  }
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country_name']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['org']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseSeeIp(Map<String, dynamic> json, String url) {
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['organization']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIfconfigCo(Map<String, dynamic> json, String url) {
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_iso']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country']),
    province: _str(json['region_name']),
    city: _str(json['city']),
    asn: _formatAsn(json['asn']),
    asName: _str(json['asn_org']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseMyIpIo(Map<String, dynamic> json, String url) {
  if (json['success'] == false) {
    return null;
  }
  final ip = _str(json['ip']);
  final country = _map(json['country']);
  final countryCode = _str(country['code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  final asn = _map(json['asn']);
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(country['name']),
    province: _str(json['region']),
    city: _str(json['city']),
    asn: _formatAsn(asn['number']),
    asName: _str(asn['name']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseMyIpLa(Map<String, dynamic> json, String url) {
  final ip = _str(json['ip']);
  final location = _map(json['location']);
  final countryCode = _str(location['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(location['country_name']),
    province: _str(location['province']),
    city: _str(location['city']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseIpGs(Map<String, dynamic> json, String url) {
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country']),
    city: _str(json['city']),
    asName: _str(json['asn_org']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseReallyFreeGeoIp(
  Map<String, dynamic> json,
  String url,
) {
  final ip = _str(json['ip']);
  final countryCode = _str(json['country_code']);
  if (ip == null || countryCode == null) {
    return null;
  }
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: _str(json['country_name']),
    province: _str(json['region_name']),
    city: _str(json['city']),
    sourceUrl: url,
  );
}

OutboundIpSnapshot? _parseMyIpIpipNet(String body, String url) {
  final match = _ipipTextReg.firstMatch(body);
  if (match == null) {
    return null;
  }
  final ip = match.group(1)!.trim();
  final parts = match
      .group(2)!
      .trim()
      .split(RegExp(r'\s+'))
      .where((item) => item.isNotEmpty)
      .toList();
  if (parts.isEmpty) {
    return null;
  }
  final country = parts.first;
  final countryCode = switch (country) {
    '中国' => 'CN',
    '香港' => 'HK',
    '台湾' || '台灣' || '臺灣' => 'TW',
    '澳门' || '澳門' => 'MO',
    _ => '',
  };
  if (countryCode.isEmpty) {
    return null;
  }
  final province = parts.length >= 2 ? parts[1] : null;
  final city = parts.length >= 3 ? parts[2] : null;
  final isp = parts.length >= 4 ? parts.sublist(3).join(' ') : null;
  return OutboundIpSnapshot(
    ip: ip,
    countryCode: countryCode,
    country: country,
    province: province,
    city: city,
    isp: isp,
    sourceUrl: url,
  );
}

final Map<String, _SnapshotParser> _proxySourceParsers = {
  'https://www.cloudflare.com/cdn-cgi/trace': _parseCloudflareTrace,
  'https://api.ip.sb/geoip': _jsonSnapshot(_parseIpSb),
  'https://ipinfo.io/json': _jsonSnapshot(_parseIpInfoIo),
  'https://ipwho.is': _jsonSnapshot(_parseIpWhoIs),
  'http://ip-api.com/json': _jsonSnapshot(_parseIpApi),
  'https://get.geojs.io/v1/ip/geo.json': _jsonSnapshot(_parseGeoJs),
  'https://api.country.is': _jsonSnapshot(_parseCountryIs),
  'https://api.ipquery.io/?format=json': _jsonSnapshot(_parseIpQuery),
  'https://ident.me/json': _jsonSnapshot(_parseIdentMe),
  'https://free.freeipapi.com/api/json': _jsonSnapshot(_parseFreeIpApi),
  'https://api.ip2location.io/': _jsonSnapshot(_parseIp2Location),
  'https://ipapi.co/json/': _jsonSnapshot(_parseIpApiCo),
  'https://api.seeip.org/geoip': _jsonSnapshot(_parseSeeIp),
  'https://ifconfig.co/json': _jsonSnapshot(_parseIfconfigCo),
  'https://api.my-ip.io/v2/ip.json': _jsonSnapshot(_parseMyIpIo),
  'https://api.myip.la/en?json': _jsonSnapshot(_parseMyIpLa),
  'https://ip.gs/json': _jsonSnapshot(_parseIpGs),
  'https://reallyfreegeoip.org/json/': _jsonSnapshot(_parseReallyFreeGeoIp),
};

final Map<String, _SnapshotParser> _directSourceParsers = {
  'https://myip.ipip.net': _parseMyIpIpipNet,
  ..._proxySourceParsers,
};

final List<String> outboundIpProxySources = List.unmodifiable(
  _proxySourceParsers.keys,
);

final List<String> outboundIpDirectSources = List.unmodifiable(
  _directSourceParsers.keys,
);

bool _isPublicIpv4Bytes(int p0, int p1) {
  if (p0 == 0 || p0 == 10 || p0 == 127 || p0 >= 224) {
    return false;
  }
  if (p0 == 100 && p1 >= 64 && p1 <= 127) {
    return false;
  }
  if (p0 == 169 && p1 == 254) {
    return false;
  }
  if (p0 == 172 && p1 >= 16 && p1 <= 31) {
    return false;
  }
  if (p0 == 192 && p1 == 168) {
    return false;
  }
  return true;
}

bool _isUsablePublicIp(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return false;
  }
  final raw = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return _isPublicIpv4Bytes(raw[0], raw[1]);
  }
  if (address.type == InternetAddressType.IPv6) {
    final allZero = raw.every((byte) => byte == 0);
    if (allZero) {
      return false;
    }
    final isV4Mapped =
        raw.take(10).every((byte) => byte == 0) &&
        raw[10] == 0xff &&
        raw[11] == 0xff;
    if (isV4Mapped) {
      return _isPublicIpv4Bytes(raw[12], raw[13]);
    }
    if ((raw[0] & 0xfe) == 0xfc ||
        (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) ||
        raw[0] == 0xff) {
      return false;
    }
  }
  return true;
}

String? normalizePublicIp(String? raw) {
  if (raw == null) {
    return null;
  }
  final trimmed = raw.trim().toLowerCase();
  if (trimmed.isEmpty) {
    return null;
  }
  final address = InternetAddress.tryParse(trimmed);
  if (address == null || !_isUsablePublicIp(address)) {
    return null;
  }
  return trimmed;
}

String? canonicalPublicIpKey(String raw) {
  final address = InternetAddress.tryParse(raw.trim());
  if (address == null || !_isUsablePublicIp(address)) {
    return null;
  }
  final bytes = address.rawAddress;
  final isV4Mapped =
      bytes.length == 16 &&
      bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff;
  final normalized = isV4Mapped ? bytes.sublist(12) : bytes;
  final buffer = StringBuffer();
  for (final byte in normalized) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

class OutboundIpRotator {
  int _cursor = 0;

  List<String> orderedCandidates(
    List<String> pool, {
    required int maxAttempts,
  }) {
    if (pool.isEmpty || maxAttempts <= 0) {
      return const [];
    }
    final start = _cursor % pool.length;
    final count = maxAttempts < pool.length ? maxAttempts : pool.length;
    return [for (var i = 0; i < count; i++) pool[(start + i) % pool.length]];
  }

  void advanceAfter(String url, List<String> pool) {
    final index = pool.indexOf(url);
    if (index >= 0) {
      _cursor = (index + 1) % pool.length;
    }
  }
}

Future<OutboundIpResult?> lookupSingleOutboundIp(
  CoreController core,
  String proxyName,
  String url, {
  Duration timeout = outboundIpSingleTimeoutDuration,
}) {
  return core.outboundIp(
    OutboundIpParams(
      proxyName: proxyName,
      urls: [url],
      timeout: timeout.inMilliseconds,
    ),
  );
}

OutboundIpSnapshot? parseOutboundIpSnapshot(OutboundIpResult? result) {
  if (result == null || result.error != null || result.body.isEmpty) {
    return null;
  }
  final parse = _directSourceParsers[result.url];
  if (parse == null) {
    return null;
  }
  try {
    final snapshot = parse(result.body, result.url);
    if (snapshot == null) {
      return null;
    }
    final address = InternetAddress.tryParse(snapshot.ip);
    if (address == null || !_isUsablePublicIp(address)) {
      return null;
    }
    if (!_countryCodeReg.hasMatch(snapshot.countryCode) ||
        _unknownCountryCodes.contains(snapshot.countryCode)) {
      return null;
    }
    return snapshot;
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

IpInfo? parseOutboundIp(OutboundIpResult? result) =>
    parseOutboundIpSnapshot(result)?.toIpInfo();
