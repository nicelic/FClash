import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_detail_dialog.dart';
import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_detail.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/probe_start_hold.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class NetworkDetection extends ConsumerStatefulWidget {
  const NetworkDetection({super.key, this.size = DashboardTileSize.small});

  final DashboardTileSize size;

  @override
  ConsumerState<NetworkDetection> createState() => _NetworkDetectionState();
}

class _NetworkDetectionState extends ConsumerState<NetworkDetection>
    with ProbeStartHold<NetworkDetection> {
  late final OutboundIpProbe _probe;
  var _watching = false;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isVisible = PageActivityScope.isRouteVisibleOf(context);
    if (_watching == isVisible) {
      return;
    }
    _watching = isVisible;
    if (isVisible) {
      _probe.watch(routedOutbound);
    } else {
      _probe.unwatch(routedOutbound);
    }
  }

  @override
  void dispose() {
    if (_watching) {
      _watching = false;
      _probe.unwatch(routedOutbound);
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    final ip = ref.read(outboundIpProbeProvider).valueOf(routedOutbound)?.ip;
    final isZh = isZhLocale(Localizations.maybeLocaleOf(context));
    if (ip != null) {
      await Future.wait([
        ipCacheStore.deleteDetail(ip),
        ipCacheStore.deleteRisk(ip),
      ]);
      if (!mounted) {
        return;
      }
      ref.invalidate(ipDetailProvider((ip: ip, isZh: isZh)));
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
            onPressed: () => unawaited(_refresh()),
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

  Widget _header(BuildContext context, String countryCode) {
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final emojiTextStyle = context.textTheme.titleMedium?.toLight.copyWith(
      fontFamily: FontFamily.twEmoji.value,
    );
    return Container(
      height: globalState.measure.titleMediumHeight * textScale + 16,
      padding: DashboardWidgetMetrics.paddingOf(context).copyWith(bottom: 0),
      child: Row(
        children: [
          countryCode.length == 2
              ? Text(countryCode.countryFlagEmoji, style: emojiTextStyle)
              : GlyphIcon(
                  AppGlyphs.networkCheck,
                  color: context.colorScheme.onSurfaceVariant,
                ),
          const SizedBox(width: 8),
          Flexible(
            child: TooltipText(
              text: Text(
                context.appLocalizations.networkDetection,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.sectionHeaderStyle,
              ),
            ),
          ),
          const SizedBox(width: 2),
          AspectRatio(aspectRatio: 1, child: _settingsButton(context)),
        ],
      ),
    );
  }

  Widget _watermark(BuildContext context, String countryCode, bool isTall) {
    const size = 80.0;
    const offset = -size * 0.17;
    final mark = countryCode.length == 2
        ? Opacity(
            opacity: 0.14,
            child: ColorFiltered(
              colorFilter: const ColorFilter.matrix([
                0.33,
                0.33,
                0.33,
                0,
                0,
                0.33,
                0.33,
                0.33,
                0,
                0,
                0.33,
                0.33,
                0.33,
                0,
                0,
                0,
                0,
                0,
                1,
                0,
              ]),
              child: Text(
                countryCode.countryFlagEmoji,
                style: TextStyle(
                  fontFamily: FontFamily.twEmoji.value,
                  fontSize: size * 0.86,
                  height: 1,
                ),
              ),
            ),
          )
        : GlyphIcon(
            AppGlyphs.proxies,
            size: size,
            color: context.colorScheme.onSurface.withValues(alpha: 0.06),
          );
    return PositionedDirectional(
      end: offset,
      top: offset,
      child: IgnorePointer(
        child: Transform.rotate(angle: isTall ? 0.18 : -0.18, child: mark),
      ),
    );
  }

  Widget _ipLabel(
    BuildContext context,
    String ip, {
    required bool isRisky,
    required TextStyle? style,
    bool tooltip = false,
  }) {
    final text = Text(
      ip,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final label = tooltip ? TooltipText(text: text) : text;
    if (!isRisky) {
      return label;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlyphIcon(
          AppGlyphs.warning,
          size: 14.ap,
          color: context.colorScheme.error,
        ),
        const SizedBox(width: 4),
        Flexible(child: label),
      ],
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: context.textTheme.labelSmall?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
              height: 1.15,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.bodyMedium?.toLight.copyWith(height: 1.2),
          ),
        ],
      ),
    );
  }

  Widget _loadingOrTimeout(BuildContext context, bool failed) {
    if (failed) {
      return Text(
        'Timeout',
        style: context.textTheme.bodyMedium
            ?.copyWith(color: context.colorScheme.error)
            .adjustSize(1),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Container(
      padding: const EdgeInsets.all(2),
      child: const AspectRatio(aspectRatio: 1, child: CommonCircleLoading()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localizations = context.appLocalizations;
    final locale = Localizations.maybeLocaleOf(context);
    final isZh = isZhLocale(locale);
    final entry = ref.watch(
      outboundIpProbeProvider.select((state) => state.entryOf(routedOutbound)),
    );
    final rawIpInfo = entry.value;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final riskAlert = ref.watch(
      appSettingProvider.select((state) => state.ipRiskAlert),
    );
    final isPublic =
        rawIpInfo != null &&
        !hideIp &&
        classifyIp(rawIpInfo.ip) == IpCategory.public;
    final detail = hideIp && rawIpInfo != null
        ? protectedIpDetail(locale)
        : isPublic
        ? ref.watch(ipDetailProvider((ip: rawIpInfo.ip, isZh: isZh))).value
        : null;
    final risk = isPublic && riskAlert
        ? ref.watch(ipRiskProvider(rawIpInfo.ip)).value
        : null;
    final failed = shownPhase(entry) == ProbePhase.failed;
    final displayIp = hideIp && rawIpInfo != null
        ? detail!.ip
        : rawIpInfo?.ip ?? '';
    final countryCode = hideIp && rawIpInfo != null
        ? detail!.countryCode
        : (detail?.countryCode.isNotEmpty == true
              ? detail!.countryCode
              : (risk?.countryCode.isNotEmpty == true
                    ? risk!.countryCode
                    : rawIpInfo?.countryCode ?? ''));
    final isRisky = !hideIp && (risk?.isRisky ?? false);
    final location = detail != null
        ? detail.locationLabel
        : risk != null
        ? [
            risk.country,
            if (risk.city != risk.country) risk.city,
          ].where((item) => item.isNotEmpty).join(' · ')
        : '';
    final operator = detail != null
        ? detail.operatorLabel
        : risk != null
        ? [
            risk.asn,
            risk.organization.isNotEmpty ? risk.organization : risk.isp,
          ].where((item) => item.isNotEmpty).join(' ')
        : '';
    final radius = DashboardWidgetMetrics.radiusOf(context);
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final padding = DashboardWidgetMetrics.paddingOf(context);
    final onPressed = switch ((rawIpInfo, failed)) {
      (final info?, _) => () => showIpDetailDialog(
        context,
        hideIp ? detail!.ip : info.ip,
        preloaded: detail,
        showRisk: isRisky,
        isProtected: hideIp,
      ),
      (_, true) => () => _probe.retry(routedOutbound),
      _ => null,
    };

    if (widget.size == DashboardTileSize.small) {
      return SizedBox(
        height: DashboardWidgetMetrics.heightOf(context, 1),
        child: CommonCard(
          radius: radius,
          onPressed: onPressed,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _header(context, countryCode),
              Container(
                padding: padding.copyWith(top: 0),
                child: SizedBox(
                  height: globalState.measure.bodyMediumHeight * textScale + 2,
                  child: FadeThroughBox(
                    child: rawIpInfo != null
                        ? _ipLabel(
                            context,
                            displayIp,
                            isRisky: isRisky,
                            tooltip: true,
                            style: context.textTheme.bodyMedium?.adjustSize(1),
                          )
                        : _loadingOrTimeout(context, failed),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isTall = widget.size == DashboardTileSize.tall;
    final ipStyle = context.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final summary = [
      location,
      operator,
    ].where((item) => item.isNotEmpty).join(' · ');

    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, widget.size.rows),
      child: CommonCard(
        radius: radius,
        onPressed: onPressed,
        child: ClipRSuperellipse(
          borderRadius: AppRadius.all(radius),
          child: Stack(
            children: [
              _watermark(context, countryCode, isTall),
              Positioned.fill(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: isTall
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.spaceBetween,
                  children: [
                    _header(context, countryCode),
                    if (isTall)
                      Expanded(
                        child: Padding(
                          padding: padding.copyWith(top: 4, bottom: 10),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                height:
                                    globalState.measure.titleMediumHeight *
                                        textScale +
                                    2,
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: rawIpInfo != null
                                      ? _ipLabel(
                                          context,
                                          displayIp,
                                          isRisky: isRisky,
                                          style: ipStyle,
                                        )
                                      : _loadingOrTimeout(context, failed),
                                ),
                              ),
                              if (location.isNotEmpty)
                                _detailRow(
                                  context,
                                  localizations.countryOrRegion,
                                  location,
                                ),
                              if (operator.isNotEmpty)
                                _detailRow(
                                  context,
                                  localizations.operatorOrAsn,
                                  operator,
                                ),
                            ],
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: padding.copyWith(top: 0),
                        child: SizedBox(
                          height:
                              globalState.measure.titleMediumHeight *
                                  textScale +
                              2,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              if (rawIpInfo != null) ...[
                                Flexible(
                                  child: _ipLabel(
                                    context,
                                    displayIp,
                                    isRisky: isRisky,
                                    style: ipStyle,
                                  ),
                                ),
                                if (summary.isNotEmpty) ...[
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      summary,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textTheme.bodySmall
                                          ?.copyWith(
                                            color: context
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ],
                              ] else
                                Flexible(
                                  child: _loadingOrTimeout(context, failed),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
