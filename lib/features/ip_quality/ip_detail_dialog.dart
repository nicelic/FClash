import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_detail.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _riskGradient = [Colors.green, Color(0xFFC57F0A), Colors.red];

Color _scoreColor(int score) {
  final t = (score / 100).clamp(0.0, 1.0);
  if (t < 0.5) {
    return Color.lerp(_riskGradient[0], _riskGradient[1], t * 2) ??
        _riskGradient[1];
  }
  return Color.lerp(_riskGradient[1], _riskGradient[2], (t - 0.5) * 2) ??
      _riskGradient[1];
}

Color _levelColor(IpRiskLevel level) => _scoreColor(switch (level) {
  IpRiskLevel.low => 0,
  IpRiskLevel.medium => 50,
  IpRiskLevel.high || IpRiskLevel.veryHigh => 100,
});

Color _tone(BuildContext context, Color color) {
  final hsl = HSLColor.fromColor(color);
  return Theme.of(context).brightness == Brightness.dark
      ? hsl.withLightness(hsl.lightness.clamp(0.66, 1.0)).toColor()
      : hsl.withLightness(hsl.lightness.clamp(0.0, 0.38)).toColor();
}

bool isZhLocale(Locale? locale) =>
    locale?.languageCode.toLowerCase().startsWith('zh') ?? false;

