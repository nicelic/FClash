import 'dart:async';

import 'package:fl_clash/common/live_polling.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/app_access.dart';
import 'package:fl_clash/providers/connection.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/page_activity.dart';
import 'package:fl_clash/views/dashboard/widgets/feed_card.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/page_activity.dart';
import 'package:fl_clash/widgets/side_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _TestPopupRoute extends PopupRoute<void> {
  _TestPopupRoute({this.barrierColor});

  @override
  final Color? barrierColor;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'test';

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return const SizedBox.shrink();
  }
}

TrackerInfo _tracker(String id, String process) {
  return TrackerInfo(
    id: id,
    start: DateTime.utc(2026),
    metadata: Metadata(
      network: 'tcp',
      host: 'example.com',
      destinationIP: '1.1.1.1',
      destinationPort: '443',
      process: process,
    ),
    chains: const ['Proxy'],
    rule: 'MATCH',
    rulePayload: '',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(const ProcessTrafficRequest());
    registerFallbackValue(const ConnectionsDeltaRequest(sessionId: 'test'));
  });

  group('route coverage policy', () {
    test('classifies pages, sheets, and dimmed popups as covering', () {
      expect(
        isCoveringRoute(
          MaterialPageRoute<void>(builder: (_) => const SizedBox()),
        ),
        isTrue,
      );
      expect(
        isCoveringRoute(
          ModalSideSheetRoute<void>(builder: (_) => const SizedBox()),
        ),
        isTrue,
      );
      expect(
        isCoveringRoute(_TestPopupRoute(barrierColor: Colors.black54)),
        isTrue,
      );
      expect(
        isCoveringRoute(_TestPopupRoute(barrierColor: Colors.transparent)),
        isFalse,
      );
      expect(isCoveringRoute(_TestPopupRoute(barrierColor: null)), isFalse);
    });
  });

  group('PageActivityRouteScope', () {
    testWidgets('hides underlying route under covering routes only', (
      tester,
    ) async {
      final observer = PageActivityObserver();
      addTearDown(observer.dispose);
      final navigatorKey = GlobalKey<NavigatorState>();
      bool? lastActive;
      bool? lastVisible;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: [observer],
          home: PageActivityRouteScope(
            child: Builder(
              builder: (context) {
                lastActive = PageActivityScope.isActiveOf(context);
                lastVisible = PageActivityScope.isRouteVisibleOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(lastActive, isTrue);
      expect(lastVisible, isTrue);

      unawaited(
        navigatorKey.currentState!.push(
          _TestPopupRoute(barrierColor: Colors.transparent),
        ),
      );
      await tester.pump();
      expect(lastActive, isTrue);
      expect(lastVisible, isTrue);

      navigatorKey.currentState!.pop();
      await tester.pump();

      unawaited(
        navigatorKey.currentState!.push(
          _TestPopupRoute(barrierColor: Colors.black54),
        ),
      );
      await tester.pump();
      expect(lastActive, isTrue);
      expect(lastVisible, isFalse);

      navigatorKey.currentState!.pop();
      await tester.pump();
      expect(lastActive, isTrue);
      expect(lastVisible, isTrue);

      unawaited(
        navigatorKey.currentState!.push(
          ModalSideSheetRoute<void>(builder: (_) => const SizedBox.shrink()),
        ),
      );
      await tester.pumpAndSettle();
      expect(lastActive, isTrue);
      expect(lastVisible, isFalse);

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(lastActive, isTrue);
      expect(lastVisible, isTrue);
    });

    testWidgets('propagates outer visibility through a nested navigator', (
      tester,
    ) async {
      final innerObserver = PageActivityObserver();
      addTearDown(innerObserver.dispose);
      bool? innerActive;
      bool? innerVisible;

      Widget buildApp({required bool isActive, required bool isRouteVisible}) {
        return MaterialApp(
          home: PageActivityScope(
            isActive: isActive,
            isRouteVisible: isRouteVisible,
            child: Navigator(
              observers: [innerObserver],
              pages: [
                MaterialPage<void>(
                  child: PageActivityRouteScope(
                    child: Builder(
                      builder: (context) {
                        innerActive = PageActivityScope.isActiveOf(context);
                        innerVisible = PageActivityScope.isRouteVisibleOf(
                          context,
                        );
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
              ],
              onDidRemovePage: (_) {},
            ),
          ),
        );
      }

      await tester.pumpWidget(buildApp(isActive: true, isRouteVisible: true));
      expect(innerActive, isTrue);
      expect(innerVisible, isTrue);

      await tester.pumpWidget(buildApp(isActive: true, isRouteVisible: false));
      expect(innerActive, isTrue);
      expect(innerVisible, isFalse);

      await tester.pumpWidget(buildApp(isActive: false, isRouteVisible: false));
      expect(innerActive, isFalse);
      expect(innerVisible, isFalse);
    });
  });

  group('ProcessTrafficStore activity', () {
    testWidgets('polls only when active and reclaims maps after delay', (
      tester,
    ) async {
      final core = _MockCoreHandlerInterface();
      final requests = <int>[];
      when(() => core.getProcessTraffic(any())).thenAnswer((invocation) async {
        final request =
            invocation.positionalArguments.single as ProcessTrafficRequest;
        requests.add(request.sinceRev);
        return const ProcessTrafficSnapshot(
          rev: 7,
          resetDays: 30,
          cycleStartMillis: 123,
          items: [ProcessTrafficItem(key: 'app', proxyDown: 100)],
        );
      });

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      try {
        final store = container.read(processTrafficProvider.notifier);
        final client = Object();

        store.attach(client, active: false, hibernate: true);
        await tester.pump();
        expect(requests, isEmpty);

        store.setClientActive(client, true, hibernate: false);
        await tester.pump();
        expect(requests, [0]);
        expect(container.read(processTrafficProvider).byKey, hasLength(1));

        store.setClientActive(client, false, hibernate: false);
        await tester.pump(backgroundReclaimDelay);
        expect(container.read(processTrafficProvider).byKey, hasLength(1));

        store.setClientActive(client, false, hibernate: true);
        await tester.pump(backgroundReclaimDelay - const Duration(seconds: 1));
        expect(container.read(processTrafficProvider).byKey, hasLength(1));
        expect(container.read(processTrafficProvider).rev, 7);

        store.setClientActive(client, true, hibernate: false);
        await tester.pump();
        expect(requests.last, 7);

        store.setClientActive(client, false, hibernate: true);
        await tester.pump(backgroundReclaimDelay);
        final reclaimed = container.read(processTrafficProvider);
        expect(reclaimed.byKey, isEmpty);
        expect(reclaimed.rev, 0);
        expect(reclaimed.resetDays, 30);
        expect(reclaimed.cycleStartMillis, 123);

        store.setClientActive(client, true, hibernate: false);
        await tester.pump();
        expect(requests.last, 0);
        expect(container.read(processTrafficProvider).byKey, hasLength(1));

        store.detach(client);
      } finally {
        container.dispose();
      }
    });
  });

  group('SeenProcessesStore activity', () {
    testWidgets('skips emitting while idle, flushes on wake, coalesces at 1s', (
      tester,
    ) async {
      final container = ProviderContainer();
      try {
        var notifications = 0;
        container.listen(seenProcessesProvider, (_, _) => notifications++);

        final store = container.read(seenProcessesProvider.notifier);
        store.recordTrackerInfo(_tracker('1', 'curl'));
        await tester.pump();
        expect(notifications, 0);

        final client = Object();
        store.attach(client, active: true);
        await tester.pump();
        expect(notifications, 1);
        expect(container.read(seenProcessesProvider), hasLength(1));

        store.recordTrackerInfo(_tracker('2', 'curl'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(notifications, 1);
        await tester.pump(const Duration(milliseconds: 500));
        expect(notifications, 2);

        store.detach(client);
      } finally {
        container.dispose();
      }
    });

    testWidgets(
      'backfills from traffic snapshots and suppresses cleared history until new traffic or cycle reset',
      (tester) async {
        final core = _MockCoreHandlerInterface();
        registerFallbackValue(const ProcessTrafficRequest());
        when(() => core.getProcessTraffic(any())).thenAnswer(
          (_) async => const ProcessTrafficSnapshot(
            rev: 1,
            cycleStartMillis: 1000,
            items: [
              ProcessTrafficItem(
                key: 'com.example.bg',
                proxyUp: 100,
                proxyDown: 200,
              ),
            ],
          ),
        );
        final container = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          ],
        );
        try {
          final seenStore = container.read(seenProcessesProvider.notifier);
          final trafficStore = container.read(processTrafficProvider.notifier);
          final client = Object();
          seenStore.attach(client, active: true);
          trafficStore.attach(client, active: true);
          await tester.pump();

          final entries = container.read(seenProcessesProvider);
          expect(entries, hasLength(1));
          expect(entries.single.process, 'com.example.bg');
          expect(entries.single.processPath, isEmpty);

          seenStore.clearUnconfigured(const {});
          trafficStore.detach(client);
          await tester.pump();
          expect(container.read(seenProcessesProvider), isEmpty);

          seenStore.syncFromTrafficSnapshot(
            const ProcessTrafficSnapshot(
              rev: 2,
              cycleStartMillis: 1000,
              items: [
                ProcessTrafficItem(
                  key: 'com.example.bg',
                  proxyUp: 100,
                  proxyDown: 200,
                ),
              ],
            ),
            isAndroid: true,
            isWindows: false,
          );
          await tester.pump();
          expect(container.read(seenProcessesProvider), isEmpty);

          seenStore.syncFromTrafficSnapshot(
            const ProcessTrafficSnapshot(
              rev: 3,
              cycleStartMillis: 1000,
              items: [
                ProcessTrafficItem(
                  key: 'com.example.bg',
                  proxyUp: 150,
                  proxyDown: 200,
                ),
              ],
            ),
            isAndroid: true,
            isWindows: false,
          );
          await tester.pump();
          expect(container.read(seenProcessesProvider), hasLength(1));

          seenStore.clearUnconfigured(const {});
          seenStore.syncFromTrafficSnapshot(
            const ProcessTrafficSnapshot(
              rev: 4,
              cycleStartMillis: 2000,
              items: [
                ProcessTrafficItem(
                  key: 'com.example.bg',
                  proxyUp: 10,
                  proxyDown: 20,
                ),
              ],
            ),
            isAndroid: true,
            isWindows: false,
          );
          await tester.pump();
          expect(container.read(seenProcessesProvider), hasLength(1));

          seenStore.detach(client);
        } finally {
          container.dispose();
        }
      },
    );
  });

  group('ConnectionStore hibernation', () {
    testWidgets('releases delta immediately and reclaims UI after delay', (
      tester,
    ) async {
      final core = _MockCoreHandlerInterface();
      var releases = 0;
      when(() => core.getConnectionsDelta(any())).thenAnswer((call) async {
        final request =
            call.positionalArguments.single as ConnectionsDeltaRequest;
        if (request.release) {
          releases++;
          return const ConnectionsDelta(epoch: 0);
        }
        return ConnectionsDelta(
          epoch: 1,
          full: true,
          total: 1,
          added: [_tracker('c1', 'curl')],
        );
      });

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      try {
        final store = container.read(connectionStoreProvider.notifier);
        final client = Object();

        store.attach(client, active: true);
        await tester.pump();
        expect(
          container.read(connectionStoreProvider).trackerInfos,
          hasLength(1),
        );

        store.setClientActive(client, false, hibernate: false);
        await tester.pump(backgroundReclaimDelay);
        expect(releases, 1);
        expect(
          container.read(connectionStoreProvider).trackerInfos,
          hasLength(1),
        );

        store.setClientActive(client, false, hibernate: true);
        await tester.pump(backgroundReclaimDelay - const Duration(seconds: 1));
        expect(
          container.read(connectionStoreProvider).trackerInfos,
          hasLength(1),
        );

        await tester.pump(const Duration(seconds: 1));
        expect(container.read(connectionStoreProvider).trackerInfos, isEmpty);

        store.detach(client);
      } finally {
        container.dispose();
      }
    });
  });

  group('dashboard activity widgets', () {
    testWidgets('ThrottledFeedCount freezes off route and catches up', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      Widget buildApp({required bool isRouteVisible}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: PageActivityScope(
              isActive: true,
              isRouteVisible: isRouteVisible,
              child: Scaffold(
                body: ThrottledFeedCount(provider: requestCountProvider),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildApp(isRouteVisible: false));
      container.read(requestCountProvider.notifier).value = 15;
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('0'), findsOneWidget);

      await tester.pumpWidget(buildApp(isRouteVisible: true));
      expect(find.text('15'), findsOneWidget);
    });

    testWidgets('ActiveValueBuilder freezes off route and catches up', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      Widget buildApp({required bool isRouteVisible}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: PageActivityScope(
              isActive: true,
              isRouteVisible: isRouteVisible,
              child: Scaffold(
                body: ActiveValueBuilder(
                  provider: runTimeProvider,
                  builder: (_, value) => Text('rt:${value ?? -1}'),
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildApp(isRouteVisible: false));
      container.read(runTimeProvider.notifier).value = 1000;
      await tester.pump();
      expect(find.text('rt:-1'), findsOneWidget);

      await tester.pumpWidget(buildApp(isRouteVisible: true));
      expect(find.text('rt:1000'), findsOneWidget);
    });

    testWidgets(
      'ActiveValueBuilder stays live on foreground visibility when opted in',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        Widget buildApp({
          required bool isRouteVisible,
          required bool isForegroundVisible,
        }) {
          return UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: PageActivityScope(
                isActive: true,
                isRouteVisible: isRouteVisible,
                isForegroundVisible: isForegroundVisible,
                child: Scaffold(
                  body: ActiveValueBuilder(
                    provider: runTimeProvider,
                    visibilityProvider: appForegroundVisibleProvider,
                    useForegroundVisibility: true,
                    builder: (_, value) => Text('rt:${value ?? -1}'),
                  ),
                ),
              ),
            ),
          );
        }

        container.read(appVisibleProvider.notifier).value = false;
        container.read(appForegroundVisibleProvider.notifier).setVisible(true);
        await tester.pumpWidget(
          buildApp(isRouteVisible: false, isForegroundVisible: true),
        );
        container.read(runTimeProvider.notifier).value = 2000;
        await tester.pump();
        expect(find.text('rt:2000'), findsOneWidget);

        container.read(appForegroundVisibleProvider.notifier).setVisible(false);
        await tester.pumpWidget(
          buildApp(isRouteVisible: false, isForegroundVisible: false),
        );
        container.read(runTimeProvider.notifier).value = 3000;
        await tester.pump();
        expect(find.text('rt:2000'), findsOneWidget);

        container.read(appForegroundVisibleProvider.notifier).setVisible(true);
        await tester.pumpWidget(
          buildApp(isRouteVisible: false, isForegroundVisible: true),
        );
        expect(find.text('rt:3000'), findsOneWidget);
      },
    );
  });
}
