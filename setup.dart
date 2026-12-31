import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

const _allTargets = <String, String>{
  'android': 'apk',
  'linux': 'deb,appimage,rpm',
  'macos': 'dmg',
  'windows': 'exe,zip',
};

const _androidFlutterTarget = {
  'arm': 'android-arm',
  'arm64': 'android-arm64',
  'amd64': 'android-x64',
};

const _hostPlatform = {
  'linux': 'linux',
  'macos': 'macos',
  'windows': 'windows',
};

Future<void> main(List<String> args) async {
  final parser = createSetupArgParser();

  if (args.contains('--help') || args.contains('-h')) {
    _showHelp(parser);
    exit(0);
  }

  final results = parser.parse(args);
  final rest = results.rest;

  final hostOs = Platform.operatingSystem;
  final host = _hostPlatform[hostOs];
  if (host == null) {
    stderr.writeln('Unsupported host platform: $hostOs');
    exit(1);
  }

  final platform = rest.isNotEmpty ? rest.first : host;

  if (platform != host && platform != 'android') {
    stderr.writeln(
      'Cannot build "$platform" on $hostOs. Allowed: $host, android',
    );
    _showHelp(parser);
    exit(1);
  }

  final env = results['env'] as String;
  final rootDir = Directory.current.path;
  final skipped = packagesNotBuildingAssets(
    File(p.join(rootDir, 'pubspec.yaml')).readAsStringSync(),
  );
  if (skipped.isNotEmpty) {
    stderr.writeln(
      'pubspec.yaml sets hooks.user_defines.<package>.build_assets: false '
      'for ${skipped.join(', ')}; a package built this way would ship '
      'whatever is left in libclash/ and no Rust library. '
      'Restore "build_assets: true".',
    );
    exit(1);
  }
  final arch = _detectArch();
  final targets = createPackageTargets(platform, results['targets']);
  final androidArch = results['arch'] as String?;
  final verbose = results['verbose'] as bool;

  final exitCode = await _package(
    platform,
    env,
    targets,
    rootDir,
    arch,
    androidArch: androidArch,
    verbose: verbose,
  );
  exit(exitCode);
}

ArgParser createSetupArgParser() {
  return ArgParser()
    ..addOption(
      'env',
      defaultsTo: 'pre',
      allowed: ['dev', 'pre', 'stable'],
      help: 'Application environment',
    )
    ..addOption(
      'targets',
      valueHelp: 'exe,zip,dmg,apk,...',
      help: 'Package targets (default: all for platform)',
    )
    ..addOption(
      'arch',
      valueHelp: 'arm,arm64,amd64',
      allowed: ['arm', 'arm64', 'amd64'],
      help: 'Target architecture (Android only)',
    )
    ..addFlag(
      'verbose',
      abbr: 'v',
      negatable: false,
      help: 'Enable verbose Flutter build output',
    );
}

List<String> createFlutterBuildArgs({
  required String platform,
  required bool verbose,
}) {
  final flutterBuildArgs = <String>[
    if (verbose) 'verbose',
    'dart-define-from-file=env.json',
  ];
  if (platform == 'android') {
    flutterBuildArgs.add('split-per-abi');
  }
  return flutterBuildArgs;
}

Map<String, String> createBuildEnvironment(
  String env, {
  String mihomoVersion = '',
  String concordVersion = '',
}) {
  return {
    'APP_ENV': env,
    if (mihomoVersion.isNotEmpty) 'MIHOMO_VERSION': mihomoVersion,
    if (concordVersion.isNotEmpty) 'CONCORD_VERSION': concordVersion,
  };
}

final _mihomoVersionPattern = RegExp(r'^v\d+\.\d+\.\d+$');
final _concordVersionPattern = RegExp(
  r'^v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:\+\d+)?$',
);

String readMihomoVersion(String rootDir) {
  return _readVersionFile(
    rootDir,
    'mihomo-version.txt',
    pattern: _mihomoVersionPattern,
  );
}

String readConcordVersion(String rootDir) {
  return _readVersionFile(
    rootDir,
    'concord-version.txt',
    pattern: _concordVersionPattern,
  );
}

