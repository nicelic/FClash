import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

@immutable
class LineChartSeries {
  const LineChartSeries({
    required this.values,
    required this.color,
    this.strokeWidth = 2.0,
    this.fill = false,
  }) : assert(strokeWidth > 0);

  final List<double> values;
  final Color color;
  final double strokeWidth;
  final bool fill;
}

class LineChart extends StatefulWidget {
  const LineChart({
    super.key,
    required this.series,
    required this.revision,
    required this.capacity,
    this.bufferKey,
    this.axisWidth = 0,
    this.axisGap = 8,
    this.bottomPadding = 0,
    this.axisLabelStyle,
    this.gridColor,
    this.textScaler = TextScaler.noScaling,
    this.textDirection = TextDirection.ltr,
  }) : assert(capacity > 1),
       assert(axisWidth >= 0),
       assert(axisGap >= 0),
       assert(bottomPadding >= 0);

  final List<LineChartSeries> series;

  /// Advances by one for each sample appended to each series. Any other
  /// change, such as a clear, starts the chart over.
  final int revision;

  final int capacity;

  final Object? bufferKey;

  final double axisWidth;
  final double axisGap;
  final double bottomPadding;
  final TextStyle? axisLabelStyle;
  final Color? gridColor;
  final TextScaler textScaler;
  final TextDirection textDirection;

  static ({double min, double max}) speedRange(List<List<double>> windows) {
    var hasSamples = false;
    var minSample = 0.0;
    var maxSample = 0.0;
    for (final values in windows) {
      for (final value in values) {
        final safe = value.isFinite && value > 0 ? value : 0.0;
        if (!hasSamples) {
          hasSamples = true;
          minSample = safe;
          maxSample = safe;
        } else {
          if (safe < minSample) {
            minSample = safe;
          }
          if (safe > maxSample) {
            maxSample = safe;
          }
        }
      }
    }
    return (min: minSample, max: maxSample);
  }

  static List<double> speedTicks(double min, double max) {
    final safeMin = min.isFinite && min > 0 ? min : 0.0;
    final safeMax = max.isFinite && max > safeMin ? max : safeMin;
    final step = (safeMax - safeMin) / 3;
    return [safeMax, safeMin + step * 2, safeMin + step, safeMin];
  }

  static String formatSpeedTick(double value) {
    if (!value.isFinite || value <= 0) {
      return '0';
    }
    const kb = 1024;
    const mb = kb * 1024;
    final bytes = value.round();
    if (bytes <= 0) {
      return '<0.01KB/s';
    }
    if (bytes < mb) {
      var whole = bytes ~/ kb;
      final rem = bytes % kb;
      var frac = (rem * 100 + kb ~/ 2) ~/ kb;
      if (frac == 100) {
        whole++;
        frac = 0;
      }
      if (whole == 0 && frac == 0) {
        return '<0.01KB/s';
      }
      if (whole < 1024) {
        return frac == 0
            ? '${whole}KB/s'
            : '$whole.${frac.toString().padLeft(2, '0')}KB/s';
      }
    }
    var mbWhole = bytes ~/ mb;
    final mbRem = bytes % mb;
    var mbFrac = (mbRem * 1000 + mb ~/ 2) ~/ mb;
    if (mbFrac == 1000) {
      mbWhole++;
      mbFrac = 0;
    }
    return mbFrac == 0
        ? '${mbWhole}MB/s'
        : '$mbWhole.${mbFrac.toString().padLeft(3, '0')}MB/s';
  }

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  late List<List<double>> _windows;

  @override
  void initState() {
    super.initState();
    _windows = _buildWindows(widget.series, widget.capacity);
  }

