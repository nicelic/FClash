// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../protocol_param_override.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_ProtocolParamOverride _$ProtocolParamOverrideFromJson(
  Map<String, dynamic> json,
) => _ProtocolParamOverride(
  id: (json['id'] as num).toInt(),
  profileId: (json['profileId'] as num).toInt(),
  protocol: $enumDecode(_$ProtocolParamTypeEnumMap, json['protocol']),
  values:
      (json['values'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(k, e as String),
      ) ??
      const {},
  fastOpen: json['fastOpen'] as bool? ?? true,
  zeroRtt: json['zeroRtt'] as bool? ?? true,
  disableMtuDiscovery: json['disableMtuDiscovery'] as bool? ?? false,
  order: (json['order'] as num?)?.toInt(),
);

Map<String, dynamic> _$ProtocolParamOverrideToJson(
  _ProtocolParamOverride instance,
) => <String, dynamic>{
  'id': instance.id,
  'profileId': instance.profileId,
  'protocol': _$ProtocolParamTypeEnumMap[instance.protocol]!,
  'values': instance.values,
  'fastOpen': instance.fastOpen,
  'zeroRtt': instance.zeroRtt,
  'disableMtuDiscovery': instance.disableMtuDiscovery,
  'order': instance.order,
};

const _$ProtocolParamTypeEnumMap = {
  ProtocolParamType.hysteria: 'hysteria',
  ProtocolParamType.hysteria2: 'hysteria2',
  ProtocolParamType.shadowquic: 'shadowquic',
};