String _readVersionFile(
  String rootDir,
  String fileName, {
  required RegExp pattern,
}) {
  final file = File(p.join(rootDir, fileName));
  if (!file.existsSync()) {
    throw StateError('$fileName is required to package the app');
  }
  final bytes = file.readAsBytesSync();
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    throw StateError('$fileName must not contain a UTF-8 BOM');
  }
  final version = utf8.decode(bytes).trim();
  if (version.isEmpty) {
    throw StateError('$fileName must not be empty');
  }
  if (!pattern.hasMatch(version)) {
    throw StateError('$fileName has invalid version format: $version');
  }
  return version;
}

/// Packages whose build hook `pubspec.yaml` turns into a no-op.
List<String> packagesNotBuildingAssets(String pubspec) {
  final document = loadYaml(pubspec);
  if (document is! Map) return const [];
  final defines = (document['hooks'] as Map?)?['user_defines'];
  if (defines is! Map) return const [];
  return [
    for (final MapEntry(:key, :value) in defines.entries)
      if (value is Map && value['build_assets'] == false) key.toString(),
  ]..sort();
}

String createPackageTargets(String platform, String? customTargets) {
  return customTargets ?? _allTargets[platform]!;
}

void _showHelp(ArgParser parser) {
  stderr.writeln('Usage: dart setup.dart [platform] [options]');
  stderr.writeln('Platform: current host platform (default) or android');
  stderr.writeln();
  stderr.writeln('Default package targets:');
  _allTargets.forEach((p, t) => stderr.writeln('  $p: $t'));
  stderr.writeln();
  stderr.writeln(parser.usage);
}

Future<int> _package(
  String platform,
  String env,
  String targets,
  String rootDir,
  String arch, {
  String? androidArch,
  required bool verbose,
}) async {
  final file = File(p.join(rootDir, 'env.json'));
  final buildEnv = createBuildEnvironment(
    env,
    mihomoVersion: readMihomoVersion(rootDir),
    concordVersion: readConcordVersion(rootDir),
  );
  await file.writeAsString(jsonEncode(buildEnv));

  final flutterBuildArgs = createFlutterBuildArgs(
    platform: platform,
    verbose: verbose,
  );
  final descriptionArgs = <String>[];
  if (platform != 'android') {
    descriptionArgs.addAll(['--description', arch]);
  }

  final depExit = await _ensureDependencies(platform);
  if (depExit != 0) return depExit;

  late ProcessResult activateResult;
  for (var attempt = 1; attempt <= 2; attempt++) {
    activateResult = await Process.run('dart', [
      'pub',
      'global',
      'activate',
      '-s',
      'git',
      'https://github.com/chen08209/flutter_distributor.git',
      '--git-ref',
      'v0.6.11-flclash.3',
      '--git-path',
      'packages/flutter_distributor',
    ]);
    if (activateResult.exitCode == 0 || attempt == 2) break;
    stderr.writeln('dart pub global activate failed; retrying...');
    await Future<void>.delayed(const Duration(seconds: 3));
  }
  if (activateResult.exitCode != 0) {
    stderr.write(activateResult.stderr);
    return activateResult.exitCode;
  }
  if (platform == 'linux') {
    final packagePath = await _patchRpmPackager();
    final patchActivateResult = await Process.run('dart', [
      'pub',
      'global',
      'activate',
      '-s',
      'path',
      packagePath,
    ]);
    if (patchActivateResult.exitCode != 0) {
      stderr.write(patchActivateResult.stderr);
      return patchActivateResult.exitCode;
    }
  }

  final process = await Process.start(
    'flutter_distributor',
    [
      'package',
      '--skip-clean',
      '--platform',
      platform,
      '--targets',
      targets,
      if (androidArch != null)
        '--build-target-platform=${_androidFlutterTarget[androidArch]!}',
      if (flutterBuildArgs.isNotEmpty)
        '--flutter-build-args=${flutterBuildArgs.join(',')}',
      ...descriptionArgs,
    ],
    includeParentEnvironment: true,
    runInShell: Platform.isWindows,
  );

  process.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen(stdout.write);
  process.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen(stderr.write);
  final exitCode = await process.exitCode;
  return exitCode;
}

