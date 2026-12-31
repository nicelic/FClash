import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show dirname, join;

final _digitsOnlyPattern = RegExp(r'^\d+$');

typedef _VpnUpdate<T> = VpnProps Function(VpnProps state, T value);

typedef _NetworkUpdate<T> = NetworkProps Function(NetworkProps state, T value);

typedef _TunUpdate<T> =
    PatchClashConfig Function(PatchClashConfig state, T value);

ConfigWriter<T> _vpnWriter<T>(_VpnUpdate<T> update) {
  return (ref, value) => ref
      .read(vpnSettingProvider.notifier)
      .update((state) => update(state, value));
}

ConfigWriter<T> _networkWriter<T>(_NetworkUpdate<T> update) {
  return (ref, value) => ref
      .read(networkSettingProvider.notifier)
      .update((state) => update(state, value));
}

ConfigWriter<T> _tunWriter<T>(_TunUpdate<T> update) {
  return (ref, value) => ref
      .read(patchClashConfigProvider.notifier)
      .update((state) => update(state, value));
}

ConfigToggleItem _vpnToggle({
  required ConfigLabel title,
  required bool Function(VpnProps state) select,
  required _VpnUpdate<bool> update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: vpnSettingProvider.select(select),
    onChanged: _vpnWriter(update),
  );
}

ConfigToggleItem _networkToggle({
  required ConfigLabel title,
  required bool Function(NetworkProps state) select,
  required _NetworkUpdate<bool> update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: networkSettingProvider.select(select),
    onChanged: _networkWriter(update),
  );
}

class VPNItem extends ConsumerWidget {
  const VPNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => 'VPN',
      select: (state) => state.enable,
      update: (state, value) => state.copyWith(enable: value),
    );
  }
}

class TUNItem extends ConsumerWidget {
  const TUNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigToggleItem(
      title: (l) => l.tun,
      selector: patchClashConfigProvider.select((state) => state.tun.enable),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(enable: value),
      ),
    );
  }
}

class AllowBypassItem extends ConsumerWidget {
  const AllowBypassItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => l.allowBypass,
      select: (state) => state.allowBypass,
      update: (state, value) => state.copyWith(allowBypass: value),
    );
  }
}

class VpnSystemProxyItem extends ConsumerWidget {
  const VpnSystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => l.systemProxy,
      select: (state) => state.systemProxy,
      update: (state, value) => state.copyWith(systemProxy: value),
    );
  }
}

class SystemProxyItem extends ConsumerWidget {
  const SystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.systemProxy,
      select: (state) => state.systemProxy,
      update: (state, value) => state.copyWith(systemProxy: value),
    );
  }
}

class Ipv6Item extends ConsumerWidget {
  const Ipv6Item({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => 'IPv6',
      select: (state) => state.ipv6,
      update: (state, value) => state.copyWith(ipv6: value),
    );
  }
}

class AutoSetSystemDnsItem extends ConsumerWidget {
  const AutoSetSystemDnsItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.autoSetSystemDns,
      select: (state) => state.autoSetSystemDns,
      update: (state, value) => state.copyWith(autoSetSystemDns: value),
    );
  }
}

class DNSHijackingItem extends ConsumerWidget {
  const DNSHijackingItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final autoRoute = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.autoRoute),
    );
    final enabled = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.tun.effective.dnsMode == TunDnsMode.hijack,
      ),
    );
    final canToggle = system.isAndroid || autoRoute;
    return ListItem.toggle(
      title: Text(context.appLocalizations.dnsHijacking),
      value: enabled,
      onChanged: canToggle
          ? (value) {
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update(
                    (state) => state.copyWith.tun(
                      dnsMode: value ? TunDnsMode.hijack : TunDnsMode.native,
                      dnsHijack: value ? forcedTunDnsHijack : const [],
                    ),
                  );
            }
          : null,
    );
  }
}

