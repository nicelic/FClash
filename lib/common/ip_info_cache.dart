import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/disk_write_center.dart';
import 'package:fl_clash/common/path.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:rust_api/rust_api.dart';

enum IpCategory { public, lan, tun }

String normalizeIpInput(String rawIp) => normalizeIpInputSync(rawIp: rawIp);

bool isTunIp(String ip, [InternetAddress? parsedAddress]) =>
    isTunIpSync(ip: ip);

bool isPrivateOrReservedIp(String ip, [InternetAddress? parsedAddress]) =>
    isPrivateOrReservedIpSync(ip: ip);

IpCategory classifyIp(String ip) => switch (classifyIpSync(ip: ip)) {
  'tun' => IpCategory.tun,
  'lan' => IpCategory.lan,
  _ => IpCategory.public,
};

bool _isTaiwanText(String? text) {
  if (text == null || text.isEmpty) {
    return false;
  }
  final trimmed = text.trim();
  final lower = trimmed.toLowerCase();
  if (lower == 'tw' ||
      lower == 'twn' ||
      lower == 'taiwan' ||
      lower == 'taiwan (china)' ||
      lower == 'taiwan, china' ||
      lower == 'taiwan, province of china' ||
      lower == 'republic of china' ||
      lower == 'republic of china (taiwan)' ||
      lower == 'taiwan (roc)' ||
      lower == 'taiwan, roc' ||
      lower == 'roc') {
    return true;
  }
  return trimmed.contains('中华民国') ||
      trimmed.contains('中華民國') ||
      trimmed.contains('台湾') ||
      trimmed.contains('台灣') ||
      trimmed.contains('臺灣');
}

final _asnPrefixPattern = RegExp(r'^(AS\d+)', caseSensitive: false);

String normalizeCountryCode(
  String countryCode, [
  String? country,
  String? province,
]) => normalizeCountryCodeSync(
  countryCode: countryCode,
  country: country,
  province: province,
);

String? normalizeCountry(
  String? country, [
  String? countryCode,
  String? province,
]) {
  final effectiveCode = countryCode?.trim().toUpperCase();
  if (country == null || country.trim().isEmpty) {
    if (effectiveCode == 'TW' || _isTaiwanText(province)) {
      return '台湾 (中国)';
    }
    return null;
  }
  final trimmed = country.trim();
  if (trimmed.endsWith('(中国)') ||
      trimmed.endsWith('（中国）') ||
      trimmed.endsWith('(China)') ||
      trimmed.endsWith('（China）') ||
      trimmed.endsWith('(中國)') ||
      trimmed.endsWith('（中國）') ||
      trimmed == '中国台湾' ||
      trimmed == '中國台灣' ||
      trimmed == '中國臺灣') {
    return trimmed;
  }
  final lower = trimmed.toLowerCase();
  if (lower == 'taiwan' ||
      lower == 'republic of china' ||
      lower == 'republic of china (taiwan)' ||
      lower == 'taiwan (roc)' ||
      lower == 'taiwan, roc' ||
      lower == 'roc' ||
      lower == 'taiwan, province of china' ||
      lower == 'taiwan, china') {
    return 'Taiwan (China)';
  }
  if (trimmed == '中華民國' ||
      trimmed.contains('中華民國') ||
      trimmed == '台灣' ||
      trimmed == '臺灣') {
    return '台灣 (中国)';
  }
  if (trimmed == '中华民国' || trimmed.contains('中华民国') || trimmed == '台湾') {
    return '台湾 (中国)';
  }
  if (trimmed == '台湾省') {
    return '台湾省 (中国)';
  }
  if (trimmed == '台灣省' || trimmed == '臺灣省') {
    return '台灣省 (中国)';
  }
  if ((effectiveCode == 'TW' || _isTaiwanText(province)) &&
      (trimmed == '中国' || trimmed == '中國')) {
    if (province != null &&
        (province.contains('中華民國') ||
            province.contains('台灣') ||
            province.contains('臺灣'))) {
      return '台灣 (中国)';
    }
    return '台湾 (中国)';
  }
  return country;
}

class IpDetail {
  final String ip;
  final String countryCode;
  final String? country;
  final String? province;
  final String? city;
  final String? isp;
  final String? asn;
  final String? asName;
  final String? asDomain;

