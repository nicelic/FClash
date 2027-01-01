part of '../action.dart';

typedef BackupDelivery = Future<bool> Function(String archivePath);

/// Returns the archive to restore, or null when the user backed out. A source
/// that downloads writes to [downloadPath], which is removed afterwards.
typedef BackupFetch = Future<String?> Function(String downloadPath);

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  Future<bool> backup(BackupDelivery deliver) {
    return _withWorkDir((workDir) async {
      return deliver(await _createArchive(workDir));
    });
  }

  Future<bool> restore(RestoreOption option, BackupFetch fetch) {
    return _withWorkDir((workDir) async {
      final archivePath = await fetch(join(workDir, 'download.zip'));
      if (archivePath == null) {
        return false;
      }
      final stagingDirPath = join(workDir, 'staging');
      final MigrationData data;
      try {
        data = await restoreTask((
          archivePath: archivePath,
          stagingDirPath: stagingDirPath,
        ));
      } on BackupException catch (e) {
        throw MessageException(switch (e.failure) {
          BackupFailure.invalid => currentAppLocalizations.invalidBackupFile,
          BackupFailure.newerVersion =>
            currentAppLocalizations.backupFromNewerVersion,
        });
      }
      await applyRestore(data, option, stagingDirPath: stagingDirPath);
      return true;
    });
  }

  Future<bool> _withWorkDir(Future<bool> Function(String workDir) run) async {
    final workDir = Directory(join(await appPath.tempPath, 'backup$uniqueId'));
    await DiskWriteCenter.instance.ensureDir(workDir.path);
    try {
      return await run(workDir.path);
    } finally {
      await workDir.safeDelete(recursive: true);
      await _discardLegacyStaging();
    }
  }

  /// Earlier versions staged restores in the home directory and never removed
  /// the downloaded archive.
  Future<void> _discardLegacyStaging() async {
    final homeDirPath = await appPath.homeDirPath;
    await File(join(homeDirPath, 'backup.zip')).safeDelete();
    await Directory(join(homeDirPath, 'restore')).safeDelete(recursive: true);
  }

  Future<String> _createArchive(String workDir) async {
    final (profiles, scriptIds, providers) = await (
      database.profilesDao.query().get(),
      database.scriptsDao.query().map((item) => item.id).get(),
      database.clashProvidersDao.query().get(),
    ).wait;
    final configMap = ref.read(configProvider).toJson();
    configMap['version'] = await preferences.getVersion();
    final archivePath = join(workDir, 'backup.zip');
    await backupTask((
      archivePath: archivePath,
      configMap: configMap,
      homeDirPath: await appPath.homeDirPath,
      entries: BackupEntries.of(
        profileIds: profiles.map((item) => item.id),
        scriptIds: scriptIds,
        providers: providers,
        groupProfiles: profiles,
      ),
    ));
    return archivePath;
  }

  @visibleForTesting
  Future<void> applyRestore(
    MigrationData data,
    RestoreOption option, {
    String? stagingDirPath,
  }) async {
    final configMap = data.configMap;
    final config = option == RestoreOption.onlyProfiles || configMap == null
        ? null
        : Config.fromJson(configMap);
    final isOverride =
        ref.read(appSettingProvider).restoreStrategy ==
        RestoreStrategy.override;
    final previousProviders = await database.clashProvidersDao.query().get();
    final existingChains = isOverride || data.proxyChains.isEmpty
        ? const <ProxyChain>[]
        : await database.proxyChainsDao.queryAll().get();
    final chainRestore = _normalizeRestoredProxyChains(
      existing: existingChains,
      incoming: data.proxyChains,
    );
    final restoredChains = chainRestore.chains;
    final restoredProfiles = chainRestore.renamedByProfile.isEmpty
        ? data.profiles
        : [
            for (final profile in data.profiles)
              _applyRenamedChainsToProfile(
                profile,
                chainRestore.renamedByProfile[profile.id],
              ),
          ];
    final restoredRules = chainRestore.renamedByProfile.isEmpty
        ? data.rules
        : [
            for (final rule in data.rules)
              _applyRenamedChainsToRule(
                rule,
                chainRestore.renamedByProfile[rule.profileId],
              ),
          ];
    final restoredProtocolOverrides =
        isOverride || data.protocolParamOverrides.isEmpty
        ? data.protocolParamOverrides
        : _deduplicateRestoredProtocolParamOverrides(
            existing: await database.protocolParamOverridesDao.queryAll().get(),
            incoming: data.protocolParamOverrides,
          );
    final putBack = stagingDirPath == null
        ? null
        : await _copyStagedFiles(data, stagingDirPath);
    try {
      await database.restore(
        restoredProfiles,
        data.scripts,
        restoredRules,
        data.disabledRules,
        data.proxyGroups,
        clashProviders: data.clashProviders,
        customProxies: data.customProxies,
        proxyDialers: data.proxyDialers,
        proxyChains: restoredChains,
        protocolParamOverrides: restoredProtocolOverrides,
        isOverride: isOverride,
      );
    } catch (_) {
      await putBack?.call();
      rethrow;
    }
    await _clearReplacedProviderCaches(previousProviders);
    await _clearOutdatedCompiledRuleSets(data.clashProviders);
    if (isOverride) {
      await _clearOrphanGroupMemberDirs(data.profiles);
    }
    if (config == null) {
      return;
    }
    // A desktop backup carries no package lists; the apps picked here stay.
    final accessControlProps = config.vpnProps.accessControlProps.hasPackages
        ? config.vpnProps.accessControlProps
        : ref.read(vpnSettingProvider).accessControlProps;
    final mergedAppAccess = ref
        .read(appAccessControlSettingProvider)
        .mergeFromBackup(
          config.appAccessControlConfig,
          currentPlatformKey: currentAccessControlPlatformKey(),
        );
    writeConfig(
      ref,
      config.copyWith(
        davProps: config.davProps ?? ref.read(davSettingProvider),
        vpnProps: config.vpnProps.copyWith(
          accessControlProps: accessControlProps,
        ),
        appAccessControlConfig: mergedAppAccess,
      ),
    );
  }

  /// The files go in before the rows that name them, so the returned callback
  /// is how a restore whose rows fail takes them back out.
  Future<Future<void> Function()> _copyStagedFiles(
    MigrationData data,
    String stagingDirPath,
  ) async {
    final homeDirPath = await appPath.homeDirPath;
    final replacedDirPath = join(stagingDirPath, 'replaced');
    final copied = <String, bool>{};
    Future<void> putBack() async {
      Object? firstError;
      StackTrace? firstStack;
      for (final MapEntry(key: entry, value: replaced) in copied.entries) {
        final target = BackupEntries.resolve(homeDirPath, entry);
        try {
          if (replaced) {
            await File(
              BackupEntries.resolve(replacedDirPath, entry),
            ).safeCopy(target);
          } else {
            await File(target).safeDelete();
          }
        } catch (error, stackTrace) {
          firstError ??= error;
          firstStack ??= stackTrace;
        }
      }
      if (firstError != null) {
        Error.throwWithStackTrace(firstError, firstStack!);
      }
    }

    try {
      for (final entry in BackupEntries.ofData(data)) {
        final staged = File(BackupEntries.resolve(stagingDirPath, entry));
        if (!await staged.exists()) {
          continue;
        }
        final target = File(BackupEntries.resolve(homeDirPath, entry));
        final replaced = await target.exists();
        if (replaced) {
          await target.safeCopy(BackupEntries.resolve(replacedDirPath, entry));
        }
        copied[entry] = replaced;
        await staged.safeCopy(target.path);
      }
    } catch (_) {
      await putBack();
      rethrow;
    }
    return putBack;
  }

  Future<void> _clearReplacedProviderCaches(
    List<ClashProvider> previousProviders,
  ) async {
    final kept = (await database.clashProvidersDao.fileNames().get()).toSet();
    for (final provider in previousProviders) {
      if (kept.contains(provider.fileName)) {
        continue;
      }
      await File(await provider.path).safeDelete();
      await File(await provider.compiledPath).safeDelete();
    }
  }

  /// A restored source outdates the mrs compiled from the one it replaced.
  Future<void> _clearOutdatedCompiledRuleSets(
    List<ClashProvider> restored,
  ) async {
    for (final provider in restored) {
      if (!provider.isRemote) {
        await File(await provider.compiledPath).safeDelete();
      }
    }
  }

  Profile _applyRenamedChainsToProfile(
    Profile profile,
    Map<String, String>? renamed,
  ) {
    if (renamed == null || renamed.isEmpty) {
      return profile;
    }
    var next = profile;
    for (final entry in renamed.entries) {
      next = renameProxyChainInProfile(
        next,
        oldName: entry.key,
        newName: entry.value,
      );
    }
    return next;
  }

  Rule _applyRenamedChainsToRule(Rule rule, Map<String, String>? renamed) {
    if (renamed == null || renamed.isEmpty) {
      return rule;
    }
    final target = rule.ruleTarget?.trim();
    final nextTarget = target == null ? null : renamed[target];
    if (nextTarget == null || nextTarget == rule.ruleTarget) {
      return rule;
    }
    return rule.copyWith(ruleTarget: nextTarget);
  }

  ({List<ProxyChain> chains, Map<int, Map<String, String>> renamedByProfile})
  _normalizeRestoredProxyChains({
    required List<ProxyChain> existing,
    required List<ProxyChain> incoming,
  }) {
    if (incoming.isEmpty) {
      return (chains: incoming, renamedByProfile: const {});
    }
    final takenByProfile = <int, Set<String>>{};
    final existingIdByProfile = <int, Map<int, String>>{};
    final existingIds = <int>{};
    for (final chain in existing) {
      final name = chain.name.trim();
      takenByProfile.putIfAbsent(chain.profileId, () => {}).add(name);
      existingIdByProfile.putIfAbsent(chain.profileId, () => {})[chain.id] =
          name;
      existingIds.add(chain.id);
    }
    final assignedIds = <int>{};
    final result = <ProxyChain>[];
    final renamedByProfile = <int, Map<String, String>>{};
    final incomingClaimedByProfile = <int, Set<String>>{};
    for (final chain in incoming) {
      final rawTrimmed = chain.name.trim();
      final base =
          rawTrimmed.isEmpty || isReservedOrDerivedProxyChainName(rawTrimmed)
          ? 'chain'
          : rawTrimmed;
      final taken = takenByProfile.putIfAbsent(chain.profileId, () => {});
      final previousName = existingIdByProfile[chain.profileId]?[chain.id];
      if (previousName != null) {
        taken.remove(previousName);
      }
      var candidate = base;
      var suffix = 2;
      while (isReservedOrDerivedProxyChainName(candidate) ||
          !taken.add(candidate)) {
        candidate = '$base ($suffix)';
        suffix++;
      }
      if (candidate != rawTrimmed &&
          rawTrimmed.isNotEmpty &&
          !incomingClaimedByProfile
              .putIfAbsent(chain.profileId, () => {})
              .contains(rawTrimmed)) {
        renamedByProfile.putIfAbsent(chain.profileId, () => {})[rawTrimmed] =
            candidate;
      }
      if (rawTrimmed.isNotEmpty) {
        incomingClaimedByProfile
            .putIfAbsent(chain.profileId, () => {})
            .add(rawTrimmed);
      }
      // Reassign ID if another profile already owns it to avoid PK overwrite.
      var resolvedId = chain.id;
      final ownedBySameProfile = previousName != null;
      if ((!ownedBySameProfile && existingIds.contains(resolvedId)) ||
          !assignedIds.add(resolvedId)) {
        do {
          resolvedId = snowflake.id;
        } while (existingIds.contains(resolvedId) ||
            !assignedIds.add(resolvedId));
      }
      result.add(
        candidate == chain.name && resolvedId == chain.id
            ? chain
            : chain.copyWith(id: resolvedId, name: candidate),
      );
    }
    return (chains: result, renamedByProfile: renamedByProfile);
  }

  List<ProtocolParamOverride> _deduplicateRestoredProtocolParamOverrides({
    required List<ProtocolParamOverride> existing,
    required List<ProtocolParamOverride> incoming,
  }) {
    final existingIdByKey = <(int, ProtocolParamType), int>{
      for (final item in existing) (item.profileId, item.protocol): item.id,
    };
    final existingIds = <int>{for (final item in existing) item.id};
    final assignedIds = <int>{};
    final resultByKey = <(int, ProtocolParamType), ProtocolParamOverride>{};
    for (final item in incoming) {
      final key = (item.profileId, item.protocol);
      final existingId = existingIdByKey[key];
      var resolvedId = existingId ?? item.id;
      if (existingId == null &&
          (existingIds.contains(resolvedId) ||
              assignedIds.contains(resolvedId))) {
        do {
          resolvedId = snowflake.id;
        } while (existingIds.contains(resolvedId) ||
            assignedIds.contains(resolvedId));
      }
      final prev = resultByKey[key];
      if (prev != null) {
        assignedIds.remove(prev.id);
      }
      assignedIds.add(resolvedId);
      resultByKey[key] = resolvedId == item.id
          ? item
          : item.copyWith(id: resolvedId);
    }
    return resultByKey.values.toList();
  }

  Future<void> _clearOrphanGroupMemberDirs(List<Profile> profiles) async {
    final root = Directory(await appPath.groupMembersRootPath);
    if (!await root.exists()) {
      return;
    }
    final liveGroupIds = {
      for (final profile in profiles)
        if (profile.type == ProfileType.group) profile.id.toString(),
    };
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      if (!liveGroupIds.contains(basename(entity.path))) {
        await entity.safeDelete(recursive: true);
      }
    }
  }
}
