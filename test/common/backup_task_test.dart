import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rust_api/rust_api.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String root;

  _FakePathProvider(this.root);

  @override
  Future<String?> getTemporaryPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationCachePath() async => root;
}

void main() {
  late Directory root;

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync('backup_task_test');
    Directory(join(root.path, 'tmp')).createSync(recursive: true);
    Directory(join(root.path, 'archive')).createSync(recursive: true);
    PathProviderPlatform.instance = _FakePathProvider(root.path);
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Directory makeDir(String name) =>
      Directory(join(root.path, name, uniqueId))..createSync(recursive: true);

  File writeFile(String path, String content) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  group('shakeOrphanFiles', () {
    test('reports only the files whose name is not a live id', () {
      final profiles = makeDir('profiles');
      final rawProfiles = makeDir(join('profiles', 'raw'));
      final scripts = makeDir('scripts');
      final providers = makeDir('providers');
      writeFile(join(profiles.path, '1.yaml'), 'keep');
      writeFile(join(profiles.path, '2.yaml'), 'drop');
      writeFile(join(rawProfiles.path, '1.yaml'), 'keep-raw');
      writeFile(join(rawProfiles.path, '2.yaml'), 'drop-raw');
      writeFile(join(scripts.path, '10.js'), 'keep');
      writeFile(join(scripts.path, '20.js'), 'drop');
      writeFile(join(providers.path, '1', 'proxies', 'abc'), 'keep');
      writeFile(join(providers.path, '2', 'proxies', 'abc'), 'drop');

      final orphans = shakeOrphanFiles(
        profileIds: [1],
        scriptIds: [10],
        profilesDirPath: profiles.path,
        rawProfilesDirPath: rawProfiles.path,
        providersDirPath: providers.path,
        scriptsDirPath: scripts.path,
        providerFileNames: const [],
        providerCacheDirPath: join(root.path, 'missing'),
      );

      expect(
        orphans.map(basename),
        unorderedEquals(['2.yaml', '2.yaml', '20.js', '2']),
      );
      expect(orphans, contains(join(rawProfiles.path, '2.yaml')));
      expect(
        orphans.singleWhere((path) => basename(path) == '2'),
        join(providers.path, '2'),
      );
    });

    test('reports the whole provider directory a dead profile left behind', () {
      final providers = makeDir('providers');
      writeFile(join(providers.path, '3', 'proxies', 'abc'), 'drop');
      writeFile(join(providers.path, '3', 'rules', 'def'), 'drop');
      writeFile(join(providers.path, 'stray'), 'drop');

      final orphans = shakeOrphanFiles(
        profileIds: const [],
        scriptIds: const [],
        profilesDirPath: join(root.path, 'missing'),
        providersDirPath: providers.path,
        scriptsDirPath: join(root.path, 'missing'),
        providerFileNames: const [],
        providerCacheDirPath: join(root.path, 'missing'),
      );

      expect(
        orphans,
        unorderedEquals([
          join(providers.path, '3'),
          join(providers.path, 'stray'),
        ]),
      );
    });

    test('ignores directories that do not exist', () {
      expect(
        shakeOrphanFiles(
          profileIds: const [],
          scriptIds: const [],
          profilesDirPath: join(root.path, 'nope'),
          providersDirPath: join(root.path, 'nope'),
          scriptsDirPath: join(root.path, 'nope'),
          providerFileNames: const [],
          providerCacheDirPath: join(root.path, 'missing'),
        ),
        isEmpty,
      );
    });
  });

  group('backup and restore', () {
    const localProvider = ClashProvider(
      id: 4,
      label: 'Local rules',
      url: 'local.yaml',
      behavior: RuleProviderBehavior.classical,
      format: RuleProviderFormat.yaml,
    );
    late Directory home;
    late Directory staging;

    setUp(() async {
      home = makeDir('home');
      staging = makeDir('staging');
      db.database = db.Database.memory();
    });

    tearDown(() async {
      await db.database.close();
    });

    Future<void> seedDatabase() async {
      await db.database.profilesDao.putAll([
        const Profile(
          id: 1,
          label: 'Backed up',
          autoUpdateDuration: Duration.zero,
        ),
      ]);
      await db.database.scriptsDao.put(
        Script(id: 2, label: 'Script', lastUpdateTime: DateTime(2026)),
      );
      await db.database.rulesDao.putRule(
        const Rule(id: 3, content: 'example.com', order: 'a'),
        profileId: 1,
      );
      await db.database.clashProvidersDao.putAll([localProvider]);
    }

    Future<String> backup({
      Map<String, Object?> configMap = const {'version': 1},
      List<String>? entries,
    }) async {
      entries ??= BackupEntries.of(
        profileIds: const [1],
        scriptIds: const [2],
        providers: const [localProvider],
      );
      final archivePath = join(root.path, 'archive', '$uniqueId.zip');
      await writeBackupArchive(
        archivePath: archivePath,
        configMap: configMap,
        homeDirPath: home.path,
        entries: entries,
      );
      return archivePath;
    }

    String rawZip(List<({String sourcePath, String archiveName})> files) {
      final archivePath = join(root.path, 'archive', '$uniqueId.zip');
      final status = RustUtilsFfi.instance.writeBackupZip(
        archivePath: archivePath,
        configEntryName: configJsonName,
        configJson: json.encode({'version': 1}),
        entries: files,
      );
      expect(status, 0);
      return archivePath;
    }

    Future<MigrationData> restore(String archivePath) {
      return readBackupArchive(
        archivePath: archivePath,
        stagingDirPath: staging.path,
      );
    }

    Matcher failsWith(BackupFailure failure) => throwsA(
      isA<BackupException>().having(
        (error) => error.failure,
        'failure',
        failure,
      ),
    );

    test('restoring returns the rows and stages the files', () async {
      await seedDatabase();
      writeFile(join(home.path, 'profiles', '1.yaml'), 'proxies: []');
      writeFile(join(home.path, 'profiles', 'raw', '1.yaml'), 'raw: []');
      writeFile(join(home.path, 'scripts', '2.js'), 'body');
      writeFile(
        join(home.path, 'providers', 'rules', localProvider.fileName),
        'payload: []',
      );
      final archivePath = await backup();

      final data = await restore(archivePath);

      expect(data.profiles.single.label, 'Backed up');
      expect(data.scripts.single.label, 'Script');
      expect(data.rules.single.content, 'example.com');
      expect(data.rules.single.profileId, 1);
      expect(data.clashProviders.single.label, 'Local rules');
      expect(data.configMap?['version'], 1);
      expect(
        BackupEntries.ofData(data).map(
          (entry) => File(
            BackupEntries.resolve(staging.path, entry),
          ).readAsStringSync(),
        ),
        ['proxies: []', 'raw: []', 'body', 'payload: []'],
      );
    });

    test(
      'an entry that climbs out of the staging directory is rejected',
      () async {
        final source = writeFile(join(home.path, 'evil.txt'), 'outside');
        final archivePath = rawZip([
          (sourcePath: source.path, archiveName: '../escaped.txt'),
        ]);

        await expectLater(
          restore(archivePath),
          failsWith(BackupFailure.invalid),
        );
        expect(
          File(join(staging.parent.path, 'escaped.txt')).existsSync(),
          isFalse,
        );
      },
    );

    test('a file that is not a zip archive is rejected', () async {
      final archivePath = writeFile(
        join(root.path, 'archive', '$uniqueId.zip'),
        'not a zip',
      ).path;

      await expectLater(restore(archivePath), failsWith(BackupFailure.invalid));
    });

    test('a config from a newer data version is rejected', () async {
      final archivePath = await backup(configMap: const {'version': 99});

      await expectLater(
        restore(archivePath),
        failsWith(BackupFailure.newerVersion),
      );
    });

    test('an archive without a database yields just the config', () async {
      final archivePath = rawZip(const []);

      final data = await restore(archivePath);

      expect(data.configMap?['version'], 1);
      expect(data.profiles, isEmpty);
      expect(data.scripts, isEmpty);
    });
  });
}