Future<String> _patchRpmPackager() async {
  final pubCache =
      Platform.environment['PUB_CACHE'] ??
      p.join(Platform.environment['HOME'] ?? '', '.pub-cache');
  final gitCache = Directory(p.join(pubCache, 'git'));
  if (!gitCache.existsSync()) {
    throw StateError('The flutter_distributor git cache is missing.');
  }

  final candidates = [
    for (final entity in gitCache.listSync(recursive: true))
      if (entity is File &&
          p.basename(entity.path) == 'make_rpm_config.dart' &&
          entity.path.contains(
            p.join(
              'packages',
              'flutter_app_packager',
              'lib',
              'src',
              'makers',
              'rpm',
            ),
          ) &&
          entity.path.contains('flutter_distributor-'))
        entity,
  ];
  if (candidates.isEmpty) {
    throw StateError('The flutter_distributor RPM config was not found.');
  }
  candidates.sort(
    (left, right) =>
        right.statSync().modified.compareTo(left.statSync().modified),
  );
  final file = candidates.first;
  String? repositoryPath;
  var cursor = Directory(p.dirname(file.path));
  while (cursor.parent.path != cursor.path) {
    final candidatePath = p.join(
      cursor.path,
      'packages',
      'flutter_distributor',
    );
    if (Directory(candidatePath).existsSync()) {
      repositoryPath = cursor.path;
      break;
    }
    cursor = cursor.parent;
  }
  final repository = repositoryPath;
  if (repository == null) {
    throw StateError('The flutter_distributor repository path was not found.');
  }

  final tempRoot = await Directory.systemTemp.createTemp(
    'flclash-rpm-distributor-',
  );
  final copyResult = await Process.run('cp', ['-R', repository, tempRoot.path]);
  if (copyResult.exitCode != 0) {
    await tempRoot.delete(recursive: true);
    throw StateError('Could not copy the flutter_distributor source.');
  }
  final localRepository = p.join(tempRoot.path, p.basename(repository));
  final relativeFile = p.relative(file.path, from: repository);
  final localFile = File(p.join(localRepository, relativeFile));
  var source = await localFile.readAsString();

  const replacements = {
    r"'cp -r $appName/* %{buildroot}%{_datadir}/%{name}'":
        r"'cp -r ../$appName/* %{buildroot}%{_datadir}/%{name}'",
    r"'cp -r $appBinaryName.desktop %{buildroot}%{_datadir}/applications/%{name}.desktop'":
        r"'cp -r ../$appBinaryName.desktop %{buildroot}%{_datadir}/applications/%{name}.desktop'",
    r"'cp -r $appBinaryName.png %{buildroot}%{_datadir}/pixmaps/%{name}.png'":
        r"'cp -r ../$appBinaryName.png %{buildroot}%{_datadir}/pixmaps/%{name}.png'",
    r"'cp -r $appBinaryName*.xml %{buildroot}%{_datadir}/metainfo/%{name}.appdata.xml || :'":
        r"'cp -r ../$appBinaryName*.xml %{buildroot}%{_datadir}/metainfo/%{name}.appdata.xml || :'",
  };
  var changed = false;
  for (final entry in replacements.entries) {
    if (source.contains(entry.key)) {
      source = source.replaceFirst(entry.key, entry.value);
      changed = true;
    }
  }
  if (!changed && !source.contains(r"'cp -r ../$appName/*")) {
    await tempRoot.delete(recursive: true);
    throw StateError(
      'The flutter_distributor RPM config format is unsupported.',
    );
  }
  if (changed) {
    await localFile.writeAsString(source);
  }
  final appImageFile = File(
    p.join(
      localRepository,
      'packages',
      'flutter_app_packager',
      'lib',
      'src',
      'makers',
      'appimage',
      'app_package_maker_appimage.dart',
    ),
  );
  final shellExecutorFile = File(
    p.join(
      localRepository,
      'packages',
      'unified_distributor',
      'lib',
      'src',
      'utils',
      'default_shell_executor.dart',
    ),
  );
  try {
    if (!appImageFile.existsSync()) {
      throw StateError('The flutter_distributor AppImage maker is missing.');
    }
    if (!shellExecutorFile.existsSync()) {
      throw StateError('The flutter_distributor shell executor is missing.');
    }
    final appImageSource = await appImageFile.readAsString();
    final patchedAppImageSource = patchAppImagePackagerSource(appImageSource);
    if (patchedAppImageSource != appImageSource) {
      await appImageFile.writeAsString(patchedAppImageSource);
    }
    final shellSource = await shellExecutorFile.readAsString();
    final patchedShellSource = patchShellExecutorSource(shellSource);
    if (patchedShellSource != shellSource) {
      await shellExecutorFile.writeAsString(patchedShellSource);
    }
  } catch (_) {
    await tempRoot.delete(recursive: true);
    rethrow;
  }
  stdout.writeln(
    'Using the RPM and AppImage compatibility patches from a temp copy.',
  );
  return p.join(localRepository, 'packages', 'flutter_distributor');
}