  @override
  void didUpdateWidget(LineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final appended = widget.revision - oldWidget.revision;
    final minLength = _minValuesLength(widget.series);
    if (widget.capacity != oldWidget.capacity ||
        widget.series.length != oldWidget.series.length ||
        widget.bufferKey != oldWidget.bufferKey ||
        appended < 0 ||
        appended > minLength) {
      _windows = _buildWindows(widget.series, widget.capacity);
    } else if (appended > 0) {
      _windows = [
        for (var i = 0; i < widget.series.length; i++)
          _appendWindow(
            _windows[i],
            widget.series[i].values.sublist(
              widget.series[i].values.length - appended,
            ),
            widget.capacity,
          ),
      ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _LineChartPainter(
            series: widget.series,
            windows: _windows,
            capacity: widget.capacity,
            axisWidth: widget.axisWidth,
            axisGap: widget.axisGap,
            bottomPadding: widget.bottomPadding,
            axisLabelStyle: widget.axisLabelStyle,
            gridColor: widget.gridColor,
            textScaler: widget.textScaler,
            textDirection: widget.textDirection,
          ),
        ),
      ),
    );
  }
}

List<List<double>> _buildWindows(List<LineChartSeries> series, int capacity) {
  return [for (final item in series) _trimWindow(item.values, capacity)];
}

List<double> _trimWindow(List<double> values, int capacity) {
  final count = math.min(values.length, capacity);
  if (count == 0) {
    return const [];
  }
  return values.sublist(values.length - count);
}

List<double> _appendWindow(
  List<double> current,
  List<double> appended,
  int capacity,
) {
  final next = [...current, ...appended];
  if (next.length <= capacity) {
    return next;
  }
  return next.sublist(next.length - capacity);
}

int _minValuesLength(List<LineChartSeries> series) {
  if (series.isEmpty) {
    return 0;
  }
  var minLength = series[0].values.length;
  for (var i = 1; i < series.length; i++) {
    minLength = math.min(minLength, series[i].values.length);
  }
  return minLength;
}

bool _seriesStyleDiffers(List<LineChartSeries> a, List<LineChartSeries> b) {
  if (a.length != b.length) {
    return true;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i].color != b[i].color ||
        a[i].strokeWidth != b[i].strokeWidth ||
        a[i].fill != b[i].fill) {
      return true;
    }
  }
  return false;
}

class _LineChartPainter extends CustomPainter {
  const _LineChartPainter({
    required this.series,
    required this.windows,
    required this.capacity,
    required this.axisWidth,
    required this.axisGap,
    required this.bottomPadding,
    required this.axisLabelStyle,
    required this.gridColor,
    required this.textScaler,
    required this.textDirection,
  });

  final List<LineChartSeries> series;
  final List<List<double>> windows;
  final int capacity;
  final double axisWidth;
  final double axisGap;
  final double bottomPadding;
  final TextStyle? axisLabelStyle;
  final Color? gridColor;
  final TextScaler textScaler;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final plotLeft = axisWidth > 0 ? axisWidth + axisGap : 0.0;
    final maxStroke = series.fold(
      0.0,
      (width, item) => math.max(width, item.strokeWidth),
    );
    final plotStart = plotLeft + maxStroke / 2;
    final plotEnd = size.width - maxStroke / 2;
    final plotWidth = plotEnd - plotStart;
    if (plotWidth <= 0) {
      return;
    }

    final bounds = LineChart.speedRange(windows);
    final minValue = bounds.min;
    final maxValue = bounds.max;
    final range = maxValue - minValue;
    final ticks = LineChart.speedTicks(minValue, maxValue);
    final showsAxis = axisWidth > 0 && axisLabelStyle != null;
    final painters = showsAxis
        ? [
            for (final tick in ticks)
              _layoutTick(LineChart.formatSpeedTick(tick)),
          ]
        : const <TextPainter>[];

