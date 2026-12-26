import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/live_polling.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_detail_dialog.dart';
import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_detail.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/probe_start_hold.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class NetworkDetection extends ConsumerStatefulWidget {
  const NetworkDetection({super.key, this.size = DashboardTileSize.small});

  final DashboardTileSize size;

  @override
  ConsumerState<NetworkDetection> createState() => _NetworkDetectionState();
}

class _NetworkDetectionState extends ConsumerState<NetworkDetection>
    with WidgetsBindingObserver, ProbeStartHold<NetworkDetection> {
  late final OutboundIpProbe _probe;
  Timer? _pollTimer;
  var _watching = false;
  var _isForeground = true;
  var _isRouteVisible = false;
  var _isAppVisible = true;
  var _pollInterval = const Duration(seconds: ipAutoPollDefaultIntervalSeconds);
  (int, int)? _pendingQualityDigest;

  bool get _canAutoPoll =>
      mounted && _isForeground && _isRouteVisible && _isAppVisible;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _probe = ref.read(outboundIpProbeProvider.notifier);
    _isForeground = allowsLivePolling(
      WidgetsBinding.instance.lifecycleState,
      isWindows: false,
    );
    _isAppVisible = ref.read(appVisibleProvider);
    _pollInterval = _clampPollInterval(
      ref.read(appSettingProvider).ipAutoPollIntervalSeconds,
    );
    ref.listenManual(appVisibleProvider, (_, next) {
      if (_isAppVisible == next) {
        return;
      }
      _isAppVisible = next;
      _syncAutoPoll();
    });
    ref.listenManual(
      appSettingProvider.select((state) => state.ipAutoPollIntervalSeconds),
      (_, next) {
        final duration = _clampPollInterval(next);
        if (_pollInterval == duration) {
          return;
        }
        _pollInterval = duration;
        _syncAutoPoll();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isVisible = PageActivityScope.isRouteVisibleOf(context);
    _isRouteVisible = isVisible;
    if (_watching != isVisible) {
      _watching = isVisible;
      if (isVisible) {
        _probe.watch(routedOutbound);
      } else {
        _probe.unwatch(routedOutbound);
      }
    }
    _syncAutoPoll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = allowsLivePolling(state, isWindows: false);
    if (_isForeground == isForeground) {
      return;
    }
    _isForeground = isForeground;
    _syncAutoPoll();
  }

  @override
  void dispose() {
    _cancelPollTimer();
    WidgetsBinding.instance.removeObserver(this);
    if (_watching) {
      _watching = false;
      _probe.unwatch(routedOutbound);
    }
    super.dispose();
  }

  Duration _clampPollInterval(int seconds) {
    final clamped = seconds.clamp(
      ipAutoPollMinIntervalSeconds,
      ipAutoPollMaxIntervalSeconds,
    );
    return Duration(seconds: clamped);
  }

  void _cancelPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _syncAutoPoll() {
    _cancelPollTimer();
    if (!_canAutoPoll) {
      return;
    }
    final lastAttempt = _probe.lastAttemptOf(routedOutbound);
    if (lastAttempt == null) {
      _pollTimer = Timer(_pollInterval, _onPollTick);
      return;
    }
    final elapsed = DateTime.now().difference(lastAttempt);
    final remaining = _pollInterval - elapsed;
    if (remaining <= Duration.zero) {
      _probe.refresh([routedOutbound], keepValueOnFailure: true);
      _pollTimer = Timer(_pollInterval, _onPollTick);
      return;
    }
    _pollTimer = Timer(remaining, _onPollTick);
  }

  void _onPollTick() {
    _pollTimer = null;
    if (!_canAutoPoll) {
      return;
    }
    if (_probe.shouldPoll(routedOutbound, _pollInterval)) {
      _probe.refresh([routedOutbound], keepValueOnFailure: true);
    }
    _pollTimer = Timer(_pollInterval, _onPollTick);
  }

  void _refresh() {
    _probe.refresh([routedOutbound], keepValueOnFailure: true);
    _syncAutoPoll();
  }

  void _scheduleQualityCheck(SealedOutboundIp sealed, String ip) {
    final digest = sealed.ipDigest;
    if (_pendingQualityDigest == digest) {
      return;
    }
    _pendingQualityDigest = digest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pendingQualityDigest == digest) {
        _pendingQualityDigest = null;
      }
      if (!mounted) {
        return;
      }
      if (!_probe.markQualityTriggeredIfChanged(sealed)) {
        return;
      }
      unawaited(
        ref.read(ipQualityProvider(ip).future).then<void>(
          (_) {},
          onError: (Object _) {},
        ),
      );
    });
  }

  IpDetail? _mergeDetail(
    OutboundIpSnapshot snapshot,
    IpDetail? detail,
    bool detailMatchesCountry,
  ) {
    if (!detailMatchesCountry) {
      return snapshot.toIpDetail();
    }
    if (detail == null) {
      return snapshot.hasLocation || snapshot.hasOperator
          ? snapshot.toIpDetail()
          : null;
    }
    final sameAsn = snapshot.asn == null || snapshot.asn == detail.asn;
    return IpDetail(
      ip: snapshot.ip,
      countryCode: snapshot.countryCode.length == 2
          ? snapshot.countryCode
          : detail.countryCode,
      country: snapshot.country ?? detail.country,
      province: snapshot.province ?? detail.province,
      city: snapshot.city ?? detail.city,
      isp: snapshot.isp ?? (sameAsn ? detail.isp : null),
      asn: snapshot.asn ?? detail.asn,
      asName: snapshot.asName ?? (sameAsn ? detail.asName : null),
      asDomain: sameAsn ? detail.asDomain : null,
    );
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
        footer: const _AutoPollIntervalField(),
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
    final sealedIp = entry.value;
    final snapshot = sealedIp?.open();
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final riskAlert = ref.watch(
      appSettingProvider.select((state) => state.ipRiskAlert),
    );
    final publicIp =
        snapshot != null &&
            !hideIp &&
            classifyIp(snapshot.ip) == IpCategory.public
        ? snapshot.ip
        : null;
    if (publicIp != null && sealedIp != null) {
      _scheduleQualityCheck(sealedIp, publicIp);
    }
    final fetchedDetail = hideIp && snapshot != null
        ? protectedIpDetail(locale)
        : publicIp != null
        ? ref.watch(ipDetailProvider((ip: publicIp, isZh: isZh))).value
        : null;
    final risk = publicIp != null && riskAlert
        ? ref.watch(ipRiskProvider(publicIp)).value
        : null;
    final detailMatchesCountry =
        fetchedDetail != null &&
        (snapshot == null ||
            snapshot.countryCode.length != 2 ||
            fetchedDetail.countryCode.isEmpty ||
            fetchedDetail.countryCode == snapshot.countryCode);
    final matchedDetail = detailMatchesCountry ? fetchedDetail : null;
    final detail = hideIp && snapshot != null
        ? fetchedDetail
        : snapshot != null
        ? _mergeDetail(snapshot, fetchedDetail, detailMatchesCountry)
        : null;
    final failed = shownPhase(entry) == ProbePhase.failed;
    final displayIp = hideIp && snapshot != null
        ? detail!.ip
        : snapshot?.ip ?? '';
    final countryCode = hideIp && snapshot != null
        ? detail!.countryCode
        : (snapshot != null && snapshot.countryCode.length == 2
              ? snapshot.countryCode
              : (fetchedDetail?.countryCode.isNotEmpty == true
                    ? fetchedDetail!.countryCode
                    : (risk?.countryCode.isNotEmpty == true
                          ? risk!.countryCode
                          : '')));
    final isRisky = !hideIp && (risk?.isRisky ?? false);
    final matchedRisk =
        risk != null &&
            (countryCode.isEmpty ||
                risk.countryCode.isEmpty ||
                risk.countryCode == countryCode)
        ? risk
        : null;
    final location = hideIp && snapshot != null
        ? detail!.locationLabel
        : snapshot != null && snapshot.hasLocation
        ? snapshot.locationLabel
        : matchedDetail != null && matchedDetail.locationLabel.isNotEmpty
        ? matchedDetail.locationLabel
        : matchedRisk != null
        ? [
            matchedRisk.country,
            if (matchedRisk.city != matchedRisk.country) matchedRisk.city,
          ].where((item) => item.isNotEmpty).join(' · ')
        : '';
    final operator = hideIp && snapshot != null
        ? detail!.operatorLabel
        : snapshot != null && snapshot.hasOperator
        ? snapshot.operatorLabel
        : matchedDetail != null && matchedDetail.operatorLabel.isNotEmpty
        ? matchedDetail.operatorLabel
        : matchedRisk != null
        ? [
            matchedRisk.asn,
            matchedRisk.organization.isNotEmpty
                ? matchedRisk.organization
                : matchedRisk.isp,
          ].where((item) => item.isNotEmpty).join(' ')
        : '';
    final radius = DashboardWidgetMetrics.radiusOf(context);
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final padding = DashboardWidgetMetrics.paddingOf(context);
    final onPressed = switch ((snapshot, failed)) {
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
                    child: snapshot != null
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
                                  child: snapshot != null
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
                              if (snapshot != null) ...[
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

class _AutoPollIntervalField extends ConsumerStatefulWidget {
  const _AutoPollIntervalField();

  @override
  ConsumerState<_AutoPollIntervalField> createState() =>
      _AutoPollIntervalFieldState();
}

class _AutoPollIntervalFieldState
    extends ConsumerState<_AutoPollIntervalField> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final current = ref.read(appSettingProvider).ipAutoPollIntervalSeconds;
    _controller = TextEditingController(text: '$current');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    final value = int.tryParse(raw);
    if (raw.isEmpty ||
        value == null ||
        value < ipAutoPollMinIntervalSeconds ||
        value > ipAutoPollMaxIntervalSeconds) {
      setState(() {
        _errorText = context.appLocalizations.autoPollIntervalInvalid;
      });
      return;
    }
    if (_errorText != null) {
      setState(() {
        _errorText = null;
      });
    }
    final current = ref.read(appSettingProvider).ipAutoPollIntervalSeconds;
    if (current != value) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(ipAutoPollIntervalSeconds: value));
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 148,
                child: TextField(
                  controller: _controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: context.textTheme.bodyMedium,
                  onChanged: _onChanged,
                  decoration: InputDecoration(
                    hintText: localizations.autoPollInterval,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                's',
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (_errorText case final errorText?) ...[
            const SizedBox(height: 4),
            SizedBox(
              width: 164,
              child: Text(
                errorText,
                style: context.textTheme.labelSmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