  IpDetail({
    required this.ip,
    required String countryCode,
    String? country,
    this.province,
    this.city,
    this.isp,
    this.asn,
    this.asName,
    this.asDomain,
  }) : countryCode = normalizeCountryCode(countryCode, country, province),
       country = normalizeCountry(
         country,
         normalizeCountryCode(countryCode, country, province),
         province,
       );

  String get locationLabel => [
    country,
    if (city != country) city,
  ].whereType<String>().where((item) => item.isNotEmpty).join(' · ');

  String get operatorLabel => [
    asn,
    asName ?? isp,
  ].whereType<String>().where((item) => item.isNotEmpty).join(' ');

  factory IpDetail.fromIpApiJson(Map<String, dynamic> json) {
    final status = json['status']?.toString();
    if (status != null && status != 'success') {
      throw FormatException('ip-api status not success: ${json['message']}');
    }
    final ip = (json['query'] ?? json['ip'])?.toString().trim() ?? '';
    if (ip.isEmpty) {
      throw const FormatException('missing ip');
    }
    final countryCode =
        (json['countryCode'] ?? json['country_code'])?.toString() ?? '';
    final country = _nonEmpty(json['country']);
    final province = _nonEmpty(
      json['regionName'] ?? json['region'] ?? json['province'],
    );
    final city = _nonEmpty(json['city']);
    final isp = _nonEmpty(json['isp']);
    final org = _nonEmpty(json['org']);
    final rawAs = (json['as'] ?? json['asn'])?.toString().trim() ?? '';
    final asnMatch = _asnPrefixPattern.firstMatch(rawAs);
    final asn = asnMatch != null
        ? asnMatch.group(1)!.toUpperCase()
        : (rawAs.isNotEmpty ? rawAs.split(' ').first : null);
    final asName =
        org ?? _nonEmpty(json['as_name']) ?? _nonEmpty(json['asName']);
    return IpDetail(
      ip: ip,
      countryCode: countryCode,
      country: country,
      province: province,
      city: city,
      isp: isp,
      asn: asn,
      asName: asName,
      asDomain: _nonEmpty(json['asDomain']),
    );
  }

  factory IpDetail.fromJson(Map<String, dynamic> json) {
    return IpDetail(
      ip: json['ip']?.toString() ?? '',
      countryCode: json['countryCode']?.toString() ?? '',
      country: _nonEmpty(json['country']),
      province: _nonEmpty(json['province']),
      city: _nonEmpty(json['city']),
      isp: _nonEmpty(json['isp']),
      asn: _nonEmpty(json['asn']),
      asName: _nonEmpty(json['asName']),
      asDomain: _nonEmpty(json['asDomain']),
    );
  }

  Map<String, dynamic> toJson() => {
    'ip': ip,
    'countryCode': countryCode,
    if (country != null) 'country': country,
    if (province != null) 'province': province,
    if (city != null) 'city': city,
    if (isp != null) 'isp': isp,
    if (asn != null) 'asn': asn,
    if (asName != null) 'asName': asName,
    if (asDomain != null) 'asDomain': asDomain,
  };
}

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

class IpCacheStore {
  IpCacheStore({
    Future<Directory> Function()? directoryLoader,
    DateTime Function()? now,
    this.ttl = const Duration(hours: 24),
    this.maxEntries = 100,
  }) : _directoryLoader = directoryLoader ?? (() => AppPath().cacheDir.future),
       _now = now ?? DateTime.now;

  static const _fileName = 'ip_detection_cache.json';

  final Future<Directory> Function() _directoryLoader;
  final DateTime Function() _now;
  final Duration ttl;
  final int maxEntries;

  Map<String, Map<String, dynamic>>? _entries;
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future.value();
  Future<void>? _pendingPersist;
  bool _persistDirty = false;

  String _detailKey(String ip, bool isZh) =>
      'detail_${ip}_${isZh ? 'zh' : 'en'}';
  String _riskKey(String ip) => 'risk_$ip';

  Future<Map<String, Map<String, dynamic>>> _load() async {
    final loaded = _entries;
    if (loaded != null) {
      return loaded;
    }
    _loadFuture ??= _readFromDisk();
    await _loadFuture;
    return _entries ??= {};
  }