    try {
      var labelHeight = 0.0;
      for (final painter in painters) {
        labelHeight = math.max(labelHeight, painter.height);
      }
      final topY = math.max(labelHeight / 2, maxStroke + 1);
      final bottomMargin = math.max(labelHeight / 2, maxStroke / 2);
      final baseline = size.height - bottomPadding - bottomMargin;
      final plotHeight = baseline - topY;
      if (plotHeight <= 0) {
        return;
      }
      final tickYs = [
        topY,
        topY + plotHeight / 3,
        topY + plotHeight * 2 / 3,
        baseline,
      ];

      if (gridColor != null) {
        final gridPaint = Paint()
          ..color = gridColor!
          ..strokeWidth = 1.0;
        for (final y in tickYs) {
          canvas.drawLine(
            Offset(plotLeft, y),
            Offset(size.width, y),
            gridPaint,
          );
        }
      }

      if (painters.isNotEmpty) {
        for (var i = 0; i < painters.length; i++) {
          final painter = painters[i];
          painter.paint(
            canvas,
            Offset(axisWidth - painter.width, tickYs[i] - painter.height / 2),
          );
        }
      }

      if (series.isEmpty) {
        return;
      }
      final step = plotWidth / (capacity - 1);
      final paths = [
        for (var s = 0; s < series.length; s++)
          _buildPath(
            windows[s],
            plotStart,
            step,
            minValue,
            range,
            baseline,
            plotHeight,
          ),
      ];
      final fillRect = Rect.fromLTWH(plotStart, topY, plotWidth, plotHeight);

      for (var s = 0; s < series.length; s++) {
        final spec = series[s];
        final path = paths[s];
        final values = windows[s];
        if (!spec.fill || path == null || values.length < 2) {
          continue;
        }
        final firstX = plotStart + (capacity - values.length) * step;
        final area = Path.from(path)
          ..lineTo(plotEnd, baseline)
          ..lineTo(firstX, baseline)
          ..close();
        final fillPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              spec.color.withValues(alpha: 0.28),
              spec.color.withValues(alpha: 0.03),
            ],
          ).createShader(fillRect);
        canvas.drawPath(area, fillPaint);
      }

      for (var s = 0; s < series.length; s++) {
        final path = paths[s];
        if (path == null) {
          continue;
        }
        final spec = series[s];
        final strokePaint = Paint()
          ..color = spec.color
          ..strokeWidth = spec.strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        canvas.drawPath(path, strokePaint);
      }
    } finally {
      for (final painter in painters) {
        painter.dispose();
      }
    }
  }

  TextPainter _layoutTick(String text) {
    return TextPainter(
      text: TextSpan(text: text, style: axisLabelStyle),
      textAlign: TextAlign.right,
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout(maxWidth: axisWidth);
  }

  Path? _buildPath(
    List<double> values,
    double plotStart,
    double step,
    double minValue,
    double range,
    double baseline,
    double plotHeight,
  ) {
    if (values.isEmpty) {
      return null;
    }
    final startIndex = capacity - values.length;
    final firstX = plotStart + startIndex * step;
    final firstY = _yFor(values[0], minValue, range, baseline, plotHeight);
    final path = Path()..moveTo(firstX, firstY);
    if (values.length == 1) {
      path.lineTo(firstX, firstY);
      return path;
    }
    for (var i = 1; i < values.length; i++) {
      path.lineTo(
        plotStart + (startIndex + i) * step,
        _yFor(values[i], minValue, range, baseline, plotHeight),
      );
    }
    return path;
  }

  double _yFor(
    double value,
    double minValue,
    double range,
    double baseline,
    double plotHeight,
  ) {
    if (range <= 0) {
      return baseline;
    }
    final safe = value.isFinite && value > 0 ? value : 0.0;
    final normalized = ((safe - minValue) / range).clamp(0.0, 1.0);
    return baseline - normalized * plotHeight;
  }

  @override
  bool shouldRepaint(_LineChartPainter oldDelegate) {
    return !identical(oldDelegate.windows, windows) ||
        oldDelegate.capacity != capacity ||
        oldDelegate.axisWidth != axisWidth ||
        oldDelegate.axisGap != axisGap ||
        oldDelegate.bottomPadding != bottomPadding ||
        oldDelegate.axisLabelStyle != axisLabelStyle ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.textDirection != textDirection ||
        _seriesStyleDiffers(oldDelegate.series, series);
  }
}
