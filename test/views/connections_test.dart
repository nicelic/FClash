import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:fl_clash/widgets/null_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

TrackerInfo _tracker({
  required String id,
  String host = 'example.com',
  String process = 'curl',
  List<String> chains = const ['Proxy'],
  int upload = 0,
  int download = 0,
  DateTime? start,
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime.utc(2026),
    metadata: Metadata(
      network: 'tcp',
      host: host,
      destinationIP: '1.1.1.1',
      destinationPort: '443',
      process: process,
    ),
    chains: chains,
    rule: 'DOMAIN',
    rulePayload: host,
  );
}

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
  });

  tearDown(() => container.dispose());

  Future<void> pumpConnections(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ConnectionsView()),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> pumpPastArrivalHold(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(commonDuration);
  }

  Future<void> teardownView(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('shows the empty state when core reports no connections', (
    tester,
  ) async {
    when(core.getConnections).thenAnswer((_) async => const <TrackerInfo>[]);

    await pumpConnections(tester);

    expect(find.byType(NullStatus), findsOneWidget);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('shows the empty state until core answers', (tester) async {
    final pending = Completer<List<TrackerInfo>>();
    when(core.getConnections).thenAnswer((_) => pending.future);

    await pumpConnections(tester);
    expect(find.byType(NullStatus), findsOneWidget);

    pending.complete([_tracker(id: 'a', host: 'alpha.test')]);
    await tester.pump();
    expect(find.byType(NullStatus), findsOneWidget);

    await pumpPastArrivalHold(tester);

    expect(find.byType(NullStatus), findsNothing);
    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('renders one row per reported connection', (tester) async {
    when(core.getConnections).thenAnswer(
      (_) async => [
        _tracker(id: 'a', host: 'alpha.test'),
        _tracker(id: 'b', host: 'beta.test'),
      ],
    );

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);

    expect(find.byType(NullStatus), findsNothing);
    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(find.textContaining('beta.test'), findsWidgets);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('orders rows by newest creation time by default', (tester) async {
    when(core.getConnections).thenAnswer(
      (_) async => [
        _tracker(id: 'a', host: 'alpha.test', download: 100),
        _tracker(id: 'b', host: 'beta.test', upload: 300, download: 300),
        _tracker(
          id: 'c',
          host: 'gamma.test',
          download: 100,
          start: DateTime.utc(2026, 2),
        ),
      ],
    );

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);

    double topOf(String host) =>
        tester.getTopLeft(find.textContaining(host).first).dy;
    expect(topOf('gamma.test'), lessThan(topOf('beta.test')));
    expect(topOf('beta.test'), lessThan(topOf('alpha.test')));
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('keeps the empty state when core throws', (tester) async {
    when(core.getConnections).thenThrow(StateError('core down'));

    await pumpConnections(tester);

    expect(find.byType(NullStatus), findsOneWidget);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('stops polling once the view is disposed', (tester) async {
    when(core.getConnections).thenAnswer((_) async => const <TrackerInfo>[]);

    await pumpConnections(tester);
    await teardownView(tester);
    clearInteractions(core);

    await tester.pump(const Duration(seconds: 3));

    verifyNever(core.getConnections);
  });

  testWidgets('applies incremental delta updates and releases on dispose', (
    tester,
  ) async {
    var calls = 0;
    ConnectionsDeltaRequest? releaseRequest;
    when(() => core.getConnectionsDelta(any())).thenAnswer((invocation) async {
      final request =
          invocation.positionalArguments.single as ConnectionsDeltaRequest;
      if (request.release) {
        releaseRequest = request;
        return const ConnectionsDelta();
      }
      calls++;
      if (calls == 1) {
        return ConnectionsDelta(
          epoch: 7,
          full: true,
          total: 1,
          added: [_tracker(id: 'a', host: 'alpha.test', download: 100)],
        );
      }
      return const ConnectionsDelta(
        epoch: 7,
        full: false,
        total: 1,
        updates: [ConnectionCounterDelta(id: 'a', upload: 0, download: 2048)],
      );
    });

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);

    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(find.textContaining('2.00KB'), findsOneWidget);

    await teardownView(tester);

    expect(releaseRequest?.release, isTrue);
    expect(releaseRequest?.sessionId, isNotEmpty);
    verifyNever(core.getConnections);
  });
}
