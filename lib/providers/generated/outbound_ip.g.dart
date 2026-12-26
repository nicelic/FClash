// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../outbound_ip.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.

@ProviderFor(OutboundIpProbe)
final outboundIpProbeProvider = OutboundIpProbeProvider._();

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.
final class OutboundIpProbeProvider
    extends
        $NotifierProvider<
          OutboundIpProbe,
          RoutedProbeState<String, SealedOutboundIp>
        > {
  /// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
  /// [routedOutbound] for whatever the rules pick right now.
  OutboundIpProbeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboundIpProbeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboundIpProbeHash();

  @$internal
  @override
  OutboundIpProbe create() => OutboundIpProbe();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RoutedProbeState<String, SealedOutboundIp> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<RoutedProbeState<String, SealedOutboundIp>>(value),
    );
  }
}

String _$outboundIpProbeHash() => r'651c350c3a2b00a798372fd41ba3542af169e7ca';

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.

abstract class _$OutboundIpProbe
    extends $Notifier<RoutedProbeState<String, SealedOutboundIp>> {
  RoutedProbeState<String, SealedOutboundIp> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              RoutedProbeState<String, SealedOutboundIp>,
              RoutedProbeState<String, SealedOutboundIp>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                RoutedProbeState<String, SealedOutboundIp>,
                RoutedProbeState<String, SealedOutboundIp>
              >,
              RoutedProbeState<String, SealedOutboundIp>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
