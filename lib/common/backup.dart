import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

enum BackupFailure { invalid, newerVersion }

final class BackupException implements Exception {
  final BackupFailure failure;

  const BackupException(this.failure);

  @override
  String toString() => 'BackupException(${failure.name})';
}

abstract final class BackupEntries {
  static String profile(Object id) => '$profilesDirectoryName/$id.yaml';

  static String rawProfile(Object id) =>
      '$profilesDirectoryName/$rawProfilesDirectoryName/$id.yaml';

  static String groupMember(Object groupId, Object memberId) =>
      '$profilesDirectoryName/$groupMembersDirectoryName/$groupId/$memberId.yaml';

  static String script(Object id) => 'scripts/$id.js';

  static String provider(ClashProvider provider) =>
      '$providersDirectoryName/$rulesProviderDirectoryName/${provider.fileName}';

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
  String homeDirPath,
  List<String> entries,
});

typedef RestoreArchiveRequest = ({String archivePath, String stagingDirPath});

Future<void> backupTask(BackupArchiveRequest request) {
  return writeBackupArchive(
    archivePath: request.archivePath,
    configMap: request.configMap,
    homeDirPath: request.homeDirPath,
    entries: request.entries,
  );
}

Future<MigrationData> restoreTask(RestoreArchiveRequest request) {
  return readBackupArchive(
    archivePath: request.archivePath,
    stagingDirPath: request.stagingDirPath,
  );
}

@visibleForTesting
Future<void> writeBackupArchive({
  required String archivePath,
  required Map<String, Object?> configMap,
  required String homeDirPath,
  required Iterable<String> entries,
}) {
  return database.writeBackupZip(
    archivePath: archivePath,
    configJson: json.encode(configMap),
    homeDir: homeDirPath,
    entries: entries.toList(),
  );
}

@visibleForTesting
Future<MigrationData> readBackupArchive({
  required String archivePath,
  required String stagingDirPath,
}) async {
  final String raw;
  try {
    raw = await readBackupZipJson(
      archivePath: archivePath,
      stagingDir: stagingDirPath,
    );
  } catch (error) {
    final text = error.toString();
    if (text.contains('backup_newer_version')) {
      throw const BackupException(BackupFailure.newerVersion);
    }
    throw const BackupException(BackupFailure.invalid);
  }
  final decoded = json.decode(raw) as Map<String, dynamic>;
  final configRaw = decoded['config'];
  final configMap = configRaw is Map
      ? Map<String, Object?>.from(configRaw)
      : null;
  final snapshotRaw = decoded['snapshot'];
  if (snapshotRaw is! Map) {
    return MigrationData(configMap: configMap);
  }
  final snap = decodeBackupSnapshot(Map<String, dynamic>.from(snapshotRaw));
  return MigrationData(
    configMap: configMap,
    profiles: snap.profiles,
    scripts: snap.scripts,
    rules: snap.rules,
    disabledRules: snap.disabledRules,
    proxyGroups: snap.proxyGroups,
    clashProviders: snap.clashProviders,
    customProxies: snap.customProxies,
    proxyDialers: snap.proxyDialers,
    proxyChains: snap.proxyChains,
    protocolParamOverrides: snap.protocolParamOverrides,
  );
}
