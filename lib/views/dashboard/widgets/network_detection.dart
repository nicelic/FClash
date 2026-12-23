import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/probe_start_hold.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class NetworkDetection extends ConsumerStatefulWidget {
  const NetworkDetection({super.key});

  @override
  ConsumerState<NetworkDetection> createState() => _NetworkDetectionState();
}

class _NetworkDetectionState extends ConsumerState<NetworkDetection>
    with ProbeStartHold<NetworkDetection> {
  late final OutboundIpProbe _probe;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier)..watch(routedOutbound);
  }

  @override
  void dispose() {
    _probe.unwatch(routedOutbound);
    super.dispose();
  }

  void _refresh() {
    final ip = ref.read(outboundIpProbeProvider).valueOf(routedOutbound)?.ip;
    if (ip != null) {
      ref.invalidate(ipQualityProvider(ip));
      ref.invalidate(ipRiskProvider(ip));
    }
    _probe.refresh([routedOutbound]);
  }

  Widget _settingsButton(BuildContext context) {
    final localizations = context.appLocalizations;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final riskAlert = ref.watch(
      appSettingProvider.select((state) => state.ipRiskAlert),
    );
    return CommonPopupBox(
      targetBuilder: (open) => IconButton(
        tooltip: localizations.settings,
        padding: EdgeInsets.zero,
        onPressed: () => open(offset: const Offset(0, 20)),
        icon: GlyphIcon(
          AppGlyphs.settings,
          size: 16.ap,
          color: context.colorScheme.onSurfaceVariant,
        ),
      ),
      popupBuilder: (_) => CommonPopupMenu(
        items: [
          CommonPopupMenuItem(
            glyph: AppGlyphs.refresh,
            label: localizations.manualRefreshIp,
            onPressed: _refresh,
          ),
          CommonPopupMenuItem(
            glyph: hideIp ? AppGlyphs.eyeOff : AppGlyphs.eye,
            checked: hideIp,
            label: localizations.ipPrivacyProtection,
            onPressed: () {
              ref
                  .read(appSettingProvider.notifier)
                  .update((state) => state.copyWith(hideIp: !hideIp));
            },
          ),
          CommonPopupMenuItem(
            glyph: AppGlyphs.warning,
            checked: riskAlert,
            label: localizations.ipRiskAlert,
            onPressed: () {
              ref
                  .read(appSettingProvider.notifier)
                  .update((state) => state.copyWith(ipRiskAlert: !riskAlert));
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final entry = ref.watch(
      outboundIpProbeProvider.select((state) => state.entryOf(routedOutbound)),
    );
    final ipInfo = entry.value;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final riskAlert = ref.watch(
      appSettingProvider.select((state) => state.ipRiskAlert),
    );
    final risk = ipInfo != null && riskAlert && !hideIp
        ? ref.watch(ipRiskProvider(ipInfo.ip)).value
        : null;
    final failed = shownPhase(entry) == ProbePhase.failed;
    final emojiTextStyle = context.textTheme.titleMedium?.toLight.copyWith(
      fontFamily: FontFamily.twEmoji.value,
    );
    final titleTextStyle = context.colorScheme.onSurfaceVariant;
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        onPressed: switch ((ipInfo, failed)) {
          (final info?, _) => () => showOutboundIpDetailSheet(
            context,
            info: info,
          ),
          (_, true) => () => _probe.retry(routedOutbound),
          _ => null,
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              height: globalState.measure.titleMediumHeight * textScale + 16,
              padding: DashboardWidgetMetrics.paddingOf(
                context,
              ).copyWith(bottom: 0),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  ipInfo != null && !hideIp
                      ? Text(
                          ipInfo.countryCode.countryFlagEmoji,
                          style: emojiTextStyle,
                        )
                      : GlyphIcon(
                          AppGlyphs.networkCheck,
                          color: titleTextStyle,
                        ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: TooltipText(
                      text: Text(
                        appLocalizations.networkDetection,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.sectionHeaderStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  AspectRatio(aspectRatio: 1, child: _settingsButton(context)),
                  AspectRatio(
                    aspectRatio: 1,
                    child: IconButton(
                      tooltip: appLocalizations.tip,
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        dialogs.showMessage(
                          title: appLocalizations.tip,
                          message: TextSpan(
                            text: appLocalizations.detectionTip,
                          ),
                          cancelable: false,
                        );
                      },
                      icon: GlyphIcon(
                        size: 16.ap,
                        AppGlyphs.info,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: DashboardWidgetMetrics.paddingOf(
                context,
              ).copyWith(top: 0),
              child: SizedBox(
                height: globalState.measure.bodyMediumHeight * textScale + 2,
                child: FadeThroughBox(
                  child: ipInfo != null
                      ? Row(
                          children: [
                            if (risk?.isRisky ?? false) ...[
                              GlyphIcon(
                                AppGlyphs.warning,
                                size: 14.ap,
                                color: context.colorScheme.error,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: IpQualityText(
                                ip: ipInfo.ip,
                                style: context.textTheme.bodyMedium?.adjustSize(
                                  1,
                                ),
                              ),
                            ),
                          ],
                        )
                      : failed
                      ? Text(
                          'Timeout',
                          style: context.textTheme.bodyMedium
                              ?.copyWith(color: context.colorScheme.error)
                              .adjustSize(1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Container(
                          padding: const EdgeInsets.all(2),
                          child: const AspectRatio(
                            aspectRatio: 1,
                            child: CommonCircleLoading(),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
