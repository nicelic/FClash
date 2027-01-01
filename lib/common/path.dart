import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

class AppPath {
  static AppPath? _instance;
  static bool get isInitialized => _instance != null;
  Completer<Directory> dataDir = Completer();
  late final Future<Directory?> _downloadDir = downloadDirectory();
  Completer<Directory> tempDir = Completer();
  Completer<Directory> cacheDir = Completer();
  late String appDirPath;

  @visibleForTesting
  static Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory;

  @visibleForTesting
  static Future<Directory> Function() temporaryDirectory =
      getTemporaryDirectory;

  @visibleForTesting
  static Future<Directory> Function() cacheDirectory =
      getApplicationCacheDirectory;

  @visibleForTesting
  static Future<Directory?> Function() downloadDirectory =
      getDownloadsDirectory;

  AppPath._internal() {
    appDirPath = join(dirname(Platform.resolvedExecutable));
    supportDirectory().then((value) {
      dataDir.complete(value);
    });
    temporaryDirectory().then((value) {
      tempDir.complete(value);
    });
    cacheDirectory().then((value) {
      cacheDir.complete(value);
    });
  }

  factory AppPath() {
    _instance ??= AppPath._internal();
    return _instance!;
  }

  String get executableExtension {
    return system.isWindows ? '.exe' : '';
  }

  String get executableDirPath {
    final currentExecutablePath = Platform.resolvedExecutable;
    return dirname(currentExecutablePath);
  }

  String get corePath {
    return join(executableDirPath, 'FlClashCore$executableExtension');
  }

  String get concordCorePath {
    return join(executableDirPath, '$concordCoreName$executableExtension');
  }

  String get concordTsnetPath {
    final fileName = system.isWindows
        ? 'concord_tsnet.dll'
        : system.isMacOS
        ? 'libconcord_tsnet.dylib'
        : 'libconcord_tsnet.so';
    return join(executableDirPath, fileName);
  }

  String get helperPath {
    return join(executableDirPath, '$appHelperService$executableExtension');
  }

  Future<String> get downloadDirPath async {
    final directory = await _downloadDir;
    return directory?.path ?? await homeDirPath;
  }

  Future<String> get homeDirPath async {
    final directory = await dataDir.future;
    return directory.path;
  }

  Future<String> get databasePath async {
    final mHomeDirPath = await homeDirPath;
    return join(mHomeDirPath, 'database.sqlite');
  }

  Future<String> get tempFilePath async {
    final mTempDir = await tempDir.future;
    return join(mTempDir.path, 'temp$uniqueId');
  }

  Future<String> get coreStagingRootPath async {
    final mHomeDirPath = await homeDirPath;
    return join(mHomeDirPath, coreStagingDirectoryName);
  }

  Future<String> get coreTempFilePath async {
    return join(await coreStagingRootPath, 'tmp_$uniqueId.yaml');
  }

  Future<Directory> createCoreStagingDir(String prefix) async {
    final dir = Directory(
      join(await coreStagingRootPath, '${prefix}_$uniqueId'),
    );
    await DiskWriteCenter.instance.ensureDir(dir.path);
    return dir;
  }

  Future<void> cleanupStaleCoreStaging({
    Duration maxAge = const Duration(hours: 1),
  }) async {
    try {
      final root = Directory(await coreStagingRootPath);
      if (!await root.exists()) {
        return;
      }
      final cutoff = DateTime.now().subtract(maxAge);
      await for (final entity in root.list(followLinks: false)) {
        try {
          final type = await FileSystemEntity.type(
            entity.path,
            followLinks: false,
          );
          final shouldDelete =
              type == FileSystemEntityType.link ||
              (await entity.stat()).modified.isBefore(cutoff);
          if (shouldDelete) {
            await DiskWriteCenter.instance.deletePath(
              entity.path,
              recursive: true,
            );
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<String> get lockFilePath async {
    final homeDirPath = await appPath.homeDirPath;
    return join(homeDirPath, 'FlClash.lock');
  }

  Future<String> get configFilePath async {
    final mHomeDirPath = await homeDirPath;
    return join(mHomeDirPath, 'config.yaml');
  }

  Future<String> get profilesPath async {
    final directory = await dataDir.future;
    return join(directory.path, profilesDirectoryName);
  }

  Future<String> getProfilePath(String fileName) async {
    return join(await profilesPath, '$fileName.yaml');
  }

  Future<String> get rawProfilesRootPath async {
    return join(await profilesPath, rawProfilesDirectoryName);
  }

  Future<String> getRawProfilePath(String fileName) async {
    return join(await rawProfilesRootPath, '$fileName.yaml');
  }

  Future<String> get groupMembersRootPath async {
    return join(await profilesPath, groupMembersDirectoryName);
  }

  Future<String> getGroupMemberDirPath(int groupId) async {
    return join(await groupMembersRootPath, groupId.toString());
  }

  Future<String> getGroupMemberPath(int groupId, int memberId) async {
    return join(await getGroupMemberDirPath(groupId), '$memberId.yaml');
  }

  Future<String> get scriptsDirPath async {
    final path = await homeDirPath;
    return join(path, 'scripts');
  }

  Future<String> getScriptPath(String fileName) async {
    final path = await scriptsDirPath;
    return join(path, '$fileName.js');
  }

  Future<String> get providerCacheRootPath async {
    final directory = await homeDirPath;
    return join(directory, providersDirectoryName);
  }

  Future<String> getProviderCachePath(String fileName) async {
    return join(
      await providerCacheRootPath,
      rulesProviderDirectoryName,
      fileName,
    );
  }

  Future<String> getProvidersRootPath() async {
    final directory = await profilesPath;
    return join(directory, providersDirectoryName);
  }

  Future<String> getProviderDirPath(int profileId, String type) async {
    final directory = await getProvidersRootPath();
    return join(directory, profileId.toString(), type);
  }

  Future<void> ensureProviderDirs(int profileId) async {
    for (final type in const [
      proxiesProviderDirectoryName,
      rulesProviderDirectoryName,
    ]) {
      final directory = Directory(await getProviderDirPath(profileId, type));
      if (await directory.exists()) {
        continue;
      }
      await DiskWriteCenter.instance.ensureDir(directory.path);
    }
  }

  Future<String> get tempPath async {
    final directory = await tempDir.future;
    return directory.path;
  }
}

final appPath = AppPath();

String getBackupFileName() {
  return '${appName}_backup_${DateTime.now().show}.zip';
}

String get logFileName {
  return '${appName}_${DateTime.now().show}.log';
}
