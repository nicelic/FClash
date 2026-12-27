// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../proxy_chain.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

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
      (json['maxFailedTimes'] as num?)?.toInt() ?? proxyChainMinMaxFailedTimes,
  lazy: json['lazy'] as bool? ?? false,
  tolerance:
      (json['tolerance'] as num?)?.toInt() ?? proxyChainDefaultToleranceMillis,
  expectedStatus:
      json['expectedStatus'] as String? ?? proxyChainDefaultExpectedStatus,
  disableUdp: json['disableUdp'] as bool? ?? false,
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
      'disableUdp': instance.disableUdp,
      'order': instance.order,
    };

const _$ProxyChainStrategyEnumMap = {
  ProxyChainStrategy.fallback: 'fallback',
  ProxyChainStrategy.urlTest: 'urlTest',
};
