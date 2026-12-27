import 'package:fl_clash/widgets/line_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _downColor = Color(0xFF4ADE80);
const _upColor = Color(0xFF38BDF8);

final _canvas = find.descendant(
  of: find.byType(LineChart),
  matching: find.byType(CustomPaint),
);

Widget _chart(
  List<LineChartSeries> series, {
  required int revision,
  int capacity = 30,
  double axisWidth = 0,
  TextStyle? axisLabelStyle,
  Color? gridColor,
}) {
  return Center(
    child: SizedBox(
      width: 290,
      height: 100,
      child: LineChart(
        series: series,
        revision: revision,
        capacity: capacity,
        axisWidth: axisWidth,
        axisLabelStyle: axisLabelStyle,
        gridColor: gridColor,
      ),
    ),
  );
}

Rect _strokeBounds(WidgetTester tester) {
  late Rect bounds;
  expect(
    tester.renderObject(_canvas),
    paints..something((method, arguments) {
      if (method != #drawPath ||
          (arguments[1] as Paint).style != PaintingStyle.stroke) {
        return false;
      }
      bounds = (arguments[0] as Path).getBounds();
      return true;
    }),
  );
  return bounds;
}

void main() {
  testWidgets('two series redraw without animations', (tester) async {
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(
          values: [1, 2, 3],
          color: _downColor,
          strokeWidth: 1.7,
          fill: true,
        ),
        LineChartSeries(
          values: [0, 1, 1],
          color: _upColor,
          strokeWidth: 1.7,
          fill: true,
        ),
      ], revision: 3),
    );
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(
          values: [1, 2, 3, 30],
          color: _downColor,
          strokeWidth: 1.7,
          fill: true,
        ),
        LineChartSeries(
          values: [0, 1, 1, 10],
          color: _upColor,
          strokeWidth: 1.7,
          fill: true,
        ),
      ], revision: 4),
    );

    expect(
      tester.hasRunningAnimations,
      isFalse,
      reason: 'an animation here repaints the whole window on every vsync',
    );
    expect(
      tester.renderObject(_canvas),
      paints
        ..path(style: PaintingStyle.fill)
        ..path(style: PaintingStyle.fill)
        ..path(color: _downColor, style: PaintingStyle.stroke)
        ..path(color: _upColor, style: PaintingStyle.stroke),
    );
  });

  testWidgets('raw samples connect directly without smoothing or hidden lag', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(values: [0, 16, 0], color: _downColor),
        ],
        revision: 3,
        capacity: 3,
      ),
    );
    final peakBounds = _strokeBounds(tester);
    expect(peakBounds.top, closeTo(3, 0.01));
    expect(peakBounds.bottom, closeTo(99, 0.01));

    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(values: [16, 0, 0], color: _downColor),
        ],
        revision: 4,
        capacity: 3,
      ),
    );
    expect(_strokeBounds(tester).top, closeTo(3, 0.01));

    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(values: [0, 0, 0], color: _downColor),
        ],
        revision: 5,
        capacity: 3,
      ),
    );
    expect(_strokeBounds(tester).height, 0);
  });

  testWidgets('partial windows scale from real min and right-align', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(values: [100, 400], color: _downColor, fill: true),
        LineChartSeries(values: [200, 300], color: _upColor),
      ], revision: 2),
    );
    final bounds = _strokeBounds(tester);
    expect(bounds.top, closeTo(3, 0.01));
    expect(bounds.bottom, closeTo(99, 0.01));
    expect(bounds.left, greaterThan(250));

    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(values: [], color: _downColor, fill: true),
        LineChartSeries(values: [], color: _upColor),
      ], revision: 0),
    );
    expect(tester.renderObject(_canvas), isNot(paints..path()));
  });

  testWidgets('axis labels and 4 grid lines paint without error', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(
            values: [512 * 1024.0, 2 * 1024 * 1024.0],
            color: _downColor,
            fill: true,
          ),
          LineChartSeries(
            values: [256 * 1024.0, 768 * 1024.0],
            color: _upColor,
          ),
        ],
        revision: 2,
        axisWidth: 64,
        axisLabelStyle: const TextStyle(fontSize: 10),
        gridColor: const Color(0x44888888),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.renderObject(_canvas),
      paints
        ..line()
        ..line()
        ..line()
        ..line()
        ..path(style: PaintingStyle.fill)
        ..path(color: _downColor, style: PaintingStyle.stroke)
        ..path(color: _upColor, style: PaintingStyle.stroke),
    );
  });

  test('dynamic speed range, trisected ticks, and labels', () {
    expect(LineChart.speedRange(const [[], []]), (min: 0.0, max: 0.0));
    expect(
      LineChart.speedRange(const [
        [0, 0],
        [0, 0],
      ]),
      (min: 0.0, max: 0.0),
    );
    expect(
      LineChart.speedRange(const [
        [0, 12],
        [6, 30],
      ]),
      (min: 0.0, max: 30.0),
    );
    expect(
      LineChart.speedRange(const [
        [300, 900],
        [600, 400],
      ]),
      (min: 300.0, max: 900.0),
    );
    expect(
      LineChart.speedRange(const [
        [512, 512],
      ]),
      (min: 512.0, max: 512.0),
    );

    expect(LineChart.speedTicks(0, 0), [0.0, 0.0, 0.0, 0.0]);
    expect(LineChart.speedTicks(0, 30), [30.0, 20.0, 10.0, 0.0]);
    expect(LineChart.speedTicks(300, 900), [900.0, 700.0, 500.0, 300.0]);
    expect(LineChart.speedTicks(512, 512), [512.0, 512.0, 512.0, 512.0]);

    expect(LineChart.formatSpeedTick(0), '0');
    expect(LineChart.formatSpeedTick(3), '<0.01KB/s');
    expect(LineChart.formatSpeedTick(512), '0.50KB/s');
    expect(LineChart.formatSpeedTick(8 * 1024.0), '8KB/s');
    expect(LineChart.formatSpeedTick(512 * 1024.0), '512KB/s');
    expect(LineChart.formatSpeedTick(1024 * 1024.0 - 5), '1MB/s');
    expect(LineChart.formatSpeedTick(1024 * 1024.0), '1MB/s');
    expect(LineChart.formatSpeedTick(128 * 1024 * 1024.0), '128MB/s');
    expect(LineChart.formatSpeedTick(1024 * 1024 * 1024.0), '1024MB/s');
  });

  testWidgets('rebuilds windows when bufferKey changes at same revision', (
    tester,
  ) async {
    Widget buildWithKey(Object bufferKey, List<double> values) {
      return Center(
        child: SizedBox(
          width: 290,
          height: 100,
          child: LineChart(
            series: [LineChartSeries(values: values, color: _downColor)],
            revision: 2,
            bufferKey: bufferKey,
            capacity: 2,
          ),
        ),
      );
    }

    await tester.pumpWidget(buildWithKey(1, const [0, 100]));
    expect(_strokeBounds(tester).height, greaterThan(0));

    await tester.pumpWidget(buildWithKey(2, const [0, 0]));
    expect(_strokeBounds(tester).height, 0);
  });
}
