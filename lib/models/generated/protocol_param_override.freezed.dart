// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of '../protocol_param_override.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$ProtocolParamOverride {

 int get id; int get profileId; ProtocolParamType get protocol; Map<String, String> get values; bool get fastOpen; bool get zeroRtt; bool get disableMtuDiscovery; int? get order;
/// Create a copy of ProtocolParamOverride
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProtocolParamOverrideCopyWith<ProtocolParamOverride> get copyWith => _$ProtocolParamOverrideCopyWithImpl<ProtocolParamOverride>(this as ProtocolParamOverride, _$identity);

  /// Serializes this ProtocolParamOverride to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as ProtocolParamOverride;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ProtocolParamOverride&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.profileId, _this.profileId) || other.profileId == _this.profileId)&&(identical(other.protocol, _this.protocol) || other.protocol == _this.protocol)&&const DeepCollectionEquality().equals(other.values, _this.values)&&(identical(other.fastOpen, _this.fastOpen) || other.fastOpen == _this.fastOpen)&&(identical(other.zeroRtt, _this.zeroRtt) || other.zeroRtt == _this.zeroRtt)&&(identical(other.disableMtuDiscovery, _this.disableMtuDiscovery) || other.disableMtuDiscovery == _this.disableMtuDiscovery)&&(identical(other.order, _this.order) || other.order == _this.order));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ProtocolParamOverride;
  return Object.hash(runtimeType,_this.id,_this.profileId,_this.protocol,const DeepCollectionEquality().hash(_this.values),_this.fastOpen,_this.zeroRtt,_this.disableMtuDiscovery,_this.order);
}

@override
String toString() {
  final _this = this as ProtocolParamOverride;
  return 'ProtocolParamOverride(id: ${_this.id}, profileId: ${_this.profileId}, protocol: ${_this.protocol}, values: ${_this.values}, fastOpen: ${_this.fastOpen}, zeroRtt: ${_this.zeroRtt}, disableMtuDiscovery: ${_this.disableMtuDiscovery}, order: ${_this.order})';
}


}

/// @nodoc
abstract mixin class $ProtocolParamOverrideCopyWith<$Res>  {
  factory $ProtocolParamOverrideCopyWith(ProtocolParamOverride value, $Res Function(ProtocolParamOverride) _then) = _$ProtocolParamOverrideCopyWithImpl;
@useResult
$Res call({
 int id, int profileId, ProtocolParamType protocol, Map<String, String> values, bool fastOpen, bool zeroRtt, bool disableMtuDiscovery, int? order
});




}
/// @nodoc
class _$ProtocolParamOverrideCopyWithImpl<$Res>
    implements $ProtocolParamOverrideCopyWith<$Res> {
  _$ProtocolParamOverrideCopyWithImpl(this._self, this._then);

  final ProtocolParamOverride _self;
  final $Res Function(ProtocolParamOverride) _then;

/// Create a copy of ProtocolParamOverride
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? profileId = null,Object? protocol = null,Object? values = null,Object? fastOpen = null,Object? zeroRtt = null,Object? disableMtuDiscovery = null,Object? order = freezed,}) {
  return _then(ProtocolParamOverride(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,profileId: null == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int,protocol: null == protocol ? _self.protocol : protocol // ignore: cast_nullable_to_non_nullable
as ProtocolParamType,values: null == values ? _self.values : values // ignore: cast_nullable_to_non_nullable
as Map<String, String>,fastOpen: null == fastOpen ? _self.fastOpen : fastOpen // ignore: cast_nullable_to_non_nullable
as bool,zeroRtt: null == zeroRtt ? _self.zeroRtt : zeroRtt // ignore: cast_nullable_to_non_nullable
as bool,disableMtuDiscovery: null == disableMtuDiscovery ? _self.disableMtuDiscovery : disableMtuDiscovery // ignore: cast_nullable_to_non_nullable
as bool,order: freezed == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}

}


/// Adds pattern-matching-related methods to [ProtocolParamOverride].
extension ProtocolParamOverridePatterns on ProtocolParamOverride {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ProtocolParamOverride value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ProtocolParamOverride() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ProtocolParamOverride value)  $default,){
final _that = this;
switch (_that) {
case _ProtocolParamOverride():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ProtocolParamOverride value)?  $default,){
final _that = this;
switch (_that) {
case _ProtocolParamOverride() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int id,  int profileId,  ProtocolParamType protocol,  Map<String, String> values,  bool fastOpen,  bool zeroRtt,  bool disableMtuDiscovery,  int? order)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ProtocolParamOverride() when $default != null:
return $default(_that.id,_that.profileId,_that.protocol,_that.values,_that.fastOpen,_that.zeroRtt,_that.disableMtuDiscovery,_that.order);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int id,  int profileId,  ProtocolParamType protocol,  Map<String, String> values,  bool fastOpen,  bool zeroRtt,  bool disableMtuDiscovery,  int? order)  $default,) {final _that = this;
switch (_that) {
case _ProtocolParamOverride():
return $default(_that.id,_that.profileId,_that.protocol,_that.values,_that.fastOpen,_that.zeroRtt,_that.disableMtuDiscovery,_that.order);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int id,  int profileId,  ProtocolParamType protocol,  Map<String, String> values,  bool fastOpen,  bool zeroRtt,  bool disableMtuDiscovery,  int? order)?  $default,) {final _that = this;
switch (_that) {
case _ProtocolParamOverride() when $default != null:
return $default(_that.id,_that.profileId,_that.protocol,_that.values,_that.fastOpen,_that.zeroRtt,_that.disableMtuDiscovery,_that.order);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _ProtocolParamOverride implements ProtocolParamOverride {
  const _ProtocolParamOverride({required this.id, required this.profileId, required this.protocol,  Map<String, String> values = const {}, this.fastOpen = true, this.zeroRtt = true, this.disableMtuDiscovery = false, this.order}): _values = values;
  factory _ProtocolParamOverride.fromJson(Map<String, dynamic> json) => _$ProtocolParamOverrideFromJson(json);

@override final  int id;
@override final  int profileId;
@override final  ProtocolParamType protocol;
 final  Map<String, String> _values;
@override@JsonKey() Map<String, String> get values {
  if (_values is EqualUnmodifiableMapView) return _values;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_values);
}

@override@JsonKey() final  bool fastOpen;
@override@JsonKey() final  bool zeroRtt;
@override@JsonKey() final  bool disableMtuDiscovery;
@override final  int? order;

/// Create a copy of ProtocolParamOverride
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProtocolParamOverrideCopyWith<_ProtocolParamOverride> get copyWith => __$ProtocolParamOverrideCopyWithImpl<_ProtocolParamOverride>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ProtocolParamOverrideToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ProtocolParamOverride&&(identical(other.id, id) || other.id == id)&&(identical(other.profileId, profileId) || other.profileId == profileId)&&(identical(other.protocol, protocol) || other.protocol == protocol)&&const DeepCollectionEquality().equals(other.values, _values)&&(identical(other.fastOpen, fastOpen) || other.fastOpen == fastOpen)&&(identical(other.zeroRtt, zeroRtt) || other.zeroRtt == zeroRtt)&&(identical(other.disableMtuDiscovery, disableMtuDiscovery) || other.disableMtuDiscovery == disableMtuDiscovery)&&(identical(other.order, order) || other.order == order));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,profileId,protocol,const DeepCollectionEquality().hash(_values),fastOpen,zeroRtt,disableMtuDiscovery,order);
}

