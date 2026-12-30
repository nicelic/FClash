import 'dart:convert';
import 'dart:io';

import 'package:rust_api/rust_api.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/migration.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

enum BackupFailure { invalid, newerVersion }

final class BackupException implements Exception {
  final BackupFailure failure;

  const BackupException(this.failure);

  @override
  String toString() => 'BackupException(${failure.name})';
}

/// Archive entries mirror the data directory, so an entry name is also the
/// file's path relative to the home directory.
abstract final class BackupEntries {
  static String profile(Object id) => '$profilesDirectoryName/$id.yaml';

  static String rawProfile(Object id) =>
      '$profilesDirectoryName/$rawProfilesDirectoryName/$id.yaml';

  static String groupMember(Object groupId, Object memberId) =>
      '$profilesDirectoryName/$groupMembersDirectoryName/$groupId/$memberId.yaml';

  static String script(Object id) => 'scripts/$id.js';

  static String provider(ClashProvider provider) =>
      '$providersDirectoryName/$rulesProviderDirectoryName/${provider.fileName}';

  /// A remote provider's cache belongs to the Core and downloads again.
  static List<String> of({
    required Iterable<int> profileIds,
    required Iterable<int> scriptIds,
    required Iterable<ClashProvider> providers,
    Iterable<Profile> groupProfiles = const [],
  }) {
    return [
      ...profileIds.map(profile),
      ...profileIds.map(rawProfile),
      for (final item in groupProfiles)
        for (final member in item.groupMembers) groupMember(item.id, member.id),
      ...scriptIds.map(script),
      ...providers.where((item) => !item.isRemote).map(provider),
    ];
  }

  static List<String> ofData(MigrationData data) {
    return of(
      profileIds: data.profiles.map((item) => item.id),
      scriptIds: data.scripts.map((item) => item.id),
      providers: data.clashProviders,
      groupProfiles: data.profiles,
    );
  }

  static String resolve(String root, String entry) {
    return joinAll([root, ...posix.split(entry)]);
  }
}

typedef BackupArchiveRequest = ({
  String archivePath,
  Map<String, Object?> configMap,
  String databaseSnapshotPath,
  String homeDirPath,
  List<String> entries,
});

typedef RestoreArchiveRequest = ({String archivePath, String stagingDirPath});

Future<void> backupTask(BackupArchiveRequest request) {
  return compute(_backupTask, request);
}

Future<void> _backupTask(BackupArchiveRequest request) {
  return writeBackupArchive(
    archivePath: request.archivePath,
    configMap: request.configMap,
    databaseSnapshotPath: request.databaseSnapshotPath,
    homeDirPath: request.homeDirPath,
    entries: request.entries,
  );
}

Future<MigrationData> restoreTask(RestoreArchiveRequest request) {
  return compute(_restoreTask, request);
}

Future<MigrationData> _restoreTask(RestoreArchiveRequest request) {
  return readBackupArchive(
    archivePath: request.archivePath,
    stagingDirPath: request.stagingDirPath,
  );
}

@visibleForTesting
Future<void> writeBackupArchive({
  required String archivePath,
  required Map<String, Object?> configMap,
  required String databaseSnapshotPath,
  required String homeDirPath,
  required Iterable<String> entries,
}) async {
  if (!await File(databaseSnapshotPath).exists()) {
    throw FileSystemException(
      'Database snapshot does not exist',
      databaseSnapshotPath,
    );
  }
  final status = RustUtilsFfi.instance.writeBackupZip(
    archivePath: archivePath,
    configEntryName: configJsonName,
    configJson: json.encode(configMap),
    entries: [
      (sourcePath: databaseSnapshotPath, archiveName: backupDatabaseName),
      for (final entry in entries)
        (
          sourcePath: BackupEntries.resolve(homeDirPath, entry),
          archiveName: entry,
        ),
    ],
  );
  if (status != 0) {
    throw FileSystemException('Failed to write backup archive', archivePath);
  }
}

