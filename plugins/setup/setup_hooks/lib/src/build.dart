import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build_cache.dart';
import 'error.dart';
import 'fingerprint.dart';
import 'go_builder.dart';
import 'options.dart';
import 'rust_builder.dart';
import 'target.dart';
import 'util.dart';

final _log = Logger('setup_hooks');

class BuildRequest {
  const BuildRequest({
    required this.rootDir,
    required this.target,
    this.harnessDir,
  });

  final String rootDir;
  final Target target;

  final String? harnessDir;
}

class BuildReport {
  const BuildReport({
    required this.inputs,
    required this.outputs,
    required this.rebuilt,
  });

  final List<String> inputs;
  final List<String> outputs;
  final bool rebuilt;

  /// A directory dependency hashes child names, not content, so a deleted
  /// artifact still reruns the hook without rereading the Core.
  List<String> get outputDirectories =>
      {for (final output in outputs) p.dirname(output)}.toList()..sort();
}

/// The Helper embeds the Core's SHA256, so the Core is built first.
Future<BuildReport> buildPlatform(BuildRequest request) async {
  final stopwatch = Stopwatch()..start();
  final target = request.target;
  final rootDir = request.rootDir;
  final config = BuildConfig.load(rootDir: rootDir);
  final cache = BuildCache(rootDir: rootDir);
  final notice = BuildNotice();
  final harnessInputs = switch (request.harnessDir) {
    null => const <String>[],
    final dir => collectPackageInputs(dir),
  };

  final core = await GoBuilder(
    rootDir: rootDir,
    config: config,
    cache: cache,
    notice: notice,
    harnessInputs: harnessInputs,
  ).build(target);
  final concordDir = p.join(rootDir, config.outputDir, target.platformDir);
  final concordPath = p.join(
    concordDir,
    'concord${target.executableExtension}',
  );
  final concordTsnetPath = p.join(concordDir, target.concordTsnetLibraryName);
  final requireConcord = Platform.environment['FLCLASH_REQUIRE_CONCORD'] == '1';
  final hasConcord = validateConcordStaging(
    concordDir: concordDir,
    concordPath: concordPath,
    concordTsnetPath: concordTsnetPath,
    required: requireConcord,
  );
  final concordInputs = hasConcord
      ? [
          concordPath,
          concordTsnetPath,
          p.join(concordDir, concordLicenseName),
          p.join(concordDir, concordThirdPartyNoticesName),
        ]
      : const <String>[];
  if (!target.hasHelper) {
    _log.info('Done in ${stopwatch.elapsed}: ${core.primaryOutput}');
    return _report([core], extraInputs: concordInputs);
  }

  final coreSha256 = await calcSha256(core.primaryOutput);
  final concordSha256 = hasConcord ? await calcSha256(concordPath) : null;
  final concordTsnetSha256 = hasConcord
      ? await calcSha256(concordTsnetPath)
      : null;
  final helper =
      await RustBuilder(
        rootDir: rootDir,
        config: config,
        cache: cache,
        notice: notice,
        harnessInputs: harnessInputs,
      ).build(
        target,
        coreSha256,
        concordCoreSha256: concordSha256,
        concordTsnetSha256: concordTsnetSha256,
      );
  final manifestPath = p.join(
    rootDir,
    config.outputDir,
    target.platformDir,
    coreManifestName,
  );
  writeCoreManifest(
    path: manifestPath,
    coreSha256: coreSha256,
    concordSha256: concordSha256,
    concordTsnetSha256: concordTsnetSha256,
  );

  _log.info(
    'Done in ${stopwatch.elapsed}: ${core.primaryOutput}, '
    '${helper.primaryOutput}',
  );
  return _report(
    [core, helper],
    extraInputs: concordInputs,
    extraOutputs: [manifestPath],
  );
}

const concordLicenseName = 'CONCORD_LICENSE';
const concordThirdPartyNoticesName = 'CONCORD_THIRD_PARTY_NOTICES.md';

bool validateConcordStaging({
  required String concordDir,
  required String concordPath,
  required String concordTsnetPath,
  required bool required,
}) {
  final hasConcord = _isNonEmptyRegularFile(concordPath);
  final hasConcordTsnet = _isNonEmptyRegularFile(concordTsnetPath);
  if (required && (!hasConcord || !hasConcordTsnet)) {
    throw BuildException(
      'Concord binaries are required but missing under $concordDir',
    );
  }
  if (hasConcord != hasConcordTsnet) {
    throw BuildException(
      'Concord core and companion library must both be staged in $concordDir',
    );
  }
  if (hasConcord) {
    final hasLicense = _isNonEmptyRegularFile(
      p.join(concordDir, concordLicenseName),
    );
    final hasNotices = _isNonEmptyRegularFile(
      p.join(concordDir, concordThirdPartyNoticesName),
    );
    if (!hasLicense || !hasNotices) {
      throw BuildException(
        'Concord notices are required when Concord is staged in $concordDir',
      );
    }
  }
  return hasConcord;
}

bool _isNonEmptyRegularFile(String path) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type != FileSystemEntityType.file) return false;
  return File(path).lengthSync() > 0;
}

BuildReport _report(
  List<BuildExecution> results, {
  List<String> extraInputs = const [],
  List<String> extraOutputs = const [],
}) {
  final inputs = <String>{...extraInputs};
  final outputs = <String>{...extraOutputs};
  for (final result in results) {
    inputs.addAll(result.inputs);
    outputs.addAll(result.outputs);
  }
  return BuildReport(
    inputs: inputs.toList()..sort(),
    outputs: outputs.toList()..sort(),
    rebuilt: results.any((result) => result.rebuilt),
  );
}
