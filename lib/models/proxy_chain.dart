import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'generated/proxy_chain.freezed.dart';
part 'generated/proxy_chain.g.dart';

const proxyChainMinIntervalSeconds = 5;
const proxyChainDefaultIntervalSeconds = 30;
const proxyChainDefaultTimeoutMillis = 3000;
const proxyChainMinTimeoutMillis = 1000;
const proxyChainMaxTimeoutMillis = 30000;
const proxyChainMinMaxFailedTimes = 2;
const proxyChainDefaultToleranceMillis = 50;
const proxyChainDefaultExpectedStatus = '204';
const proxyChainMaxDualSideCount = 10;
const proxyChainDerivedPrefix = '__fc_chain__';

bool canSetProxyChainSideCounts({
  required int relayCount,
  required int landingCount,
}) {
  return relayCount <= 1 ||
      landingCount <= 1 ||
      (relayCount <= proxyChainMaxDualSideCount &&
          landingCount <= proxyChainMaxDualSideCount);
}

@freezed
abstract class ProxyChain with _$ProxyChain {
  const factory ProxyChain({
    required int id,
    required int profileId,
    required String name,
    @Default([]) List<String> relayNodes,
    @Default([]) List<String> landingNodes,
    @Default(ProxyChainStrategy.fallback) ProxyChainStrategy strategy,
    @Default(defaultTestUrl) String testUrl,
    @Default(proxyChainDefaultIntervalSeconds) int interval,
    @Default(proxyChainDefaultTimeoutMillis) int timeout,
    @Default(proxyChainMinMaxFailedTimes) int maxFailedTimes,
    @Default(false) bool lazy,
    @Default(proxyChainDefaultToleranceMillis) int tolerance,
    @Default(proxyChainDefaultExpectedStatus) String expectedStatus,
    @Default(false) bool disableUdp,
    int? order,
  }) = _ProxyChain;

  factory ProxyChain.fromJson(Map<String, Object?> json) =>
      _$ProxyChainFromJson(json);
}

extension ProxyChainExt on ProxyChain {
  bool get usesAutoCheck => relayNodes.length > 1 || landingNodes.length > 1;
}
