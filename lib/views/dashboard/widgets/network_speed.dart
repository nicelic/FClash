import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _minSpeedScale = 8 * 1024.0;
const _axisGap = 8.0;
const _wideHeaderBreakpoint = 400.0;

class _SpeedColors {
  const _SpeedColors({
    required this.upload,
    required this.download,
    required this.total,
  });

  factory _SpeedColors.of(Brightness brightness) {
    return brightness == Brightness.dark
        ? const _SpeedColors(
            upload: Color(0xFF38BDF8),
            download: Color(0xFF4ADE80),
            total: Color(0xFFC084FC),
          )
        : const _SpeedColors(
            upload: Color(0xFF0284C7),
            download: Color(0xFF16A34A),
            total: Color(0xFF9333EA),
          );
  }

  final Color upload;
  final Color download;
  final Color total;
}

class NetworkSpeed extends StatelessWidget {
  const NetworkSpeed({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final colors = _SpeedColors.of(colorScheme.brightness);
    final horizontalInset = DashboardWidgetMetrics.insetOf(context);
    final verticalInset = DashboardWidgetMetrics.verticalInsetOf(context);
    final axisLeftInset = horizontalInset * 0.5;
    final axisLabelStyle = context.textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant.opacity80,
      height: 1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final axisWidth = _measureAxisWidth(
      '512MB/s',
      axisLabelStyle,
      textDirection,
      textScaler,
    );
    final headerLeftInset = axisLeftInset + axisWidth + _axisGap;
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 2),
      child: RepaintBoundary(
        child: CommonCard(
          radius: DashboardWidgetMetrics.radiusOf(context),
          onPressed: () {},
          child: Consumer(
            builder: (_, ref, _) {
              final traffics = ref.watch(trafficsProvider);
              final upValues = <double>[];
              final downValues = <double>[];
              final totalValues = <double>[];
              for (final traffic in traffics.list) {
                upValues.add(traffic.up.toDouble());
                downValues.add(traffic.down.toDouble());
                totalValues.add(traffic.speed.toDouble());
              }
              final latest = traffics.list.safeLast(const Traffic());
              return Column(
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: headerLeftInset,
                      right: horizontalInset,
                      top: verticalInset,
                    ),
                    child: LayoutBuilder(
                      builder: (_, constraints) {
                        final header = InfoHeader(
                          padding: EdgeInsets.zero,
                          info: Info(
                            label: appLocalizations.networkSpeed,
                            glyph: AppGlyphs.speed,
                          ),
                        );
                        if (constraints.maxWidth >= _wideHeaderBreakpoint) {
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(child: header),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth * 0.72,
                                ),
                                child: _SpeedLegend(
                                  colors: colors,
                                  traffic: latest,
                                  totalLabel: appLocalizations.total,
                                  alignment: Alignment.centerRight,
                                ),
                              ),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            header,
                            const SizedBox(height: 4),
                            _SpeedLegend(
                              colors: colors,
                              traffic: latest,
                              totalLabel: appLocalizations.total,
                              alignment: Alignment.centerLeft,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: axisLeftInset,
                        right: horizontalInset,
                      ),
                      child: LineChart(
                        series: [
                          LineChartSeries(
                            values: totalValues,
                            color: colors.total.withValues(alpha: 0.85),
                            strokeWidth: 2.8,
                            fill: true,
                          ),
                          LineChartSeries(
                            values: downValues,
                            color: colors.download,
                            strokeWidth: 1.7,
                          ),
                          LineChartSeries(
                            values: upValues,
                            color: colors.upload,
                            strokeWidth: 1.7,
                          ),
                        ],
                        revision: traffics.revision,
                        capacity: traffics.maxLength,
                        minScale: _minSpeedScale,
                        axisWidth: axisWidth,
                        axisGap: _axisGap,
                        bottomPadding: verticalInset,
                        axisLabelStyle: axisLabelStyle,
                        gridColor: colorScheme.outlineVariant.withValues(
                          alpha: 0.35,
                        ),
                        textScaler: textScaler,
                        textDirection: textDirection,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

double _measureAxisWidth(
  String sample,
  TextStyle? style,
  TextDirection textDirection,
  TextScaler textScaler,
) {
  final painter = TextPainter(
    text: TextSpan(text: sample, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

class _SpeedLegend extends StatelessWidget {
  const _SpeedLegend({
    required this.colors,
    required this.traffic,
    required this.totalLabel,
    required this.alignment,
  });

  final _SpeedColors colors;
  final Traffic traffic;
  final String totalLabel;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          _LegendItem(
            color: colors.upload,
            text: '↑ ${traffic.up.traffic.show}/s',
          ),
          _LegendItem(
            color: colors.download,
            text: '↓ ${traffic.down.traffic.show}/s',
          ),
          _LegendItem(
            color: colors.total,
            text: '$totalLabel ${traffic.speed.traffic.show}/s',
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = context.textTheme.labelSmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant.opacity80,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(text, style: style),
      ],
    );
  }
}
