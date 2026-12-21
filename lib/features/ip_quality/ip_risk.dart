import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum IpRiskLevel { low, medium, high, veryHigh }

enum IpRiskGroup { blacklist, proxy }

class IpRiskCheck {
  const IpRiskCheck({
    required this.group,
    required this.name,
    required this.hit,
  });

  final IpRiskGroup group;
  final String name;
  final bool? hit;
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
  });

  final String ip;
  final int score;
  final IpRiskLevel level;
  final String country;
  final String countryCode;
  final String region;
  final String city;
  final String asn;
  final String organization;
  final List<IpRiskCheck> checks;

  bool get isRisky => level != IpRiskLevel.low;

  List<IpRiskCheck> checksFor(IpRiskGroup group) {
    return checks.where((check) => check.group == group).toList();
  }
}

final ipRiskProvider =
    FutureProvider.autoDispose.family<IpRiskReport, String>((ref, ip) async {
      final cancelToken = CancelToken();
      ref.onDispose(cancelToken.cancel);
      const timeout = Duration(seconds: 10);
      final response = await request.dio.get<List<int>>(
        'https://scamalytics.com/ip/' + Uri.encodeComponent(ip),
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      final bytes = response.data;
      if (response.statusCode != HttpStatus.ok || bytes == null) {
        throw const HttpException('ip risk request failed');
      }
      final risk = await Isolate.run(() => parseIpRiskReport(ip, bytes));
      if (risk == null) {
        throw const FormatException('ip risk response was not recognized');
      }
      ref.keepAlive();
      return risk;
    });

final _commentReg = RegExp(r'<!--[\s\S]*?-->');
final _scoreReg = RegExp(r'Fraud Score:\s*(\d+)');
final _jsonScoreReg = RegExp(r'"score"\s*:\s*"(\d+)"');
final _jsonRiskReg = RegExp(r'"risk"\s*:\s*"([^"]+)"');
final _panelRiskReg = RegExp(r'class="panel_title[^"]*"[^>]*>([^<]+)<');
final _rowReg = RegExp(
  r'<th\s+class="title[^"]*"[^>]*>([\s\S]*?)</th>|<th>([\s\S]*?)</th>\s*<td[^>]*>([\s\S]*?)</td>',
);
final _tagReg = RegExp(r'<[^>]+>');
final _spaceReg = RegExp(r'\s+');

const _entities = {
  '&amp;': '&',
  '&nbsp;': ' ',
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&#39;': "'",
  '&rsquo;': '’',
};

IpRiskReport? parseIpRiskReport(String ip, List<int> data) {
  final bytes = data.length > 2 && data[0] == 0x1f && data[1] == 0x8b
      ? gzip.decode(data)
      : data;
  final body = utf8.decode(bytes, allowMalformed: true).replaceAll(_commentReg, '');
  final rawScore = int.tryParse(
    _scoreReg.firstMatch(body)?.group(1) ??
        _jsonScoreReg.firstMatch(body)?.group(1) ??
        '',
  );
  if (rawScore == null) {
    return null;
  }

  final fields = <String, String>{};
  final checks = <IpRiskCheck>[];
  var section = '';
  for (final match in _rowReg.allMatches(body)) {
    final title = match.group(1);
    if (title != null) {
      section = _text(title).toLowerCase();
      continue;
    }
    final name = _text(match.group(2) ?? '');
    final value = _text(match.group(3) ?? '');
    if (name.isEmpty || value.isEmpty) {
      continue;
    }
    final group = switch (section) {
      'external blacklists' => IpRiskGroup.blacklist,
      'proxies' => IpRiskGroup.proxy,
      _ => null,
    };
    if (group == null) {
      if (value.toLowerCase() != 'n/a') {
        fields.putIfAbsent(name, () => value);
      }
      continue;
    }
    checks.add(
      IpRiskCheck(
        group: group,
        name: name,
        hit: switch (value.toLowerCase()) {
          'yes' => true,
          'no' => false,
          _ => null,
        },
      ),
    );
  }

  final score = rawScore.clamp(0, 100).toInt();
  final riskText =
      _jsonRiskReg.firstMatch(body)?.group(1) ??
      _panelRiskReg.firstMatch(body)?.group(1) ??
      '';
  final asn = fields['ASN'] ?? '';
  return IpRiskReport(
    ip: ip,
    score: score,
    level: _levelOf(riskText, score),
    country: fields['Country Name'] ?? '',
    countryCode: fields['Country Code'] ?? '',
    region: fields['State / Province'] ?? '',
    city: fields['City'] ?? '',
    asn: asn.isEmpty || asn.startsWith('AS') ? asn : 'AS' + asn,
    organization: fields['Organization Name'] ?? fields['ISP Name'] ?? '',
    checks: checks,
  );
}

IpRiskLevel _levelOf(String text, int score) {
  final value = text.toLowerCase();
  if (value.contains('very high')) {
    return IpRiskLevel.veryHigh;
  }
  if (value.contains('high')) {
    return IpRiskLevel.high;
  }
  if (value.contains('medium')) {
    return IpRiskLevel.medium;
  }
  if (value.contains('low')) {
    return IpRiskLevel.low;
  }
  return switch (score) {
    >= 90 => IpRiskLevel.veryHigh,
    >= 60 => IpRiskLevel.high,
    >= 30 => IpRiskLevel.medium,
    _ => IpRiskLevel.low,
  };
}

String _text(String html) {
  var result = html.replaceAll(_tagReg, ' ').replaceAll(_spaceReg, ' ').trim();
  for (final MapEntry(:key, :value) in _entities.entries) {
    result = result.replaceAll(key, value);
  }
  return result;
}
