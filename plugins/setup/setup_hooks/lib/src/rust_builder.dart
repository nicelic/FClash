import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build_cache.dart';
import 'fingerprint.dart';
import 'options.dart';
import 'target.dart';
import 'util.dart';

final _log = Logger('rust_builder');

class RustBuilder {
  RustBuilder({
    required this.rootDir,
    required this.config,
    required this.cache,
    required this.notice,
    this.harnessInputs = const [],
  });

  final String rootDir;
  final BuildConfig config;
  final BuildCache cache;
  final BuildNotice notice;
  final List<String> harnessInputs;

  String get _helperPath => p.join(rootDir, config.helperDir);
  String get _workspacePath => p.join(rootDir, 'rust');
  String get _outputPath => p.join(rootDir, config.outputDir);

  Future<BuildExecution> build(
    Target target,
    String coreSha256, {
    String? concordCoreSha256,
    String? concordTsnetSha256,
  }) async {
    final triple = target.rustTriple;
    final args = [
      'build',
      '--manifest-path',
      p.join(_workspacePath, 'Cargo.toml'),
      '--package',
      'helper',
      '--profile',
      'helper-release',
      '--target',
      triple,
      if (target.goos == 'windows') ...['--features', 'windows-service'],
    ];
    final env = {
      'CORE_SHA256': coreSha256,
      'CORE_NAME': '${config.coreName}${target.executableExtension}',
      'CONCORD_CORE_SHA256': concordCoreSha256 ?? '',
      'CONCORD_CORE_NAME': 'concord${target.executableExtension}',
      'CONCORD_TSNET_SHA256': concordTsnetSha256 ?? '',
      'CONCORD_TSNET_NAME': target.concordTsnetLibraryName,
    };

    final srcPath = p.join(
      _workspacePath,
      'target',
      triple,
      'helper-release',
      'helper${target.executableExtension}',
    );
    final destDir = p.join(_outputPath, target.platformDir);
    final destPath = p.join(
      destDir,
      '${config.helperName}${target.executableExtension}',
    );
    return cache.run(
      key: '${target.platformDir}-${target.goarch}-helper-release',
      fingerprint: () => _calculateFingerprint(
        target: target,
        coreSha256: coreSha256,
        concordCoreSha256: concordCoreSha256 ?? '',
        concordTsnetSha256: concordTsnetSha256 ?? '',
        args: args,
      ),
      primaryOutput: destPath,
      notice: notice,
      build: () async {
        _log.info('Building Rust helper: $target');

        await runCommandStream(
          'cargo',
          args,
          workingDirectory: _workspacePath,
          environment: env,
        );

        ensureDir(destDir);
        copyFile(srcPath, destPath);

        _log.info('Built: $destPath');
        return [destPath];
      },
    );
  }

  Future<Fingerprint> _calculateFingerprint({
    required Target target,
    required String coreSha256,
    required String concordCoreSha256,
    required String concordTsnetSha256,
    required List<String> args,
  }) async {
    final builder = FingerprintBuilder(rootDir: rootDir)
      ..addValue('cache_schema', BuildCache.schemaVersion)
      ..addValue('kind', 'helper')
      ..addValue('target', {'goos': target.goos, 'goarch': target.goarch})
      ..addValue('arguments', args)
      ..addValue('core_sha256', coreSha256)
      ..addValue('concord_core_sha256', concordCoreSha256)
      ..addValue('concord_tsnet_sha256', concordTsnetSha256)
      ..addValue('environment', _rustEnvironment())
      ..addValue('config', config.toFingerprintMap());

    final cargoVersion = runCommand('cargo', [
      '--version',
    ], workingDirectory: _workspacePath);
    builder.addValue('cargo_version', (cargoVersion.stdout as String).trim());
    final rustVersion = runCommand('rustc', [
      '-Vv',
    ], workingDirectory: _workspacePath);
    builder.addValue('rustc_version', (rustVersion.stdout as String).trim());

    final inputs = collectFiles(
      _helperPath,
      excludedDirectories: const {'target', '.git', '.idea'},
    );
    inputs.add(p.join(_workspacePath, 'Cargo.toml'));
    inputs.add(p.join(_workspacePath, 'Cargo.lock'));
    inputs.addAll(
      collectFiles(
        p.join(_workspacePath, 'crates', 'fc_types'),
        excludedDirectories: const {'target', '.git', '.idea'},
      ),
    );
    inputs.addAll(harnessInputs);
    builder.addFiles(inputs);
    return builder.finishWithInputs();
  }

  Map<String, String> _rustEnvironment() {
    const exactKeys = {
      'CARGO_BUILD_TARGET',
      'CARGO_ENCODED_RUSTFLAGS',
      'RUSTFLAGS',
      'RUSTUP_TOOLCHAIN',
      'RUSTC_WRAPPER',
      'RUSTC_WORKSPACE_WRAPPER',
    };
    final values = <String, String>{};
    final entries = Platform.environment.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in entries) {
      if (exactKeys.contains(entry.key) ||
          entry.key.startsWith('CARGO_PROFILE_') ||
          entry.key.startsWith('CARGO_TARGET_')) {
        values[entry.key] = entry.value;
      }
    }
    return values;
  }
}