Future<void> showIpDetailDialog(
  BuildContext context,
  String rawIp, {
  IpDetail? preloaded,
  bool showRisk = false,
  bool followRiskSetting = true,
  bool isProtected = false,
}) async {
  final cleanIp = normalizeIpInput(rawIp);
  if (cleanIp.isEmpty) {
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final isPublic = !isProtected && classifyIp(cleanIp) == IpCategory.public;
  final riskView =
      (showRisk ||
          (followRiskSetting &&
              container.read(appSettingProvider).ipRiskDetail)) &&
      isPublic;
  await dialogs.showCommonDialog<void>(
    context: context,
    child: _IpDetailDialog(
      ip: cleanIp,
      preloaded: preloaded,
      riskView: riskView,
      persistRisk: followRiskSetting && !isProtected,
      isProtected: isProtected,
    ),
  );
}

class _IpDetailDialog extends ConsumerStatefulWidget {
  const _IpDetailDialog({
    required this.ip,
    this.preloaded,
    this.riskView = false,
    this.persistRisk = true,
    this.isProtected = false,
  });

  final String ip;
  final IpDetail? preloaded;
  final bool riskView;
  final bool persistRisk;
  final bool isProtected;

  @override
  ConsumerState<_IpDetailDialog> createState() => _IpDetailDialogState();
}

class _IpDetailDialogState extends ConsumerState<_IpDetailDialog> {
  final _ipController = TextEditingController();

  String? _riskIp;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    if (widget.riskView) {
      _riskIp = widget.ip;
    }
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _retryDetail(bool isZh) async {
    await ipCacheStore.deleteDetail(widget.ip);
    if (!mounted) {
      return;
    }
    ref.invalidate(ipDetailProvider((ip: widget.ip, isZh: isZh)));
  }

  Future<void> _retryRisk(String ip) async {
    await ipCacheStore.deleteRisk(ip);
    if (!mounted) {
      return;
    }
    ref.invalidate(ipRiskProvider(ip));
  }

  void _submitIp(String value) {
    final clean = normalizeIpInput(value);
    final address = InternetAddress.tryParse(clean);
    if (address == null || classifyIp(address.address) != IpCategory.public) {
      context.showNotifier(context.appLocalizations.ipRiskInvalid);
      return;
    }
    setState(() {
      _riskIp = address.address;
      _editing = false;
    });
  }

  void _toggleRisk() {
    final nextRisk = _riskIp == null;
    if (widget.persistRisk) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(ipRiskDetail: nextRisk));
    }
    setState(() {
      _riskIp = nextRisk ? widget.ip : null;
      _editing = false;
    });
  }

  Widget _tileSurface({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: ShapeDecoration(
        color: context.colorScheme.surfaceContainerHigh,
        shape: AppShape.md,
      ),
      child: child,
    );
  }

  Widget _statTile({
    required Glyph glyph,
    required Color iconColor,
    required String value,
    String label = '',
    Widget? action,
    Widget? customValue,
  }) {
    final valueStyle = context.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final body =
        customValue ?? SelectableText(value, style: valueStyle, maxLines: 1);
    return _tileSurface(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: GlyphIcon(glyph, size: 14, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: label.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: context.textTheme.labelSmall?.copyWith(
                          color: context.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 1),
                      body,
                    ],
                  )
                : body,
          ),
          if (action != null) ...[const SizedBox(width: 4), action],
        ],
      ),
    );
  }

  Widget _compactIconButton({
    required Glyph glyph,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      onPressed: onPressed,
      icon: GlyphIcon(
        glyph,
        size: 16,
        color: context.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _toggleButton() {
    return _compactIconButton(
      glyph: AppGlyphs.swapHorizontal,
      tooltip: context.appLocalizations.toggle,
      onPressed: _toggleRisk,
    );
  }

  Widget _spaced(List<Widget> items, {Key? key}) {
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          items[i],
          if (i < items.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _fadeSwitcher(Widget child) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0.35, 1.0, curve: Curves.easeOut),
        ),
        child: child,
      ),
      layoutBuilder: (current, previous) => Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topLeft,
        children: [
          for (final item in previous)
            Positioned(left: 0, top: 0, right: 0, child: item),
          ?current,
        ],
      ),
      child: child,
    );
  }

  Widget _buildBasicContent(bool isZh) {
    final localizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final category = widget.isProtected
        ? IpCategory.public
        : classifyIp(widget.ip);
    if (category == IpCategory.tun) {
      return _spaced(key: const ValueKey('basic-tun'), [
        _statTile(
          glyph: AppGlyphs.pin,
          iconColor: colorScheme.primary,
          label: localizations.ipAddress,
          value: widget.ip,
        ),
        _statTile(
          glyph: AppGlyphs.networkCheck,
          iconColor: colorScheme.tertiary,
          label: localizations.tunVirtualAddress,
          value: 'TUN Virtual Network Adapter',
        ),
      ]);
    }
    if (category == IpCategory.lan) {
      return _spaced(key: const ValueKey('basic-lan'), [
        _statTile(
          glyph: AppGlyphs.pin,
          iconColor: colorScheme.primary,
          label: localizations.ipAddress,
          value: widget.ip,
        ),
        _statTile(
          glyph: AppGlyphs.devices,
          iconColor: colorScheme.secondary,
          label: localizations.privateIp,
          value: 'LAN / Private Network',
        ),
      ]);
    }

    final detailAsync = widget.isProtected || widget.preloaded != null
        ? null
        : ref.watch(ipDetailProvider((ip: widget.ip, isZh: isZh)));
    final detail = widget.preloaded ?? detailAsync?.value;
    if (detail == null && (detailAsync?.isLoading ?? false)) {
      return const SizedBox(
        key: ValueKey('basic-loading'),
        height: 120,
        child: Center(
          child: SizedBox(width: 28, height: 28, child: CommonCircleLoading()),
        ),
      );
    }
    if (detail == null && (detailAsync?.hasError ?? false)) {
      return _spaced(key: const ValueKey('basic-error'), [
        _statTile(
          glyph: AppGlyphs.pin,
          iconColor: colorScheme.primary,
          label: localizations.ipAddress,
          value: widget.ip,
          action: widget.isProtected ? null : _toggleButton(),
        ),
        _statTile(
          glyph: AppGlyphs.error,
          iconColor: colorScheme.error,
          value: localizations.networkErrorRetryLater,
          customValue: Text(
            localizations.networkErrorRetryLater,
            style: context.textTheme.bodyMedium?.copyWith(
              color: colorScheme.error,
            ),
          ),
          action: _compactIconButton(
            glyph: AppGlyphs.refresh,
            tooltip: localizations.retry,
            onPressed: () => unawaited(_retryDetail(isZh)),
          ),
        ),
      ]);
    }

    final flagEmoji = (detail != null && detail.countryCode.isNotEmpty)
        ? detail.countryCode.countryFlagEmoji
        : '';
    final countryText = detail == null
        ? ''
        : [
            if (detail.country != null && detail.country!.isNotEmpty)
              detail.country!,
            if (detail.countryCode.isNotEmpty) detail.countryCode,
          ].join(' · ');
    final provinceCity = detail == null
        ? ''
        : [
            if (detail.province != null && detail.province!.isNotEmpty)
              detail.province!,
            if (detail.city != null &&
                detail.city!.isNotEmpty &&
                detail.city != detail.province)
              detail.city!,
          ].join(' · ');
    final operatorText = detail == null
        ? ''
        : [
            if (detail.asName != null &&
                detail.asName!.isNotEmpty &&
                detail.asName != detail.isp &&
                detail.asName != detail.asDomain)
              detail.asName!,
            if (detail.asn != null && detail.asn!.isNotEmpty) detail.asn!,
          ].join(' · ');
    final ispText = detail?.isp ?? '';
    final domainText = detail?.asDomain ?? '';

    return _spaced(key: const ValueKey('basic-data'), [
      _statTile(
        glyph: AppGlyphs.pin,
        iconColor: colorScheme.primary,
        label: localizations.ipAddress,
        value: detail?.ip ?? widget.ip,
        action: widget.isProtected ? null : _toggleButton(),
      ),
      if (countryText.isNotEmpty || flagEmoji.isNotEmpty)
        _statTile(
          glyph: AppGlyphs.flag,
          iconColor: colorScheme.secondary,
          label: localizations.countryOrRegion,
          value: countryText,
          customValue: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (flagEmoji.isNotEmpty) ...[
                Text(
                  flagEmoji,
                  style: TextStyle(
                    fontFamily: FontFamily.twEmoji.value,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: SelectableText(
                  countryText,
                  style: context.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      if (provinceCity.isNotEmpty)
        _statTile(
          glyph: AppGlyphs.building,
          iconColor: colorScheme.tertiary,
          label: localizations.provinceOrCity,
          value: provinceCity,
        ),
      if (operatorText.isNotEmpty)
        _statTile(
          glyph: AppGlyphs.building,
          iconColor: colorScheme.secondary,
          label: localizations.operatorOrAsn,
          value: operatorText,
        ),
      if (ispText.isNotEmpty)
        _statTile(
          glyph: AppGlyphs.dns,
          iconColor: colorScheme.primary,
          label: localizations.isp,
          value: ispText,
        ),
      if (domainText.isNotEmpty)
        _statTile(
          glyph: AppGlyphs.link,
          iconColor: colorScheme.tertiary,
          label: localizations.organizationDomain,
          value: domainText,
        ),
    ]);
  }

  Widget _buildRiskIpTile(String ip) {
    final localizations = context.appLocalizations;
    final valueStyle = context.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return _statTile(
      glyph: AppGlyphs.pin,
      iconColor: context.colorScheme.primary,
      label: localizations.ipAddress,
      value: ip,
      customValue: _editing
          ? TextField(
              controller: _ipController,
              autofocus: true,
              style: valueStyle,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: localizations.ipRiskHint,
                hintStyle: valueStyle?.copyWith(
                  fontWeight: FontWeight.normal,
                  color: context.colorScheme.onSurfaceVariant,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: _submitIp,
            )
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _ipController.text = ip;
                setState(() => _editing = true);
              },
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      ip,
                      style: valueStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  GlyphIcon(
                    AppGlyphs.edit,
                    size: 13,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
      action: _editing
          ? _compactIconButton(
              glyph: AppGlyphs.search,
              tooltip: localizations.search,
              onPressed: () => _submitIp(_ipController.text),
            )
          : _toggleButton(),
    );
  }

  Widget _riskInfoCell(String label, String value, {Widget? leading}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.textTheme.labelSmall?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 1),
        Row(
          children: [
            ?leading,
            Flexible(
              child: SelectableText(
                value,
                style: context.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRiskInfoCard(IpRiskReport risk) {
    final localizations = context.appLocalizations;
    final countryCode = normalizeCountryCode(
      risk.countryCode,
      risk.country,
      risk.region,
    );
    final countryName =
        normalizeCountry(risk.country, countryCode, risk.region) ?? '';
    final countryValue = countryName.isNotEmpty ? countryName : countryCode;
    final regionValue = [
      if (risk.region.isNotEmpty) risk.region,
      if (risk.city.isNotEmpty && risk.city != risk.region) risk.city,
    ].join(' · ');
    final operatorValue = [
      if (risk.organization.isNotEmpty) risk.organization,
      if (risk.asn.isNotEmpty) risk.asn,
    ].join(' · ');
    final countryWidget = countryValue.isNotEmpty
        ? _riskInfoCell(
            localizations.countryOrRegion,
            countryValue,
            leading: countryCode.length == 2
                ? Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      countryCode.countryFlagEmoji,
                      style: TextStyle(
                        fontFamily: FontFamily.twEmoji.value,
                        fontSize: 14,
                      ),
                    ),
                  )
                : null,
          )
        : null;
    final regionWidget = regionValue.isNotEmpty
        ? _riskInfoCell(localizations.provinceOrCity, regionValue)
        : null;
    final rows = <Widget>[
      if (countryWidget != null && regionWidget != null)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: countryWidget),
            const SizedBox(width: 12),
            Expanded(child: regionWidget),
          ],
        )
      else
        ?(countryWidget ?? regionWidget),
      if (operatorValue.isNotEmpty)
        _riskInfoCell(localizations.operatorOrAsn, operatorValue),
      if (risk.isp.isNotEmpty && risk.isp != risk.organization)
        _riskInfoCell(localizations.isp, risk.isp),
      if (risk.hostname.isNotEmpty)
        _riskInfoCell(localizations.ipRiskHostname, risk.hostname),
    ];
    return _tileSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildRiskContent(String ip) {
    final localizations = context.appLocalizations;
    final riskAsync = ref.watch(ipRiskProvider(ip));
    final risk = riskAsync.value;
    final riskFailed = riskAsync.hasError && !riskAsync.isLoading;
    final body = risk != null
        ? _spaced(key: ValueKey(risk), [
            _tileSurface(child: _IpRiskScoreCard(risk: risk)),
            if (risk.checks.isNotEmpty)
              _tileSurface(child: _IpRiskChecksCard(risk: risk)),
            _buildRiskInfoCard(risk),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${localizations.ipRiskDataSource} Scamalytics',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: context.colorScheme.outline,
                  ),
                ),
              ),
            ),
          ])
        : KeyedSubtree(
            key: ValueKey(riskFailed),
            child: _tileSurface(
              child: SizedBox(
                height: 88,
                child: riskFailed
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            localizations.networkErrorRetryLater,
                            style: context.textTheme.bodyMedium?.copyWith(
                              color: context.colorScheme.error,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => unawaited(_retryRisk(ip)),
                            icon: const GlyphIcon(AppGlyphs.refresh, size: 16),
                            label: Text(localizations.retry),
                          ),
                        ],
                      )
                    : const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CommonCircleLoading(),
                        ),
                      ),
              ),
            ),
          );
    return _spaced(key: const ValueKey('risk'), [
      _buildRiskIpTile(ip),
      _fadeSwitcher(body),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isZh = isZhLocale(Localizations.maybeLocaleOf(context));
    final riskIp = _riskIp;
    final content = riskIp != null
        ? _buildRiskContent(riskIp)
        : _buildBasicContent(isZh);
    return CommonDialog(
      title: context.appLocalizations.moreIpInfo,
      maxWidth: 400,
      maxHeight: 560,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      actions: [
        FilledButton.tonal(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.appLocalizations.confirm),
        ),
      ],
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        child: _fadeSwitcher(content),
      ),
    );
  }
}

