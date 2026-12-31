part of 'task.dart';

typedef ShakingStoreArgs = ({
  Iterable<int> profileIds,
  Iterable<int> scriptIds,
  Iterable<String> providerFileNames,
  Map<int, Set<int>>? liveGroupMemberIds,
});

Future<List<String>> shakingProfileTask(ShakingStoreArgs data) async {
  return shakeOrphanFilesJson(
    requestJson: json.encode({
      'profileIds': data.profileIds.toList(),
      'scriptIds': data.scriptIds.toList(),
      'providerFileNames': data.providerFileNames.toList(),
      if (data.liveGroupMemberIds != null)
        'liveGroupMemberIds': {
          for (final entry in data.liveGroupMemberIds!.entries)
            '${entry.key}': entry.value.toList(),
        },
      'profilesDirPath': await appPath.profilesPath,
      'rawProfilesDirPath': await appPath.rawProfilesRootPath,
      'groupMembersDirPath': await appPath.groupMembersRootPath,
      'providersDirPath': await appPath.getProvidersRootPath(),
      'providerCacheDirPath': await appPath.providerCacheRootPath,
      'scriptsDirPath': await appPath.scriptsDirPath,
    }),
  );
}

@visibleForTesting
List<String> shakeOrphanFiles({
  required Iterable<int> profileIds,
  required Iterable<int> scriptIds,
  required Iterable<String> providerFileNames,
  Map<int, Set<int>>? liveGroupMemberIds,
  required String profilesDirPath,
  String? rawProfilesDirPath,
  String? groupMembersDirPath,
  required String providersDirPath,
  required String providerCacheDirPath,
  required String scriptsDirPath,
}) {
  final List<String> targets = [];
  void scanDirectory(
    Directory dir,
    bool Function(String baseName) isLive, {
    bool includeDirectories = false,
  }) {
    if (!dir.existsSync()) return;
    final entities = dir.listSync(recursive: false, followLinks: false);

    for (final entity in entities) {
      final selected =
          entity is File || (includeDirectories && entity is Directory);
      if (!selected) {
        continue;
      }
      if (!isLive(basenameWithoutExtension(entity.path))) {
        targets.add(entity.path);
      }
    }
  }

  bool Function(String) isLiveId(Iterable<int> ids) {
    final liveIds = ids.toSet();
    return (baseName) => liveIds.contains(int.tryParse(baseName));
  }

  scanDirectory(Directory(profilesDirPath), isLiveId(profileIds));
  if (rawProfilesDirPath != null) {
    scanDirectory(Directory(rawProfilesDirPath), isLiveId(profileIds));
  }
  if (groupMembersDirPath != null) {
    scanDirectory(
      Directory(groupMembersDirPath),
      isLiveId(profileIds),
      includeDirectories: true,
    );
    if (liveGroupMemberIds != null) {
      final profileIdSet = profileIds.toSet();
      for (final entry in liveGroupMemberIds.entries) {
        if (!profileIdSet.contains(entry.key)) continue;
        scanDirectory(
          Directory(join(groupMembersDirPath, entry.key.toString())),
          isLiveId(entry.value),
        );
      }
    }
  }
  scanDirectory(
    Directory(providersDirPath),
    isLiveId(profileIds),
    includeDirectories: true,
  );
  scanDirectory(
    Directory(join(providerCacheDirPath, rulesProviderDirectoryName)),
    providerFileNames.toSet().contains,
  );
  scanDirectory(Directory(scriptsDirPath), isLiveId(scriptIds));
  return targets;
}

Future<String> encodeLogsTask(List<Log> data) {
  return Future.value(data.map((item) => item.toString()).join('\n'));
}
