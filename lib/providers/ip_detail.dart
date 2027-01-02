import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/bounded_keep_alive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef IpDetailQuery = ({String ip, bool isZh});

String protectedCountryCode(Locale? locale) {
  return switch (locale?.languageCode.toLowerCase()) {
    'ja' => 'JP',
    'ko' => 'KR',
    'ru' => 'RU',
    'fa' => 'IR',
    _ => 'CN',
  };
}

IpDetail protectedIpDetail(Locale? locale) => IpDetail(
  ip: '10.0.0.108',
  countryCode: protectedCountryCode(locale),
  country: 'Protected Mode',
  asn: 'AS 166188',
);

Future<IpDetail> fetchIpDetail(
  String ip, {
  required bool isZh,
  bool force = false,
  CancelSignal? cancelSignal,
  HttpTransport? transport,
  IpCacheStore? cache,
}) async {
  final store = cache ?? ipCacheStore;
  if (!force) {
    final cached = await store.readDetail(ip, isZh: isZh);
    if (cached != null) {
      return cached;
    }
  }
  const timeout = Duration(seconds: 5);
  final client = transport ?? request.transport;
  final encodedIp = Uri.encodeComponent(ip);
  final langQuery = isZh ? '?lang=zh-CN' : '';
  final sources = [
    (
      url: 'http://ip-api.com/json/$encodedIp$langQuery',
      parserKey: 'http://ip-api.com/json',
    ),
    (
      url: 'https://api.ip.sb/geoip/$encodedIp',
      parserKey: 'https://api.ip.sb/geoip',
    ),
    (
      url: 'https://free.freeipapi.com/api/json/$encodedIp',
      parserKey: 'https://free.freeipapi.com/api/json',
    ),
  ];
  Exception? lastError;
  for (final source in sources) {
    try {
      final uri = Uri.parse(source.url);
      final state = request.syncRoutedState(uri);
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
      if (response.statusCode != HttpStatus.ok || response.data == null) {
        lastError = const HttpException('ip detail request failed');
        continue;
      }
      final text = utf8.decode(response.data!, allowMalformed: true);
      final data = jsonDecode(text) as Map<String, dynamic>;
      final detail = _parseIpDetail(source.parserKey, data);
      await store.writeDetail(detail, isZh: isZh);
      return detail;
    } on HttpClientException catch (error) {
      if (error.kind == HttpErrorKind.cancelled) {
        rethrow;
      }
      lastError = error;
    } on Exception catch (error) {
      lastError = error;
    } on TypeError catch (error) {
      lastError = FormatException('$error');
    }
  }
  throw lastError ?? const HttpException('ip detail request failed');
}

IpDetail _parseIpDetail(String parserKey, Map<String, dynamic> data) {
  if (parserKey == 'http://ip-api.com/json') {
    return IpDetail.fromIpApiJson(data);
  }
  final snapshot = parseOutboundIpSnapshot(
    OutboundIpResult(url: parserKey, body: jsonEncode(data)),
  );
  if (snapshot == null) {
    throw const FormatException('ip detail response invalid');
  }
  return snapshot.toIpDetail();
}

final _ipDetailKeepAlive = BoundedKeepAliveCache<IpDetailQuery>(100);

void clearIpDetailKeepAlive() {
  _ipDetailKeepAlive.clear();
}

final ipDetailProvider = FutureProvider.autoDispose
    .family<IpDetail, IpDetailQuery>((ref, query) async {
      final cancelSignal = CancelSignal();
      ref.onDispose(cancelSignal.cancel);
      final detail = await fetchIpDetail(
        query.ip,
        isZh: query.isZh,
        cancelSignal: cancelSignal,
      );
      if (!ref.mounted) {
        return detail;
      }
      final close = ref.keepAlive().close;
      _ipDetailKeepAlive.retain(query, close);
      ref.onDispose(() => _ipDetailKeepAlive.release(query, close));
      return detail;
    });
