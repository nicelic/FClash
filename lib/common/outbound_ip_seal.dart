import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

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

  List<String?> _toWire() => [
    ip,
    countryCode,
    country,
    province,
    city,
    asn,
    asName,
    isp,
    sourceUrl,
  ];

  static OutboundIpSnapshot _fromWire(List<dynamic> wire) {
    String? at(int index) {
      if (index >= wire.length) {
        return null;
      }
      final value = wire[index];
      return value is String && value.isNotEmpty ? value : null;
    }

    return OutboundIpSnapshot(
      ip: at(0) ?? '',
      countryCode: at(1) ?? '',
      country: at(2),
      province: at(3),
      city: at(4),
      asn: at(5),
      asName: at(6),
      isp: at(7),
      sourceUrl: at(8),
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

class _IpMemoryCipher {
  _IpMemoryCipher() {
    final random = _secureOrFallback();
    _maskKey = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    _permSeed = random.nextInt(0x7fffffff) ^ 0x5bd1e995;
  }

  late final Uint8List _maskKey;
  late final int _permSeed;

  static Random _secureOrFallback() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  // Two-step reversible seal: byte transform first, then Fisher-Yates shuffle.
  Uint8List seal(Uint8List plain) {
    final length = plain.length;
    final transformed = Uint8List(length);
    for (var i = 0; i < length; i++) {
      transformed[i] = plain[i] ^ _maskByte(i);
    }
    final permutation = _buildPermutation(length);
    final shuffled = Uint8List(length);
    for (var i = 0; i < length; i++) {
      shuffled[i] = transformed[permutation[i]];
    }
    transformed.fillRange(0, length, 0);
    return shuffled;
  }

  // Inverse order: restore byte positions first, then reverse the transform.
  Uint8List unseal(Uint8List sealed) {
    final length = sealed.length;
    final permutation = _buildPermutation(length);
    final transformed = Uint8List(length);
    for (var i = 0; i < length; i++) {
      transformed[permutation[i]] = sealed[i];
    }
    final plain = Uint8List(length);
    for (var i = 0; i < length; i++) {
      plain[i] = transformed[i] ^ _maskByte(i);
    }
    transformed.fillRange(0, length, 0);
    return plain;
  }

  int _maskByte(int index) {
    return _maskKey[index % _maskKey.length] ^ ((index * 31 + 17) & 0xff);
  }

  List<int> _buildPermutation(int length) {
    final order = List<int>.generate(length, (i) => i);
    var state = (_permSeed ^ (length * 0x9e3779b1)) & 0xffffffff;
    if (state == 0) {
      state = 0x6d2b79f5;
    }
    for (var i = length - 1; i > 0; i--) {
      state ^= (state << 13) & 0xffffffff;
      state ^= state >> 17;
      state ^= (state << 5) & 0xffffffff;
      final j = (state & 0x7fffffff) % (i + 1);
      final tmp = order[i];
      order[i] = order[j];
      order[j] = tmp;
    }
    return order;
  }
}

final _memoryCipher = _IpMemoryCipher();

int _fnv1a(List<int> bytes, int seed) {
  var hash = seed & 0xffffffff;
  for (final byte in bytes) {
    hash ^= byte & 0xff;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

(int, int) _digestPair(List<int> bytes) {
  return (_fnv1a(bytes, 0x811c9dc5), _fnv1a(bytes, 0x9e3779b9));
}

(int, int) ipDigestOf(String ip) {
  final normalized = utf8.encode(ip.trim().toLowerCase());
  return _digestPair(normalized);
}

class SealedOutboundIp {
  SealedOutboundIp._(this._sealed, this._snapshotDigest, this._ipDigest);

  factory SealedOutboundIp.seal(OutboundIpSnapshot snapshot) {
    final plain = Uint8List.fromList(
      utf8.encode(jsonEncode(snapshot._toWire())),
    );
    final snapshotDigest = _digestPair(plain);
    final ipDigest = ipDigestOf(snapshot.ip);
    final sealed = _memoryCipher.seal(plain);
    plain.fillRange(0, plain.length, 0);
    return SealedOutboundIp._(sealed, snapshotDigest, ipDigest);
  }

  final Uint8List _sealed;
  final (int, int) _snapshotDigest;
  final (int, int) _ipDigest;

  OutboundIpSnapshot open() {
    final plain = _memoryCipher.unseal(_sealed);
    try {
      final decoded = jsonDecode(utf8.decode(plain)) as List<dynamic>;
      return OutboundIpSnapshot._fromWire(decoded);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  (int, int) get ipDigest => _ipDigest;

  bool sameIp(SealedOutboundIp other) => _ipDigest == other._ipDigest;

  bool sameIpAs(String ip) => _ipDigest == ipDigestOf(ip);

  @override
  bool operator ==(Object other) =>
      other is SealedOutboundIp &&
      other._snapshotDigest == _snapshotDigest &&
      other._ipDigest == _ipDigest &&
      listEquals(other._sealed, _sealed);

  @override
  int get hashCode => Object.hash(
    _snapshotDigest.$1,
    _snapshotDigest.$2,
    _ipDigest.$1,
    _ipDigest.$2,
  );

  @override
  String toString() => 'SealedOutboundIp(bytes: ${_sealed.length})';
}
