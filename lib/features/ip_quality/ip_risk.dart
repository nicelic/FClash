import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/providers/bounded_keep_alive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  CancelToken? cancelToken,
  Dio? dio,
  IpCacheStore? cache,
}) async {
  final store = cache ?? ipCacheStore;
  if (!force) {
    final cached = await store.readRiskJson(ip);
    if (cached != null) {
      try {
        return IpRiskReport.fromJson(cached);
      } catch (_) {}
    }
  }
  const timeout = Duration(seconds: 10);
  final client = dio ?? request.dio;
  final response = await client.get<List<int>>(
    'https://scamalytics.com/ip/${Uri.encodeComponent(ip)}',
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
  await store.writeRiskJson(ip, risk.toJson());
  return risk;
}

final _ipRiskKeepAlive = BoundedKeepAliveCache<String>(100);

final ipRiskProvider = FutureProvider.autoDispose.family<IpRiskReport, String>((
  ref,
  ip,
) async {
  final cancelToken = CancelToken();
  ref.onDispose(cancelToken.cancel);
  final risk = await fetchIpRisk(ip, cancelToken: cancelToken);
  if (!ref.mounted) {
    return risk;
  }
  final close = ref.keepAlive().close;
  _ipRiskKeepAlive.retain(ip, close);
  ref.onDispose(() => _ipRiskKeepAlive.release(ip, close));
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
final _noteTagReg = RegExp(r'<(?!/?b>)[^>]+>');
final _panelReg = RegExp(r'<div class="panel_body">([\s\S]*?)</div>');
final _indirectReg = RegExp(
  r'no visibility into the web traffic directly from[\s\S]*?overall risk from <b>([^<]+)</b>',
);
final _amountReg = RegExp(r'see (\w+) levels of');
final _shareReg = RegExp(r'network, ([a-z ]+?) of which');
final _operatorReg = RegExp(
  r'operated by <b>([^<]+)</b> whose (?:<b>)?web traffic(?:</b>)? we (?:also )?consider to present a potentially <b>([^<]+)</b>',
);
final _ownerReg = RegExp(
  r'owned by <b>([^<]+)</b> whose web traffic we (?:also )?consider to present a potentially <b>([^<]+)</b>',
);
final _deviceReg = RegExp(
  r'is operating an? ([A-Za-z ]+?), which could be proxying',
);
final _warningReg = RegExp(
  r'there is potentially an? ([a-z ]+?) risk that',
  caseSensitive: false,
);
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
  final body = utf8
      .decode(bytes, allowMalformed: true)
      .replaceAll(_commentReg, '');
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
      'datacenter' => IpRiskGroup.datacenter,
      'external blacklists' => IpRiskGroup.blacklist,
      'proxies' => IpRiskGroup.proxy,
      'residential proxy' when name == 'Residential Proxy' =>
        IpRiskGroup.datacenter,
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

  final isServer = checks.any(
    (check) =>
        check.group == IpRiskGroup.proxy &&
        check.name == 'Server' &&
        check.hit == true,
  );
  final score = rawScore.clamp(0, 100);
  final riskText =
      _jsonRiskReg.firstMatch(body)?.group(1) ??
      _panelRiskReg.firstMatch(body)?.group(1) ??
      '';
  final asn = fields['ASN'] ?? '';
  final region = fields['State / Province'] ?? '';
  final countryCode = normalizeCountryCode(
    fields['Country Code'] ?? '',
    fields['Country Name'],
    region,
  );
  final country =
      normalizeCountry(fields['Country Name'], countryCode, region) ?? '';
  return IpRiskReport(
    ip: ip,
    score: score,
    level: _levelOf(riskText, score),
    hostname: fields['Hostname'] ?? '',
    country: country,
    countryCode: countryCode,
    region: region,
    city: fields['City'] ?? '',
    asn: asn.isEmpty || asn.startsWith('AS') ? asn : 'AS$asn',
    isp: fields['ISP Name'] ?? '',
    organization: fields['Organization Name'] ?? '',
    checks: [
      for (final check in checks)
        isServer && check.name == 'Datacenter' && check.hit == null
            ? check.copyWith(hit: true)
            : check,
    ],
    note: _parseNote(body),
  ).normalized;
}

IpRiskNote? _parseNote(String body) {
  final panel = _panelReg.firstMatch(body)?.group(1);
  if (panel == null) {
    return null;
  }
  final text = _unescape(
    panel.replaceAll(_noteTagReg, ' '),
  ).replaceAll(_spaceReg, ' ');
  final indirect = _indirectReg.firstMatch(text);
  final operator = _operatorReg.firstMatch(text);
  final owner = _ownerReg.firstMatch(text);
  final device = _deviceReg.firstMatch(text)?.group(1)?.toLowerCase();
  final lowerText = text.toLowerCase();
  return IpRiskNote(
    direct: lowerText.contains('where we have visibility, we apply')
        ? true
        : indirect != null
        ? false
        : null,
    isp: indirect?.group(1)?.trim() ?? '',
    amount: switch (_amountReg.firstMatch(text)?.group(1)) {
      'low' => IpRiskAmount.low,
      'medium' => IpRiskAmount.medium,
      'high' => IpRiskAmount.high,
      _ => null,
    },
    share: switch (_shareReg.firstMatch(text)?.group(1)) {
      'little' => IpRiskShare.little,
      'some' => IpRiskShare.some,
      'almost all' => IpRiskShare.almostAll,
      _ => null,
    },
    operatorName: operator?.group(1)?.trim() ?? '',
    operatorLevel: _levelWord(operator?.group(2)),
    ownerName: owner?.group(1)?.trim() ?? '',
    ownerLevel: _levelWord(owner?.group(2)),
    connection: lowerText.contains('it is a commercial server')
        ? IpRiskConnection.server
        : switch (device) {
            'anonymising vpn' || 'anonymizing vpn' => IpRiskConnection.vpn,
            'public proxy' => IpRiskConnection.publicProxy,
            'tor exit node' => IpRiskConnection.tor,
            'web proxy' => IpRiskConnection.webProxy,
            _ => null,
          },
    warning: _levelWord(_warningReg.firstMatch(text)?.group(1)),
  );
}

IpRiskLevel? _levelWord(String? word) => switch (word?.trim().toLowerCase()) {
  'low' => IpRiskLevel.low,
  'medium' => IpRiskLevel.medium,
  'high' => IpRiskLevel.high,
  'very high' => IpRiskLevel.veryHigh,
  _ => null,
};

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

String _unescape(String text) {
  var result = text;
  for (final MapEntry(:key, :value) in _entities.entries) {
    result = result.replaceAll(key, value);
  }
  return result;
}

String _text(String html) =>
    _unescape(html.replaceAll(_tagReg, ' ')).replaceAll(_spaceReg, ' ').trim();