const _upstreamAppImageCopyBlock = r'''
      await Future.wait(
        appSOLibs.map((so) async {
          final referencedSharedLibs =
              await _getSharedDependencies(so.path).then(
            (d) => d.difference(libFlutterGtkDeps)
              ..removeWhere(
                (lib) => lib.contains('libflutter_linux_gtk.so'),
              ),
          );

          if (referencedSharedLibs.isEmpty) return;

          await $(
            'cp',
            [
              ...referencedSharedLibs,
              path.join(
                makeConfig.packagingDirectory.path,
                '${makeConfig.appName}.AppDir/usr/lib',
              ),
            ],
          ).then((value) {
            if (value.exitCode != 0) {
              throw MakeError(value.stderr as String);
            }
          });
        }),
      );''';

const _sequentialAppImageCopyBlock = r'''
      final sharedLibsToCopy = <String>{};
      for (final so in appSOLibs) {
        final referencedSharedLibs =
            await _getSharedDependencies(so.path).then(
          (d) => d.difference(libFlutterGtkDeps)
            ..removeWhere(
              (lib) => lib.contains('libflutter_linux_gtk.so'),
            ),
        );
        sharedLibsToCopy.addAll(referencedSharedLibs);
      }
      if (sharedLibsToCopy.isNotEmpty) {
        await $(
          'cp',
          [
            ...sharedLibsToCopy,
            path.join(
              makeConfig.packagingDirectory.path,
              '${makeConfig.appName}.AppDir/usr/lib',
            ),
          ],
        ).then((value) {
          if (value.exitCode != 0) {
            throw MakeError(
              (value.stderr?.toString().trim().isNotEmpty ?? false)
                  ? value.stderr.toString()
                  : 'cp exited with ${value.exitCode}',
            );
          }
        });
      }''';

/// Copies AppImage shared libraries sequentially and guards null stderr casts.
String patchAppImagePackagerSource(String source) {
  const stderrGuard = 'throw MakeError(value.stderr as String);';
  const safeStderrGuard =
      'throw MakeError(\n'
      '  (value.stderr?.toString().trim().isNotEmpty ?? false)\n'
      '      ? value.stderr.toString()\n'
      "      : 'command exited with \${value.exitCode}',\n"
      ');';
  final alreadyPatched = source.contains(
    'final sharedLibsToCopy = <String>{};',
  );
  if (!alreadyPatched && !source.contains(_upstreamAppImageCopyBlock)) {
    throw StateError(
      'The flutter_distributor AppImage copy block format is unsupported.',
    );
  }
  var patched = source;
  if (!alreadyPatched) {
    patched = patched.replaceFirst(
      _upstreamAppImageCopyBlock,
      _sequentialAppImageCopyBlock,
    );
  }
  if (patched.contains(_upstreamIncludeCopyHead) &&
      patched.contains(_upstreamIncludeCopyTail)) {
    patched = patched
        .replaceFirst(
          _upstreamIncludeCopyHead,
          '      for (final so in makeConfig.include) {',
        )
        .replaceFirst(
          _upstreamIncludeCopyTail,
          '      }\n\n      var outputMakeConfig',
        );
  } else if (!patched.contains('for (final so in makeConfig.include) {')) {
    throw StateError(
      'The flutter_distributor AppImage include loop format is unsupported.',
    );
  }
  if (patched.contains(stderrGuard)) {
    patched = patched.replaceAll(stderrGuard, safeStderrGuard);
  }
  return patched;
}