class StrictRouteItem extends ConsumerWidget {
  const StrictRouteItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final autoRoute = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.autoRoute),
    );
    final strictRoute = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.tun.effective.strictRoute,
      ),
    );
    return ListItem.toggle(
      title: Text(context.appLocalizations.strictRoute),
      value: strictRoute,
      onChanged: autoRoute
          ? (value) {
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update((state) => state.copyWith.tun(strictRoute: value));
            }
          : null,
    );
  }
}

class AutoRouteItem extends ConsumerWidget {
  const AutoRouteItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigToggleItem(
      title: (l) => l.autoRoute,
      selector: patchClashConfigProvider.select((state) => state.tun.autoRoute),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(autoRoute: value),
      ),
    );
  }
}

class IcmpForwardingItem extends ConsumerWidget {
  const IcmpForwardingItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigToggleItem(
      title: (l) => l.icmpForwarding,
      selector: patchClashConfigProvider.select(
        (state) => !state.tun.disableIcmpForwarding,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(disableIcmpForwarding: !value),
      ),
    );
  }
}

class NetworkInterfaceItem extends ConsumerStatefulWidget {
  const NetworkInterfaceItem({super.key});

  @override
  ConsumerState<NetworkInterfaceItem> createState() =>
      _NetworkInterfaceItemState();
}

class _NetworkInterfaceItemState extends ConsumerState<NetworkInterfaceItem> {
  static const _cacheDuration = Duration(seconds: 30);

  Future<List<NetworkInterface>>? _interfacesFuture;
  DateTime? _interfacesLoadedAt;

  Future<List<NetworkInterface>> _loadInterfaces() async {
    final loadedAt = _interfacesLoadedAt;
    final future = _interfacesFuture;
    if (future != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) < _cacheDuration) {
      return future;
    }
    final next = listAvailableNetworkInterfaces();
    _interfacesFuture = next;
    _interfacesLoadedAt = DateTime.now();
    try {
      return await next;
    } catch (_) {
      _interfacesFuture = null;
      _interfacesLoadedAt = null;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final current = ref.watch(
      patchClashConfigProvider.select((state) => state.interfaceName),
    );
    return ListItem(
      title: Text(appLocalizations.networkInterface),
      subtitle: Text(current.isEmpty ? appLocalizations.auto : current),
      onTap: () async {
        late final List<NetworkInterface> interfaces;
        try {
          interfaces = await _loadInterfaces();
        } catch (error) {
          if (mounted) {
            dialogs.showNotifier(error.toString(), level: MessageLevel.error);
          }
          return;
        }
        if (!mounted) {
          return;
        }
        final tunDevice = ref.read(
          patchClashConfigProvider.select((state) => state.tun.device),
        );
        final available = [
          for (final item in interfaces)
            if (!isSelfTunInterface(item.name, device: tunDevice)) item,
        ];
        final availableNames = {for (final item in available) item.name};
        final names = <String>{
          '',
          ...availableNames,
          if (current.isNotEmpty) current,
        }.toList();
        final addresses = {
          for (final item in available)
            item.name: item.addresses
                .map((address) => address.address)
                .join(', '),
        };
        final value = await dialogs.showCommonDialog<String>(
          child: OptionsDialog<String>(
            title: appLocalizations.networkInterface,
            options: names,
            value: current,
            textBuilder: (name) {
              if (name.isEmpty) {
                return appLocalizations.auto;
              }
              if (!availableNames.contains(name)) {
                return '$name (${appLocalizations.networkInterfaceUnavailable})';
              }
              final address = addresses[name];
              return address == null || address.isEmpty
                  ? name
                  : '$name\n$address';
            },
          ),
        );
        if (value == null || !mounted) {
          return;
        }
        ref
            .read(patchClashConfigProvider.notifier)
            .update(
              (state) => state.copyWith(
                interfaceName: value,
                interfaceNameMode: value.isEmpty
                    ? InterfaceNameMode.clear
                    : InterfaceNameMode.custom,
                tun: state.tun.copyWith(autoDetectInterface: value.isEmpty),
              ),
            );
      },
    );
  }
}