class _IpRiskScoreCard extends StatelessWidget {
  const _IpRiskScoreCard({required this.risk});

  final IpRiskReport risk;

  String _levelLabel(BuildContext context, IpRiskLevel level) {
    final localizations = context.appLocalizations;
    return switch (level) {
      IpRiskLevel.low => localizations.ipRiskLow,
      IpRiskLevel.medium => localizations.ipRiskMedium,
      IpRiskLevel.high => localizations.ipRiskHigh,
      IpRiskLevel.veryHigh => localizations.ipRiskVeryHigh,
    };
  }

  @override
  Widget build(BuildContext context) {
    final localizations = context.appLocalizations;
    final score = risk.displayScore;
    final color = _scoreColor(score);
    final toned = _tone(context, color);
    final muted = context.textTheme.labelSmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(localizations.ipRiskScore, style: muted),
                    IconButton(
                      tooltip: localizations.ipRiskNoteTitle,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      onPressed: () => _showIpRiskNoteDialog(context, risk),
                      icon: GlyphIcon(
                        AppGlyphs.error,
                        size: 13,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '$score',
                      style: context.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: toned,
                      ),
                    ),
                    Text(' / 100', style: muted),
                  ],
                ),
              ],
            ),
            const Spacer(),
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: ShapeDecoration(
                color: color.withValues(alpha: 0.14),
                shape: AppShape.sm,
              ),
              child: Text(
                _levelLabel(context, risk.level),
                style: context.textTheme.labelSmall?.copyWith(
                  color: toned,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _IpRiskScoreBar(score: score),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(localizations.ipRiskLow, style: muted),
            Text(localizations.ipRiskHigh, style: muted),
          ],
        ),
      ],
    );
  }
}

