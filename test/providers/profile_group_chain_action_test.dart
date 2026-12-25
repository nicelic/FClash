import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yaml/yaml.dart';

import '../helpers/test_profiles.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late _MockCoreHandlerInterface core;
  late db.Database testDatabase;

  setUpAll(() async {
    await AppLocalizations.load(const Locale('en'));
    home = Directory.systemTemp.createTempSync('flclash-group-chain-');
    AppPath.supportDirectory = () async => home;
    AppPath.temporaryDirectory = () async => home;
    AppPath.cacheDirectory = () async => home;
    AppPath.downloadDirectory = () async => home;
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() {
    core = _MockCoreHandlerInterface();
    when(() => core.validateConfig(any())).thenAnswer((_) async => '');
    when(() => core.clearEffect(any())).thenAnswer((_) async => '');
    testDatabase = db.Database(NativeDatabase.memory());
    db.database = testDatabase;
  });

  tearDown(() async {
    await testDatabase.close();
  });

  ProviderContainer buildContainer(List<Profile> profiles) {
    final container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        profilesProvider.overrideWith(() => TestProfiles(profiles)),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('saveProxyChain and deleteProxyChain', () {
    test('trims names, computes DB order, renames, and cleans up', () async {
      const profile = Profile(
        id: 100,
        label: 'Main',
        autoUpdateDuration: defaultUpdateDuration,
        currentGroupName: 'Old',
        selectedMap: {'Selector': 'Old', 'Old': 'n1', 'Other': 'DIRECT'},
        unfoldSet: {'Old', 'Selector'},
      );
      await testDatabase.profilesDao.putAll([profile.toCompanion(0)]);
      final container = buildContainer([profile]);
      final action = container.read(profilesActionProvider.notifier);

      await action.saveProxyChain(
        const ProxyChain(
          id: 1,
          profileId: 100,
          name: '  Old  ',
          relayNodes: [' r1 '],
          landingNodes: [' l1 '],
        ),
      );
      await action.saveProxyChain(
        const ProxyChain(
          id: 2,
          profileId: 100,
          name: 'Second',
          relayNodes: ['r1'],
          landingNodes: ['l1'],
        ),
      );

      var rows = await testDatabase.proxyChainsDao.query(100).get();
      expect(rows.map((e) => (e.name, e.order)), [('Old', 0), ('Second', 1)]);
      expect(rows.first.relayNodes, ['r1']);
      expect(rows.first.landingNodes, ['l1']);

      await action.saveProxyChain(
        rows.first.copyWith(name: '  Renamed  '),
        previousName: 'Old',
      );
      final renamedProfile = container.read(profilesProvider).single;
      expect(renamedProfile.currentGroupName, 'Renamed');
      expect(renamedProfile.selectedMap['Selector'], 'Renamed');
      expect(renamedProfile.selectedMap['Renamed'], 'n1');
      expect(renamedProfile.unfoldSet, {'Renamed', 'Selector'});

      await action.deleteProxyChain(rows.first.copyWith(name: 'Renamed'));
      rows = await testDatabase.proxyChainsDao.query(100).get();
      expect(rows.map((e) => e.id), [2]);
      final cleanedProfile = container.read(profilesProvider).single;
      expect(cleanedProfile.currentGroupName, isNull);
      expect(cleanedProfile.selectedMap, {'Other': 'DIRECT'});
      expect(cleanedProfile.unfoldSet, {'Selector'});
    });

    test('rejects empty, reserved, derived, and duplicate names', () async {
      const profile = Profile(
        id: 101,
        label: 'Main',
        autoUpdateDuration: defaultUpdateDuration,
      );
      await testDatabase.profilesDao.putAll([profile.toCompanion(0)]);
      final container = buildContainer([profile]);
      final action = container.read(profilesActionProvider.notifier);

      await action.saveProxyChain(
        const ProxyChain(
          id: 1,
          profileId: 101,
          name: 'Existing',
          relayNodes: ['r1'],
          landingNodes: ['l1'],
        ),
      );

      for (final bad in [
        '   ',
        'DIRECT',
        'GLOBAL',
        '${proxyChainDerivedPrefix}abc',
        ' Existing ',
      ]) {
        await expectLater(
          action.saveProxyChain(
            ProxyChain(
              id: 2,
              profileId: 101,
              name: bad,
              relayNodes: const ['r1'],
              landingNodes: const ['l1'],
            ),
          ),
          throwsA(isA<MessageException>()),
        );
      }
    });
  });

  group('group lifecycle safety', () {
    test('rebuilds missing group file with stable member tags', () async {
      const mainMember = ProfileGroupMember(
        id: 11,
        kind: GroupMemberKind.file,
        label: 'main.yaml',
      );
      const subMember = ProfileGroupMember(
        id: 22,
        kind: GroupMemberKind.file,
        label: 'sub.yaml',
      );
      const group = Profile(
        id: 200,
        type: ProfileType.group,
        label: '分组-G',
        autoUpdateDuration: defaultUpdateDuration,
        groupMembers: [mainMember, subMember],
      );
      final mainPath = await appPath.getGroupMemberPath(200, 11);
      final subPath = await appPath.getGroupMemberPath(200, 22);
      await File(mainPath).writeAsStringAtomically('proxies: []');
      await File(subPath).writeAsStringAtomically('proxies: []');
      when(() => core.getConfig(mainPath)).thenAnswer(
        (_) async => {
          'proxies': [
            {'name': 'HK', 'type': 'ss', 'server': 'm', 'port': 443},
          ],
          'proxy-groups': [
            {
              'name': 'Proxy',
              'type': 'select',
              'proxies': ['HK'],
            },
          ],
          'rule': <String>[],
        },
      );
      when(() => core.getConfig(subPath)).thenAnswer(
        (_) async => {
          'proxies': [
            {'name': 'HK', 'type': 'ss', 'server': 's', 'port': 443},
          ],
          'rule': <String>[],
        },
      );
      final container = buildContainer([group]);
      final rebuilt = await container
          .read(profilesActionProvider.notifier)
          .ensureGroupConfigFile(group);
      expect(rebuilt, isNotNull);
      final mergedFile = await group.file;
      expect(mergedFile.existsSync(), isTrue);
      final doc = loadYaml(await mergedFile.readAsString()) as Map;
      final names = [
        for (final p in doc['proxies'] as List) (p as Map)['name'],
      ];
      expect(names, ['HK', 'HK-${groupMemberTag(22)}']);
    });

    test('keeps removed member cache when rebuild validation fails', () async {
      const mainMember = ProfileGroupMember(
        id: 31,
        kind: GroupMemberKind.file,
        label: 'main.yaml',
      );
      const subMember = ProfileGroupMember(
        id: 32,
        kind: GroupMemberKind.url,
        url: 'https://sub.example/list',
      );
      const group = Profile(
        id: 201,
        type: ProfileType.group,
        label: '分组-Keep',
        autoUpdate: true,
        autoUpdateDuration: defaultUpdateDuration,
        groupMembers: [mainMember, subMember],
      );
      final mainPath = await appPath.getGroupMemberPath(201, 31);
      final subPath = await appPath.getGroupMemberPath(201, 32);
      await File(mainPath).writeAsStringAtomically('proxies: []');
      await File(subPath).writeAsStringAtomically('proxies: []');
      when(() => core.getConfig(mainPath)).thenAnswer(
        (_) async => {
          'proxies': [
            {'name': 'HK', 'type': 'ss', 'server': 'm', 'port': 443},
          ],
          'rule': <String>[],
        },
      );
      when(
        () => core.validateConfig(any()),
      ).thenAnswer((_) async => 'invalid yaml');
      final container = buildContainer([group]);
      await expectLater(
        container
            .read(profilesActionProvider.notifier)
            .removeGroupMember(group, 32),
        throwsA(isA<MessageException>()),
      );
      expect(File(subPath).existsSync(), isTrue);

      when(() => core.validateConfig(any())).thenAnswer((_) async => '');
      await container
          .read(profilesActionProvider.notifier)
          .removeGroupMember(group, 32);
      expect(File(subPath).existsSync(), isFalse);
      final updated = container.read(profilesProvider).single;
      expect(updated.groupMembers.map((m) => m.id), [31]);
      expect(updated.autoUpdate, isFalse);
    });

    test(
      'serializes delete behind group rebuild without resurrection',
      () async {
        const mainMember = ProfileGroupMember(
          id: 41,
          kind: GroupMemberKind.file,
          label: 'main.yaml',
        );
        const subMember = ProfileGroupMember(
          id: 42,
          kind: GroupMemberKind.file,
          label: 'sub.yaml',
        );
        const group = Profile(
          id: 202,
          type: ProfileType.group,
          label: '分组-Race',
          autoUpdateDuration: defaultUpdateDuration,
          groupMembers: [mainMember, subMember],
        );
        final mainPath = await appPath.getGroupMemberPath(202, 41);
        final subPath = await appPath.getGroupMemberPath(202, 42);
        await File(mainPath).writeAsStringAtomically('proxies: []');
        await File(subPath).writeAsStringAtomically('proxies: []');
        final gate = Completer<Map<String, dynamic>>();
        when(() => core.getConfig(mainPath)).thenAnswer((_) => gate.future);
        final container = buildContainer([group]);
        final action = container.read(profilesActionProvider.notifier);

        final removeFuture = action.removeGroupMember(group, 42);
        final deleteFuture = action.deleteProfile(202);
        gate.complete({
          'proxies': [
            {'name': 'HK', 'type': 'ss', 'server': 'm', 'port': 443},
          ],
          'rule': <String>[],
        });
        await Future.wait([removeFuture, deleteFuture]);

        expect(container.read(profilesProvider), isEmpty);
        expect(
          Directory(await appPath.getGroupMemberDirPath(202)).existsSync(),
          isFalse,
        );
      },
    );
  });
}
