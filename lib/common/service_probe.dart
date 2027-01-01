import 'dart:convert';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:rust_api/rust_api.dart';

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

const List<String> outboundIpProxySources = [
  'https://www.cloudflare.com/cdn-cgi/trace',
  'https://api.ip.sb/geoip',
  'https://ipwho.is',
  'http://ip-api.com/json',
  'https://get.geojs.io/v1/ip/geo.json',
  'https://api.country.is',
  'https://api.ipquery.io/?format=json',
  'https://ident.me/json',
  'https://free.freeipapi.com/api/json',
  'https://api.ip2location.io/',
  'https://api.seeip.org/geoip',
  'https://ifconfig.co/json',
];

const List<String> outboundIpDirectSources = [
  'https://myip.ipip.net',
  'https://api.myip.la/en?json',
  ...outboundIpProxySources,
];

String? normalizePublicIp(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return null;
  }
  return normalizeOutboundPublicIpSync(raw: raw);
}

String? canonicalPublicIpKey(String raw) {
  return canonicalPublicIpKeySync(raw: raw);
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
  final raw = parseOutboundIpSnapshotJsonSync(
    url: result.url,
    body: result.body,
  );
  if (raw == null) {
    return null;
  }
  final decoded = jsonDecode(raw) as Map<String, dynamic>;
  return OutboundIpSnapshot(
    ip: decoded['ip'] as String,
    countryCode: decoded['countryCode'] as String,
    country: decoded['country'] as String?,
    province: decoded['province'] as String?,
    city: decoded['city'] as String?,
    asn: decoded['asn'] as String?,
    asName: decoded['asName'] as String?,
    isp: decoded['isp'] as String?,
    sourceUrl: decoded['sourceUrl'] as String?,
  );
}

IpInfo? parseOutboundIp(OutboundIpResult? result) =>
    parseOutboundIpSnapshot(result)?.toIpInfo();