class TunStackItem extends ConsumerWidget {
  const TunStackItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigOptionsItem<TunStack>(
      title: (l) => l.stackMode,
      options: TunStack.values,
      textBuilder: (stack) => stack.name,
      selector: patchClashConfigProvider.select((state) => state.tun.stack),
      onChanged: _tunWriter((state, value) => state.copyWith.tun(stack: value)),
    );
  }
}

class BypassPrivateRouteItem extends ConsumerWidget {
  const BypassPrivateRouteItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.bypassPrivateRoute,
      select: (state) => state.bypassPrivateRoute,
      update: (state, value) => state.copyWith(bypassPrivateRoute: value),
    );
  }
}

class BypassDomainItem extends ConsumerWidget {
  const BypassDomainItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigListEditItem(
      title: (l) => l.bypassDomain,
      itemMaxLength: TextInputLimits.domain,
      selector: networkSettingProvider.select((state) => state.bypassDomain),
      onChanged: _networkWriter(
        (state, value) => state.copyWith(bypassDomain: value),
      ),
    );
  }
}

class RouteAddressItem extends ConsumerWidget {
  const RouteAddressItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigListEditItem(
      title: (l) => l.routeAddress,
      itemMaxLength: TextInputLimits.cidr,
      itemValidator: validateCidr,
      selector: patchClashConfigProvider.select(
        (state) => state.tun.routeAddress,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(routeAddress: value),
      ),
    );
  }
}

class LoopbackItem extends StatelessWidget {
  const LoopbackItem({super.key});

  @override
  Widget build(BuildContext context) {
    return ListItem(
      title: Text(context.appLocalizations.loopback),
      onTap: () {
        windows?.runas(
          '"${join(dirname(Platform.resolvedExecutable), "EnableLoopback.exe")}"',
          '',
        );
      },
    );
  }
}

const _maxUint32 = 0xFFFFFFFF;

class _NumberItem extends ConsumerWidget {
  const _NumberItem({
    required this.title,
    required this.select,
    required this.update,
    this.isSeconds = false,
    this.min = 0,
    this.max = _maxUint32,
    this.maxLength,
  });

  final ConfigLabel title;
  final int Function(PatchClashConfig state) select;
  final _TunUpdate<int> update;
  final bool isSeconds;
  final int min;
  final int max;
  final int? maxLength;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final label = title(appLocalizations);
    final limit = maxLength ?? TextInputLimits.number;
    final value = ref.watch(patchClashConfigProvider.select(select));
    return ListItem.input(
      title: Text(label),
      subtitle: Text(
        isSeconds ? appLocalizations.secondsCount(value) : '$value',
      ),
      dialogTitle: label,
      value: '$value',
      resetValue: '${select(defaultClashConfig)}',
      suffixText: isSeconds ? appLocalizations.seconds : null,
      maxLength: limit,
      inputFormatters: TextInputLimits.digitsOnly(limit),
      keyboardType: TextInputType.number,
      validator: (value) {
        final trimmed = value?.trim() ?? '';
        final number = _digitsOnlyPattern.hasMatch(trimmed)
            ? int.tryParse(trimmed)
            : null;
        if (number == null) {
          return appLocalizations.numberTip(label);
        }
        return number < min || number > max
            ? appLocalizations.numberRangeTip(label, '$min', '$max')
            : null;
      },
      onChanged: (value) {
        if (value == null) {
          return;
        }
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => update(state, int.parse(value.trim())));
      },
    );
  }
}