const _upstreamIncludeCopyHead = r'''
      await Future.wait(
        makeConfig.include.map((so) async {''';

const _upstreamIncludeCopyTail = r'''
        }),
      );

      var outputMakeConfig''';

const _upstreamShellDrainBlock = r'''
    String? stdoutStr;
    String? stderrStr;

    process.stdout.listen((data) {
      String msg = convertToString(data);
      stdoutStr = '${stdoutStr ?? ''}$msg';
      stdout.write(msg.brightBlack());
    });
    process.stderr.listen((data) {
      String msg = convertToString(data);
      stderrStr = '${stderrStr ?? ''}$msg';
      stderr.write(msg.brightRed());
    });
    int exitCode = await process.exitCode;
    return ProcessResult(process.pid, exitCode, stdoutStr, stderrStr);''';

const _awaitedShellDrainBlock = r'''
    var stdoutStr = '';
    var stderrStr = '';

    final stdoutDone = process.stdout.listen((data) {
      String msg = convertToString(data);
      stdoutStr = '$stdoutStr$msg';
      stdout.write(msg.brightBlack());
    }).asFuture<void>();
    final stderrDone = process.stderr.listen((data) {
      String msg = convertToString(data);
      stderrStr = '$stderrStr$msg';
      stderr.write(msg.brightRed());
    }).asFuture<void>();
    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone, stderrDone]);
    return ProcessResult(process.pid, exitCode, stdoutStr, stderrStr);''';

/// Awaits stdout/stderr draining before returning process results.
String patchShellExecutorSource(String source) {
  final alreadyPatched = source.contains(
    'await Future.wait([stdoutDone, stderrDone]);',
  );
  if (alreadyPatched) return source;
  if (!source.contains(_upstreamShellDrainBlock)) {
    throw StateError(
      'The flutter_distributor shell executor format is unsupported.',
    );
  }
  return source.replaceFirst(_upstreamShellDrainBlock, _awaitedShellDrainBlock);
}

String _detectArch() {
  if (Platform.isWindows) {
    final pa = Platform.environment['PROCESSOR_ARCHITECTURE'] ?? 'AMD64';
    return pa.toUpperCase() == 'ARM64' ? 'arm64' : 'amd64';
  }
  final result = Process.runSync('uname', ['-m']);
  final machine = (result.stdout as String).trim();
  if (machine == 'aarch64') return 'arm64';
  if (machine == 'x86_64') return 'amd64';
  return machine;
}

Future<bool> _hasCommand(String cmd) async {
  final which = Platform.isWindows ? 'where' : 'command';
  final args = Platform.isWindows ? [cmd] : ['-v', cmd];
  final result = await Process.run(which, args);
  return result.exitCode == 0;
}

Future<int> _ensureDependencies(String platform) async {
  switch (platform) {
    case 'macos':
      return _ensureMacosDependencies();
    case 'linux':
      return _ensureLinuxDependencies();
    default:
      return 0;
  }
}

Future<int> _ensureMacosDependencies() async {
  if (await _hasCommand('appdmg')) {
    stdout.writeln('appdmg already installed, skipping.');
    return 0;
  }
  stdout.writeln('Installing appdmg (DMG creator)...');
  final result = await Process.run('npm', ['install', '-g', 'appdmg']);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
  }
  return result.exitCode;
}

