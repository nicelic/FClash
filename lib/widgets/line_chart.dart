import 'dart:math' as math;
import 'dart:typed_data';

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

void clearLineChartCaches() => _LineChartPainter.clearCaches();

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
  final total = current.length + appended.length;
  if (total <= capacity) {
    return [...current, ...appended];
  }
  final drop = total - capacity;
  if (drop >= current.length) {
    return appended.sublist(appended.length - capacity);
  }
  return [...current.sublist(drop), ...appended];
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

  static final Paint _gridPaint = Paint()..strokeWidth = 1.0;
  static final Paint _fillPaint = Paint();
  static final Paint _strokePaint = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  static final Map<
    (double, double, double, TextStyle?, TextScaler, TextDirection),
    List<TextPainter>
  >
  _tickCache = {};
  static final Map<(Rect, Color), Shader> _fillShaderCache = {};
  static final List<Path> _strokePaths = [];
  static final Path _areaPath = Path();
  static final Float64List _tickYs = Float64List(4);

  static void clearCaches() {
    for (final painters in _tickCache.values) {
      for (final painter in painters) {
        painter.dispose();
      }
    }
    _tickCache.clear();
    _fillShaderCache.clear();
  }

  static List<TextPainter> _cachedTickPainters(
    double minValue,
    double maxValue,
    double axisWidth,
    TextStyle style,
    TextScaler textScaler,
    TextDirection textDirection,
  ) {
    final key = (
      minValue,
      maxValue,
      axisWidth,
      style,
      textScaler,
      textDirection,
    );
    final hit = _tickCache.remove(key);
    if (hit != null) {
      return _tickCache[key] = hit;
    }
    final ticks = LineChart.speedTicks(minValue, maxValue);
    final painters = [
      for (final tick in ticks)
        TextPainter(
          text: TextSpan(text: LineChart.formatSpeedTick(tick), style: style),
          textAlign: TextAlign.right,
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: 1,
        )..layout(maxWidth: axisWidth),
    ];
    while (_tickCache.length >= 8) {
      final oldest = _tickCache.remove(_tickCache.keys.first);
      if (oldest != null) {
        for (final painter in oldest) {
          painter.dispose();
        }
      }
    }
    return _tickCache[key] = painters;
  }

  static Shader _cachedFillShader(Rect rect, Color color) {
    final key = (rect, color);
    final hit = _fillShaderCache.remove(key);
    if (hit != null) {
      return _fillShaderCache[key] = hit;
    }
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.03)],
    ).createShader(rect);
    while (_fillShaderCache.length >= 8) {
      _fillShaderCache.remove(_fillShaderCache.keys.first);
    }
    return _fillShaderCache[key] = shader;
  }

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
    final style = axisLabelStyle;
    final showsAxis = axisWidth > 0 && style != null;
    final painters = showsAxis
        ? _cachedTickPainters(
            minValue,
            maxValue,
            axisWidth,
            style,
            textScaler,
            textDirection,
          )
        : const <TextPainter>[];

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
    _tickYs[0] = topY;
    _tickYs[1] = topY + plotHeight / 3;
    _tickYs[2] = topY + plotHeight * 2 / 3;
    _tickYs[3] = baseline;

    if (gridColor != null) {
      _gridPaint.color = gridColor!;
      for (var i = 0; i < 4; i++) {
        final y = _tickYs[i];
        canvas.drawLine(
          Offset(plotLeft, y),
          Offset(size.width, y),
          _gridPaint,
        );
      }
    }

    if (painters.isNotEmpty) {
      for (var i = 0; i < painters.length; i++) {
        final painter = painters[i];
        painter.paint(
          canvas,
          Offset(axisWidth - painter.width, _tickYs[i] - painter.height / 2),
        );
      }
    }

    if (series.isEmpty) {
      return;
    }
    while (_strokePaths.length < series.length) {
      _strokePaths.add(Path());
    }
    final step = plotWidth / (capacity - 1);
    final fillRect = Rect.fromLTWH(plotStart, topY, plotWidth, plotHeight);

    for (var s = 0; s < series.length; s++) {
      final values = windows[s];
      if (values.isEmpty) {
        continue;
      }
      final path = _buildPathInto(
        _strokePaths[s],
        values,
        plotStart,
        step,
        minValue,
        range,
        baseline,
        plotHeight,
      );
      final spec = series[s];
      if (!spec.fill || values.length < 2) {
        continue;
      }
      final firstX = plotStart + (capacity - values.length) * step;
      _areaPath
        ..reset()
        ..addPath(path, Offset.zero)
        ..lineTo(plotEnd, baseline)
        ..lineTo(firstX, baseline)
        ..close();
      _fillPaint.shader = _cachedFillShader(fillRect, spec.color);
      canvas.drawPath(_areaPath, _fillPaint);
    }

    for (var s = 0; s < series.length; s++) {
      if (windows[s].isEmpty) {
        continue;
      }
      final spec = series[s];
      _strokePaint
        ..color = spec.color
        ..strokeWidth = spec.strokeWidth;
      canvas.drawPath(_strokePaths[s], _strokePaint);
    }
  }

  Path _buildPathInto(
    Path path,
    List<double> values,
    double plotStart,
    double step,
    double minValue,
    double range,
    double baseline,
    double plotHeight,
  ) {
    final startIndex = capacity - values.length;
    final firstX = plotStart + startIndex * step;
    final firstY = _yFor(values[0], minValue, range, baseline, plotHeight);
    path
      ..reset()
      ..moveTo(firstX, firstY);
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