List<Widget> tunItems({
  required bool isAndroid,
  required bool isMipsStack,
  bool isConcordNativeStack = false,
}) {
  final showCongestion = isMipsStack || isConcordNativeStack;
  final congestionOptions = isConcordNativeStack
      ? concordTunCongestionControllers
      : tunCongestionControllers;
  return [
    const DNSHijackingItem(),
    if (!isAndroid) const AutoRouteItem(),
    const IcmpForwardingItem(),
    _NumberItem(
      title: (l) => l.mtu,
      min: minTunMtu,
      max: maxTunMtu,
      maxLength: 5,
      select: (state) => state.tun.mtu,
      update: (state, value) => state.copyWith.tun(mtu: value),
    ),
    if (showCongestion)
      ConfigOptionsItem<String>(
        title: (l) => l.congestionController,
        options: congestionOptions,
        textBuilder: (value) => value,
        selector: patchClashConfigProvider.select(
          (state) => isConcordNativeStack
              ? normalizeTunCongestionForKernel(
                  state.tun.congestionController,
                  KernelKind.concord,
                )
              : state.tun.congestionController,
        ),
        onChanged: _tunWriter(
          (state, value) => state.copyWith.tun(congestionController: value),
        ),
      ),
    if (!isAndroid) const StrictRouteItem(),
    const BypassPrivateRouteItem(),
    const RouteAddressItem(),
    ConfigListEditItem(
      title: (l) => l.routeExcludeAddress,
      itemMaxLength: TextInputLimits.cidr,
      itemValidator: validateCidr,
      selector: patchClashConfigProvider.select(
        (state) => state.tun.routeExcludeAddress,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(routeExcludeAddress: value),
      ),
    ),
  ];
}

class TunSection extends ConsumerWidget {
  const TunSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capabilities = ref.watch(kernelCapabilitiesProvider);
    final isMipsStack = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.tun.stack == TunStack.mips,
      ),
    );
    final appLocalizations = context.appLocalizations;
    return generateSectionV3(
      title: appLocalizations.tun,
      items: tunItems(
        isAndroid: system.isAndroid,
        isMipsStack: isMipsStack,
        isConcordNativeStack: capabilities.tunCongestionUsesNativeStack,
      ),
      footer: [
        appLocalizations.dnsHijackingDesc,
        capabilities.tunCongestionUsesNativeStack
            ? appLocalizations.concordCongestionControllerDesc
            : appLocalizations.congestionControllerDesc,
        if (!system.isAndroid) appLocalizations.strictRouteDesc,
        appLocalizations.bypassPrivateRouteDesc,
      ].join('\n'),
    );
  }
}

// mihomo keeps TCP keep-alive off on Android whatever the config says
// (component/keepalive), and only Linux honours a routing mark.
List<Widget> outboundItems({required bool isDesktop, required bool isLinux}) {
  return [
    if (isDesktop) ...[
      ConfigToggleItem(
        title: (l) => l.disableKeepAlive,
        selector: patchClashConfigProvider.select(
          (state) => state.disableKeepAlive,
        ),
        onChanged: _tunWriter(
          (state, value) => state.copyWith(disableKeepAlive: value),
        ),
      ),
      _NumberItem(
        title: (l) => l.keepAliveIdle,
        isSeconds: true,
        select: (state) => state.keepAliveIdle,
        update: (state, value) => state.copyWith(keepAliveIdle: value),
      ),
      _NumberItem(
        title: (l) => l.keepAliveIntervalDesc,
        isSeconds: true,
        select: (state) => state.keepAliveInterval,
        update: (state, value) => state.copyWith(keepAliveInterval: value),
      ),
    ],
    if (isLinux)
      _NumberItem(
        title: (l) => l.routingMark,
        select: (state) => state.routingMark,
        update: (state, value) => state.copyWith(routingMark: value),
      ),
    const OutboundUdpOverrideItem(),
    const OutboundUdpOverTcpOverrideItem(),
    const OutboundSmuxOverrideItem(),
  ];
}

const _maxSmuxLimit = 1000000;

BorderRadius _groupedBorderRadius(BuildContext context) {
  final position = ItemPositionProvider.of(context)?.position;
  final isStart =
      position == ItemPosition.start || position == ItemPosition.startAndEnd;
  final isEnd =
      position == ItemPosition.end || position == ItemPosition.startAndEnd;
  return AppRadius.vertical(
    top: isStart ? AppCorner.xl : AppCorner.none,
    bottom: isEnd ? AppCorner.xl : AppCorner.none,
  );
}