/// Writes nothing outside [stagingDirPath]; the files the result names are left
/// there at their [BackupEntries] paths.
@visibleForTesting
Future<MigrationData> readBackupArchive({
  required String archivePath,
  required String stagingDirPath,
}) async {
  await _extract(archivePath, stagingDirPath);
  final configFile = File(join(stagingDirPath, configJsonName));
  if (!await configFile.exists()) {
    throw const BackupException(BackupFailure.invalid);
  }
  final configMap = _decodeConfig(await configFile.readAsString());
  final version = configMap['version'] ?? 0;
  if (version is! int) {
    throw const BackupException(BackupFailure.invalid);
  }
  if (version > Migration.currentVersion) {
    throw const BackupException(BackupFailure.newerVersion);
  }
  if (version == 0) {
    return migrateLegacyConfig(
      configMap: configMap,
      sourcePath: stagingDirPath,
      targetPath: stagingDirPath,
    );
  }
  final databaseFile = File(join(stagingDirPath, backupDatabaseName));
  if (!await databaseFile.exists()) {
    return MigrationData(configMap: configMap);
  }
  final schemaVersion = await _readSchemaVersion(databaseFile);
  final database = Database(
    driftDatabase(
      name: basenameWithoutExtension(backupDatabaseName),
      // Left unset, drift asks path_provider for a temp directory, and this
      // isolate has no platform channel to answer it.
      native: DriftNativeOptions(
        databaseDirectory: () async => Directory(stagingDirPath),
        tempDirectoryPath: () async => stagingDirPath,
      ),
    ),
  );
  try {
    if (schemaVersion > database.schemaVersion) {
      throw const BackupException(BackupFailure.newerVersion);
    }
    final results = await Future.wait([
      database.profilesDao.query().get(),
      database.scriptsDao.query().get(),
      (database.select(database.rules)..orderBy([
            (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
          ]))
          .map((item) => item.toRule())
          .get(),
      database
          .select(database.disabledRules)
          .map((item) => item.toDisabledRule())
          .get(),
      (database.select(database.proxyGroups)..orderBy([
            (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
          ]))
          .map((item) => item.toProxyGroup())
          .get(),
      database.clashProvidersDao.query().get(),
      database.customProxiesDao.query().get(),
      database.proxyDialers.readable((row) => row.toProxyDialer()).get(),
      database.proxyChainsDao.queryAll().get(),
      database.protocolParamOverridesDao.queryAll().get(),
    ]);
    return MigrationData(
      configMap: configMap,
      profiles: results[0].cast<Profile>(),
      scripts: results[1].cast<Script>(),
      rules: results[2].cast<Rule>(),
      disabledRules: results[3].cast<DisabledRule>(),
      proxyGroups: results[4].cast<ProxyGroup>(),
      clashProviders: results[5].cast<ClashProvider>(),
      customProxies: results[6].cast<CustomProxy>(),
      proxyDialers: results[7].cast<ProxyDialer>(),
      proxyChains: results[8].cast<ProxyChain>(),
      protocolParamOverrides: results[9].cast<ProtocolParamOverride>(),
    );
  } finally {
    await database.close();
  }
}

Future<void> _extract(String archivePath, String stagingDirPath) async {
  final status = RustUtilsFfi.instance.extractBackupZip(
    archivePath,
    stagingDirPath,
  );
  if (status != 0) {
    throw const BackupException(BackupFailure.invalid);
  }
}

Map<String, Object?> _decodeConfig(String source) {
  final Object? decoded;
  try {
    decoded = json.decode(source);
  } on FormatException {
    throw const BackupException(BackupFailure.invalid);
  }
  if (decoded is! Map<String, Object?>) {
    throw const BackupException(BackupFailure.invalid);
  }
  return decoded;
}

/// Opening the database through drift would already run its migrations, so the
/// version is read from the file header: SQLite keeps `user_version` as a
/// big-endian integer at byte 60.
Future<int> _readSchemaVersion(File databaseFile) async {
  final handle = await databaseFile.open();
  try {
    final header = await handle.read(64);
    if (header.length < 64) {
      throw const BackupException(BackupFailure.invalid);
    }
    return ByteData.sublistView(header).getInt32(60);
  } finally {
    await handle.close();
  }
}
