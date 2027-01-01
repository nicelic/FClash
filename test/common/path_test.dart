import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:yaml/yaml.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider({required this.supportRoot, required this.tempRoot});

  final String supportRoot;
  final String tempRoot;

  @override
  Future<String?> getTemporaryPath() async => tempRoot;

  @override
  Future<String?> getApplicationSupportPath() async => supportRoot;

  @override
  Future<String?> getApplicationCachePath() async => tempRoot;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory separateTempRoot;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('path_test_');
    separateTempRoot = Directory.systemTemp.createTempSync('path_test_temp_');
    PathProviderPlatform.instance = _FakePathProvider(
      supportRoot: root.path,
      tempRoot: separateTempRoot.path,
    );
  });

  tearDownAll(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
    if (separateTempRoot.existsSync()) {
      separateTempRoot.deleteSync(recursive: true);
    }
  });

  test('provider directories match the paths handed to the core', () async {
    const proxiesUrl = 'https://example.com/a.yaml';
    const rulesUrl = 'https://example.com/b.yaml';
    final proxiesDir = await appPath.getProviderDirPath(
      7,
      proxiesProviderDirectoryName,
    );
    final rulesDir = await appPath.getProviderDirPath(
      7,
      rulesProviderDirectoryName,
    );

    final result = await makeRealProfileTask(
      MakeRealProfileState(
        profilesPath: await appPath.profilesPath,
        profileId: 7,
        rawConfig: {
          'proxy-providers': {
            'a': {'type': 'http', 'url': proxiesUrl},
          },
          'rule-providers': {
            'b': {'type': 'http', 'url': rulesUrl},
          },
        },
        realPatchConfig: const PatchClashConfig(),
        appendSystemDns: false,
        proxyGroups: const [],
        rules: const [],
        addedRules: const [],
        defaultUA: 'FlClash',
      ),
    );
    final config = loadYaml(result.yaml) as YamlMap;

    expect(
      config['proxy-providers']['a']['path'],
      join(proxiesDir, 'a@$proxiesUrl'.toMd5()),
    );
    expect(
      config['rule-providers']['b']['path'],
      join(rulesDir, 'b@$rulesUrl'.toMd5()),
    );
  });

  test('confines a provider path the profile tried to choose', () async {
    final proxiesDir = await appPath.getProviderDirPath(
      7,
      proxiesProviderDirectoryName,
    );
    final rulesDir = await appPath.getProviderDirPath(
      7,
      rulesProviderDirectoryName,
    );

    final result = await makeRealProfileTask(
      MakeRealProfileState(
        profilesPath: await appPath.profilesPath,
        profileId: 7,
        rawConfig: {
          'proxy-providers': {
            'escape': {'type': 'file', 'path': '../../../../config.yaml'},
            'urlless': {'type': 'http', 'path': 'cache.db'},
            'literal': {
              'type': 'inline',
              'payload': ['DIRECT'],
            },
          },
          'rule-providers': {
            'sneak': {'type': 'file', 'path': '/etc/hosts'},
          },
        },
        realPatchConfig: const PatchClashConfig(),
        appendSystemDns: false,
        proxyGroups: const [],
        rules: const [],
        addedRules: const [],
        defaultUA: 'FlClash',
      ),
    );
    final config = loadYaml(result.yaml) as YamlMap;

    expect(
      config['proxy-providers']['escape']['path'],
      join(proxiesDir, 'proxy-providers/escape'.toMd5()),
    );
    expect(
      config['proxy-providers']['urlless']['path'],
      join(proxiesDir, 'proxy-providers/urlless'.toMd5()),
    );
    expect(config['proxy-providers']['literal']['path'], isNull);
    expect(
      config['rule-providers']['sneak']['path'],
      join(rulesDir, 'rule-providers/sneak'.toMd5()),
    );
  });

  test('survives a provider section that is not a map', () async {
    final result = await makeRealProfileTask(
      MakeRealProfileState(
        profilesPath: await appPath.profilesPath,
        profileId: 7,
        rawConfig: {
          'proxy-providers': ['not-a-map'],
          'rule-providers': {
            'broken': ['also-not-a-map'],
          },
        },
        realPatchConfig: const PatchClashConfig(),
        appendSystemDns: false,
        proxyGroups: const [],
        rules: const [],
        addedRules: const [],
        defaultUA: 'FlClash',
      ),
    );

    expect(result.yaml, isNotEmpty);
  });

  test('ensureProviderDirs creates both provider directories', () async {
    await appPath.ensureProviderDirs(9);

    for (final type in const [
      proxiesProviderDirectoryName,
      rulesProviderDirectoryName,
    ]) {
      expect(
        Directory(await appPath.getProviderDirPath(9, type)).existsSync(),
        isTrue,
      );
    }

    await expectLater(appPath.ensureProviderDirs(9), completes);
  });

  group('core staging path contract', () {
    test('keeps core staging paths inside homeDirPath', () async {
      final homeDir = await appPath.homeDirPath;
      final stagingRoot = await appPath.coreStagingRootPath;
      final tempFile = await appPath.coreTempFilePath;
      final stagingDir = await appPath.createCoreStagingDir('group_stage_1');

      expect(stagingRoot, join(homeDir, coreStagingDirectoryName));
      expect(isWithin(stagingRoot, tempFile), isTrue);
      expect(isWithin(separateTempRoot.path, tempFile), isFalse);
      expect(isWithin(stagingRoot, stagingDir.path), isTrue);
      expect(stagingDir.existsSync(), isTrue);
    });

    test(
      'cleanupStaleCoreStaging deletes stale entries and symlinks',
      () async {
        final stagingRoot = await appPath.coreStagingRootPath;
        Directory(stagingRoot).createSync(recursive: true);

        final staleFile = File(join(stagingRoot, 'stale.yaml'))
          ..writeAsStringSync('proxies: []');
        staleFile.setLastModifiedSync(
          DateTime.now().subtract(const Duration(hours: 2)),
        );
        final freshFile = File(join(stagingRoot, 'fresh.yaml'))
          ..writeAsStringSync('proxies: []');

        final targetFile = File(join(separateTempRoot.path, 'target.yaml'))
          ..writeAsStringSync('proxies: []');
        final linkPath = join(stagingRoot, 'symlink.yaml');
        var linkCreated = false;
        try {
          Link(linkPath).createSync(targetFile.path);
          linkCreated = true;
        } on FileSystemException {
          linkCreated = false;
        }

        await appPath.cleanupStaleCoreStaging(maxAge: const Duration(hours: 1));

        expect(staleFile.existsSync(), isFalse);
        expect(freshFile.existsSync(), isTrue);
        if (linkCreated) {
          expect(
            FileSystemEntity.typeSync(linkPath, followLinks: false),
            FileSystemEntityType.notFound,
          );
          expect(targetFile.existsSync(), isTrue);
        }
      },
    );

    test('core-facing profile paths never reference appPath.tempFilePath', () {
      const guardedFiles = [
        'lib/models/profile.dart',
        'lib/core/controller.dart',
        'lib/providers/actions/profiles.dart',
      ];
      for (final path in guardedFiles) {
        final content = File(path).readAsStringSync();
        expect(content, isNot(contains('appPath.tempFilePath')), reason: path);
        expect(content, isNot(contains('appPath.tempPath')), reason: path);
      }
    });
  });
}
