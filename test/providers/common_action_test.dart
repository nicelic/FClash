import 'dart:async';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

class MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _ClockCommonAction extends CommonAction {
  _ClockCommonAction(this._nowMicros);

  final int Function() _nowMicros;

  @override
  int readTrafficClockMicros() => _nowMicros();
}

const runningVersion = '0.8.96';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockCoreHandlerInterface core;

  setUpAll(() {
    core = MockCoreHandlerInterface();
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: runningVersion,
      buildNumber: '1',
    );
  });

  setUp(() => reset(core));

  ProviderContainer buildContainer({int Function()? nowMicros}) {
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        if (nowMicros != null)
          commonActionProvider.overrideWith(
            () => _ClockCommonAction(nowMicros),
          ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('CommonAction.updateMode', () {
    test('advances through every mode and wraps back to the first', () {
      final container = buildContainer();
      final action = container.read(commonActionProvider.notifier);
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(mode: Mode.values.first));

      final seen = <Mode>[container.read(patchClashConfigProvider).mode];
      for (var i = 0; i < Mode.values.length; i++) {
        action.updateMode();
        seen.add(container.read(patchClashConfigProvider).mode);
      }

      expect(seen.sublist(0, Mode.values.length), Mode.values);
      expect(seen.last, Mode.values.first, reason: 'wraps after the last mode');
    });
  });

  group('CommonAction.updateSpeedStatistics', () {
    test('toggles the tray title flag both ways', () {
      final container = buildContainer();
      final action = container.read(commonActionProvider.notifier);
      final initial = container.read(appSettingProvider).showTrayTitle;

      action.updateSpeedStatistics();
      expect(container.read(appSettingProvider).showTrayTitle, !initial);

      action.updateSpeedStatistics();
      expect(container.read(appSettingProvider).showTrayTitle, initial);
    });
  });

  group('TrafficSpeedSampler', () {
    test('baselines, derives delta speed, and guards edge intervals', () {
      var nowMicros = 1000000;
      final sampler = TrafficSpeedSampler(nowMicros: () => nowMicros);

      expect(
        sampler.sample(
          const Traffic(up: 1000, down: 2000),
          onlyStatisticsProxy: false,
        ),
        isNull,
      );

      nowMicros += 100000;
      expect(
        sampler.sample(
          const Traffic(up: 2000, down: 3000),
          onlyStatisticsProxy: false,
        ),
        isNull,
      );

      nowMicros += 900000;
      expect(
        sampler.sample(
          const Traffic(up: 2000, down: 4000),
          onlyStatisticsProxy: false,
        ),
        const Traffic(up: 1000, down: 2000),
      );

      nowMicros += 2000000;
      expect(
        sampler.sample(
          const Traffic(up: 3000, down: 6000),
          onlyStatisticsProxy: false,
        ),
        const Traffic(up: 500, down: 1000),
      );

      nowMicros += 1000000;
      expect(
        sampler.sample(
          const Traffic(up: 100, down: 200),
          onlyStatisticsProxy: false,
        ),
        const Traffic(),
      );

      nowMicros += 11000000;
      expect(
        sampler.sample(
          const Traffic(up: 5000, down: 9000),
          onlyStatisticsProxy: false,
        ),
        const Traffic(),
      );

      nowMicros += 1000000;
      expect(
        sampler.sample(
          const Traffic(up: 7000, down: 11000),
          onlyStatisticsProxy: true,
        ),
        isNull,
      );

      sampler.reset();
      nowMicros += 1000000;
      expect(
        sampler.sample(
          const Traffic(up: 9000, down: 13000),
          onlyStatisticsProxy: true,
        ),
        isNull,
      );
    });
  });

  group('CommonAction.updateTraffic', () {
    test('records running total and derives speed from total deltas', () async {
      var nowMicros = 1000000;
      final container = buildContainer(nowMicros: () => nowMicros);
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(onlyStatisticsProxy: true));
      when(
        () => core.getTotalTraffic(true, timeout: const Duration(seconds: 3)),
      ).thenAnswer((_) async => const Traffic(up: 100, down: 200));

      await container.read(commonActionProvider.notifier).updateTraffic();

      expect(container.read(trafficsProvider).list, isEmpty);
      expect(
        container.read(totalTrafficProvider),
        const Traffic(up: 100, down: 200),
      );

      nowMicros += 1000000;
      when(
        () => core.getTotalTraffic(true, timeout: const Duration(seconds: 3)),
      ).thenAnswer((_) async => const Traffic(up: 1124, down: 2248));

      await container.read(commonActionProvider.notifier).updateTraffic();

      expect(container.read(trafficsProvider).list.last.up, 1024);
      expect(container.read(trafficsProvider).list.last.down, 2048);
      expect(
        container.read(totalTrafficProvider),
        const Traffic(up: 1124, down: 2248),
      );
      verify(
        () => core.getTotalTraffic(true, timeout: const Duration(seconds: 3)),
      ).called(2);
      verifyNever(() => core.getTraffic(any()));
    });

    test('keeps state and baseline unchanged when core returns null', () async {
      var nowMicros = 1000000;
      final container = buildContainer(nowMicros: () => nowMicros);
      final action = container.read(commonActionProvider.notifier);
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) async => const Traffic(up: 1000, down: 2000));
      await action.updateTraffic();

      nowMicros += 1000000;
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) async => null);
      await action.updateTraffic();
      expect(
        container.read(totalTrafficProvider),
        const Traffic(up: 1000, down: 2000),
      );
      expect(container.read(trafficsProvider).list, isEmpty);

      nowMicros += 1000000;
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) async => const Traffic(up: 3000, down: 6000));
      await action.updateTraffic();
      expect(container.read(trafficsProvider).list.last.up, 1000);
      expect(container.read(trafficsProvider).list.last.down, 2000);
    });

    test('swallows a core failure and keeps state unchanged', () async {
      final container = buildContainer();
      final before = container.read(totalTrafficProvider);
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenThrow(StateError('core down'));

      await expectLater(
        container.read(commonActionProvider.notifier).updateTraffic(),
        completes,
      );
      expect(container.read(totalTrafficProvider), before);
      expect(container.read(trafficsProvider).list, isEmpty);
    });

    test('resetTrafficSampler re-baselines the next sample', () async {
      var nowMicros = 1000000;
      final container = buildContainer(nowMicros: () => nowMicros);
      final action = container.read(commonActionProvider.notifier);
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) async => const Traffic(up: 1000, down: 2000));

      await action.updateTraffic();
      action.resetTrafficSampler();

      nowMicros += 1000000;
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) async => const Traffic(up: 5000, down: 9000));

      await action.updateTraffic();
      expect(container.read(trafficsProvider).list, isEmpty);
      expect(
        container.read(totalTrafficProvider),
        const Traffic(up: 5000, down: 9000),
      );
    });

    test('ignores an in-flight response invalidated by reset', () async {
      final container = buildContainer();
      final completer = Completer<Traffic>();
      final action = container.read(commonActionProvider.notifier);
      when(
        () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((_) => completer.future);

      final pending = action.updateTraffic();
      action.resetTrafficSampler();
      completer.complete(const Traffic(up: 9000, down: 12000));
      await pending;

      expect(container.read(totalTrafficProvider), const Traffic());
      expect(container.read(trafficsProvider).list, isEmpty);
    });

    test(
      'drops concurrent in-flight updates while one is in progress',
      () async {
        final container = buildContainer();
        final completer = Completer<Traffic>();
        when(
          () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
        ).thenAnswer((_) => completer.future);

        final first = container
            .read(commonActionProvider.notifier)
            .updateTraffic();
        final second = container
            .read(commonActionProvider.notifier)
            .updateTraffic();

        await expectLater(second, completes);
        completer.complete(const Traffic(up: 5, down: 10));
        await first;

        verify(
          () => core.getTotalTraffic(any(), timeout: any(named: 'timeout')),
        ).called(1);
      },
    );
  });

  group('CommonAction.autoCheckUpdate', () {
    test('returns without a network call when the setting is off', () async {
      final container = buildContainer();
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoCheckUpdate: false));

      await expectLater(
        container.read(commonActionProvider.notifier).autoCheckUpdate(),
        completion(isFalse),
      );
    });
  });
}
