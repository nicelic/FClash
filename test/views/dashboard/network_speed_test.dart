import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/views/dashboard/widgets/network_speed.dart';
import 'package:fl_clash/widgets/line_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    required double width,
    required FixedList<Traffic> traffics,
    double unitHeight = 100,
  }) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        overrides: [trafficsProvider.overrideWithBuild((_, _) => traffics)],
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: DashboardWidgetMetrics(
                unitHeight: unitHeight,
                child: const NetworkSpeed(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders up and down series without total line or dot', (
    tester,
  ) async {
    final traffics = FixedList<Traffic>(
      trafficSampleLength,
      list: const [
        Traffic(up: 100 * 1024, down: 400 * 1024),
        Traffic(up: 200 * 1024, down: 700 * 1024),
      ],
    );

    await pumpCard(tester, width: 560, traffics: traffics);

    expect(find.text('Network speed'), findsOneWidget);
    expect(find.text('↑ 200.00KB/s'), findsOneWidget);
    expect(find.text('↓ 700.00KB/s'), findsOneWidget);
    expect(find.text('Total 900.00KB/s'), findsOneWidget);

    final dots = find.byWidgetPredicate((widget) {
      if (widget is! Container) {
        return false;
      }
      final decoration = widget.decoration;
      return decoration is BoxDecoration && decoration.shape == BoxShape.circle;
    });
    expect(dots, findsNWidgets(2));

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.series.length, 2);
    expect(chart.bufferKey, traffics.bufferId);
    expect(chart.series.every((item) => item.fill), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders idle zero ticks on narrow card without overflow', (
    tester,
  ) async {
    final traffics = FixedList<Traffic>(trafficSampleLength);

    await pumpCard(tester, width: 320, unitHeight: 80, traffics: traffics);

    expect(find.text('↑ 0.00KB/s'), findsOneWidget);
    expect(find.text('↓ 0.00KB/s'), findsOneWidget);
    expect(find.text('Total 0.00KB/s'), findsOneWidget);
    final canvas = find.descendant(
      of: find.byType(LineChart),
      matching: find.byType(CustomPaint),
    );
    expect(
      tester.renderObject(canvas),
      paints
        ..line()
        ..line()
        ..line()
        ..line(),
    );
    expect(tester.takeException(), isNull);
  });
}