class _IpRiskScoreBar extends StatelessWidget {
  const _IpRiskScoreBar({required this.score});

  final int score;

  @override
  Widget build(BuildContext context) {
    const gradient = LinearGradient(colors: _riskGradient);
    final factor = (score / 100).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final knobLeft = (width * factor - 7).clamp(
          0.0,
          (width - 14).clamp(0.0, double.infinity),
        );
        return SizedBox(
          height: 14,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 6,
                decoration: ShapeDecoration(
                  gradient: LinearGradient(
                    colors: [
                      for (final color in gradient.colors)
                        color.withValues(alpha: color.a * 0.22),
                    ],
                  ),
                  shape: AppShape.full,
                ),
              ),
              ClipRSuperellipse(
                borderRadius: AppRadius.full,
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: factor,
                  child: Container(
                    width: width,
                    height: 6,
                    decoration: const BoxDecoration(gradient: gradient),
                  ),
                ),
              ),
              Positioned(
                left: knobLeft,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colorScheme.surfaceContainerLowest,
                    border: Border.all(color: _scoreColor(score), width: 3),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _IpRiskChecksCard extends StatelessWidget {
  const _IpRiskChecksCard({required this.risk});

  final IpRiskReport risk;

  String _groupLabel(BuildContext context, IpRiskGroup group) {
    final localizations = context.appLocalizations;
    return switch (group) {
      IpRiskGroup.datacenter => localizations.ipRiskHostingOrProxy,
      IpRiskGroup.blacklist => localizations.ipRiskBlacklist,
      IpRiskGroup.proxy => localizations.ipRiskProxyTypes,
    };
  }

  String _checkLabel(BuildContext context, String name) {
    final localizations = context.appLocalizations;
    return switch (name) {
      'Datacenter' => localizations.ipRiskDatacenter,
      'Anonymizing VPN' => localizations.ipRiskAnonymousVpn,
      'Tor Exit Node' => localizations.ipRiskTorExit,
      'Server' => localizations.ipRiskServer,
      'Public Proxy' => localizations.ipRiskPublicProxy,
      'Web Proxy' => localizations.ipRiskWebProxy,
      'Search Engine Robot' => localizations.ipRiskSearchRobot,
      'Residential Proxy' => localizations.ipRiskResidentialProxy,
      _ => name,
    };
  }

  Widget _chip(BuildContext context, IpRiskCheck check) {
    final colorScheme = context.colorScheme;
    final hit = check.hit;
    final highRisk = risk.displayScore > 10;
    final hitBase = highRisk ? colorScheme.error : _riskGradient[1];
    final color = switch (hit) {
      true => highRisk ? colorScheme.error : _tone(context, hitBase),
      false => colorScheme.onSurfaceVariant,
      null => colorScheme.outline,
    };
    final glyph = switch (hit) {
      true => AppGlyphs.error,
      false => AppGlyphs.circleOutline,
      null => AppGlyphs.info,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
      decoration: ShapeDecoration(
        color: hit == true
            ? hitBase.withValues(alpha: highRisk ? 0.12 : 0.14)
            : colorScheme.onSurface.withValues(alpha: 0.05),
        shape: AppShape.sm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlyphIcon(glyph, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            _checkLabel(context, check.name),
            style: context.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: hit == true ? FontWeight.bold : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _homeChip(BuildContext context) {
    final color = _tone(context, Colors.green);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
      decoration: ShapeDecoration(
        color: Colors.green.withValues(alpha: 0.14),
        shape: AppShape.sm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlyphIcon(AppGlyphs.checkCircle, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            context.appLocalizations.ipRiskHomeBroadband,
            style: context.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.textTheme.labelSmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant,
    );
    final groups = [
      for (final group in IpRiskGroup.values) (group, risk.checksFor(group)),
    ].where((entry) => entry.$2.isNotEmpty).toList();
    final isHome = risk.isHomeBroadband;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, (group, checks)) in groups.indexed) ...[
          if (index > 0) const SizedBox(height: 8),
          Text(_groupLabel(context, group), style: muted),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: isHome && group == IpRiskGroup.datacenter
                ? [_homeChip(context)]
                : [for (final check in checks) _chip(context, check)],
          ),
        ],
      ],
    );
  }
}

Future<void> _showIpRiskNoteDialog(
  BuildContext context,
  IpRiskReport risk,
) async {
  await dialogs.showCommonDialog<void>(
    context: context,
    child: CommonDialog(
      title: context.appLocalizations.ipRiskNoteTitle,
      maxWidth: 380,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.appLocalizations.confirm),
        ),
      ],
      child: _IpRiskNoteView(risk: risk.normalized),
    ),
  );
}

