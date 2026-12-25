import 'dart:async';

import 'package:fl_clash/common/auto_update.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  @override
  void cancel() {
    cancelled = true;
  }

  @override
  bool get isActive => !cancelled && !fired;

  @override
  int get tick => fired ? 1 : 0;

  void fire() {
    if (!isActive) {
      return;
    }
    fired = true;
    callback();
  }
}

void main() {
  group('computeNextAutoUpdateDelay', () {
    final now = DateTime.utc(2026, 12, 26, 12);

    test('returns zero when never updated', () {
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: null,
        interval: const Duration(minutes: 10),
      );
      expect(delay, Duration.zero);
    });

    test('returns remaining duration based on last success timestamp', () {
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: now.subtract(const Duration(minutes: 6)),
        interval: const Duration(minutes: 10),
      );
      expect(delay, const Duration(minutes: 4));
    });

    test('returns zero when overdue across app restarts', () {
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: now.subtract(const Duration(hours: 12)),
        interval: const Duration(minutes: 10),
      );
      expect(delay, Duration.zero);
    });

    test('uses persisted lastCheckedAt when newer than file mtime', () {
      final checked = now.subtract(const Duration(minutes: 2));
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: now.subtract(const Duration(days: 3)),
        interval: const Duration(hours: 1),
        entry: AutoUpdateEntry(
          lastCheckedAtSec: checked.millisecondsSinceEpoch ~/ 1000,
        ),
        requireSuccessTimestamp: true,
      );
      expect(delay, const Duration(minutes: 58));
    });

    test('treats missing required file as due unless in backoff', () {
      final due = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: null,
        interval: const Duration(hours: 24),
        entry: AutoUpdateEntry(
          lastCheckedAtSec:
              now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch ~/
              1000,
        ),
        requireSuccessTimestamp: true,
      );
      expect(due, Duration.zero);

      final backoff = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: null,
        interval: const Duration(hours: 24),
        entry: AutoUpdateEntry(
          nextRetryAtSec:
              now.add(const Duration(minutes: 2)).millisecondsSinceEpoch ~/
              1000,
          failCount: 1,
        ),
        requireSuccessTimestamp: true,
      );
      expect(backoff, const Duration(minutes: 2));
    });

    test('re-anchors backward clock jump to interval', () {
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: now.add(const Duration(days: 2)),
        interval: const Duration(hours: 6),
      );
      expect(delay, const Duration(hours: 6));
    });

    test('clamps wakeup delay to max wakeup slice', () {
      expect(
        clampAutoUpdateWakeup(const Duration(hours: 24)),
        autoUpdateMaxWakeupDelay,
      );
      expect(
        clampAutoUpdateWakeup(const Duration(minutes: 10)),
        const Duration(minutes: 10),
      );
      expect(
        clampAutoUpdateWakeup(const Duration(seconds: -5)),
        Duration.zero,
      );
    });
  });

  group('AutoUpdateStateStore', () {
    test(
      'persists success, failure backoff, pruning, and reloads cleanly',
      () async {
        Map<String, Object?> disk = {
          'profile_stale': {'failCount': 2},
        };
        var saves = 0;
        final store = AutoUpdateStateStore(
          load: () async => disk,
          save: (snapshot) async {
            saves++;
            disk = Map<String, Object?>.from(snapshot);
          },
          saveDebounce: const Duration(hours: 1),
        );
        final now = DateTime.utc(2026, 12, 26, 12);

        await store.ensureLoaded();
        await store.prunePrefix('profile_', {'profile_1'});
        await store.recordFailure('profile_1', now);
        await store.recordFailure('profile_1', now);
        await store.flush();

        expect(saves, 1);
        expect(disk.containsKey('profile_stale'), isFalse);
        final failed = store.entryFor('profile_1');
        expect(failed?.failCount, 2);
        expect(
          failed?.nextRetryAtSec,
          now.add(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000,
        );

        final reloaded = AutoUpdateStateStore(
          load: () async => disk,
          save: (snapshot) async {
            disk = Map<String, Object?>.from(snapshot);
          },
        );
        await reloaded.ensureLoaded();
        expect(reloaded.entryFor('profile_1'), failed);

        await reloaded.recordSuccess(
          'profile_1',
          now.add(const Duration(hours: 1)),
        );
        await reloaded.flush();
        expect(reloaded.entryFor('profile_1')?.failCount, 0);
        expect(reloaded.entryFor('profile_1')?.nextRetryAtSec, isNull);
      },
    );

    test(
      'tolerates corrupt entries and retries flush after save error',
      () async {
        var shouldFail = true;
        Map<String, Object?> saved = {};
        final store = AutoUpdateStateStore(
          load: () async => {'bad': 'not-a-map', 'empty': <String, Object?>{}},
          save: (snapshot) async {
            if (shouldFail) {
              throw StateError('disk full');
            }
            saved = snapshot;
          },
          saveDebounce: const Duration(hours: 1),
        );
        final now = DateTime.utc(2026, 12, 26, 12);

        await store.recordSuccess('script_1', now);
        await store.flush();
        expect(saved, isEmpty);

        shouldFail = false;
        await store.flush();
        expect(saved.containsKey('script_1'), isTrue);
      },
    );
  });

  group('AutoUpdateScheduler', () {
    test(
      'schedules exact dynamic delay and stays idle when disabled',
      () async {
        var now = DateTime.utc(2026, 12, 26, 12);
        final timers = <_FakeTimer>[];
        var profileRuns = 0;
        var resourceRuns = 0;
        var invalidated = 0;
        Duration? nextProfile = const Duration(minutes: 10);
        Duration? nextResource = const Duration(hours: 2);

        final scheduler = AutoUpdateScheduler(
          now: () => now,
          createTimer: (duration, callback) {
            final timer = _FakeTimer(duration, callback);
            timers.add(timer);
            return timer;
          },
          runDueProfiles: () async {
            profileRuns++;
            return nextProfile;
          },
          runDueResources: () async {
            resourceRuns++;
            return nextResource;
          },
          onInvalidateResources: () {
            invalidated++;
          },
        );

        scheduler.start();
        expect(timers.single.duration, Duration.zero);

        timers.last.fire();
        await Future<void>.delayed(Duration.zero);
        expect(profileRuns, 1);
        expect(resourceRuns, 1);
        expect(timers.last.duration, const Duration(minutes: 10));

        now = now.add(const Duration(seconds: 5));
        scheduler.onResumed();
        expect(invalidated, 1);
        expect(timers.last.duration, Duration.zero);

        now = now.add(const Duration(seconds: 2));
        scheduler.onResumed();
        expect(invalidated, 1);

        nextProfile = null;
        nextResource = null;
        final beforeCount = timers.length;
        timers.last.fire();
        await Future<void>.delayed(Duration.zero);
        expect(timers.length, beforeCount);

        scheduler.dispose();
      },
    );

    test('coalesces reschedule requested while a cycle is running', () async {
      final timers = <_FakeTimer>[];
      final completer = Completer<void>();
      var runs = 0;

      final scheduler = AutoUpdateScheduler(
        createTimer: (duration, callback) {
          final timer = _FakeTimer(duration, callback);
          timers.add(timer);
          return timer;
        },
        runDueProfiles: () async {
          runs++;
          if (runs == 1) {
            await completer.future;
          }
          return const Duration(hours: 1);
        },
        runDueResources: () async => null,
      );

      scheduler.start();
      timers.last.fire();
      scheduler.reschedule(delay: Duration.zero);
      scheduler.reschedule(delay: Duration.zero);
      completer.complete();
      await Future<void>.delayed(Duration.zero);

      expect(timers.last.duration, const Duration(milliseconds: 300));
      timers.last.fire();
      await Future<void>.delayed(Duration.zero);
      expect(runs, 2);
      expect(timers.last.duration, autoUpdateMaxWakeupDelay);

      scheduler.dispose();
    });
  });
}
