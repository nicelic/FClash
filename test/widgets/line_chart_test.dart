import 'package:fl_clash/widgets/line_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _totalColor = Color(0xFFC084FC);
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
  double minScale = 1,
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
        minScale: minScale,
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
  testWidgets('three series redraw without animations', (tester) async {
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(
          values: [1, 2, 3],
          color: _totalColor,
          strokeWidth: 2.8,
          fill: true,
        ),
        LineChartSeries(values: [1, 1, 2], color: _downColor),
        LineChartSeries(values: [0, 1, 1], color: _upColor),
      ], revision: 3),
    );
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(
          values: [1, 2, 3, 40],
          color: _totalColor,
          strokeWidth: 2.8,
          fill: true,
        ),
        LineChartSeries(values: [1, 1, 2, 30], color: _downColor),
        LineChartSeries(values: [0, 1, 1, 10], color: _upColor),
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
        ..path(color: _totalColor, style: PaintingStyle.stroke)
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
          LineChartSeries(values: [0, 16, 0], color: _totalColor),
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
          LineChartSeries(values: [16, 0, 0], color: _totalColor),
        ],
        revision: 4,
        capacity: 3,
      ),
    );
    expect(_strokeBounds(tester).top, closeTo(3, 0.01));

    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(values: [0, 0, 0], color: _totalColor),
        ],
        revision: 5,
        capacity: 3,
      ),
    );
    expect(_strokeBounds(tester).height, 0);
  });

  testWidgets('a clear starts the chart over', (tester) async {
    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(values: [1, 2, 3], color: _totalColor),
      ], revision: 3),
    );
    expect(_strokeBounds(tester).height, greaterThan(0));

    await tester.pumpWidget(
      _chart(const [
        LineChartSeries(values: [], color: _totalColor),
      ], revision: 0),
    );
    expect(_strokeBounds(tester).height, 0);
  });

  testWidgets('axis labels and grid lines paint without error', (tester) async {
    await tester.pumpWidget(
      _chart(
        const [
          LineChartSeries(
            values: [512 * 1024.0, 2 * 1024 * 1024.0],
            color: _totalColor,
            fill: true,
          ),
        ],
        revision: 2,
        minScale: 8 * 1024.0,
        axisWidth: 48,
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
        ..path(style: PaintingStyle.fill)
        ..path(color: _totalColor, style: PaintingStyle.stroke),
    );
  });

  test('binary speed ceiling and labels use uppercase byte units', () {
    expect(LineChart.binarySpeedCeiling(0, 8 * 1024.0), 8 * 1024.0);
    expect(LineChart.binarySpeedCeiling(8 * 1024.0, 8 * 1024.0), 8 * 1024.0);
    expect(
      LineChart.binarySpeedCeiling(8 * 1024.0 + 1, 8 * 1024.0),
      16 * 1024.0,
    );
    expect(
      LineChart.binarySpeedCeiling(100 * 1024 * 1024.0, 8 * 1024.0),
      128 * 1024 * 1024.0,
    );
    expect(
      LineChart.binarySpeedCeiling(150 * 1024 * 1024.0, 8 * 1024.0),
      256 * 1024 * 1024.0,
    );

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
}
