import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/direct_ip_version.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'core.dart';
import 'direct_outbound.dart';
import 'route_state.dart';
import 'routed_probe.dart';

part 'generated/outbound_ip.g.dart';

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.
@Riverpod(keepAlive: true)
class OutboundIpProbe extends _$OutboundIpProbe
    with RoutedProbe<String, SealedOutboundIp> {
  static const _maxAttemptsPerCycle = 6;
  static const _maxCycleBudget = Duration(seconds: 15);

  final OutboundIpRotator _rotator = OutboundIpRotator();
  final Map<String, DateTime> _lastAttemptAt = {};
  (int, int)? _lastQualityIpDigest;

  @override
  RoutedProbeState<String, SealedOutboundIp> build() => buildProbe();

  DateTime? lastAttemptOf(String target) => _lastAttemptAt[target];

  bool shouldPoll(String target, Duration interval, {DateTime? now}) {
    final last = _lastAttemptAt[target];
    if (last == null) {
      return true;
    }
    return (now ?? DateTime.now()).difference(last) >= interval;
  }

  bool markQualityTriggeredIfChanged(SealedOutboundIp sealed) {
    if (_lastQualityIpDigest == sealed.ipDigest) {
      return false;
    }
    _lastQualityIpDigest = sealed.ipDigest;
    return true;
  }

  @override
  Future<Map<String, ProbeAnswer<SealedOutboundIp>>> probe(
    String target,
    RouteState route,
  ) => probeWithGuard(target, route, () => false);

  @override
  Future<Map<String, ProbeAnswer<SealedOutboundIp>>> probeWithGuard(
    String target,
    RouteState route,
    bool Function() isCancelled,
  ) async {
    final startedAt = DateTime.now();
    _lastAttemptAt[target] = startedAt;
    final activeDirect = ref.read(activeDirectOutboundProvider);
    final isDirect =
        target == directOutbound ||
        (target == routedOutbound && !route.proxied);
    final proxyName = isDirect
        ? (activeDirect?.outboundName ?? directOutbound)
        : target;
    final pool = isDirect ? outboundIpDirectSources : outboundIpProxySources;
    final candidates = _rotator.orderedCandidates(
      pool,
      maxAttempts: _maxAttemptsPerCycle,
    );
    final core = ref.read(coreHandlerProvider);
    final previousExit = state.entryOf(target).stamp?.chains.firstOrNull;
    int? lastEpoch;
    int? lastPicksVersion;

    for (var i = 0; i < candidates.length; i++) {
      if (isCancelled()) {
        return {};
      }
      if (i > 0 && DateTime.now().difference(startedAt) >= _maxCycleBudget) {
        break;
      }
      final url = candidates[i];
      final result = await lookupSingleOutboundIp(
        core,
        proxyName,
        url,
        timeout: outboundIpSingleTimeoutDuration,
      );
      if (result != null) {
        lastEpoch = result.coreEpoch;
        lastPicksVersion = result.picksVersion;
      }
      final snapshot = parseOutboundIpSnapshot(result);
      _rotator.advanceAfter(url, pool);
      if (snapshot == null) {
        continue;
      }
      final chains = result?.chains ?? const <String>[];
      final exit = chains.firstOrNull;
      if (target == routedOutbound &&
          route.proxied &&
          isDirectOutboundTarget(exit, activeDirect) &&
          previousExit != null &&
          !isDirectOutboundTarget(previousExit, activeDirect)) {
        commonPrint.log(
          'outbound ip probe routed DIRECT via $url while previous exit was $previousExit',
          logLevel: LogLevel.warning,
        );
      }
      final previousTarget = state.valueOf(target)?.open();
      final mergedTarget = previousTarget != null
          ? previousTarget.mergeFrom(snapshot)
          : snapshot;
      final sealedTarget = SealedOutboundIp.seal(mergedTarget);
      SealedOutboundIp? sealedExit;
      if (exit != null && exit != target) {
        final previousNode = state.valueOf(exit)?.open();
        final mergedNode = previousNode != null
            ? previousNode.mergeFrom(snapshot)
            : snapshot;
        sealedExit = SealedOutboundIp.seal(mergedNode);
      }
      return {
        target: ProbeAnswer(
          value: sealedTarget,
          coreEpoch: result?.coreEpoch,
          picksVersion: result?.picksVersion,
          chains: chains,
        ),
        if (sealedExit != null && exit != null)
          exit: ProbeAnswer(
            value: sealedExit,
            coreEpoch: result?.coreEpoch,
            picksVersion: result?.picksVersion,
            chains: [exit],
          ),
      };
    }

    return {
      target: ProbeAnswer(coreEpoch: lastEpoch, picksVersion: lastPicksVersion),
    };
  }
}
