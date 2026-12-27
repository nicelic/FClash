part of '../action.dart';

@Riverpod(keepAlive: true)
class StoreAction extends _$StoreAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  Future<void> _configSaveChain = Future.value();
  var _saveGeneration = 0;

  @override
  void build() {}

  Future<void> shakingStore() async {
    // The lists leave out rows they cannot read, whose files must survive, and
    // the tables may not hold an optimistic write yet.
    final memoryProfiles = ref.read(profilesProvider);
    final dbProfiles = await database.profilesDao.query().get();
    final profileIds = {
      ...memoryProfiles.map((item) => item.id),
      ...dbProfiles.map((item) => item.id),
      ...await database.profilesDao.ids().get(),
    };
    final liveGroupMemberIds = <int, Set<int>>{};
    for (final profile in [...memoryProfiles, ...dbProfiles]) {
      if (profile.type != ProfileType.group) continue;
      final members = liveGroupMemberIds.putIfAbsent(profile.id, () => {});
      for (final member in profile.groupMembers) {
        members.add(member.id);
      }
    }
    final scripts = await ref.read(scriptsProvider.future);
    final scriptIds = {
      ...scripts.map((item) => item.id),
      ...await database.scriptsDao.ids().get(),
    };
    final providerFileNames = await database.clashProvidersDao
        .fileNames()
        .get();
    final pathsToDelete = await shakingProfileTask((
      profileIds: profileIds,
      scriptIds: scriptIds,
      providerFileNames: providerFileNames,
      liveGroupMemberIds: liveGroupMemberIds,
    ));
    await Future.wait(pathsToDelete.map(safeDeletePath));
  }

  void savePreferencesDebounce() {
    final generation = _saveGeneration;
    debouncer.call(FunctionTag.savePreferences, () async {
      if (generation != _saveGeneration) {
        return;
      }
      await savePreferencesNow();
    });
  }

  Future<void> savePreferencesNow() {
    debouncer.cancel(FunctionTag.savePreferences);
    final generation = _saveGeneration;
    final snapshot = ref.read(configProvider);
    final completer = Completer<void>();
    _configSaveChain = _configSaveChain.then((_) async {
      if (generation != _saveGeneration) {
        completer.complete();
        return;
      }
      try {
        await preferences.saveConfig(snapshot);
      } catch (error) {
        commonPrint.log(
          'saveConfig failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      } finally {
        completer.complete();
      }
    });
    return completer.future;
  }

  Future handleClear() async {
    _saveGeneration++;
    debouncer.cancel(FunctionTag.savePreferences);
    await _configSaveChain;
    final profileIds = ref
        .read(profilesProvider)
        .map((item) => item.id)
        .toSet();
    final providersDir = Directory(await appPath.getProvidersRootPath());
    if (await providersDir.exists()) {
      await for (final entity in providersDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final profileId = int.tryParse(basename(entity.path));
        if (profileId != null && profileId > 0) {
          profileIds.add(profileId);
        }
      }
    }
    final clearResults = await Future.wait(
      profileIds.map((profileId) async {
        try {
          return await _core.clearEffect(profileId);
        } catch (error) {
          return 'clearEffect($profileId) failed: $error';
        }
      }),
    );
    for (final error in clearResults.where((error) => error.isNotEmpty)) {
      commonPrint.log(error, logLevel: LogLevel.warning);
    }
    await clearAppData();
    unawaited(ref.read(systemActionProvider.notifier).handleExit(false));
  }
}
