import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'generated/proxy_chain.freezed.dart';
part 'generated/proxy_chain.g.dart';

const proxyChainDefaultIntervalSeconds = 15;
// Exceeds mihomo DefaultTCPTimeout (5s) so failedTimes is not reset early.
const proxyChainDefaultTimeoutMillis = 6000;
// mihomo checks failedTimes >= maxFailedTimes only from the 2nd failure on.
const proxyChainDefaultMaxFailedTimes = 2;
const proxyChainDefaultToleranceMillis = 50;
// Empty maps to '*' in mihomo, accepting any HTTP status regardless of 204.
const proxyChainDefaultExpectedStatus = '';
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
abstract class ProxyChainDefaults with _$ProxyChainDefaults {
  const factory ProxyChainDefaults({
    @Default(ProxyChainStrategy.fallback) ProxyChainStrategy strategy,
    @Default('') String testUrl,
    @Default(proxyChainDefaultIntervalSeconds) int interval,
    @Default(proxyChainDefaultTimeoutMillis) int timeout,
    @Default(proxyChainDefaultMaxFailedTimes) int maxFailedTimes,
    @Default(false) bool lazy,
    @Default(proxyChainDefaultToleranceMillis) int tolerance,
    @Default(proxyChainDefaultExpectedStatus) String expectedStatus,
  }) = _ProxyChainDefaults;

  factory ProxyChainDefaults.fromJson(Map<String, Object?> json) =>
      _$ProxyChainDefaultsFromJson(json);

  static ProxyChainDefaults? safeFromNullableJson(Map<String, Object?>? json) {
    if (json == null) {
      return null;
    }
    return decodeSalvaging(
      'proxy chain defaults',
      json,
      ProxyChainDefaults.fromJson,
    );
  }
}

ProxyChainDefaults resolveProxyChainDefaults(
  ProxyChainDefaults? saved,
  String settingsTestUrl,
) {
  final fallbackUrl = settingsTestUrl.trim().isEmpty
      ? defaultTestUrl
      : settingsTestUrl.trim();
  if (saved == null) {
    return ProxyChainDefaults(testUrl: fallbackUrl);
  }
  return saved.testUrl.trim().isEmpty
      ? saved.copyWith(testUrl: fallbackUrl)
      : saved;
}

extension ProxyChainDefaultsExt on ProxyChainDefaults {
  bool matchesChain(ProxyChain chain, {required String fallbackTestUrl}) {
    final effectiveUrl = testUrl.trim().isEmpty
        ? fallbackTestUrl.trim()
        : testUrl.trim();
    final chainUrl = chain.testUrl.trim().isEmpty
        ? fallbackTestUrl.trim()
        : chain.testUrl.trim();
    return strategy == chain.strategy &&
        effectiveUrl == chainUrl &&
        interval == chain.interval &&
        timeout == chain.timeout &&
        maxFailedTimes == chain.maxFailedTimes &&
        lazy == chain.lazy &&
        tolerance == chain.tolerance &&
        expectedStatus.trim() == chain.expectedStatus.trim();
  }

  ProxyChain applyToChain(ProxyChain chain, {required String fallbackTestUrl}) {
    final effectiveUrl = testUrl.trim().isEmpty
        ? fallbackTestUrl.trim()
        : testUrl.trim();
    return chain.copyWith(
      strategy: strategy,
      testUrl: effectiveUrl,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: lazy,
      tolerance: tolerance,
      expectedStatus: expectedStatus.trim(),
    );
  }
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
    @Default(proxyChainDefaultMaxFailedTimes) int maxFailedTimes,
    @Default(false) bool lazy,
    @Default(proxyChainDefaultToleranceMillis) int tolerance,
    @Default(proxyChainDefaultExpectedStatus) String expectedStatus,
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