  Future<File> _cacheFile() async {
    final dir = await _directoryLoader();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<void> _readFromDisk() async {
    final loaded = <MapEntry<String, Map<String, dynamic>>>[];
    try {
      final file = await _cacheFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            final value = entry.value;
            if (value is Map<String, dynamic> &&
                value['at'] is int &&
                value['data'] is Map<String, dynamic>) {
              loaded.add(MapEntry(entry.key, value));
            }
          }
        }
      }
    } catch (error) {
      debugPrint('IpCacheStore read failed: $error');
    }
    loaded.sort(
      (a, b) => (a.value['at'] as int).compareTo(b.value['at'] as int),
    );
    _entries = {for (final entry in loaded) entry.key: entry.value};
  }

  Map<String, dynamic>? _readValid(
    Map<String, Map<String, dynamic>> entries,
    String key,
  ) {
    final item = entries[key];
    if (item == null) {
      return null;
    }
    final at = item['at'] as int;
    final age = _now().millisecondsSinceEpoch - at;
    if (age < 0 || age > ttl.inMilliseconds) {
      entries.remove(key);
      return null;
    }
    return item['data'] as Map<String, dynamic>;
  }

  void _prune(Map<String, Map<String, dynamic>> entries) {
    final nowMs = _now().millisecondsSinceEpoch;
    entries.removeWhere((_, item) {
      final at = item['at'] as int;
      final age = nowMs - at;
      return age < 0 || age > ttl.inMilliseconds;
    });
    while (entries.length > maxEntries) {
      entries.remove(entries.keys.first);
    }
  }

  Future<void> _persist() {
    final pending = _pendingPersist;
    if (pending != null) {
      _persistDirty = true;
      return pending;
    }
    _persistDirty = true;
    final previous = _writeChain;
    final completer = Completer<void>();
    _pendingPersist = completer.future;
    unawaited(() async {
      try {
        await previous;
        _pendingPersist = null;
        if (!_persistDirty) {
          completer.complete();
          return;
        }
        _persistDirty = false;
        final entries = _entries;
        if (entries == null) {
          completer.complete();
          return;
        }
        final snapshot = Map<String, Map<String, dynamic>>.of(entries);
        final file = await _cacheFile();
        await DiskWriteCenter.instance.writeTextAtomic(
          file.path,
          jsonEncode(snapshot),
        );
        completer.complete();
      } catch (error) {
        _persistDirty = true;
        if (identical(_pendingPersist, completer.future)) {
          _pendingPersist = null;
        }
        debugPrint('IpCacheStore persist failed: $error');
        completer.complete();
      }
    }());
    _writeChain = completer.future;
    return completer.future;
  }

  Future<IpDetail?> readDetail(String ip, {required bool isZh}) async {
    final entries = await _load();
    final data = _readValid(entries, _detailKey(ip, isZh));
    if (data == null) {
      return null;
    }
    try {
      return IpDetail.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeDetail(IpDetail detail, {required bool isZh}) async {
    final entries = await _load();
    final key = _detailKey(detail.ip, isZh);
    entries.remove(key);
    entries[key] = {
      'at': _now().millisecondsSinceEpoch,
      'data': detail.toJson(),
    };
    _prune(entries);
    await _persist();
  }

  Future<void> deleteDetail(String ip) async {
    final entries = await _load();
    entries.remove(_detailKey(ip, true));
    entries.remove(_detailKey(ip, false));
    await _persist();
  }

  Future<Map<String, dynamic>?> readRiskJson(String ip) async {
    final entries = await _load();
    return _readValid(entries, _riskKey(ip));
  }

  Future<void> writeRiskJson(String ip, Map<String, dynamic> data) async {
    final entries = await _load();
    final key = _riskKey(ip);
    entries.remove(key);
    entries[key] = {'at': _now().millisecondsSinceEpoch, 'data': data};
    _prune(entries);
    await _persist();
  }

  void clearMemoryCache() {
    if (_persistDirty) {
      unawaited(
        _persist().whenComplete(() {
          if (!_persistDirty) {
            _entries = null;
            _loadFuture = null;
          }
        }),
      );
      return;
    }
    _entries = null;
    _loadFuture = null;
  }

  Future<void> deleteRisk(String ip) async {
    final entries = await _load();
    entries.remove(_riskKey(ip));
    await _persist();
  }
}

final ipCacheStore = IpCacheStore();
