import 'dart:convert';

import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/kernel.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

const _sharedState = SharedState(
  stopTip: 'stop',
  startTip: 'start',
  localNetworkTip: 'local',
  currentProfileName: 'profile',
  stopText: 'stopped',
  onlyStatisticsProxy: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    db.database = db.Database.memory();
  });

  tearDown(() async {
    await db.database.close();
  });

  group('version', () {
    test('defaults to 0 when never written', () async {
      expect(await preferences.getVersion(), 0);
    });

    test('round-trips a written version', () async {
      await preferences.setVersion(7);

      expect(await preferences.getVersion(), 7);
    });
  });

  group('config', () {
    test('getConfig returns null when nothing is stored', () async {
      expect(await preferences.getConfig(), isNull);
    });

    test('saveConfig then getConfig round-trips the model', () async {
      const config = Config(
        themeProps: defaultThemeProps,
        currentProfileId: 42,
        excludeSSIDs: ['home'],
      );

      expect(await preferences.saveConfig(config), isTrue);
      final restored = await preferences.getConfig();

      expect(restored, isNotNull);
      expect(restored!.currentProfileId, 42);
      expect(restored.excludeSSIDs, ['home']);
    });

    test('getConfigMap returns null for malformed JSON', () async {
      await db.database.kvSet(configKey, 'not-json');

      expect(await preferences.getConfigMap(), isNull);
    });

    test('getConfigMap returns null when the payload is not a map', () async {
      await db.database.kvSet(configKey, '123');

      expect(await preferences.getConfigMap(), isNull);
    });
  });

  group('clash config', () {
    test('getClashConfigMap returns null when nothing is stored', () async {
      expect(await preferences.getClashConfigMap(), isNull);
    });

    test('getClashConfigMap decodes a stored map', () async {
      await db.database.kvSet(clashConfigKey, json.encode({'mode': 'rule'}));

      expect(await preferences.getClashConfigMap(), {'mode': 'rule'});
    });

    test('getClashConfigMap returns null for malformed JSON', () async {
      await db.database.kvSet(clashConfigKey, '{oops');

      expect(await preferences.getClashConfigMap(), isNull);
    });

    test('clearClashConfig removes only the clash config entry', () async {
      await db.database.kvSet(clashConfigKey, json.encode({'mode': 'rule'}));
      await preferences.setVersion(3);

      await preferences.clearClashConfig();

      expect(await preferences.getClashConfigMap(), isNull);
      expect(await preferences.getVersion(), 3);
    });
  });

  test('saveShareState writes the encoded shared state', () async {
    await preferences.saveShareState(_sharedState);

    final raw = await db.database.kvGet('sharedState');
    expect(raw, isNotNull);
    expect(
      SharedState.fromJson(json.decode(raw!) as Map<String, Object?>),
      _sharedState,
    );
  });

  test('clearPreferences empties every stored key', () async {
    await preferences.setVersion(9);
    await preferences.saveConfig(const Config(themeProps: defaultThemeProps));

    await preferences.clearPreferences();

    expect(await preferences.getVersion(), 0);
    expect(await preferences.getConfig(), isNull);
  });

  test('isInit resolves true once database KV is available', () async {
    expect(await preferences.isInit, isTrue);
  });

  group('boot record', () {
    test('getBootRecord returns null when nothing is stored', () async {
      expect(await preferences.getBootRecord(), isNull);
    });

    test('saveBootRecord then getBootRecord round-trips the record', () async {
      const record = BootRecord(
        stage: BootStage.starting,
        profileId: 5,
        startedAt: 111,
        failureCount: 1,
        lastFailedProfileId: 4,
        handledExitAt: 99,
      );

      await preferences.saveBootRecord(record);

      expect(await preferences.getBootRecord(), record);
    });

    test('getBootRecord survives a corrupt entry', () async {
      await db.database.kvSet(bootRecordKey, 'not json');

      expect(await preferences.getBootRecord(), isNull);
    });
  });

  group('app access display filter', () {
    test('defaults to all without requesting repair when missing', () async {
      final result = await preferences.readAppAccessDisplayFilter();

      expect(result.filter, AppAccessDisplayFilter.all);
      expect(result.needsRepair, isFalse);
    });

    test('round-trips every value by overwriting one scalar key', () async {
      for (final filter in AppAccessDisplayFilter.values) {
        final saved = await preferences.setAppAccessDisplayFilter(filter);
        expect(saved, isTrue);
        expect(
          await db.database.kvGet(appAccessDisplayFilterKey),
          json.encode(filter.id),
        );

        final result = await preferences.readAppAccessDisplayFilter();
        expect(result.filter, filter);
        expect(result.needsRepair, isFalse);
      }

      final reset = await preferences.setAppAccessDisplayFilter(
        AppAccessDisplayFilter.all,
      );
      expect(reset, isTrue);
      expect(
        await db.database.kvGet(appAccessDisplayFilterKey),
        json.encode(AppAccessDisplayFilter.all.id),
      );
    });

    test('flags empty and corrupt values for repair to all', () async {
      const invalidRawValues = [
        '',
        '   ',
        '{broken',
        'direct',
        'null',
        '123',
        'true',
        '[]',
        '{}',
        '""',
        '"DIRECT"',
        '" direct "',
        '"direct,proxy"',
        '"unknown"',
        '\uFFFD\u0000乱码',
        '"乱码"',
      ];

      for (final raw in invalidRawValues) {
        await db.database.kvSet(appAccessDisplayFilterKey, raw);
        final result = await preferences.readAppAccessDisplayFilter();

        expect(result.filter, AppAccessDisplayFilter.all, reason: 'raw=$raw');
        expect(result.needsRepair, isTrue, reason: 'raw=$raw');
      }
    });

    test('matches only the selected access action', () {
      expect(AppAccessDisplayFilter.all.matches(null), isTrue);
      expect(
        AppAccessDisplayFilter.all.matches(AppAccessAction.direct),
        isTrue,
      );
      expect(AppAccessDisplayFilter.all.matches(AppAccessAction.proxy), isTrue);
      expect(
        AppAccessDisplayFilter.all.matches(AppAccessAction.reject),
        isTrue,
      );

      expect(AppAccessDisplayFilter.defaultAction.matches(null), isTrue);
      expect(
        AppAccessDisplayFilter.defaultAction.matches(AppAccessAction.direct),
        isFalse,
      );
      expect(
        AppAccessDisplayFilter.direct.matches(AppAccessAction.direct),
        isTrue,
      );
      expect(AppAccessDisplayFilter.direct.matches(null), isFalse);
      expect(
        AppAccessDisplayFilter.proxy.matches(AppAccessAction.proxy),
        isTrue,
      );
      expect(
        AppAccessDisplayFilter.reject.matches(AppAccessAction.reject),
        isTrue,
      );
      expect(
        AppAccessDisplayFilter.reject.matches(AppAccessAction.proxy),
        isFalse,
      );
    });

    test('tryParse accepts only exact enum ids', () {
      expect(
        AppAccessDisplayFilter.tryParse('all'),
        AppAccessDisplayFilter.all,
      );
      expect(
        AppAccessDisplayFilter.tryParse('defaultAction'),
        AppAccessDisplayFilter.defaultAction,
      );
      expect(
        AppAccessDisplayFilter.tryParse('direct'),
        AppAccessDisplayFilter.direct,
      );
      expect(
        AppAccessDisplayFilter.tryParse('proxy'),
        AppAccessDisplayFilter.proxy,
      );
      expect(
        AppAccessDisplayFilter.tryParse('reject'),
        AppAccessDisplayFilter.reject,
      );
      expect(AppAccessDisplayFilter.tryParse(null), isNull);
      expect(AppAccessDisplayFilter.tryParse(123), isNull);
      expect(AppAccessDisplayFilter.tryParse(''), isNull);
      expect(AppAccessDisplayFilter.tryParse('DIRECT'), isNull);
      expect(AppAccessDisplayFilter.tryParse('all,direct'), isNull);
    });
  });

  group('active kernel storage contract', () {
    tearDown(() {
      preferences.isAndroidOverride = null;
      preferences.androidKernelReader = null;
    });

    test('desktop reads and writes active_kernel through SQLite', () async {
      preferences.isAndroidOverride = () => false;

      expect(await preferences.getActiveKernel(), KernelKind.mihomo);
      expect(await preferences.setActiveKernel(KernelKind.concord), isTrue);
      expect(await preferences.getActiveKernel(), KernelKind.concord);
      expect(
        await db.database.kvGet(activeKernelPrefsKey),
        json.encode(KernelKind.concord.id),
      );
    });

    test(
      'android reads only native KernelSelector and ignores SQLite',
      () async {
        await db.database.kvSet(
          activeKernelPrefsKey,
          json.encode(KernelKind.mihomo.id),
        );
        preferences.isAndroidOverride = () => true;
        preferences.androidKernelReader = () async => KernelKind.concord;

        expect(await preferences.getActiveKernel(), KernelKind.concord);
        expect(await preferences.setActiveKernel(KernelKind.concord), isFalse);
        expect(
          await db.database.kvGet(activeKernelPrefsKey),
          json.encode(KernelKind.mihomo.id),
        );
      },
    );

    test(
      'android falls back to mihomo when native reader fails or returns null',
      () async {
        preferences.isAndroidOverride = () => true;
        preferences.androidKernelReader = () async => null;
        expect(await preferences.getActiveKernel(), KernelKind.mihomo);

        preferences.androidKernelReader = () async => throw StateError('boom');
        expect(await preferences.getActiveKernel(), KernelKind.mihomo);
      },
    );
  });
}
