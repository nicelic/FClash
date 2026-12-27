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
const proxyChainMaxHops = 6;
const proxyChainMaxTotalCombinations = 100;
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

bool canSetProxyChainHopCounts(List<int> stageCounts) {
  if (stageCounts.length < 2 || stageCounts.length > proxyChainMaxHops) {
    return false;
  }
  if (stageCounts.length == 2) {
    return canSetProxyChainSideCounts(
      relayCount: stageCounts[0],
      landingCount: stageCounts[1],
    );
  }
  var product = 1;
  for (final count in stageCounts) {
    if (count <= 0) {
      continue;
    }
    product *= count;
    if (product > proxyChainMaxTotalCombinations) {
      return false;
    }
  }
  return true;
}

@freezed
abstract class ProxyChain with _$ProxyChain {
  const factory ProxyChain({
    required int id,
    required int profileId,
    required String name,
    @Default([]) List<String> relayNodes,
    @Default([]) List<List<String>> extraRelayHops,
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
  List<List<String>> get relayStages => [relayNodes, ...extraRelayHops];

  int get totalHopCount => 2 + extraRelayHops.length;

  bool get isMultiHop => extraRelayHops.isNotEmpty;

  bool get usesAutoCheck =>
      relayStages.any((stage) => stage.length > 1) || landingNodes.length > 1;
}
