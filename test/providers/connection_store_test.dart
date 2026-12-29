import 'package:fl_clash/common/live_polling.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/tracker_info_list.dart';
import 'package:fl_clash/features/connection/tracker_speed_ranker.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/connection.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _FakeClockConnectionStore extends ConnectionStore {
  Duration elapsed = Duration.zero;

  @override
  Duration readClockElapsed() => elapsed;
}

TrackerInfo _tracker({
  required String id,
  String host = 'example.com',
  int upload = 0,
  int download = 0,
  DateTime? start,
  List<String> chains = const ['DIRECT'],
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
      process: 'curl',
    ),
    chains: chains,
    rule: 'DOMAIN',
    rulePayload: host,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(const ConnectionsDeltaRequest(sessionId: 'test'));
  });

  group('live polling lifecycle policy', () {
    test('keeps polling while inactive only on Windows', () {
      expect(allowsLivePolling(null, isWindows: true), isTrue);
      expect(
        allowsLivePolling(AppLifecycleState.resumed, isWindows: true),
        isTrue,
      );
      expect(
        allowsLivePolling(AppLifecycleState.inactive, isWindows: true),
        isTrue,
      );
      expect(
        allowsLivePolling(AppLifecycleState.hidden, isWindows: true),
        isFalse,
      );
      expect(
        allowsLivePolling(AppLifecycleState.paused, isWindows: true),
        isFalse,
      );
      expect(
        allowsLivePolling(AppLifecycleState.detached, isWindows: true),
        isFalse,
      );

      expect(
        allowsLivePolling(AppLifecycleState.resumed, isWindows: false),
        isTrue,
      );
      expect(
        allowsLivePolling(AppLifecycleState.inactive, isWindows: false),
        isFalse,
      );
      expect(
        allowsLivePolling(AppLifecycleState.hidden, isWindows: false),
        isFalse,
      );
      expect(
        allowsLivePolling(AppLifecycleState.paused, isWindows: false),
        isFalse,
      );
    });

    test('reports focus strictly for null and resumed', () {
      expect(isWindowFocused(null), isTrue);
      expect(isWindowFocused(AppLifecycleState.resumed), isTrue);
      expect(isWindowFocused(AppLifecycleState.inactive), isFalse);
      expect(isWindowFocused(AppLifecycleState.hidden), isFalse);
      expect(isWindowFocused(AppLifecycleState.paused), isFalse);
    });
  });

  group('TrackerSpeedRanker', () {
    test('reuses unchanged instances and decays idle speed to zero', () {
      final ranker = TrackerSpeedRanker();
      final t0 = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final t1 = t0.add(const Duration(seconds: 1));
      final t2 = t1.add(const Duration(seconds: 1));
      final t3 = t2.add(const Duration(seconds: 1));

      final full = ranker.rankDelta(
        ConnectionsDelta(
          epoch: 1,
          full: true,
          total: 2,
          added: [
            _tracker(
              id: 'a',
              host: 'alpha.test',
              download: 100,
              start: t0.subtract(const Duration(seconds: 10)),
            ),
            _tracker(id: 'b', host: 'beta.test', download: 500, start: t0),
          ],
        ),
        t0,
      );
      expect(full.changed, isTrue);
      final idleB = full.trackerInfos.firstWhere((item) => item.id == 'b');

      final active = ranker.rankDelta(
        const ConnectionsDelta(
          epoch: 1,
          total: 2,
          updates: [ConnectionCounterDelta(id: 'a', upload: 0, download: 1124)],
        ),
        t1,
      );
      expect(active.changed, isTrue);
      final activeA = active.trackerInfos.firstWhere((item) => item.id == 'a');
      final stillB = active.trackerInfos.firstWhere((item) => item.id == 'b');
      expect(activeA.downloadSpeed, 1024);
      expect(identical(stillB, idleB), isTrue);

      final decayed = ranker.rankDelta(
        const ConnectionsDelta(epoch: 1, total: 2),
        t2,
      );
      expect(decayed.changed, isTrue);
      final decayedA = decayed.trackerInfos.firstWhere(
        (item) => item.id == 'a',
      );
      expect(decayedA.downloadSpeed, 0);
      expect(
        identical(
          decayed.trackerInfos.firstWhere((item) => item.id == 'b'),
          idleB,
        ),
        isTrue,
      );

      final unchanged = ranker.rankDelta(
        const ConnectionsDelta(epoch: 1, total: 2),
        t3,
      );
      expect(unchanged.changed, isFalse);
      expect(identical(unchanged.trackerInfos, decayed.trackerInfos), isTrue);

      final resorted = ranker.resort(ConnectionSortOrder.trafficDesc);
      expect(resorted.changed, isTrue);
      expect(resorted.trackerInfos.first.id, 'a');
      expect(identical(resorted.trackerInfos.first, decayedA), isTrue);

      ranker.clear();
      expect(ranker.isEmpty, isTrue);
    });

    test('handles closed and added entries in delta mode', () {
      final ranker = TrackerSpeedRanker();
      final t0 = DateTime.utc(2026);
      final t1 = t0.add(const Duration(seconds: 1));

      ranker.rankDelta(
        ConnectionsDelta(
          epoch: 1,
          full: true,
          total: 1,
          added: [_tracker(id: 'a', host: 'alpha.test')],
        ),
        t0,
      );

      final next = ranker.rankDelta(
        ConnectionsDelta(
          epoch: 1,
          total: 1,
          added: [_tracker(id: 'b', host: 'beta.test')],
          closed: const ['a'],
        ),
        t1,
      );
      expect(next.changed, isTrue);
      expect(next.trackerInfos.map((item) => item.id).toList(), ['b']);
    });

    test('rankFull skips publishing when nothing changed', () {
      final ranker = TrackerSpeedRanker();
      final t0 = DateTime.utc(2026);
      final t1 = t0.add(const Duration(seconds: 1));

      final first = ranker.rankFull([_tracker(id: 'a', download: 100)], t0);
      final second = ranker.rankFull([_tracker(id: 'a', download: 100)], t1);
      expect(first.changed, isTrue);
      expect(second.changed, isFalse);
      expect(identical(second.trackerInfos, first.trackerInfos), isTrue);
    });

    test('uses Core elapsedUs for delta speed calculation', () {
      final ranker = TrackerSpeedRanker();
      final t0 = DateTime.utc(2026);
      ranker.rankDelta(
        ConnectionsDelta(
          epoch: 1,
          full: true,
          total: 1,
          added: [_tracker(id: 'a', download: 100)],
        ),
        t0,
      );

      final next = ranker.rankDelta(
        const ConnectionsDelta(
          epoch: 1,
          total: 1,
          elapsedUs: 2000000,
          updates: [ConnectionCounterDelta(id: 'a', upload: 0, download: 2100)],
        ),
        t0.add(const Duration(seconds: 1)),
      );
      expect(next.trackerInfos.single.downloadSpeed, 1000);
    });

    test('rebaseline holds prior speed and resets sampling clock', () {
      final ranker = TrackerSpeedRanker();
      final t0 = DateTime.utc(2026);
      final t1 = t0.add(const Duration(seconds: 1));
      final tResume = t1.add(const Duration(seconds: 15));
      final tNext = tResume.add(const Duration(seconds: 1));

      ranker.rankDelta(
        ConnectionsDelta(
          epoch: 1,
          full: true,
          total: 1,
          added: [_tracker(id: 'a', download: 100)],
        ),
        t0,
      );
      final active = ranker.rankDelta(
        const ConnectionsDelta(
          epoch: 1,
          total: 1,
          elapsedUs: 1000000,
          updates: [ConnectionCounterDelta(id: 'a', upload: 0, download: 1100)],
        ),
        t1,
      );
      expect(active.trackerInfos.single.downloadSpeed, 1000);

      final resumed = ranker.rankDelta(
        ConnectionsDelta(
          epoch: 2,
          full: true,
          total: 2,
          added: [
            _tracker(id: 'a', download: 31100),
            _tracker(id: 'b', download: 500),
          ],
        ),
        tResume,
        rebaseline: true,
      );
      final resumedA = resumed.trackerInfos.firstWhere(
        (item) => item.id == 'a',
      );
      final resumedB = resumed.trackerInfos.firstWhere(
        (item) => item.id == 'b',
      );
      expect(resumedA.download, 31100);
      expect(resumedA.downloadSpeed, 1000);
      expect(resumedB.downloadSpeed, 0);

      final next = ranker.rankDelta(
        const ConnectionsDelta(
          epoch: 2,
          total: 2,
          elapsedUs: 1000000,
          updates: [
            ConnectionCounterDelta(id: 'a', upload: 0, download: 32600),
          ],
        ),
        tNext,
      );
      expect(
        next.trackerInfos.firstWhere((item) => item.id == 'a').downloadSpeed,
        1500,
      );
    });
  });

  group('TrackerInfoListController search cache', () {
    test('filters across counter updates and prunes removed ids', () {
      final controller = TrackerInfoListController();
      controller.search('ALPHA.TEST');
      final initial = _tracker(id: 'a', host: 'alpha.test', download: 10);
      controller.setTrackerInfos([initial]);
      expect(controller.filteredList.map((item) => item.id), ['a']);

      final updated = initial.copyWith(download: 999, downloadSpeed: 120);
      controller.setTrackerInfos([updated]);
      expect(controller.filteredList.single.download, 999);

      controller.setTrackerInfos([_tracker(id: 'b', host: 'beta.test')]);
      expect(controller.filteredList, isEmpty);
      controller.dispose();
    });
  });

  group('ConnectionStore delta lifecycle', () {
    test('carries epoch, skips unchanged state, and falls back', () async {
      final core = _MockCoreHandlerInterface();
      final requests = <ConnectionsDeltaRequest>[];
      var call = 0;
      Future<ConnectionsDelta?> answerDelta(Invocation invocation) async {
        final request =
            invocation.positionalArguments.single as ConnectionsDeltaRequest;
        requests.add(request);
        if (request.release) {
          return const ConnectionsDelta();
        }
        call++;
        if (call == 1) {
          return ConnectionsDelta(
            epoch: 9,
            full: true,
            total: 1,
            added: [_tracker(id: 'a', host: 'alpha.test')],
          );
        }
        return const ConnectionsDelta(epoch: 9, total: 1);
      }

      when(() => core.getConnectionsDelta(any())).thenAnswer(answerDelta);

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      addTearDown(container.dispose);

      var notifications = 0;
      container.listen(
        connectionStoreProvider.select((state) => state.trackerInfos),
        (_, _) => notifications++,
      );

      final client = Object();
      final store = container.read(connectionStoreProvider.notifier);
      store.attach(client, active: true);
      await pumpEventQueue();
      expect(notifications, 1);
      expect(requests.first.full, isTrue);

      await store.refresh();
      expect(notifications, 1);
      expect(requests[1].epoch, 9);
      expect(requests[1].full, isFalse);

      store.detach(client);
      await pumpEventQueue();
      expect(requests.last.release, isTrue);
    });

    test('falls back permanently when core returns not_implemented', () async {
      final core = _MockCoreHandlerInterface();
      when(() => core.getConnectionsDelta(any())).thenThrow(
        const CoreMethodException(
          code: 'not_implemented',
          message: 'unknown method',
        ),
      );
      when(
        () => core.getConnections(),
      ).thenAnswer((_) async => [_tracker(id: 'a', host: 'alpha.test')]);

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      addTearDown(container.dispose);

      final client = Object();
      final store = container.read(connectionStoreProvider.notifier);
      store.attach(client, active: true);
      await pumpEventQueue();
      await store.refresh();

      verify(() => core.getConnectionsDelta(any())).called(1);
      verify(() => core.getConnections()).called(2);
      store.detach(client);
    });

    test('resets delta epoch when getConnectionsDelta returns null', () async {
      final core = _MockCoreHandlerInterface();
      final requests = <ConnectionsDeltaRequest>[];
      var call = 0;
      when(() => core.getConnectionsDelta(any())).thenAnswer((
        invocation,
      ) async {
        final request =
            invocation.positionalArguments.single as ConnectionsDeltaRequest;
        requests.add(request);
        if (request.release) {
          return const ConnectionsDelta();
        }
        call++;
        if (call == 1) {
          return ConnectionsDelta(
            epoch: 5,
            full: true,
            total: 1,
            added: [_tracker(id: 'a')],
          );
        }
        if (call == 2) {
          return null;
        }
        return ConnectionsDelta(
          epoch: 6,
          full: true,
          total: 1,
          added: [_tracker(id: 'a')],
        );
      });

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      addTearDown(container.dispose);

      final client = Object();
      final store = container.read(connectionStoreProvider.notifier);
      store.attach(client, active: true);
      await pumpEventQueue();
      await store.refresh();
      await store.refresh();

      expect(requests[0].full, isTrue);
      expect(requests[1].epoch, 5);
      expect(requests[1].full, isFalse);
      expect(requests[2].epoch, 0);
      expect(requests[2].full, isTrue);
      store.detach(client);
    });

    testWidgets(
      'keeps 1s polling while desktop inactive, rebaselines, and cools down '
      'rapid resume',
      (tester) async {
        final core = _MockCoreHandlerInterface();
        final fakeStore = _FakeClockConnectionStore();
        final dataRequests = <ConnectionsDeltaRequest>[];
        var call = 0;

        when(() => core.getConnectionsDelta(any())).thenAnswer((
          invocation,
        ) async {
          final req =
              invocation.positionalArguments.single as ConnectionsDeltaRequest;
          if (req.release) {
            return const ConnectionsDelta();
          }
          dataRequests.add(req);
          call++;
          return switch (call) {
            1 => ConnectionsDelta(
              epoch: 1,
              full: true,
              total: 1,
              added: [_tracker(id: 'a', download: 0)],
            ),
            2 => const ConnectionsDelta(
              epoch: 1,
              total: 1,
              elapsedUs: 1000000,
              updates: [
                ConnectionCounterDelta(id: 'a', upload: 0, download: 1000),
              ],
            ),
            3 => ConnectionsDelta(
              epoch: 2,
              full: true,
              total: 1,
              added: [_tracker(id: 'a', download: 31000)],
            ),
            4 => const ConnectionsDelta(
              epoch: 2,
              total: 1,
              elapsedUs: 1000000,
              updates: [
                ConnectionCounterDelta(id: 'a', upload: 0, download: 32500),
              ],
            ),
            _ => ConnectionsDelta(
              epoch: 3,
              full: true,
              total: 1,
              added: [_tracker(id: 'a', download: 33000)],
            ),
          };
        });

        final container = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            connectionStoreProvider.overrideWith(() => fakeStore),
          ],
        );
        try {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          final client = Object();
          final store = container.read(connectionStoreProvider.notifier);
          store.attach(client, active: true);
          await tester.pump();
          expect(dataRequests, hasLength(1));

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          expect(container.read(connectionStoreProvider).isFocused, isFalse);

          fakeStore.elapsed = const Duration(seconds: 1);
          await tester.pump(const Duration(seconds: 1));
          expect(dataRequests, hasLength(2));
          expect(
            container
                .read(connectionStoreProvider)
                .trackerInfos
                .single
                .downloadSpeed,
            1000,
          );

          store.setClientActive(client, false, hibernate: true);
          await tester.pump();
          fakeStore.elapsed = const Duration(seconds: 16);
          await tester.pump(const Duration(seconds: 15));
          expect(
            container.read(connectionStoreProvider).trackerInfos,
            hasLength(1),
          );

          store.setClientActive(client, true, hibernate: false);
          await tester.pump();
          expect(dataRequests, hasLength(3));
          expect(dataRequests.last.full, isTrue);
          final resumed = container
              .read(connectionStoreProvider)
              .trackerInfos
              .single;
          expect(resumed.download, 31000);
          expect(resumed.downloadSpeed, 1000);

          fakeStore.elapsed = const Duration(seconds: 17);
          await tester.pump(const Duration(seconds: 1));
          expect(dataRequests, hasLength(4));
          expect(
            container
                .read(connectionStoreProvider)
                .trackerInfos
                .single
                .downloadSpeed,
            1500,
          );

          store.setClientActive(client, false, hibernate: true);
          fakeStore.elapsed = const Duration(milliseconds: 17300);
          await tester.pump(const Duration(milliseconds: 300));
          store.setClientActive(client, true, hibernate: false);
          await tester.pump();
          expect(dataRequests, hasLength(4));

          await store.refresh();
          expect(dataRequests, hasLength(5));

          store.detach(client);
        } finally {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          container.dispose();
        }
      },
    );
  });
}
