import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

Future<ProviderContainer> _openTestUrlDialog(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [profilesProvider.overrideWith(TestProfiles.new)],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container
      .read(viewSizeProvider.notifier)
      .update((_) => const Size(1000, 900));

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        child: Scaffold(body: ListView(children: const [TestUrlItem()])),
      ),
    ),
  );
  await tester.pump();

  await tester.tap(find.byType(TestUrlItem));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('defaults to http://1.1.1.1 and lists all presets', (
    tester,
  ) async {
    final container = await _openTestUrlDialog(tester);
    final setting = container.read(appSettingProvider);

    expect(setting.testUrl, defaultTestUrl);
    expect(setting.testUrl, 'http://1.1.1.1');
    expect(setting.overrideTestUrl, isFalse);
    for (final url in defaultTestUrls) {
      expect(find.text(url), findsWidgets);
    }
  });

  testWidgets('toggling override keeps the dialog open', (tester) async {
    final container = await _openTestUrlDialog(tester);
    final l = currentAppLocalizations;

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).overrideTestUrl, isTrue);
    expect(find.text(l.overrideConfig), findsOneWidget);
  });

  testWidgets('adds custom URL without selecting and selects on tap', (
    tester,
  ) async {
    final container = await _openTestUrlDialog(tester);
    final l = currentAppLocalizations;
    const customUrl = 'https://example.test/check';

    final addButton = find.text(l.customUrl);
    await tester.ensureVisible(addButton);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), customUrl);
    await tester.tap(find.text(l.submit));
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).customTestUrls, [customUrl]);
    expect(container.read(appSettingProvider).testUrl, defaultTestUrl);
    final customItem = find.text(customUrl);
    expect(customItem, findsOneWidget);

    await tester.ensureVisible(customItem);
    await tester.tap(customItem);
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).testUrl, customUrl);
    expect(find.text(l.overrideConfig), findsNothing);
  });

  testWidgets('deleting the selected custom URL falls back to default', (
    tester,
  ) async {
    final container = await _openTestUrlDialog(tester);
    final l = currentAppLocalizations;
    const customUrl = 'https://example.test/delete';

    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            customTestUrls: const [customUrl],
            testUrl: customUrl,
          ),
        );
    await tester.pumpAndSettle();

    final deleteButton = find.byTooltip(l.delete);
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).customTestUrls, isEmpty);
    expect(container.read(appSettingProvider).testUrl, defaultTestUrl);
  });
}
