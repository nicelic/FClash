import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ip_quality_text.dart';
import 'ip_risk.dart';

Future<void> showOutboundIpDetailSheet(
  BuildContext context, {
  required IpInfo info,
}) {
  if (isSheetPage(context)) {
    return Navigator.of(
      context,
    ).push(PagedSheetRoute(builder: (_) => _OutboundIpDetailSheet(info: info)));
  }
  return showSheet<void>(
    context: context,
    builder: (_) => _OutboundIpDetailSheet(info: info),
  );
}

class _OutboundIpDetailSheet extends ConsumerWidget {
  const _OutboundIpDetailSheet({required this.info});

  final IpInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ip = info.ip;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final riskAlert = ref.watch(
      appSettingProvider.select((state) => state.ipRiskAlert),
    );
    final quality = ref.watch(ipQualityProvider(ip)).value;
    final risk = riskAlert && !hideIp
        ? ref.watch(ipRiskProvider(ip))
        : null;
    return CommonScaffold(
      title: context.appLocalizations.moreIpInfo,
      actions: [
        AppBarActionButton(
          data: IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: context.appLocalizations.manualRefreshIp,
            isLoading: risk?.isLoading ?? false,
            onPressed: () {
              ref.invalidate(ipQualityProvider(ip));
              ref.invalidate(ipRiskProvider(ip));
            },
          ),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          bottom: 20,
          top: context.contentTopPadding,
        ),
        children: [
          generateSectionV3(
            title: context.appLocalizations.basicInfo,
            items: _basicItems(context, quality, risk?.value, hideIp),
          ),
          generateSectionV3(
            title: context.appLocalizations.ipRisk,
            items: _riskItems(context, riskAlert && !hideIp, risk),
          ),
        ],
      ),
    );
  }

  List<Widget> _basicItems(
    BuildContext context,
    IpQuality? quality,
    IpRiskReport? risk,
    bool hideIp,
  ) {
    final localizations = context.appLocalizations;
    if (hideIp) {
      return [
        DetailRow(
          title: localizations.ipAddress,
          value: IpQualityText(ip: info.ip),
        ),
      ];
    }
    final countryCode = risk?.countryCode.isNotEmpty == true
        ? risk!.countryCode
        : info.countryCode;
    final country = risk?.country ?? '';
    final location = [
      countryCode.countryFlagEmoji,
      country,
    ].where((value) => value.isNotEmpty).join(' ');
    final region = [
      risk?.region ?? '',
      risk?.city ?? '',
    ].where((value) => value.isNotEmpty).join(' · ');
    final asn = risk?.asn.isNotEmpty == true
        ? risk!.asn
        : switch (quality?.asn) {
            final value? => 'AS' + value.toString(),
            null => '',
          };
    final organization = risk?.organization.isNotEmpty == true
        ? risk!.organization
        : quality?.organization ?? '';
    return [
      DetailRow(
        title: localizations.ipAddress,
        copyText: info.ip,
        value: IpQualityText(ip: info.ip),
      ),
      DetailRow(
        title: localizations.countryOrRegion,
        value: _value(location),
      ),
      DetailRow(
        title: localizations.provinceOrCity,
        value: _value(region),
      ),
      DetailRow(
        title: localizations.ipAsn,
        copyText: asn.isEmpty ? null : asn,
        value: _value(asn),
      ),
      DetailRow(
        title: localizations.ipOrganization,
        copyText: organization.isEmpty ? null : organization,
        value: _value(organization),
      ),
    ];
  }

  List<Widget> _riskItems(
    BuildContext context,
    bool enabled,
    AsyncValue<IpRiskReport>? result,
  ) {
    final localizations = context.appLocalizations;
    final risk = result?.value;
    if (!enabled) {
      return [
        DetailRow(
          title: localizations.ipRiskAlert,
          value: Text(localizations.ipRiskDisabled),
        ),
      ];
    }
    if (result?.isLoading ?? false) {
      return const [
        DetailRow(title: ' ', value: SkeletonText(width: 120)),
        DetailRow(title: ' ', value: SkeletonText(width: 160)),
      ];
    }
    if (risk == null) {
      return [
        DetailRow(
          title: localizations.ipRiskScore,
          value: Text(
            localizations.ipRiskUnavailable,
            style: TextStyle(color: context.colorScheme.error),
          ),
        ),
      ];
    }
    final blacklist = risk.checksFor(IpRiskGroup.blacklist);
    final proxy = risk.checksFor(IpRiskGroup.proxy);
    return [
      DetailRow(
        title: localizations.ipRiskScore,
        value: _RiskScore(risk: risk),
      ),
      DetailRow(
        title: localizations.ipRiskProxyTypes,
        value: _checks(context, proxy),
      ),
      DetailRow(
        title: localizations.ipRiskBlacklist,
        value: _checks(context, blacklist),
      ),
      DetailRow(
        title: localizations.ipRiskDataSource,
        value: const Text('Scamalytics'),
      ),
    ];
  }

  Widget _checks(BuildContext context, List<IpRiskCheck> checks) {
    final hits = checks.where((check) => check.hit == true).toList();
    if (hits.isEmpty) {
      return Text(context.appLocalizations.none);
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [for (final check in hits) MetaChip(label: check.name)],
    );
  }

  Widget _value(String value) {
    return value.isEmpty ? const Text('—') : Text(value);
  }
}

class _RiskScore extends StatelessWidget {
  const _RiskScore({required this.risk});

  final IpRiskReport risk;

  @override
  Widget build(BuildContext context) {
    final color = switch (risk.level) {
      IpRiskLevel.low => context.colorScheme.primary,
      IpRiskLevel.medium => context.colorScheme.tertiary,
      IpRiskLevel.high || IpRiskLevel.veryHigh => context.colorScheme.error,
    };
    final label = switch (risk.level) {
      IpRiskLevel.low => context.appLocalizations.ipRiskLow,
      IpRiskLevel.medium => context.appLocalizations.ipRiskMedium,
      IpRiskLevel.high => context.appLocalizations.ipRiskHigh,
      IpRiskLevel.veryHigh => context.appLocalizations.ipRiskVeryHigh,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          risk.score.toString() + ' / 100 · ' + label,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: 132,
          child: LinearProgressIndicator(value: risk.score / 100, color: color),
        ),
      ],
    );
  }
}
