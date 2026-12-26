import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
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
  CancelToken? cancelToken,
  Dio? dio,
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
  final client = dio ?? request.dio;
  final encodedIp = Uri.encodeComponent(ip);
  final langQuery = isZh ? '?lang=zh-CN' : '';
  // ip-api.com serves HTTPS only on its paid plan.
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
      final response = await client.get<Map<String, dynamic>>(
        source.url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.json,
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      final data = response.data;
      if (response.statusCode != HttpStatus.ok || data == null) {
        lastError = const HttpException('ip detail request failed');
        continue;
      }
      final detail = _parseIpDetail(source.parserKey, data);
      await store.writeDetail(detail, isZh: isZh);
      return detail;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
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

final ipDetailProvider = FutureProvider.autoDispose
    .family<IpDetail, IpDetailQuery>((ref, query) async {
      final cancelToken = CancelToken();
      ref.onDispose(cancelToken.cancel);
      final detail = await fetchIpDetail(
        query.ip,
        isZh: query.isZh,
        cancelToken: cancelToken,
      );
      if (!ref.mounted) {
        return detail;
      }
      final close = ref.keepAlive().close;
      _ipDetailKeepAlive.retain(query, close);
      ref.onDispose(() => _ipDetailKeepAlive.release(query, close));
      return detail;
    });
