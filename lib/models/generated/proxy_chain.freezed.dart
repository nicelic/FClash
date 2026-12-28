// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of '../proxy_chain.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$ProxyChainDefaults {

 ProxyChainStrategy get strategy; String get testUrl; int get interval; int get timeout; int get maxFailedTimes; bool get lazy; int get tolerance; String get expectedStatus;
/// Create a copy of ProxyChainDefaults
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProxyChainDefaultsCopyWith<ProxyChainDefaults> get copyWith => _$ProxyChainDefaultsCopyWithImpl<ProxyChainDefaults>(this as ProxyChainDefaults, _$identity);

  /// Serializes this ProxyChainDefaults to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as ProxyChainDefaults;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ProxyChainDefaults&&(identical(other.strategy, _this.strategy) || other.strategy == _this.strategy)&&(identical(other.testUrl, _this.testUrl) || other.testUrl == _this.testUrl)&&(identical(other.interval, _this.interval) || other.interval == _this.interval)&&(identical(other.timeout, _this.timeout) || other.timeout == _this.timeout)&&(identical(other.maxFailedTimes, _this.maxFailedTimes) || other.maxFailedTimes == _this.maxFailedTimes)&&(identical(other.lazy, _this.lazy) || other.lazy == _this.lazy)&&(identical(other.tolerance, _this.tolerance) || other.tolerance == _this.tolerance)&&(identical(other.expectedStatus, _this.expectedStatus) || other.expectedStatus == _this.expectedStatus));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ProxyChainDefaults;
  return Object.hash(runtimeType,_this.strategy,_this.testUrl,_this.interval,_this.timeout,_this.maxFailedTimes,_this.lazy,_this.tolerance,_this.expectedStatus);
}

@override
String toString() {
  final _this = this as ProxyChainDefaults;
  return 'ProxyChainDefaults(strategy: ${_this.strategy}, testUrl: ${_this.testUrl}, interval: ${_this.interval}, timeout: ${_this.timeout}, maxFailedTimes: ${_this.maxFailedTimes}, lazy: ${_this.lazy}, tolerance: ${_this.tolerance}, expectedStatus: ${_this.expectedStatus})';
}


}

