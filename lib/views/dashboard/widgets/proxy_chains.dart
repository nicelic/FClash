import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/views/proxy_chains.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProxyChainsCard extends ConsumerWidget {
  const ProxyChainsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final chains = profile == null || profile.type == ProfileType.custom
        ? const []
        : (ref.watch(proxyChainsProvider(profile.id)).value ?? const []);
    final colorScheme = context.colorScheme;
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final padding = DashboardWidgetMetrics.paddingOf(context);
    final subtitle = switch (profile) {
      null => appLocalizations.proxyChainNoProfile,
      _ when profile.type == ProfileType.custom =>
        appLocalizations.proxyChainCustomUnsupported,
      _ when chains.isEmpty => appLocalizations.proxyChainEmpty,
      _ => appLocalizations.proxyChainCount(chains.length),
    };
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        onPressed: () => showProxyChainsSheet(context),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              height: globalState.measure.titleMediumHeight * textScale + 16,
              padding: padding.copyWith(bottom: 0),
              child: Row(
                children: [
                  GlyphIcon(
                    AppGlyphs.link,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TooltipText(
                      text: Text(
                        appLocalizations.proxyChains,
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
