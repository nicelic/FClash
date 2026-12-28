// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../proxy_chain.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_ProxyChainDefaults _$ProxyChainDefaultsFromJson(
  Map<String, dynamic> json,
) => _ProxyChainDefaults(
  strategy:
      $enumDecodeNullable(_$ProxyChainStrategyEnumMap, json['strategy']) ??
      ProxyChainStrategy.fallback,
  testUrl: json['testUrl'] as String? ?? '',
  interval:
      (json['interval'] as num?)?.toInt() ?? proxyChainDefaultIntervalSeconds,
  timeout: (json['timeout'] as num?)?.toInt() ?? proxyChainDefaultTimeoutMillis,
  maxFailedTimes:
      (json['maxFailedTimes'] as num?)?.toInt() ??
      proxyChainDefaultMaxFailedTimes,
  lazy: json['lazy'] as bool? ?? false,
  tolerance:
      (json['tolerance'] as num?)?.toInt() ?? proxyChainDefaultToleranceMillis,
  expectedStatus:
      json['expectedStatus'] as String? ?? proxyChainDefaultExpectedStatus,
);

Map<String, dynamic> _$ProxyChainDefaultsToJson(_ProxyChainDefaults instance) =>
    <String, dynamic>{
      'strategy': _$ProxyChainStrategyEnumMap[instance.strategy]!,
      'testUrl': instance.testUrl,
      'interval': instance.interval,
      'timeout': instance.timeout,
      'maxFailedTimes': instance.maxFailedTimes,
      'lazy': instance.lazy,
      'tolerance': instance.tolerance,
      'expectedStatus': instance.expectedStatus,
    };

const _$ProxyChainStrategyEnumMap = {
  ProxyChainStrategy.fallback: 'fallback',
  ProxyChainStrategy.urlTest: 'urlTest',
};

_ProxyChain _$ProxyChainFromJson(Map<String, dynamic> json) => _ProxyChain(
  id: (json['id'] as num).toInt(),
  profileId: (json['profileId'] as num).toInt(),
  name: json['name'] as String,
  relayNodes:
      (json['relayNodes'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  extraRelayHops:
      (json['extraRelayHops'] as List<dynamic>?)
          ?.map((e) => (e as List<dynamic>).map((e) => e as String).toList())
          .toList() ??
      const [],
  landingNodes:
      (json['landingNodes'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  strategy:
      $enumDecodeNullable(_$ProxyChainStrategyEnumMap, json['strategy']) ??
      ProxyChainStrategy.fallback,
  testUrl: json['testUrl'] as String? ?? defaultTestUrl,
  interval:
      (json['interval'] as num?)?.toInt() ?? proxyChainDefaultIntervalSeconds,
  timeout: (json['timeout'] as num?)?.toInt() ?? proxyChainDefaultTimeoutMillis,
  maxFailedTimes:
      (json['maxFailedTimes'] as num?)?.toInt() ??
      proxyChainDefaultMaxFailedTimes,
  lazy: json['lazy'] as bool? ?? false,
  tolerance:
      (json['tolerance'] as num?)?.toInt() ?? proxyChainDefaultToleranceMillis,
  expectedStatus:
      json['expectedStatus'] as String? ?? proxyChainDefaultExpectedStatus,
  order: (json['order'] as num?)?.toInt(),
);

Map<String, dynamic> _$ProxyChainToJson(_ProxyChain instance) =>
    <String, dynamic>{
      'id': instance.id,
      'profileId': instance.profileId,
      'name': instance.name,
      'relayNodes': instance.relayNodes,
      'extraRelayHops': instance.extraRelayHops,
      'landingNodes': instance.landingNodes,
      'strategy': _$ProxyChainStrategyEnumMap[instance.strategy]!,
      'testUrl': instance.testUrl,
      'interval': instance.interval,
      'timeout': instance.timeout,
      'maxFailedTimes': instance.maxFailedTimes,
      'lazy': instance.lazy,
      'tolerance': instance.tolerance,
      'expectedStatus': instance.expectedStatus,
      'order': instance.order,
    };