/// @nodoc
abstract mixin class $ProxyChainDefaultsCopyWith<$Res>  {
  factory $ProxyChainDefaultsCopyWith(ProxyChainDefaults value, $Res Function(ProxyChainDefaults) _then) = _$ProxyChainDefaultsCopyWithImpl;
@useResult
$Res call({
 ProxyChainStrategy strategy, String testUrl, int interval, int timeout, int maxFailedTimes, bool lazy, int tolerance, String expectedStatus
});




}
/// @nodoc
class _$ProxyChainDefaultsCopyWithImpl<$Res>
    implements $ProxyChainDefaultsCopyWith<$Res> {
  _$ProxyChainDefaultsCopyWithImpl(this._self, this._then);

  final ProxyChainDefaults _self;
  final $Res Function(ProxyChainDefaults) _then;

/// Create a copy of ProxyChainDefaults
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? strategy = null,Object? testUrl = null,Object? interval = null,Object? timeout = null,Object? maxFailedTimes = null,Object? lazy = null,Object? tolerance = null,Object? expectedStatus = null,}) {
  return _then(ProxyChainDefaults(
strategy: null == strategy ? _self.strategy : strategy // ignore: cast_nullable_to_non_nullable
as ProxyChainStrategy,testUrl: null == testUrl ? _self.testUrl : testUrl // ignore: cast_nullable_to_non_nullable
as String,interval: null == interval ? _self.interval : interval // ignore: cast_nullable_to_non_nullable
as int,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,maxFailedTimes: null == maxFailedTimes ? _self.maxFailedTimes : maxFailedTimes // ignore: cast_nullable_to_non_nullable
as int,lazy: null == lazy ? _self.lazy : lazy // ignore: cast_nullable_to_non_nullable
as bool,tolerance: null == tolerance ? _self.tolerance : tolerance // ignore: cast_nullable_to_non_nullable
as int,expectedStatus: null == expectedStatus ? _self.expectedStatus : expectedStatus // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [ProxyChainDefaults].
extension ProxyChainDefaultsPatterns on ProxyChainDefaults {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ProxyChainDefaults value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ProxyChainDefaults() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ProxyChainDefaults value)  $default,){
final _that = this;
switch (_that) {
case _ProxyChainDefaults():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ProxyChainDefaults value)?  $default,){
final _that = this;
switch (_that) {
case _ProxyChainDefaults() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ProxyChainDefaults() when $default != null:
return $default(_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus)  $default,) {final _that = this;
switch (_that) {
case _ProxyChainDefaults():
return $default(_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus)?  $default,) {final _that = this;
switch (_that) {
case _ProxyChainDefaults() when $default != null:
return $default(_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _ProxyChainDefaults implements ProxyChainDefaults {
  const _ProxyChainDefaults({this.strategy = ProxyChainStrategy.fallback, this.testUrl = '', this.interval = proxyChainDefaultIntervalSeconds, this.timeout = proxyChainDefaultTimeoutMillis, this.maxFailedTimes = proxyChainDefaultMaxFailedTimes, this.lazy = false, this.tolerance = proxyChainDefaultToleranceMillis, this.expectedStatus = proxyChainDefaultExpectedStatus});
  factory _ProxyChainDefaults.fromJson(Map<String, dynamic> json) => _$ProxyChainDefaultsFromJson(json);

@override@JsonKey() final  ProxyChainStrategy strategy;
@override@JsonKey() final  String testUrl;
@override@JsonKey() final  int interval;
@override@JsonKey() final  int timeout;
@override@JsonKey() final  int maxFailedTimes;
@override@JsonKey() final  bool lazy;
@override@JsonKey() final  int tolerance;
@override@JsonKey() final  String expectedStatus;

/// Create a copy of ProxyChainDefaults
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProxyChainDefaultsCopyWith<_ProxyChainDefaults> get copyWith => __$ProxyChainDefaultsCopyWithImpl<_ProxyChainDefaults>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ProxyChainDefaultsToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ProxyChainDefaults&&(identical(other.strategy, strategy) || other.strategy == strategy)&&(identical(other.testUrl, testUrl) || other.testUrl == testUrl)&&(identical(other.interval, interval) || other.interval == interval)&&(identical(other.timeout, timeout) || other.timeout == timeout)&&(identical(other.maxFailedTimes, maxFailedTimes) || other.maxFailedTimes == maxFailedTimes)&&(identical(other.lazy, lazy) || other.lazy == lazy)&&(identical(other.tolerance, tolerance) || other.tolerance == tolerance)&&(identical(other.expectedStatus, expectedStatus) || other.expectedStatus == expectedStatus));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,strategy,testUrl,interval,timeout,maxFailedTimes,lazy,tolerance,expectedStatus);
}

@override
String toString() {
    return 'ProxyChainDefaults(strategy: $strategy, testUrl: $testUrl, interval: $interval, timeout: $timeout, maxFailedTimes: $maxFailedTimes, lazy: $lazy, tolerance: $tolerance, expectedStatus: $expectedStatus)';
}


}

/// @nodoc
abstract mixin class _$ProxyChainDefaultsCopyWith<$Res> implements $ProxyChainDefaultsCopyWith<$Res> {
  factory _$ProxyChainDefaultsCopyWith(_ProxyChainDefaults value, $Res Function(_ProxyChainDefaults) _then) = __$ProxyChainDefaultsCopyWithImpl;
@override @useResult
$Res call({
 ProxyChainStrategy strategy, String testUrl, int interval, int timeout, int maxFailedTimes, bool lazy, int tolerance, String expectedStatus
});




}
/// @nodoc
class __$ProxyChainDefaultsCopyWithImpl<$Res>
    implements _$ProxyChainDefaultsCopyWith<$Res> {
  __$ProxyChainDefaultsCopyWithImpl(this._self, this._then);

  final _ProxyChainDefaults _self;
  final $Res Function(_ProxyChainDefaults) _then;

/// Create a copy of ProxyChainDefaults
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? strategy = null,Object? testUrl = null,Object? interval = null,Object? timeout = null,Object? maxFailedTimes = null,Object? lazy = null,Object? tolerance = null,Object? expectedStatus = null,}) {
  return _then(_ProxyChainDefaults(
strategy: null == strategy ? _self.strategy : strategy // ignore: cast_nullable_to_non_nullable
as ProxyChainStrategy,testUrl: null == testUrl ? _self.testUrl : testUrl // ignore: cast_nullable_to_non_nullable
as String,interval: null == interval ? _self.interval : interval // ignore: cast_nullable_to_non_nullable
as int,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,maxFailedTimes: null == maxFailedTimes ? _self.maxFailedTimes : maxFailedTimes // ignore: cast_nullable_to_non_nullable
as int,lazy: null == lazy ? _self.lazy : lazy // ignore: cast_nullable_to_non_nullable
as bool,tolerance: null == tolerance ? _self.tolerance : tolerance // ignore: cast_nullable_to_non_nullable
as int,expectedStatus: null == expectedStatus ? _self.expectedStatus : expectedStatus // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$ProxyChain {

 int get id; int get profileId; String get name; List<String> get relayNodes; List<List<String>> get extraRelayHops; List<String> get landingNodes; ProxyChainStrategy get strategy; String get testUrl; int get interval; int get timeout; int get maxFailedTimes; bool get lazy; int get tolerance; String get expectedStatus; int? get order;
/// Create a copy of ProxyChain
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProxyChainCopyWith<ProxyChain> get copyWith => _$ProxyChainCopyWithImpl<ProxyChain>(this as ProxyChain, _$identity);

  /// Serializes this ProxyChain to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as ProxyChain;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ProxyChain&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.profileId, _this.profileId) || other.profileId == _this.profileId)&&(identical(other.name, _this.name) || other.name == _this.name)&&const DeepCollectionEquality().equals(other.relayNodes, _this.relayNodes)&&const DeepCollectionEquality().equals(other.extraRelayHops, _this.extraRelayHops)&&const DeepCollectionEquality().equals(other.landingNodes, _this.landingNodes)&&(identical(other.strategy, _this.strategy) || other.strategy == _this.strategy)&&(identical(other.testUrl, _this.testUrl) || other.testUrl == _this.testUrl)&&(identical(other.interval, _this.interval) || other.interval == _this.interval)&&(identical(other.timeout, _this.timeout) || other.timeout == _this.timeout)&&(identical(other.maxFailedTimes, _this.maxFailedTimes) || other.maxFailedTimes == _this.maxFailedTimes)&&(identical(other.lazy, _this.lazy) || other.lazy == _this.lazy)&&(identical(other.tolerance, _this.tolerance) || other.tolerance == _this.tolerance)&&(identical(other.expectedStatus, _this.expectedStatus) || other.expectedStatus == _this.expectedStatus)&&(identical(other.order, _this.order) || other.order == _this.order));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ProxyChain;
  return Object.hash(runtimeType,_this.id,_this.profileId,_this.name,const DeepCollectionEquality().hash(_this.relayNodes),const DeepCollectionEquality().hash(_this.extraRelayHops),const DeepCollectionEquality().hash(_this.landingNodes),_this.strategy,_this.testUrl,_this.interval,_this.timeout,_this.maxFailedTimes,_this.lazy,_this.tolerance,_this.expectedStatus,_this.order);
}

@override
String toString() {
  final _this = this as ProxyChain;
  return 'ProxyChain(id: ${_this.id}, profileId: ${_this.profileId}, name: ${_this.name}, relayNodes: ${_this.relayNodes}, extraRelayHops: ${_this.extraRelayHops}, landingNodes: ${_this.landingNodes}, strategy: ${_this.strategy}, testUrl: ${_this.testUrl}, interval: ${_this.interval}, timeout: ${_this.timeout}, maxFailedTimes: ${_this.maxFailedTimes}, lazy: ${_this.lazy}, tolerance: ${_this.tolerance}, expectedStatus: ${_this.expectedStatus}, order: ${_this.order})';
}


}

/// @nodoc
abstract mixin class $ProxyChainCopyWith<$Res>  {
  factory $ProxyChainCopyWith(ProxyChain value, $Res Function(ProxyChain) _then) = _$ProxyChainCopyWithImpl;
@useResult
$Res call({
 int id, int profileId, String name, List<String> relayNodes, List<List<String>> extraRelayHops, List<String> landingNodes, ProxyChainStrategy strategy, String testUrl, int interval, int timeout, int maxFailedTimes, bool lazy, int tolerance, String expectedStatus, int? order
});




}
/// @nodoc
class _$ProxyChainCopyWithImpl<$Res>
    implements $ProxyChainCopyWith<$Res> {
  _$ProxyChainCopyWithImpl(this._self, this._then);

  final ProxyChain _self;
  final $Res Function(ProxyChain) _then;

/// Create a copy of ProxyChain
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? profileId = null,Object? name = null,Object? relayNodes = null,Object? extraRelayHops = null,Object? landingNodes = null,Object? strategy = null,Object? testUrl = null,Object? interval = null,Object? timeout = null,Object? maxFailedTimes = null,Object? lazy = null,Object? tolerance = null,Object? expectedStatus = null,Object? order = freezed,}) {
  return _then(ProxyChain(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,profileId: null == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,relayNodes: null == relayNodes ? _self.relayNodes : relayNodes // ignore: cast_nullable_to_non_nullable
as List<String>,extraRelayHops: null == extraRelayHops ? _self.extraRelayHops : extraRelayHops // ignore: cast_nullable_to_non_nullable
as List<List<String>>,landingNodes: null == landingNodes ? _self.landingNodes : landingNodes // ignore: cast_nullable_to_non_nullable
as List<String>,strategy: null == strategy ? _self.strategy : strategy // ignore: cast_nullable_to_non_nullable
as ProxyChainStrategy,testUrl: null == testUrl ? _self.testUrl : testUrl // ignore: cast_nullable_to_non_nullable
as String,interval: null == interval ? _self.interval : interval // ignore: cast_nullable_to_non_nullable
as int,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,maxFailedTimes: null == maxFailedTimes ? _self.maxFailedTimes : maxFailedTimes // ignore: cast_nullable_to_non_nullable
as int,lazy: null == lazy ? _self.lazy : lazy // ignore: cast_nullable_to_non_nullable
as bool,tolerance: null == tolerance ? _self.tolerance : tolerance // ignore: cast_nullable_to_non_nullable
as int,expectedStatus: null == expectedStatus ? _self.expectedStatus : expectedStatus // ignore: cast_nullable_to_non_nullable
as String,order: freezed == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}

}


/// Adds pattern-matching-related methods to [ProxyChain].
extension ProxyChainPatterns on ProxyChain {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ProxyChain value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ProxyChain() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ProxyChain value)  $default,){
final _that = this;
switch (_that) {
case _ProxyChain():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ProxyChain value)?  $default,){
final _that = this;
switch (_that) {
case _ProxyChain() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int id,  int profileId,  String name,  List<String> relayNodes,  List<List<String>> extraRelayHops,  List<String> landingNodes,  ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus,  int? order)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ProxyChain() when $default != null:
return $default(_that.id,_that.profileId,_that.name,_that.relayNodes,_that.extraRelayHops,_that.landingNodes,_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus,_that.order);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int id,  int profileId,  String name,  List<String> relayNodes,  List<List<String>> extraRelayHops,  List<String> landingNodes,  ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus,  int? order)  $default,) {final _that = this;
switch (_that) {
case _ProxyChain():
return $default(_that.id,_that.profileId,_that.name,_that.relayNodes,_that.extraRelayHops,_that.landingNodes,_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus,_that.order);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int id,  int profileId,  String name,  List<String> relayNodes,  List<List<String>> extraRelayHops,  List<String> landingNodes,  ProxyChainStrategy strategy,  String testUrl,  int interval,  int timeout,  int maxFailedTimes,  bool lazy,  int tolerance,  String expectedStatus,  int? order)?  $default,) {final _that = this;
switch (_that) {
case _ProxyChain() when $default != null:
return $default(_that.id,_that.profileId,_that.name,_that.relayNodes,_that.extraRelayHops,_that.landingNodes,_that.strategy,_that.testUrl,_that.interval,_that.timeout,_that.maxFailedTimes,_that.lazy,_that.tolerance,_that.expectedStatus,_that.order);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _ProxyChain implements ProxyChain {
  const _ProxyChain({required this.id, required this.profileId, required this.name,  List<String> relayNodes = const [],  List<List<String>> extraRelayHops = const [],  List<String> landingNodes = const [], this.strategy = ProxyChainStrategy.fallback, this.testUrl = defaultTestUrl, this.interval = proxyChainDefaultIntervalSeconds, this.timeout = proxyChainDefaultTimeoutMillis, this.maxFailedTimes = proxyChainDefaultMaxFailedTimes, this.lazy = false, this.tolerance = proxyChainDefaultToleranceMillis, this.expectedStatus = proxyChainDefaultExpectedStatus, this.order}): _relayNodes = relayNodes,_extraRelayHops = extraRelayHops,_landingNodes = landingNodes;
  factory _ProxyChain.fromJson(Map<String, dynamic> json) => _$ProxyChainFromJson(json);

@override final  int id;
@override final  int profileId;
@override final  String name;
 final  List<String> _relayNodes;
@override@JsonKey() List<String> get relayNodes {
  if (_relayNodes is EqualUnmodifiableListView) return _relayNodes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_relayNodes);
}

 final  List<List<String>> _extraRelayHops;
@override@JsonKey() List<List<String>> get extraRelayHops {
  if (_extraRelayHops is EqualUnmodifiableListView) return _extraRelayHops;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_extraRelayHops);
}

 final  List<String> _landingNodes;
@override@JsonKey() List<String> get landingNodes {
  if (_landingNodes is EqualUnmodifiableListView) return _landingNodes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_landingNodes);
}

@override@JsonKey() final  ProxyChainStrategy strategy;
@override@JsonKey() final  String testUrl;
@override@JsonKey() final  int interval;
@override@JsonKey() final  int timeout;
@override@JsonKey() final  int maxFailedTimes;
@override@JsonKey() final  bool lazy;
@override@JsonKey() final  int tolerance;
@override@JsonKey() final  String expectedStatus;
@override final  int? order;

/// Create a copy of ProxyChain
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProxyChainCopyWith<_ProxyChain> get copyWith => __$ProxyChainCopyWithImpl<_ProxyChain>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ProxyChainToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ProxyChain&&(identical(other.id, id) || other.id == id)&&(identical(other.profileId, profileId) || other.profileId == profileId)&&(identical(other.name, name) || other.name == name)&&const DeepCollectionEquality().equals(other.relayNodes, _relayNodes)&&const DeepCollectionEquality().equals(other.extraRelayHops, _extraRelayHops)&&const DeepCollectionEquality().equals(other.landingNodes, _landingNodes)&&(identical(other.strategy, strategy) || other.strategy == strategy)&&(identical(other.testUrl, testUrl) || other.testUrl == testUrl)&&(identical(other.interval, interval) || other.interval == interval)&&(identical(other.timeout, timeout) || other.timeout == timeout)&&(identical(other.maxFailedTimes, maxFailedTimes) || other.maxFailedTimes == maxFailedTimes)&&(identical(other.lazy, lazy) || other.lazy == lazy)&&(identical(other.tolerance, tolerance) || other.tolerance == tolerance)&&(identical(other.expectedStatus, expectedStatus) || other.expectedStatus == expectedStatus)&&(identical(other.order, order) || other.order == order));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,profileId,name,const DeepCollectionEquality().hash(_relayNodes),const DeepCollectionEquality().hash(_extraRelayHops),const DeepCollectionEquality().hash(_landingNodes),strategy,testUrl,interval,timeout,maxFailedTimes,lazy,tolerance,expectedStatus,order);
}

