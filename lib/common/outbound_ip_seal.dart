import 'dart:convert';

import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

class OutboundIpSnapshot {
  OutboundIpSnapshot({
    required String ip,
    required String countryCode,
    String? country,
    String? province,
    String? city,
    String? asn,
    String? asName,
    String? isp,
    String? sourceUrl,
  }) : ip = ip.trim(),
       province = _clean(province),
       city = _clean(city),
       asn = _clean(asn),
       asName = _clean(asName),
       isp = _clean(isp),
       sourceUrl = _clean(sourceUrl),
       countryCode = normalizeCountryCode(
         countryCode,
         _clean(country),
         _clean(province),
       ),
       country = normalizeCountry(
         _clean(country),
         normalizeCountryCode(countryCode, _clean(country), _clean(province)),
         _clean(province),
       );

  final String ip;
  final String countryCode;
  final String? country;
  final String? province;
  final String? city;
  final String? asn;
  final String? asName;
  final String? isp;
  final String? sourceUrl;

  bool get hasLocation =>
      (country?.isNotEmpty ?? false) || (city?.isNotEmpty ?? false);

  bool get hasOperator =>
      (asn?.isNotEmpty ?? false) ||
      (asName?.isNotEmpty ?? false) ||
      (isp?.isNotEmpty ?? false);

  String get locationLabel => [
    country,
    if (city != country) city,
  ].whereType<String>().where((item) => item.isNotEmpty).join(' · ');

  String get operatorLabel => [
    asn,
    asName ?? isp,
  ].whereType<String>().where((item) => item.isNotEmpty).join(' ');

  IpInfo toIpInfo() => IpInfo(ip: ip, countryCode: countryCode);

  IpDetail toIpDetail() => IpDetail(
    ip: ip,
    countryCode: countryCode,
    country: country,
    province: province,
    city: city,
    isp: isp,
    asn: asn,
    asName: asName,
  );

  OutboundIpSnapshot mergeFrom(OutboundIpSnapshot incoming) {
    if (incoming.ip != ip) {
      return incoming;
    }
    final nextCountryCode = incoming.countryCode.isNotEmpty
        ? incoming.countryCode
        : countryCode;
    final countryChanged =
        incoming.countryCode.isNotEmpty && incoming.countryCode != countryCode;
    final nextCountry = countryChanged
        ? incoming.country
        : (incoming.country ?? country);
    final nextProvince = countryChanged
        ? incoming.province
        : (incoming.province ?? province);
    final nextCity = countryChanged ? incoming.city : (incoming.city ?? city);

    final asnChanged =
        asn != null &&
        incoming.asn != null &&
        incoming.asn!.isNotEmpty &&
        incoming.asn != asn;
    final nextAsn = incoming.asn ?? asn;
    final nextAsName = asnChanged
        ? incoming.asName
        : (incoming.asName ?? asName);
    final nextIsp = asnChanged ? incoming.isp : (incoming.isp ?? isp);

    return OutboundIpSnapshot(
      ip: ip,
      countryCode: nextCountryCode,
      country: nextCountry,
      province: nextProvince,
      city: nextCity,
      asn: nextAsn,
      asName: nextAsName,
      isp: nextIsp,
      sourceUrl: incoming.sourceUrl ?? sourceUrl,
    );
  }

  Map<String, dynamic> _toJson() => {
    'ip': ip,
    'countryCode': countryCode,
    'country': country,
    'province': province,
    'city': city,
    'asn': asn,
    'asName': asName,
    'isp': isp,
    'sourceUrl': sourceUrl,
  };

  static OutboundIpSnapshot _fromJson(Map<String, dynamic> map) {
    return OutboundIpSnapshot(
      ip: (map['ip'] as String?) ?? '',
      countryCode: (map['countryCode'] as String?) ?? '',
      country: map['country'] as String?,
      province: map['province'] as String?,
      city: map['city'] as String?,
      asn: map['asn'] as String?,
      asName: map['asName'] as String?,
      isp: map['isp'] as String?,
      sourceUrl: map['sourceUrl'] as String?,
    );
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is OutboundIpSnapshot &&
      other.ip == ip &&
      other.countryCode == countryCode &&
      other.country == country &&
      other.province == province &&
      other.city == city &&
      other.asn == asn &&
      other.asName == asName &&
      other.isp == isp &&
      other.sourceUrl == sourceUrl;

  @override
  int get hashCode => Object.hash(
    ip,
    countryCode,
    country,
    province,
    city,
    asn,
    asName,
    isp,
    sourceUrl,
  );
}

(int, int) ipDigestOf(String ip) {
  final pair = ipDigestOfSync(ip: ip);
  return (pair[0], pair[1]);
}

class SealedOutboundIp {
  SealedOutboundIp._(this._bridge, this._ipDigest);

  factory SealedOutboundIp.seal(OutboundIpSnapshot snapshot) {
    final bridge = SealedIpBridge.sealJson(
      snapshotJson: jsonEncode(snapshot._toJson()),
    );
    final pair = bridge.ipDigest();
    return SealedOutboundIp._(bridge, (pair[0], pair[1]));
  }

  final SealedIpBridge _bridge;
  final (int, int) _ipDigest;

  OutboundIpSnapshot open() {
    final raw = _bridge.openJson();
    if (raw == null) {
      return OutboundIpSnapshot(ip: '', countryCode: '');
    }
    return OutboundIpSnapshot._fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  }

  (int, int) get ipDigest => _ipDigest;

  bool sameIp(SealedOutboundIp other) => _ipDigest == other._ipDigest;

  bool sameIpAs(String ip) => _bridge.sameIpAs(ip: ip);

  @override
  bool operator ==(Object other) =>
      other is SealedOutboundIp &&
      other._ipDigest == _ipDigest &&
      _bridge.sameSnapshot(other: other._bridge);

  @override
  int get hashCode => Object.hash(_ipDigest.$1, _ipDigest.$2);

  @override
  String toString() => 'SealedOutboundIp(sealed)';
}
