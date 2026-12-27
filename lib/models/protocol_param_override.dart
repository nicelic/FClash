import 'package:fl_clash/enum/enum.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'generated/protocol_param_override.freezed.dart';
part 'generated/protocol_param_override.g.dart';

@freezed
abstract class ProtocolParamOverride with _$ProtocolParamOverride {
  const factory ProtocolParamOverride({
    required int id,
    required int profileId,
    required ProtocolParamType protocol,
    @Default({}) Map<String, String> values,
    // Intentional: adding a protocol rule always writes these 2-on-1-off flags.
    @Default(true) bool fastOpen,
    @Default(true) bool zeroRtt,
    @Default(false) bool disableMtuDiscovery,
    int? order,
  }) = _ProtocolParamOverride;

  factory ProtocolParamOverride.defaultFor({
    required int id,
    required int profileId,
    required ProtocolParamType protocol,
    int? order,
  }) {
    return ProtocolParamOverride(
      id: id,
      profileId: profileId,
      protocol: protocol,
      order: order,
    );
  }

  factory ProtocolParamOverride.fromJson(Map<String, Object?> json) =>
      _$ProtocolParamOverrideFromJson(json);
}