Future<int> _ensureLinuxDependencies() async {
  const pkgGroups = <List<String>>[
    ['ninja-build', 'libgtk-3-dev'],
    ['libayatana-appindicator3-dev'],
    ['libsecret-1-dev'],
    ['locate'],
    ['rpm', 'patchelf'],
    ['libfuse2'],
  ];

  final missingGroups = <List<String>>[];
  for (final group in pkgGroups) {
    final missingPkgs = <String>[];
    for (final pkg in group) {
      if (!await _isDebianPackageInstalled(pkg)) {
        missingPkgs.add(pkg);
      }
    }
    if (missingPkgs.isNotEmpty) {
      missingGroups.add(missingPkgs);
    }
  }

  if (missingGroups.isEmpty) {
    stdout.writeln('All Linux build dependencies already installed, skipping.');
  } else {
    stdout.writeln('Updating apt package lists...');
    final updateExit = await _runLinuxDependencyCommand([
      'apt-get',
      'update',
      '-y',
    ]);
    if (updateExit != 0) {
      stderr.writeln(
        'apt-get update exited with $updateExit; continuing and verifying '
        'dependency installation directly.',
      );
    }

    for (final missingPkgs in missingGroups) {
      stdout.writeln(
        'Installing Linux build dependencies: ${missingPkgs.join(', ')}...',
      );
      final installExit = await _installLinuxPackages(missingPkgs);
      if (installExit != 0) return installExit;
    }
  }

  const appimagetool = '/usr/local/bin/appimagetool';
  if (File(appimagetool).existsSync()) {
    stdout.writeln('appimagetool already installed, skipping.');
    return 0;
  }
  stdout.writeln('Downloading appimagetool...');
  final downloadName =
      'appimagetool-${appImageToolArch(_detectArch())}.AppImage';
  const tempTool = '/usr/local/bin/.appimagetool.tmp';
  final dlResult = await Process.run('wget', [
    '--tries=3',
    '--waitretry=2',
    '--timeout=30',
    '-O',
    tempTool,
    'https://github.com/AppImage/AppImageKit/releases/download/continuous/$downloadName',
  ]);
  final tempFile = File(tempTool);
  if (dlResult.exitCode != 0 ||
      !tempFile.existsSync() ||
      tempFile.lengthSync() == 0) {
    if (tempFile.existsSync()) {
      tempFile.deleteSync();
    }
    stderr.write(dlResult.stderr);
    return dlResult.exitCode != 0 ? dlResult.exitCode : 1;
  }
  final chmodResult = await Process.run('chmod', ['+x', tempTool]);
  if (chmodResult.exitCode != 0) {
    if (tempFile.existsSync()) {
      tempFile.deleteSync();
    }
    stderr.write(chmodResult.stderr);
    return chmodResult.exitCode;
  }
  await tempFile.rename(appimagetool);
  return 0;
}

String appImageToolArch(String arch) {
  return arch == 'arm64' ? 'aarch64' : 'x86_64';
}

/// Ubuntu 24.04 ships libfuse2 under its time64 name and replaces locate with plocate.
const _debianPackageAliases = <String, List<String>>{
  'libfuse2': ['libfuse2t64'],
  'locate': ['plocate'],
};

Future<bool> _isDebianPackageInstalled(String pkg) async {
  for (final name in [pkg, ...?_debianPackageAliases[pkg]]) {
    final result = await Process.run('dpkg', ['-s', name]);
    if (result.exitCode == 0 &&
        (result.stdout as String).contains('Status: install ok installed')) {
      return true;
    }
  }
  return false;
}

Future<bool> _areDebianPackagesInstalled(List<String> pkgs) async {
  for (final pkg in pkgs) {
    if (!await _isDebianPackageInstalled(pkg)) {
      return false;
    }
  }
  return true;
}

Future<int> _installLinuxPackages(List<String> pkgs) async {
  final exitCode = await _runLinuxDependencyCommand([
    'apt-get',
    'install',
    '-y',
    ...pkgs,
  ]);
  if (exitCode == 0) return 0;

  if (await _areDebianPackagesInstalled(pkgs)) {
    stderr.writeln(
      'apt-get install exited with $exitCode, but all requested packages are '
      'installed; continuing.',
    );
    return 0;
  }

  return exitCode;
}

Future<int> _runLinuxDependencyCommand(List<String> command) async {
  final sudoCommand = [
    'env',
    'DEBIAN_FRONTEND=noninteractive',
    'NEEDRESTART_MODE=a',
    ...command,
  ];
  stdout.writeln('exec: sudo ${sudoCommand.join(' ')}');
  final result = await Process.start('sudo', sudoCommand);
  result.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen(stdout.write);
  result.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen(stderr.write);
  final exitCode = await result.exitCode;
  if (exitCode != 0) {
    stderr.writeln('Linux dependency command failed with exit code $exitCode.');
  }
  return exitCode;
}
