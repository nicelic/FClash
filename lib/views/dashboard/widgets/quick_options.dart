import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _QuickSwitchCard extends StatelessWidget {
  const _QuickSwitchCard({
    required this.label,
    required this.glyph,
    required this.watchValue,
    required this.onChanged,
    required this.sheetBuilder,
  });

  final String label;
  final Glyph glyph;
  final bool Function(WidgetRef ref) watchValue;
  final void Function(WidgetRef ref, bool value) onChanged;
  final WidgetBuilder sheetBuilder;

  /// A shrink-wrapped Switch still lays out 4 above and below its track, so
  /// the row may poke into the header's box while the track stays under it.
  static const _switchHeight = kMinInteractiveDimension - 8;

  @override
  Widget build(BuildContext context) {
    final inset = DashboardWidgetMetrics.insetOf(context);
    final lineHeight =
        globalState.measure.bodyMediumHeight *
            DashboardWidgetMetrics.textScaleOf(context) +
        2;
    final overhang = max(0.0, (_switchHeight - lineHeight) / 2);
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        infoPadding: DashboardWidgetMetrics.paddingOf(
          context,
        ).copyWith(bottom: 0),
        onPressed: () => showSheet(context: context, builder: sheetBuilder),
        info: Info(label: label, glyph: glyph),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            DashboardWidgetMetrics.verticalInsetOf(context) - overhang,
          ),
          child: OverflowBox(
            alignment: Alignment.bottomCenter,
            maxHeight: double.infinity,
            child: Consumer(
              builder: (_, ref, _) {
                final value = watchValue(ref);
                return Row(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      flex: 1,
                      child: TooltipText(
                        text: Text(
                          value
                              ? context.appLocalizations.enabled
                              : context.appLocalizations.disabled,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.titleSmall
                              ?.adjustSize(-2)
                              .toLight,
                        ),
                      ),
                    ),
                    Switch(
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      value: value,
                      onChanged: (value) => onChanged(ref, value),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NetworkSheet extends StatelessWidget {
  const _NetworkSheet({required this.title, required this.sections});

  final String title;
  final List<Widget> sections;

  @override
  Widget build(BuildContext context) {
    final isSideSheet = SheetProvider.of(context)?.type == SheetType.sideSheet;
    return CommonScaffold(
      title: title,
      body: Builder(
        builder: (context) {
          final list = ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
              top: isSideSheet ? 12 : context.contentTopPadding,
              bottom: 16,
            ),
            children: sections,
          );
          if (!isSideSheet) {
            return list;
          }
          return AppBarClearance(child: ClipRect(child: list));
        },
      ),
    );
  }
}

class TUNButton extends StatelessWidget {
  const TUNButton({super.key});

  @override
  Widget build(BuildContext context) {
    final label = context.appLocalizations.tun;
    return _QuickSwitchCard(
      label: label,
      glyph: AppGlyphs.vpn,
      sheetBuilder: (_) => _NetworkSheet(
        title: label,
        sections: const [NetworkOptionsSection(), TunSection()],
      ),
      watchValue: (ref) => ref.watch(
        patchClashConfigProvider.select((state) => state.tun.enable),
      ),
      onChanged: (ref, value) {
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: value));
      },
    );
  }
}

class SystemProxyButton extends StatelessWidget {
  const SystemProxyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final label = context.appLocalizations.systemProxy;
    return _QuickSwitchCard(
      label: label,
      glyph: AppGlyphs.shuffle,
      sheetBuilder: (_) =>
          _NetworkSheet(title: label, sections: const [SystemProxySection()]),
      watchValue: (ref) => ref.watch(
        networkSettingProvider.select((state) => state.systemProxy),
      ),
      onChanged: (ref, value) {
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: value));
      },
    );
  }
}

class VpnButton extends StatelessWidget {
  const VpnButton({super.key});

  @override
  Widget build(BuildContext context) {
    return _QuickSwitchCard(
      label: 'VPN',
      glyph: AppGlyphs.vpn,
      sheetBuilder: (_) => const _NetworkSheet(
        title: 'VPN',
        sections: [VpnSections(), NetworkOptionsSection(), TunSection()],
      ),
      watchValue: (ref) =>
          ref.watch(vpnSettingProvider.select((state) => state.enable)),
      onChanged: (ref, value) {
        ref
            .read(vpnSettingProvider.notifier)
            .update((state) => state.copyWith(enable: value));
      },
    );
  }
}

class _Ipv6OptionsSection extends StatelessWidget {
  const _Ipv6OptionsSection({required this.includeVpn});

  final bool includeVpn;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      children: [
        generateSectionV3(
          title: appLocalizations.core,
          items: const [CoreIpv6Item(), DnsIpv6Item(), DirectIpVersionItem()],
        ),
        if (includeVpn)
          generateSectionV3(
            title: 'VPN',
            items: const [Ipv6Item()],
            footer: appLocalizations.ipv6InboundDesc,
          ),
      ],
    );
  }
}

class Ipv6Button extends StatelessWidget {
  const Ipv6Button({super.key, this.includeVpn});

  final bool? includeVpn;

  @override
  Widget build(BuildContext context) {
    final controlsVpn = includeVpn ?? system.isAndroid;
    final inset = DashboardWidgetMetrics.insetOf(context);
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        infoPadding: DashboardWidgetMetrics.paddingOf(
          context,
        ).copyWith(bottom: 0),
        onPressed: () => showSheet(
          context: context,
          builder: (_) => _NetworkSheet(
            title: 'IPv6',
            sections: [_Ipv6OptionsSection(includeVpn: controlsVpn)],
          ),
        ),
        info: const Info(label: 'IPv6', glyph: AppGlyphs.ipv6),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            DashboardWidgetMetrics.verticalInsetOf(context),
          ),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Consumer(
              builder: (context, ref, _) {
                final appLocalizations = context.appLocalizations;
                final coreIpv6 = ref.watch(
                  patchClashConfigProvider.select((state) => state.ipv6),
                );
                final isOverridden = watchDnsIpv6Overridden(ref);
                final dnsIpv6 = isOverridden
                    ? null
                    : ref.watch(
                        patchClashConfigProvider.select(
                          (state) => state.dnsIpv6,
                        ),
                      );
                final directIpVersion = ref.watch(
                  patchClashConfigProvider.select(
                    (state) => state.directIpVersion,
                  ),
                );
                final hasDirectPolicy =
                    directIpVersion != null &&
                    directIpVersion != IpVersion.dual;
                final label =
                    'V6 ${ipv6OptionLabel(appLocalizations, value: coreIpv6)}'
                    ' · DNS ${ipv6OptionLabel(appLocalizations, value: dnsIpv6)}'
                    '${hasDirectPolicy ? ' · ${appLocalizations.directIpVersionShort} ${directIpVersionOptionLabel(appLocalizations, value: directIpVersion)}' : ''}';
                return TooltipText(
                  text: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.titleSmall?.adjustSize(-2).toLight,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
