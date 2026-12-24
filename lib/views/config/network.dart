import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show dirname, join;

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
        final number = RegExp(r'^\d+$').hasMatch(trimmed)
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

List<Widget> tunItems({required bool isAndroid, required bool isMipsStack}) {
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
    if (isMipsStack)
      ConfigOptionsItem<String>(
        title: (l) => l.congestionController,
        options: tunCongestionControllers,
        textBuilder: (value) => value,
        selector: patchClashConfigProvider.select(
          (state) => state.tun.congestionController,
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
    final isMipsStack = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.tun.stack == TunStack.mips,
      ),
    );
    final appLocalizations = context.appLocalizations;
    return generateSectionV3(
      title: appLocalizations.tun,
      items: tunItems(isAndroid: system.isAndroid, isMipsStack: isMipsStack),
      footer: [
        appLocalizations.dnsHijackingDesc,
        appLocalizations.congestionControllerDesc,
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
  ];
}

List<Widget> networkOptionsItems({
  required bool isDesktop,
  required bool isMacOS,
}) {
  return [
    if (isDesktop) const TUNItem(),
    if (isMacOS) const AutoSetSystemDnsItem(),
    const TunStackItem(),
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
    final isCustomInterfaceName = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.interfaceNameMode == InterfaceNameMode.custom,
      ),
    );
    final appLocalizations = context.appLocalizations;
    final footer = [
      if (system.isDesktop) ...[
        appLocalizations.tunDesc,
        if (isCustomInterfaceName) appLocalizations.interfaceNameDesc,
      ],
    ];
    return generateSectionV3(
      title: appLocalizations.options,
      items: networkOptionsItems(
        isDesktop: system.isDesktop,
        isMacOS: system.isMacOS,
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