@override
String toString() {
    return 'ProtocolParamOverride(id: $id, profileId: $profileId, protocol: $protocol, values: $values, fastOpen: $fastOpen, zeroRtt: $zeroRtt, disableMtuDiscovery: $disableMtuDiscovery, order: $order)';
}


}

/// @nodoc
abstract mixin class _$ProtocolParamOverrideCopyWith<$Res> implements $ProtocolParamOverrideCopyWith<$Res> {
  factory _$ProtocolParamOverrideCopyWith(_ProtocolParamOverride value, $Res Function(_ProtocolParamOverride) _then) = __$ProtocolParamOverrideCopyWithImpl;
@override @useResult
$Res call({
 int id, int profileId, ProtocolParamType protocol, Map<String, String> values, bool fastOpen, bool zeroRtt, bool disableMtuDiscovery, int? order
});




}
/// @nodoc
class __$ProtocolParamOverrideCopyWithImpl<$Res>
    implements _$ProtocolParamOverrideCopyWith<$Res> {
  __$ProtocolParamOverrideCopyWithImpl(this._self, this._then);

  final _ProtocolParamOverride _self;
  final $Res Function(_ProtocolParamOverride) _then;

/// Create a copy of ProtocolParamOverride
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? profileId = null,Object? protocol = null,Object? values = null,Object? fastOpen = null,Object? zeroRtt = null,Object? disableMtuDiscovery = null,Object? order = freezed,}) {
  return _then(_ProtocolParamOverride(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,profileId: null == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int,protocol: null == protocol ? _self.protocol : protocol // ignore: cast_nullable_to_non_nullable
as ProtocolParamType,values: null == values ? _self._values : values // ignore: cast_nullable_to_non_nullable
as Map<String, String>,fastOpen: null == fastOpen ? _self.fastOpen : fastOpen // ignore: cast_nullable_to_non_nullable
as bool,zeroRtt: null == zeroRtt ? _self.zeroRtt : zeroRtt // ignore: cast_nullable_to_non_nullable
as bool,disableMtuDiscovery: null == disableMtuDiscovery ? _self.disableMtuDiscovery : disableMtuDiscovery // ignore: cast_nullable_to_non_nullable
as bool,order: freezed == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

// dart format on
