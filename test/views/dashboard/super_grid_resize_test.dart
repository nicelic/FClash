import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/dashboard/widget_registry.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  test('resolves supported dashboard tile sizes safely', () {
    expect(dashboardWidgetSizes(DashboardWidget.networkDetection), [
      DashboardTileSize.small,
      DashboardTileSize.wide,
      DashboardTileSize.tall,
    ]);
    expect(canResizeDashboardWidget(DashboardWidget.networkDetection), isTrue);
    expect(canResizeDashboardWidget(DashboardWidget.intranetIp), isFalse);
    expect(
      resolveDashboardSize(DashboardWidget.networkDetection, const {}),
      DashboardTileSize.small,
    );
    expect(
      resolveDashboardSize(DashboardWidget.networkDetection, const {
        'networkDetection': 'wide',
      }),
      DashboardTileSize.wide,
    );
    expect(
      resolveDashboardSize(DashboardWidget.networkDetection, const {
        'networkDetection': 'unknown',
      }),
      DashboardTileSize.small,
    );
    expect(
      DashboardWidget.networkDetection
          .buildWidget(size: DashboardTileSize.wide)
          .crossAxisCellCount,
      8,
    );
    expect(
      DashboardWidget.networkDetection
          .buildWidget(size: DashboardTileSize.tall)
          .crossAxisCellCount,
      4,
    );
  });

  testWidgets('tapping a resizable tile in edit mode invokes onResize', (
    tester,
  ) async {
    Key? resized;
    const resizableKey = ValueKey(DashboardWidget.networkDetection);
    const fixedKey = ValueKey(DashboardWidget.intranetIp);

    await tester.pumpWidget(
      TestApp(
        child: Scaffold(
          body: SuperGrid(
            editing: true,
            crossAxisCount: 8,
            canResize: (key) => key == resizableKey,
            onResize: (key) => resized = key,
            children: const [
              GridItem(
                key: resizableKey,
                crossAxisCellCount: 4,
                child: SizedBox(height: 80, child: Text('network')),
              ),
              GridItem(
                key: fixedKey,
                crossAxisCellCount: 4,
                child: SizedBox(height: 80, child: Text('intranet')),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('intranet'));
    await tester.pump();
    expect(resized, isNull);

    await tester.tap(find.text('network'));
    await tester.pump();
    expect(resized, resizableKey);
  });
}