@override
String toString() {
    return 'ProxyChain(id: $id, profileId: $profileId, name: $name, relayNodes: $relayNodes, extraRelayHops: $extraRelayHops, landingNodes: $landingNodes, strategy: $strategy, testUrl: $testUrl, interval: $interval, timeout: $timeout, maxFailedTimes: $maxFailedTimes, lazy: $lazy, tolerance: $tolerance, expectedStatus: $expectedStatus, order: $order)';
}


}

/// @nodoc
abstract mixin class _$ProxyChainCopyWith<$Res> implements $ProxyChainCopyWith<$Res> {
  factory _$ProxyChainCopyWith(_ProxyChain value, $Res Function(_ProxyChain) _then) = __$ProxyChainCopyWithImpl;
@override @useResult
$Res call({
 int id, int profileId, String name, List<String> relayNodes, List<List<String>> extraRelayHops, List<String> landingNodes, ProxyChainStrategy strategy, String testUrl, int interval, int timeout, int maxFailedTimes, bool lazy, int tolerance, String expectedStatus, int? order
});




}
/// @nodoc
class __$ProxyChainCopyWithImpl<$Res>
    implements _$ProxyChainCopyWith<$Res> {
  __$ProxyChainCopyWithImpl(this._self, this._then);

  final _ProxyChain _self;
  final $Res Function(_ProxyChain) _then;

/// Create a copy of ProxyChain
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? profileId = null,Object? name = null,Object? relayNodes = null,Object? extraRelayHops = null,Object? landingNodes = null,Object? strategy = null,Object? testUrl = null,Object? interval = null,Object? timeout = null,Object? maxFailedTimes = null,Object? lazy = null,Object? tolerance = null,Object? expectedStatus = null,Object? order = freezed,}) {
  return _then(_ProxyChain(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,profileId: null == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,relayNodes: null == relayNodes ? _self._relayNodes : relayNodes // ignore: cast_nullable_to_non_nullable
as List<String>,extraRelayHops: null == extraRelayHops ? _self._extraRelayHops : extraRelayHops // ignore: cast_nullable_to_non_nullable
as List<List<String>>,landingNodes: null == landingNodes ? _self._landingNodes : landingNodes // ignore: cast_nullable_to_non_nullable
as List<String>,strategy: null == strategy ? _self.strategy : strategy // ignore: cast_nullable_to_non_nullable
as ProxyChainStrategy,testUrl: null == testUrl ? _self.testUrl : testUrl // ignore: cast_nullable_to_non_nullable
as String,interval: null == interval ? _self.interval : interval // ignore: cast_nullable_to_non_nullable
as int,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,maxFailedTimes: null == maxFailedTimes ? _self.maxFailedTimes : maxFailedTimes // ignore: cast_nullable_to_non_nullable
as int,lazy: null == lazy ? _self.lazy : lazy // ignore: cast_nullable_to_non_nullable
as bool,tolerance: null == tolerance ? _self.tolerance : tolerance // ignore: cast_nullable_to_non_nullable
as int,expectedStatus: null == expectedStatus ? _self.expectedStatus : expectedStatus // ignore: cast_nullable_to_non_nullable
as String,order: freezed == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

// dart format on