class _IpRiskNoteView extends StatelessWidget {
  const _IpRiskNoteView({required this.risk});

  final IpRiskReport risk;

  String _levelLabel(BuildContext context, IpRiskLevel level) {
    final localizations = context.appLocalizations;
    return switch (level) {
      IpRiskLevel.low => localizations.ipRiskLow,
      IpRiskLevel.medium => localizations.ipRiskMedium,
      IpRiskLevel.high => localizations.ipRiskHigh,
      IpRiskLevel.veryHigh => localizations.ipRiskVeryHigh,
    };
  }

  String _basis(BuildContext context) {
    final localizations = context.appLocalizations;
    final note = risk.note;
    final score = risk.displayScore;
    final isp = note?.isp ?? '';
    return switch (note?.direct) {
      true => localizations.ipRiskNoteDirect(score),
      false => localizations.ipRiskNoteIndirect(
        score,
        isp.isNotEmpty ? isp : risk.isp,
      ),
      null => localizations.ipRiskNoteGeneric,
    };
  }

  Widget _row(
    BuildContext context,
    String label,
    InlineSpan value, {
    String? detail,
  }) {
    final muted = context.textTheme.labelSmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  value,
                  textAlign: TextAlign.end,
                  style: context.textTheme.labelMedium?.copyWith(
                    color: context.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(detail, style: muted),
          ],
        ],
      ),
    );
  }

  InlineSpan _party(BuildContext context, String name, IpRiskLevel? level) {
    return TextSpan(
      children: [
        TextSpan(text: name),
        if (level != null) ...[
          const TextSpan(text: ' · '),
          TextSpan(
            text: _levelLabel(context, level),
            style: TextStyle(color: _tone(context, _levelColor(level))),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final localizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final note = risk.note;
    final amountLabel = switch (note?.amount) {
      IpRiskAmount.low => localizations.ipRiskNoteAmountLow,
      IpRiskAmount.medium => localizations.ipRiskNoteAmountMedium,
      IpRiskAmount.high => localizations.ipRiskNoteAmountHigh,
      null => null,
    };
    final shareLabel = switch (note?.share) {
      IpRiskShare.little => localizations.ipRiskNoteShareLittle,
      IpRiskShare.some => localizations.ipRiskNoteShareSome,
      IpRiskShare.almostAll => localizations.ipRiskNoteShareAlmostAll,
      null => null,
    };
    final connectionLabel = switch (note?.connection) {
      IpRiskConnection.server => localizations.ipRiskNoteCommercialServer,
      IpRiskConnection.vpn => localizations.ipRiskAnonymousVpn,
      IpRiskConnection.publicProxy => localizations.ipRiskPublicProxy,
      IpRiskConnection.tor => localizations.ipRiskTorExit,
      IpRiskConnection.webProxy => localizations.ipRiskWebProxy,
      null => null,
    };
    final rows = <Widget>[
      if (amountLabel != null)
        _row(
          context,
          note?.direct == false
              ? localizations.ipRiskNoteAmountIsp
              : localizations.ipRiskNoteAmount,
          TextSpan(text: amountLabel),
        ),
      if (shareLabel != null)
        _row(
          context,
          localizations.ipRiskNoteShare,
          TextSpan(text: shareLabel),
        ),
      if (note != null && note.operatorName.isNotEmpty)
        _row(
          context,
          localizations.isp,
          _party(context, note.operatorName, note.operatorLevel),
        ),
      if (note != null &&
          note.ownerName.isNotEmpty &&
          (note.ownerName != note.operatorName ||
              note.ownerLevel != note.operatorLevel))
        _row(
          context,
          localizations.ipRiskNoteOwner,
          _party(context, note.ownerName, note.ownerLevel),
        ),
      if (connectionLabel != null)
        _row(
          context,
          localizations.ipRiskNoteConnection,
          TextSpan(text: connectionLabel),
          detail: note?.connection == IpRiskConnection.server
              ? null
              : localizations.ipRiskNoteProxying,
        ),
    ];
    final warning = switch (note?.warning) {
      IpRiskLevel.veryHigh => localizations.ipRiskNoteWarningVeryHigh,
      IpRiskLevel.high => localizations.ipRiskNoteWarningHigh,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_basis(context)),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: ShapeDecoration(
              color: colorScheme.onSurface.withValues(alpha: 0.05),
              shape: AppShape.lg,
            ),
            child: Column(children: rows),
          ),
        ],
        if (warning != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            decoration: ShapeDecoration(
              color: colorScheme.error.withValues(alpha: 0.14),
              shape: AppShape.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlyphIcon(
                  AppGlyphs.warning,
                  size: 16,
                  color: colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    warning,
                    style: context.textTheme.labelMedium?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          localizations.ipRiskNoteFootnote,
          style: context.textTheme.labelSmall?.copyWith(
            color: colorScheme.outline,
          ),
        ),
      ],
    );
  }
}
