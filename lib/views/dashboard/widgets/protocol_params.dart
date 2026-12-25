import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/views/protocol_params.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProtocolParamsCard extends ConsumerWidget {
  const ProtocolParamsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final isSupported =
        profile != null &&
        profile.type != ProfileType.custom &&
        profile.ageSecretKey.isEmpty;
    final rules = isSupported
        ? (ref.watch(protocolParamOverridesProvider(profile.id)).value ??
              const [])
        : const [];
    final colorScheme = context.colorScheme;
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final padding = DashboardWidgetMetrics.paddingOf(context);
    final subtitle = switch (profile) {
      null => appLocalizations.protocolParamsNoProfile,
      _ when profile.type == ProfileType.custom =>
        appLocalizations.protocolParamsCustomUnsupported,
      _ when profile.ageSecretKey.isNotEmpty =>
        appLocalizations.protocolParamsAgeUnsupported,
      _ when rules.isEmpty => appLocalizations.protocolParamsEmpty,
      _ => appLocalizations.protocolParamsRuleCount(rules.length),
    };
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        onPressed: () => showProtocolParamsSheet(context),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              height: globalState.measure.titleMediumHeight * textScale + 16,
              padding: padding.copyWith(bottom: 0),
              child: Row(
                children: [
                  GlyphIcon(
                    AppGlyphs.sliders,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TooltipText(
                      text: Text(
                        appLocalizations.protocolParams,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.sectionHeaderStyle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: padding.copyWith(top: 0),
              height:
                  globalState.measure.bodyMediumHeight * textScale +
                  2 +
                  padding.bottom,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodyMedium?.toLight.adjustSize(1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