bool _isGroupedEnd(BuildContext context) {
  final position = ItemPositionProvider.of(context)?.position;
  return position == ItemPosition.end || position == ItemPosition.startAndEnd;
}

Future<bool> _commitOutboundOverride({
  required WidgetRef ref,
  required Profile profile,
  required OutboundOverride next,
  required AppLocalizations appLocalizations,
  required bool cleared,
}) async {
  try {
    final result = await ref
        .read(profilesActionProvider.notifier)
        .saveOutboundOverride(profile.id, next);
    if (result.status == ProtocolParamSaveStatus.rolledBack) {
      dialogs.showNotifier(
        appLocalizations.outboundOverrideRolledBack,
        level: MessageLevel.error,
      );
      return false;
    }
    if (result.status == ProtocolParamSaveStatus.profileUnavailable) {
      dialogs.showNotifier(
        appLocalizations.outboundOverrideNoProfile,
        level: MessageLevel.warning,
      );
      return false;
    }
    dialogs.showNotifier(
      cleared
          ? appLocalizations.outboundOverrideCleared(profile.realLabel)
          : appLocalizations.outboundOverrideSaved(
              profile.realLabel,
              result.modified,
              result.matched,
            ),
    );
    return true;
  } catch (error) {
    dialogs.showNotifier(
      userFacingErrorMessage(error, appLocalizations),
      level: MessageLevel.error,
    );
    return false;
  }
}

class OutboundUdpOverrideItem extends StatelessWidget {
  const OutboundUdpOverrideItem({super.key});

  @override
  Widget build(BuildContext context) {
    return _OutboundBoolOverrideItem(
      title: (l) => l.outboundUdpSupport,
      select: (state) => state.udp,
      update: (state, value) => state.copyWith(udp: value),
    );
  }
}

class OutboundUdpOverTcpOverrideItem extends StatelessWidget {
  const OutboundUdpOverTcpOverrideItem({super.key});

  @override
  Widget build(BuildContext context) {
    return _OutboundBoolOverrideItem(
      title: (l) => l.outboundUdpOverTcp,
      select: (state) => state.udpOverTcp,
      update: (state, value) => state.copyWith(udpOverTcp: value),
    );
  }
}

class _OutboundBoolOverrideItem extends ConsumerStatefulWidget {
  final ConfigLabel title;
  final bool? Function(OutboundOverride state) select;
  final OutboundOverride Function(OutboundOverride state, bool? value) update;

  const _OutboundBoolOverrideItem({
    required this.title,
    required this.select,
    required this.update,
  });

  @override
  ConsumerState<_OutboundBoolOverrideItem> createState() =>
      _OutboundBoolOverrideItemState();
}

