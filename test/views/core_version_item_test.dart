import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder optionFinder(KernelKind option) {
    return find
        .ancestor(
          of: find.text(option.displayLabel),
          matching: find.byType(InkWell),
        )
        .first;
  }

  BoxDecoration? findDotDecoration(WidgetTester tester, KernelKind option) {
    final boxes = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: optionFinder(option),
        matching: find.byType(DecoratedBox),
      ),
    );
    for (final box in boxes) {
      final decoration = box.decoration;
      if (decoration is BoxDecoration && decoration.shape == BoxShape.circle) {
        return decoration;
      }
    }
    return null;
  }

  Finder findLoading(KernelKind option) {
    return find.descendant(
      of: optionFinder(option),
      matching: find.byType(CommonCircleLoading),
    );
  }

  String? findTooltip(WidgetTester tester, KernelKind option) {
    final tooltipFinder = find.ancestor(
      of: optionFinder(option),
      matching: find.byType(Tooltip),
    );
    if (tooltipFinder.evaluate().isEmpty) {
      return null;
    }
    return tester.widget<Tooltip>(tooltipFinder.first).message;
  }

  FontWeight? findOptionFontWeight(WidgetTester tester, KernelKind option) {
    return tester
        .widget<Text>(find.text(option.displayLabel))
        .style
        ?.fontWeight;
  }

  Future<ProviderContainer> pumpItem(
    WidgetTester tester, {
    KernelKind initialKernel = KernelKind.mihomo,
    CoreStatus initialStatus = CoreStatus.connected,
    double? width,
  }) async {
    final container = ProviderContainer(
      overrides: [
        activeKernelProvider.overrideWith(
          () => ActiveKernelNotifier(initialKernel),
        ),
      ],
    );
    addTearDown(() {
      KernelSelection.setActive(KernelKind.mihomo);
      container.dispose();
    });
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = initialStatus;

    final item = width == null
        ? const CoreVersionItem()
        : SizedBox(width: width, child: const CoreVersionItem());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          includeNavigatorKey: false,
          homeBuilder: (child) => Scaffold(body: Center(child: child)),
          child: item,
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  testWidgets('decouples selection from core status across transitions', (
    tester,
  ) async {
    final container = await pumpItem(tester);
    final element = tester.element(find.byType(CoreVersionItem));
    final colorScheme = Theme.of(element).colorScheme;
    final l10n = AppLocalizations.of(element);

    expect(
      findDotDecoration(tester, KernelKind.mihomo)?.color,
      colorScheme.success,
    );
    expect(findDotDecoration(tester, KernelKind.concord), isNull);
    expect(findTooltip(tester, KernelKind.mihomo), l10n.connected);
    expect(findTooltip(tester, KernelKind.concord), isNull);
    expect(findOptionFontWeight(tester, KernelKind.mihomo), FontWeight.w600);
    expect(findOptionFontWeight(tester, KernelKind.concord), FontWeight.w400);
    expect(
      tester.widget<InkWell>(optionFinder(KernelKind.mihomo)).onTap,
      isNull,
    );
    expect(
      tester.widget<InkWell>(optionFinder(KernelKind.concord)).onTap,
      isNotNull,
    );

    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(findLoading(KernelKind.mihomo), findsOneWidget);
    expect(findDotDecoration(tester, KernelKind.mihomo), isNull);
    expect(findTooltip(tester, KernelKind.mihomo), l10n.connecting);

    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(findLoading(KernelKind.mihomo), findsNothing);
    expect(
      findDotDecoration(tester, KernelKind.mihomo)?.color,
      colorScheme.error,
    );
    expect(findTooltip(tester, KernelKind.mihomo), l10n.disconnected);
    expect(findOptionFontWeight(tester, KernelKind.mihomo), FontWeight.w600);
  });

  testWidgets(
    'shows loading while switching and reflects failure without false success',
    (tester) async {
      final container = await pumpItem(tester);
      final element = tester.element(find.byType(CoreVersionItem));
      final colorScheme = Theme.of(element).colorScheme;
      final l10n = AppLocalizations.of(element);

      container.read(kernelSwitchingProvider.notifier).setSwitching(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(findLoading(KernelKind.mihomo), findsOneWidget);
      expect(findDotDecoration(tester, KernelKind.mihomo), isNull);
      expect(findTooltip(tester, KernelKind.mihomo), l10n.connecting);
      expect(
        tester.widget<InkWell>(optionFinder(KernelKind.concord)).onTap,
        isNull,
      );

      container
          .read(activeKernelProvider.notifier)
          .setActive(KernelKind.concord);
      container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(findLoading(KernelKind.mihomo), findsNothing);
      expect(findLoading(KernelKind.concord), findsOneWidget);
      expect(findTooltip(tester, KernelKind.mihomo), isNull);
      expect(findTooltip(tester, KernelKind.concord), l10n.connecting);

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      container.read(kernelSwitchingProvider.notifier).setSwitching(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(findLoading(KernelKind.concord), findsNothing);
      expect(
        findDotDecoration(tester, KernelKind.concord)?.color,
        colorScheme.error,
      );
      expect(findTooltip(tester, KernelKind.concord), l10n.disconnected);
      expect(findOptionFontWeight(tester, KernelKind.concord), FontWeight.w600);
      expect(
        tester.widget<InkWell>(optionFinder(KernelKind.mihomo)).onTap,
        isNotNull,
      );

      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        findDotDecoration(tester, KernelKind.concord)?.color,
        colorScheme.success,
      );
      expect(findTooltip(tester, KernelKind.concord), l10n.connected);
    },
  );

  testWidgets('prompts before switching and keeps selection on cancel', (
    tester,
  ) async {
    await pumpItem(tester, initialStatus: CoreStatus.disconnected);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(CoreVersionItem)),
    );

    await tester.tap(optionFinder(KernelKind.concord));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(l10n.switchKernelTitle), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(l10n.switchKernelTitle), findsNothing);
    expect(findOptionFontWeight(tester, KernelKind.mihomo), FontWeight.w600);
  });

  testWidgets('renders status indicator cleanly in compact layout', (
    tester,
  ) async {
    await pumpItem(tester, width: 360);
    final element = tester.element(find.byType(CoreVersionItem));
    final colorScheme = Theme.of(element).colorScheme;

    expect(
      findDotDecoration(tester, KernelKind.mihomo)?.color,
      colorScheme.success,
    );
    expect(tester.takeException(), isNull);
  });
}
