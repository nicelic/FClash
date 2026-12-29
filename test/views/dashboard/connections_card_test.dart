import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:fl_clash/views/dashboard/widgets/connections.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

class MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockCoreHandlerInterface core;
  late ProviderContainer container;

  setUpAll(() {
    registerFallbackValue(const ConnectionsDeltaRequest(sessionId: 'test'));
    core = MockCoreHandlerInterface();
    CoreController.resetInstance();
    CoreController.test(core);
  });

  tearDownAll(CoreController.resetInstance);

  setUp(() {
    reset(core);
    when(() => core.getConnections()).thenAnswer((_) async => const []);
    when(() => core.getConnectionCount()).thenAnswer((_) async => 0);
    when(() => core.getConnectionsDelta(any())).thenThrow(
      const CoreMethodException(
        code: 'not_implemented',
        message: 'not implemented',
      ),
    );
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1200, 1000);
  });

  tearDown(() => container.dispose());

  Future<void> pumpCard(
    WidgetTester tester, {
    Size size = const Size(1200, 1000),
    Future<int> Function()? countReader,
    Locale? locale,
  }) async {
    container.read(viewSizeProvider.notifier).value = size;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          child: Scaffold(
            body: ListView(
              children: [ConnectionsCard(countReader: countReader)],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> teardownCard(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets(
    'counts what the Core is holding open every 1s including inactive',
    (tester) async {
      var count = 2;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      try {
        await pumpCard(tester, countReader: () async => count);

        expect(find.text('Live connections'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);

        count = 1;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('1'), findsOneWidget);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        count = 3;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('3'), findsOneWidget);

        await teardownCard(tester);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );

  testWidgets('a large count is shortened with K and M in any locale', (
    tester,
  ) async {
    await pumpCard(
      tester,
      locale: const Locale('zh', 'CN'),
      countReader: () async => 12345,
    );

    expect(find.text('12.3K'), findsOneWidget);

    await teardownCard(tester);
  });

  testWidgets('tapping the card opens the connections in a sheet', (
    tester,
  ) async {
    await pumpCard(
      tester,
      size: const Size(400, 800),
      countReader: () async => 0,
    );

    await tester.tap(find.byType(ConnectionsCard));
    await tester.pumpAndSettle();

    expect(find.byType(ConnectionsView), findsOneWidget);

    await teardownCard(tester);
  });

  testWidgets('polls getConnectionCount without fetching full connections', (
    tester,
  ) async {
    when(() => core.getConnectionCount()).thenAnswer((_) async => 42);

    await pumpCard(tester);

    expect(find.text('42'), findsOneWidget);
    verify(() => core.getConnectionCount()).called(greaterThanOrEqualTo(1));
    verifyNever(() => core.getConnections());
    verifyNever(() => core.getConnectionsDelta(any()));

    await teardownCard(tester);
  });
}