class _OutboundBoolOverrideItemState
    extends ConsumerState<_OutboundBoolOverrideItem> {
  bool _saving = false;

  Future<void> _onSelected(Profile profile, bool? value) async {
    final current = profile.overrides.outbound;
    if (_saving || widget.select(current) == value) {
      return;
    }
    setState(() => _saving = true);
    try {
      await _commitOutboundOverride(
        ref: ref,
        profile: profile,
        next: widget.update(current, value),
        appLocalizations: context.appLocalizations,
        cleared: value == null,
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final selected = widget.select(
      profile?.overrides.outbound ?? const OutboundOverride(),
    );
    final borderRadius = _groupedBorderRadius(context);
    final isEnd = _isGroupedEnd(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CommonCard(
          shape: AppShape.of(borderRadius),
          padding: EdgeInsets.zero,
          type: CommonCardType.filled,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: listRowVerticalPadding,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(
                      widget.title(appLocalizations),
                      style: context.listTitleStyle,
                    ),
                    PillChoiceGroup<bool?>(
                      selected: selected,
                      onSelected: profile == null || _saving
                          ? null
                          : (value) => _onSelected(profile, value),
                      options: [
                        PillChoiceOption(
                          value: null,
                          label: appLocalizations.outboundUnset,
                        ),
                        const PillChoiceOption(value: true, label: 'true'),
                        const PillChoiceOption(value: false, label: 'false'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!isEnd)
          Divider(
            height: 1,
            thickness: 0.5,
            indent: 16,
            endIndent: 14,
            color: context.colorScheme.outlineVariant.opacity50,
          ),
      ],
    );
  }
}

class OutboundSmuxOverrideItem extends ConsumerStatefulWidget {
  const OutboundSmuxOverrideItem({super.key});

  @override
  ConsumerState<OutboundSmuxOverrideItem> createState() =>
      _OutboundSmuxOverrideItemState();
}

class _OutboundSmuxOverrideItemState
    extends ConsumerState<OutboundSmuxOverrideItem> {
  final _maxConnectionsController = TextEditingController();
  final _minStreamsController = TextEditingController();
  final _maxStreamsController = TextEditingController();

  int? _syncedProfileId;
  SmuxOverride? _syncedSmux;
  String? _protocol;
  bool _statistic = false;
  bool _onlyTcp = false;
  bool _dirty = false;
  bool _saving = false;
  String? _errorText;

  @override
  void dispose() {
    _maxConnectionsController.dispose();
    _minStreamsController.dispose();
    _maxStreamsController.dispose();
    super.dispose();
  }

  void _syncDraft(int? profileId, SmuxOverride smux) {
    final profileChanged = _syncedProfileId != profileId;
    final smuxChanged = _syncedSmux != smux;
    if (!profileChanged && (!smuxChanged || _dirty || _saving)) {
      return;
    }
    _syncedProfileId = profileId;
    _syncedSmux = smux;
    _protocol = smuxProtocolOptions.contains(smux.protocol)
        ? smux.protocol
        : null;
    _maxConnectionsController.text = smux.maxConnections == null
        ? ''
        : '${smux.maxConnections}';
    _minStreamsController.text = smux.minStreams == null
        ? ''
        : '${smux.minStreams}';
    _maxStreamsController.text = smux.maxStreams == null
        ? ''
        : '${smux.maxStreams}';
    _statistic = smux.statistic;
    _onlyTcp = smux.onlyTcp;
    _dirty = false;
    _errorText = null;
  }

  int? _parseLimit(String raw, AppLocalizations appLocalizations) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < 0 || parsed > _maxSmuxLimit) {
      throw MessageException(
        appLocalizations.outboundOverrideInvalidInt(_maxSmuxLimit),
      );
    }
    return parsed == 0 ? null : parsed;
  }

  SmuxOverride _buildDraft(bool enabled, AppLocalizations appLocalizations) {
    final rawProto = _protocol?.trim().toLowerCase();
    return SmuxOverride(
      enabled: enabled,
      protocol: rawProto == null || rawProto.isEmpty ? null : rawProto,
      maxConnections: _parseLimit(
        _maxConnectionsController.text,
        appLocalizations,
      ),
      minStreams: _parseLimit(_minStreamsController.text, appLocalizations),
      maxStreams: _parseLimit(_maxStreamsController.text, appLocalizations),
      statistic: _statistic,
      onlyTcp: _onlyTcp,
    );
  }

  Future<void> _handleToggle(Profile profile, bool enabled) async {
    if (_saving) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final current = profile.overrides.outbound;
    SmuxOverride? draft;
    if (enabled) {
      try {
        draft = _buildDraft(true, appLocalizations);
      } on MessageException {
        draft = null;
      }
    }
    final nextSmux = draft ?? current.smux.copyWith(enabled: enabled);
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final ok = await _commitOutboundOverride(
        ref: ref,
        profile: profile,
        next: current.copyWith(smux: nextSmux),
        appLocalizations: appLocalizations,
        cleared: !enabled,
      );
      if (mounted && ok) {
        setState(() {
          _dirty = false;
          _syncedSmux = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _handleSave(Profile profile) async {
    if (_saving) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final SmuxOverride nextSmux;
    try {
      nextSmux = _buildDraft(true, appLocalizations);
    } on MessageException catch (e) {
      setState(() => _errorText = e.message);
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final ok = await _commitOutboundOverride(
        ref: ref,
        profile: profile,
        next: profile.overrides.outbound.copyWith(smux: nextSmux),
        appLocalizations: appLocalizations,
        cleared: false,
      );
      if (mounted && ok) {
        setState(() {
          _dirty = false;
          _syncedSmux = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _handleReset(Profile profile) {
    setState(() {
      _syncedSmux = null;
      _dirty = false;
      _syncDraft(profile.id, profile.overrides.outbound.smux);
    });
  }

  Widget _buildIntField({
    required String label,
    required TextEditingController controller,
  }) {
    return TextField(
      controller: controller,
      enabled: !_saving,
      keyboardType: TextInputType.number,
      maxLength: 7,
      inputFormatters: TextInputLimits.digitsOnly(7),
      decoration: InputDecoration(
        labelText: label,
        hintText: '0',
        counterText: '',
        isDense: true,
      ),
      onChanged: (_) => setState(() {
        _dirty = true;
        _errorText = null;
      }),
    );
  }

  Widget _buildBoolDropdown({
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return DropdownButtonFormField<bool>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: const [
        DropdownMenuItem(value: true, child: Text('true')),
        DropdownMenuItem(value: false, child: Text('false')),
      ],
      onChanged: _saving
          ? null
          : (next) {
              if (next != null) {
                setState(() {
                  onChanged(next);
                  _dirty = true;
                  _errorText = null;
                });
              }
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final smux = profile?.overrides.outbound.smux ?? const SmuxOverride();
    _syncDraft(profile?.id, smux);
    final borderRadius = _groupedBorderRadius(context);
    final isEnd = _isGroupedEnd(context);
    final colorScheme = context.colorScheme;

    final fields = <Widget>[
      DropdownButtonFormField<String>(
        key: ValueKey('smux_protocol:${_protocol ?? ''}'),
        initialValue: _protocol ?? '',
        isExpanded: true,
        decoration: InputDecoration(
          labelText: appLocalizations.smuxProtocol,
          isDense: true,
        ),
        items: const [
          DropdownMenuItem(value: '', child: Text('')),
          DropdownMenuItem(value: 'smux', child: Text('smux')),
          DropdownMenuItem(value: 'yamux', child: Text('yamux')),
          DropdownMenuItem(value: 'h2mux', child: Text('h2mux')),
        ],
        onChanged: _saving
            ? null
            : (next) {
                setState(() {
                  _protocol = next == null || next.isEmpty ? null : next;
                  _dirty = true;
                  _errorText = null;
                });
              },
      ),
      _buildIntField(
        label: appLocalizations.smuxMaxConnections,
        controller: _maxConnectionsController,
      ),
      _buildIntField(
        label: appLocalizations.smuxMinStreams,
        controller: _minStreamsController,
      ),
      _buildIntField(
        label: appLocalizations.smuxMaxStreams,
        controller: _maxStreamsController,
      ),
      _buildBoolDropdown(
        label: appLocalizations.smuxStatistic,
        value: _statistic,
        onChanged: (value) => _statistic = value,
      ),
      _buildBoolDropdown(
        label: appLocalizations.smuxOnlyTcp,
        value: _onlyTcp,
        onChanged: (value) => _onlyTcp = value,
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CommonCard(
          shape: AppShape.of(borderRadius),
          padding: EdgeInsets.zero,
          type: CommonCardType.filled,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                title: Text(appLocalizations.outboundMultiplex),
                titleTextStyle: context.listTitleStyle,
                minVerticalPadding: listRowVerticalPadding,
                minTileHeight: listRowMinHeight,
                trailing: Switch(
                  value: smux.enabled,
                  onChanged: profile == null || _saving
                      ? null
                      : (value) => _handleToggle(profile, value),
                ),
                onTap: profile == null || _saving
                    ? null
                    : () => _handleToggle(profile, !smux.enabled),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: smux.enabled && profile != null
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                const spacing = 12.0;
                                final columns = constraints.maxWidth >= 420
                                    ? 3
                                    : (constraints.maxWidth >= 260 ? 2 : 1);
                                final itemWidth =
                                    (constraints.maxWidth -
                                        spacing * (columns - 1)) /
                                    columns;
                                return Wrap(
                                  spacing: spacing,
                                  runSpacing: spacing,
                                  children: [
                                    for (final field in fields)
                                      SizedBox(width: itemWidth, child: field),
                                  ],
                                );
                              },
                            ),
                            if (_errorText != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _errorText!,
                                style: context.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton(
                                  onPressed: _saving || !_dirty
                                      ? null
                                      : () => _handleReset(profile),
                                  child: Text(appLocalizations.cancel),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  onPressed: _saving
                                      ? null
                                      : () => _handleSave(profile),
                                  child: _saving
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(appLocalizations.save),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        if (!isEnd)
          Divider(
            height: 1,
            thickness: 0.5,
            indent: 16,
            endIndent: 14,
            color: colorScheme.outlineVariant.opacity50,
          ),
      ],
    );
  }
}

List<Widget> networkOptionsItems({
  required bool isDesktop,
  required bool isMacOS,
  bool supportsTunStack = true,
}) {
  return [
    if (isDesktop) const TUNItem(),
    if (isMacOS) const AutoSetSystemDnsItem(),
    if (supportsTunStack) const TunStackItem(),
    if (isDesktop) const NetworkInterfaceItem(),
  ];
}

class VpnSections extends ConsumerWidget {
  const VpnSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final authenticationEnable = ref.watch(
      networkSettingProvider.select((state) => state.authentication.enable),
    );
    return Column(
      children: [
        generateSectionV3(
          items: const [VPNItem()],
          footer: appLocalizations.vpnEnableDesc,
        ),
        generateSectionV3(
          title: 'VPN',
          items: const [
            VpnSystemProxyItem(),
            BypassDomainItem(),
            AllowBypassItem(),
            Ipv6Item(),
          ],
          footer: [
            if (authenticationEnable)
              appLocalizations.authenticationSystemProxyDesc,
            appLocalizations.bypassDomainDesc,
            appLocalizations.ipv6InboundDesc,
          ].join('\n'),
        ),
      ],
    );
  }
}

class SystemProxySection extends StatelessWidget {
  const SystemProxySection({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return generateSectionV3(
      title: appLocalizations.system,
      items: [
        const SystemProxyItem(),
        const BypassDomainItem(),
        if (system.isWindows) const LoopbackItem(),
      ],
      footer: appLocalizations.bypassDomainDesc,
    );
  }
}

class NetworkOptionsSection extends ConsumerWidget {
  const NetworkOptionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capabilities = ref.watch(kernelCapabilitiesProvider);
    final isCustomInterfaceName = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.interfaceNameMode == InterfaceNameMode.custom,
      ),
    );
    final appLocalizations = context.appLocalizations;
    final footer = [
      if (system.isDesktop) appLocalizations.tunDesc,
      if (!capabilities.supportsTunStackSelection)
        appLocalizations.concordTunNotice,
      if (system.isDesktop && isCustomInterfaceName)
        appLocalizations.interfaceNameDesc,
    ];
    return generateSectionV3(
      title: appLocalizations.options,
      items: networkOptionsItems(
        isDesktop: system.isDesktop,
        isMacOS: system.isMacOS,
        supportsTunStack: capabilities.supportsTunStackSelection,
      ),
      footer: footer.isEmpty ? null : footer.join('\n'),
    );
  }
}

class NetworkListView extends StatelessWidget {
  const NetworkListView({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ).copyWith(top: context.contentTopPadding, bottom: 16),
      children: [
        if (system.isAndroid) const VpnSections(),
        if (system.isDesktop) const SystemProxySection(),
        const NetworkOptionsSection(),
        const TunSection(),
        generateSectionV3(
          title: context.appLocalizations.outbound,
          items: outboundItems(
            isDesktop: system.isDesktop,
            isLinux: system.isLinux,
          ),
        ),
      ],
    );
  }
}
