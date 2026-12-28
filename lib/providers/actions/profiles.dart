part of '../action.dart';

enum ProtocolParamSaveStatus {
  applied,
  providerRefreshed,
  profileUnavailable,
  rolledBack,
}

typedef ProtocolParamSaveResult = ({
  ProtocolParamSaveStatus status,
  int matched,
  int modified,
});

typedef _RemoteMemberResult = ({
  int index,
  ProfileGroupMember member,
  SubscriptionInfo? subscriptionInfo,
  String? dispositionName,
  bool needsAgeKey,
  Object? error,
  StackTrace? stackTrace,
});

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  final _profileLocks = <int, Future<void>>{};

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  void build() {}

  void updateCurrentSelectedMap(String groupName, String proxyName) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile != null &&
        currentProfile.selectedMap[groupName] != proxyName) {
      final selectedMap = Map<String, String>.from(currentProfile.selectedMap)
        ..[groupName] = proxyName;
      ref
          .read(profilesProvider.notifier)
          .put(currentProfile.copyWith(selectedMap: selectedMap));
    }
  }

  bool _profileExists(int id) =>
      ref.read(profilesProvider).any((item) => item.id == id);

  Future<void> deleteProfile(int id) async {
    await _runProfileExclusive(id, () async {
      await ref.read(profilesProvider.notifier).del(id);
      unawaited(
        autoUpdateStateStore
            .remove('profile_$id')
            .then((_) => autoUpdateStateStore.flush()),
      );
      ref.read(proxiesActionProvider.notifier).clearPendingAutoDelayTest(id);
      ref.read(nodeRegionProvider.notifier).removeProfile(id);
      await clearEffect(id);
      final currentProfileId = ref.read(currentProfileIdProvider);
      if (currentProfileId == id) {
        final profiles = ref.read(profilesProvider);
        if (profiles.isNotEmpty) {
          final updateId = profiles.first.id;
          ref.read(currentProfileIdProvider.notifier).value = updateId;
        } else {
          ref.read(currentProfileIdProvider.notifier).value = null;
          unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
        }
      }
    });
  }

  Future<String> validateConfigWithData(String data) async {
    return _core.validateConfigWithData(data);
  }

  bool _isProfileAutoUpdateEligible(Profile profile) {
    if (!profile.autoUpdate) {
      return false;
    }
    if (profile.type == ProfileType.url) {
      return true;
    }
    return profile.type == ProfileType.group && profile.hasRemoteGroupMembers;
  }

  Duration? _nextProfilesAutoUpdateDelay(List<Profile> profiles, DateTime now) {
    Duration? minDelay;
    for (final profile in profiles) {
      if (!_isProfileAutoUpdateEligible(profile)) {
        continue;
      }
      final delay = _profileLocks.containsKey(profile.id)
          ? const Duration(seconds: 15)
          : computeNextAutoUpdateDelay(
              now: now,
              lastSuccess: profile.lastUpdateDate,
              interval: profile.autoUpdateDuration,
              entry: autoUpdateStateStore.entryFor(profile.updatingKey),
            );
      if (minDelay == null || delay < minDelay) {
        minDelay = delay;
      }
    }
    return minDelay;
  }

  Future<Duration?> autoUpdateProfiles({bool requireCoreReady = false}) async {
    final profiles = ref.read(profilesProvider);
    final eligible = [
      for (final profile in profiles)
        if (_isProfileAutoUpdateEligible(profile)) profile,
    ];
    if (eligible.isEmpty) {
      return null;
    }
    await autoUpdateStateStore.ensureLoaded();
    await autoUpdateStateStore.prunePrefix('profile_', {
      for (final profile in profiles) profile.updatingKey,
    });
    final now = DateTime.now();
    final due = <Profile>[];
    for (final profile in eligible) {
      if (_profileLocks.containsKey(profile.id)) {
        continue;
      }
      final delay = computeNextAutoUpdateDelay(
        now: now,
        lastSuccess: profile.lastUpdateDate,
        interval: profile.autoUpdateDuration,
        entry: autoUpdateStateStore.entryFor(profile.updatingKey),
      );
      if (delay == Duration.zero) {
        due.add(profile);
      }
    }
    if (due.isNotEmpty) {
      if (requireCoreReady &&
          ref.read(coreStatusProvider) != CoreStatus.connected) {
        return null;
      }
      for (final profile in due) {
        if (!_profileExists(profile.id) ||
            _profileLocks.containsKey(profile.id)) {
          continue;
        }
        final succeeded = await _updateProfileForAuto(profile);
        if (!succeeded && _profileExists(profile.id)) {
          await autoUpdateStateStore.recordFailure(
            profile.updatingKey,
            DateTime.now(),
          );
        }
      }
      await autoUpdateStateStore.flush();
    }
    return _nextProfilesAutoUpdateDelay(
      ref.read(profilesProvider),
      DateTime.now(),
    );
  }

  Future<bool> _updateProfileForAuto(Profile profile) async {
    if (profile.type == ProfileType.group) {
      return _updateGroupProfile(
        profile,
        showLoading: false,
        interactive: false,
      );
    }
    try {
      await updateProfile(profile, interactive: false);
      return true;
    } catch (e) {
      commonPrint.log(compactError(e), logLevel: LogLevel.warning);
      return false;
    }
  }

  void putProfile(Profile profile) {
    final isNew = !ref
        .read(profilesProvider)
        .any((item) => item.id == profile.id);
    ref.read(profilesProvider.notifier).put(profile);
    if (isNew && profile.type != ProfileType.custom) {
      ref
          .read(proxiesActionProvider.notifier)
          .markPendingAutoDelayTest(profile.id);
    }
    if (ref.read(currentProfileIdProvider) != null) return;
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
  }

  Future<List<Profile>> providerUsers(Profile profile) async {
    if (profile.type == ProfileType.custom) {
      return const [];
    }
    final users = await ref
        .read(clashProvidersActionProvider.notifier)
        .profilesReferencing(ProviderKind.proxy, profile.realLabel);
    return [
      for (final user in users)
        if (user.id != profile.id) user,
    ];
  }

  /// Where a profile's own group takes a name, the name stands for that group.
  Future<List<Profile>> proxyUsers(Set<String> names) async {
    final (ruleTargets, dialerTargets) = await (
      database.rulesDao.targetsNaming(names),
      database.proxyDialersDao.targetsNaming(names),
    ).wait;
    final users = <Profile>[];
    for (final profile in ref.read(profilesProvider)) {
      if (profile.type != ProfileType.custom) {
        continue;
      }
      final groups = await database.proxyGroupsDao.query(profile.id).get();
      final inUse = proxyNamesInUse(
        names.difference({for (final group in groups) group.name}),
        groups: groups,
        ruleTargets: ruleTargets[profile.id] ?? const {},
        dialerTargets: dialerTargets[profile.id] ?? const {},
        overrides: profile.overrides,
      );
      if (inUse.isNotEmpty) {
        users.add(profile);
      }
    }
    return users;
  }

  Future<Set<String>> groupsInUse(int profileId, Set<int> groupIds) async {
    final groups = await database.proxyGroupsDao.query(profileId).get();
    final names = {
      for (final group in groups)
        if (groupIds.contains(group.id)) group.name,
    };
    final (ruleTargets, dialerTargets) = await (
      database.rulesDao.targetsNaming(names),
      database.proxyDialersDao.targetsNaming(names),
    ).wait;
    return proxyNamesInUse(
      names,
      groups: groups.where((group) => !groupIds.contains(group.id)),
      ruleTargets: ruleTargets[profileId] ?? const {},
      dialerTargets: dialerTargets[profileId] ?? const {},
      overrides:
          ref.read(profilesProvider).getProfile(profileId)?.overrides ??
          const ProfileOverrides(),
    );
  }

  Future<void> updateProfiles() async {
    for (final profile in ref.read(profilesProvider)) {
      if (profile.type != ProfileType.url &&
          profile.type != ProfileType.group) {
        continue;
      }
      await updateProfile(profile, showLoading: true);
    }
  }

  Future<void> updateProfile(
    Profile profile, {
    bool showLoading = false,
    bool interactive = true,
  }) async {
    if (profile.type == ProfileType.group) {
      await updateGroupProfile(
        profile,
        showLoading: showLoading,
        interactive: interactive,
      );
      return;
    }
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    var updatedOk = false;
    try {
      await _runProfileExclusive(profile.id, () async {
        if (!_profileExists(profile.id)) {
          return;
        }
        ref.read(profilesProvider.notifier).put(profile);
        final newProfile = await profile.update(
          validate: (path, key) => _core.validateProfile(path, key),
          transformYaml: (yaml) async {
            final paramOverrides = await database.protocolParamOverridesDao
                .query(profile.id)
                .get();
            if (paramOverrides.isEmpty) {
              return yaml;
            }
            return _applyProtocolParamOverridesToYaml(
              profile.id,
              yaml,
              paramOverrides,
            );
          },
          validatePatchedPath: (tempPath) async {
            final paramOverrides = await database.protocolParamOverridesDao
                .query(profile.id)
                .get();
            if (paramOverrides.isNotEmpty) {
              await _validatePatchedProxiesForOverrides(
                tempPath,
                paramOverrides,
              );
            }
          },
        );
        if (!_profileExists(profile.id)) {
          await File(
            await appPath.getProfilePath(profile.id.toString()),
          ).safeDelete();
          return;
        }
        ref.read(profilesProvider.notifier).put(newProfile);
        _markProfileContentChanged(newProfile.id);
        await autoUpdateStateStore.recordSuccess(
          profile.updatingKey,
          DateTime.now(),
        );
        unawaited(autoUpdateStateStore.flush());
        await _reconcileProxyChainsLocked(newProfile);
        updatedOk = true;
      });
      if (updatedOk) {
        await _reloadOrRefreshProfile(profile.id, silence: true);
      }
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(profile.updatingKey, operation);
      }
    }
  }

  Future<void> addProfileFormFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    if (platformFile == null) return;
    final bytes = await platformFile.readBytes();
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () => _withAgeSecretKey(
        Profile.normal(label: platformFile.name),
        (profile) => profile.saveFile(
          bytes,
          validate: (path, key) => _core.validateProfile(path, key),
          saveRawBaseline: true,
        ),
      ),
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  int addCustomProfile(String label) {
    final profile = Profile.custom(label: label);
    putProfile(profile);
    return profile.id;
  }

  void touchProfile(int id) {
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(lastUpdateDate: DateTime.now()));
  }

  Future<CustomProfileImport> readCustomImport(
    int profileId,
    Uint8List bytes,
  ) async {
    final profiles = ref.read(profilesProvider);
    final (ruleProviders, proxies, groupNames) = await (
      database.clashProvidersDao.query().get(),
      database.customProxiesDao.query().get(),
      database.proxyGroupsDao.names(except: profileId).get(),
    ).wait;
    final CustomImportApp app = (
      profileLabels: {
        for (final profile in profiles) ...[profile.label, profile.realLabel],
      },
      profileSources: {
        for (final profile in profiles)
          if (profile.type == ProfileType.url)
            (url: profile.url, ageSecretKey: profile.ageSecretKey):
                profile.realLabel,
      },
      ruleProviderLabels: {
        for (final provider in ruleProviders) provider.label,
      },
      ruleProviderSources: {
        for (final provider in ruleProviders)
          if (provider.isRemote)
            (url: provider.url, ageSecretKey: ''): provider.label,
      },
      proxies: [for (final proxy in proxies) proxy.definition],
      groupNames: groupNames.toSet(),
    );
    try {
      return await compute(readCustomProfileImport, (bytes: bytes, app: app));
    } on CustomImportException catch (error) {
      final appLocalizations = currentAppLocalizations;
      throw MessageException(switch (error.issue) {
        CustomImportIssue.unreadable => appLocalizations.importConfigInvalid,
        CustomImportIssue.ruleType => appLocalizations.failedItem(
          error.item,
          appLocalizations.ruleTextInvalid,
        ),
        CustomImportIssue.entry => appLocalizations.failedItem(
          error.item,
          error.detail,
        ),
      });
    }
  }

  /// [config] replaces what [profileId] holds. The providers it adds are saved
  /// before the groups and rules naming them, and loaded afterwards; the
  /// future completes once they have loaded.
  Future<void> importCustomProfile(int profileId, CustomProfileImport config) {
    final profiles = ref.read(profilesProvider.notifier);
    final clashProviders = ref.read(clashProvidersProvider.notifier);
    final loads = <({String label, Future<void> Function() load})>[];
    for (final (:label, :url, :ageSecretKey, :content)
        in config.proxyProviders) {
      final profile = Profile.normal(
        label: label,
        url: url,
      ).copyWith(ageSecretKey: ageSecretKey);
      profiles.put(profile);
      loads.add((
        label: label,
        load: url.isNotEmpty
            ? () => updateProfile(profile, showLoading: true)
            : () async => profiles.put(
                await profile.saveFile(
                  utf8.encode(content),
                  validate: (path, key) => _core.validateProfile(path, key),
                ),
              ),
      ));
    }
    for (final (:label, :url, ageSecretKey: _, :content)
        in config.ruleProviders) {
      final provider = ClashProvider.create(label: label, url: url);
      clashProviders.put(provider);
      loads.add((
        label: label,
        load: url.isNotEmpty
            ? () => ref
                  .read(resourcesActionProvider.notifier)
                  .updateRuleProvider(provider)
            : () => ref
                  .read(clashProvidersActionProvider.notifier)
                  .putProvider(provider, content: utf8.encode(content)),
      ));
    }
    final customProxies = ref.read(customProxiesProvider.notifier);
    customProxies.putAll([
      for (final definition in config.proxies)
        CustomProxy.fromDefinition(definition),
    ]);
    final proxyIds = {
      for (final proxy in customProxies.value) proxy.name: proxy.id,
    };
    ref.read(proxyGroupsProvider(profileId).notifier).setAll([
      for (final group in config.proxyGroups) group.copyWith(id: snowflake.id),
    ]);
    ref.read(profileRulesProvider(profileId).notifier).setAll([
      for (final rule in config.rules) rule.copyWith(id: snowflake.id),
    ]);
    ref.read(proxyDialersProvider(profileId).notifier).setAll({
      for (final MapEntry(:key, :value) in config.dialers.entries)
        ?proxyIds[key]: value,
    });
    profiles.updateProfile(
      profileId,
      (profile) => profile.copyWith(overrides: config.overrides),
    );
    return globalState.batchRun(
      loads,
      (item) => item.load(),
      label: (item) => item.label,
      concurrency: maxConcurrentImports,
      tag: null,
    );
  }

  void _showProfiles() {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
  }

  Future<void> addProfileFromLink(
    String link, {
    String? label,
    String ageSecretKey = '',
  }) async {
    _showProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () => link.isShareLink
          ? _fromShareLinks(Profile.normal(label: label), [link])
          : _withAgeSecretKey(
              Profile.normal(
                label: label,
                url: link,
              ).copyWith(ageSecretKey: ageSecretKey),
              _download,
            ),
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  /// Ids are taken up front so the list keeps the order of [links]; the share
  /// links among them make up one profile, in the place of the first.
  Future<void> addProfilesFromLinks(List<String> links) async {
    _showProfiles();
    final shareLinks = [
      for (final link in links)
        if (link.isShareLink) link,
    ];
    await globalState.batchRun(
      [
        for (final link in links)
          if (!link.isShareLink)
            (profile: Profile.normal(url: link), shareLinks: const <String>[])
          else if (link == shareLinks.first)
            (profile: Profile.normal(), shareLinks: shareLinks),
      ],
      (item) async => putProfile(
        await (item.shareLinks.isEmpty
            ? _download(item.profile)
            : _fromShareLinks(item.profile, item.shareLinks)),
      ),
      label: (item) => item.shareLinks.firstOrNull ?? item.profile.url,
      concurrency: maxConcurrentImports,
      tag: LoadingTag.profiles,
    );
  }

  Future<Profile> _download(Profile profile) {
    return profile.update(
      validate: (path, key) => _core.validateProfile(path, key),
    );
  }

  Future<Profile> _withAgeSecretKey(
    Profile profile,
    Future<Profile> Function(Profile profile) save,
  ) async {
    try {
      return await save(profile);
    } on AgeSecretKeyRequiredException {
      final key = (await dialogs.showAgeSecretKeyInput())?.trim();
      if (key == null || key.isEmpty) {
        rethrow;
      }
      return save(profile.copyWith(ageSecretKey: key));
    }
  }

  Future<({String label, String yaml})> _decodeShareLinkYaml(
    List<String> links,
  ) async {
    final appLocalizations = currentAppLocalizations;
    final decoded = await _core.decodeShareLinks(links);
    final taken = {...reservedCustomProxyNames};
    final proxies = <Map<String, dynamic>>[];
    for (final (index, definitions) in decoded.indexed) {
      if (definitions.isEmpty) {
        throw MessageException(
          links.length == 1
              ? appLocalizations.shareLinksInvalid
              : appLocalizations.shareLinkUnreadable(links[index]),
        );
      }
      for (final definition in definitions) {
        final name = freeProxyName(linkProxyName(definition), taken);
        proxies.add({...definition, 'name': name});
      }
    }
    final first = proxies.first['name'] as String;
    final label = proxies.length == 1
        ? first
        : appLocalizations.proxiesProfileLabel(first, proxies.length);
    final config = await encodeYamlTask({'proxies': proxies});
    return (label: label, yaml: config);
  }

  Future<Profile> _fromShareLinks(Profile profile, List<String> links) async {
    final decoded = await _decodeShareLinkYaml(links);
    return profile
        .copyWith(label: profile.label.takeFirstValid([decoded.label]))
        .saveFile(
          utf8.encode(decoded.yaml),
          validate: (path, _) => _core.validateConfig(path),
        );
  }

  void setProfileAndAutoApply(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (profile.id == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  Future<void> addProfileFormQrCode() async {
    final url = await globalState.safeRun(picker.pickerConfigQRCode);
    if (url == null) return;
    unawaited(addProfileFromLink(url));
  }

  void reorder(List<Profile> profiles) {
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  Future<Map<String, dynamic>> _loadEffectiveBaseConfig(Profile profile) async {
    final rawConfig = await _core.getConfig(profile.id);
    var normalized = normalizeConfigNames(rawConfig);
    final scriptId = profile.scriptId;
    if (profile.type != ProfileType.custom &&
        profile.extendType == ExtendType.script &&
        scriptId != null) {
      final script = await database.scriptsDao.get(scriptId).getSingleOrNull();
      final scriptContent = await script?.content;
      if (scriptContent != null && scriptContent.isNotEmpty) {
        normalized = normalizeConfigNames(
          await handleEvaluate(scriptContent, normalized),
        );
      }
    }
    return normalized;
  }

  Future<void> _warnRulesReferencingRemovedChains(
    int profileId,
    Set<String> removedNames,
  ) async {
    if (removedNames.isEmpty) {
      return;
    }
    final rules = await database.rulesDao.queryAddedRules(profileId).get();
    final affectedNames = <String>{};
    var affectedCount = 0;
    for (final rule in rules) {
      final target = rule.ruleTarget?.trim();
      if (target != null && removedNames.contains(target)) {
        affectedCount++;
        affectedNames.add(target);
      }
    }
    if (affectedCount > 0) {
      dialogs.showNotifier(
        currentAppLocalizations.proxyChainRulesAffectedTip(
          affectedCount,
          affectedNames.join(', '),
        ),
        level: MessageLevel.warning,
      );
    }
  }

  Future<void> reconcileProxyChainsForProfile(int profileId) async {
    await _runProfileExclusive(profileId, () async {
      final profile = ref.read(profilesProvider).getProfile(profileId);
      if (profile == null) {
        return;
      }
      await _reconcileProxyChainsLocked(profile);
    });
  }

  Future<void> reconcileProxyChainsForScript(int scriptId) async {
    final affected = [
      for (final profile in ref.read(profilesProvider))
        if (profile.type != ProfileType.custom &&
            profile.extendType == ExtendType.script &&
            profile.scriptId == scriptId)
          profile,
    ];
    for (final profile in affected) {
      await reconcileProxyChainsForProfile(profile.id);
    }
  }

  Future<void> _reconcileProxyChainsLocked(
    Profile profile, {
    bool allowTinyReplace = false,
  }) async {
    if (profile.type == ProfileType.custom || !_profileExists(profile.id)) {
      return;
    }
    final chains = await database.proxyChainsDao.query(profile.id).get();
    if (chains.isEmpty) {
      return;
    }
    final Map<String, dynamic> effectiveConfig;
    try {
      effectiveConfig = await _loadEffectiveBaseConfig(profile);
    } catch (error) {
      commonPrint.log(
        'reconcileProxyChains(${profile.id}) failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      if (profile.extendType == ExtendType.script && profile.scriptId != null) {
        dialogs.showNotifier(
          currentAppLocalizations.proxyChainScriptEvalFailedTip(
            compactError(error),
          ),
          level: MessageLevel.warning,
        );
      }
      return;
    }
    if (!_profileExists(profile.id)) {
      return;
    }
    final availableNames = extractRawProxyNames(effectiveConfig);
    final availableGroupNames = extractSelectableRelayGroupNames(
      effectiveConfig,
    );
    final ProxyChainReconcileResult result = reconcileProxyChains(
      chains: chains,
      availableProxyNames: availableNames,
      availableGroupNames: availableGroupNames,
      rawConfig: effectiveConfig,
      allowTinyReplace: allowTinyReplace,
    );
    if (result.skippedEmptySubscription) {
      dialogs.showNotifier(
        currentAppLocalizations.proxyChainSkippedEmptyTip,
        level: MessageLevel.warning,
      );
      return;
    }
    if (result.skippedSuspiciousShrink) {
      dialogs.showNotifier(
        currentAppLocalizations.proxyChainSkippedShrinkTip(
          result.availableNodeCount,
        ),
        level: MessageLevel.warning,
      );
      return;
    }
    if (result.hasChanges) {
      await database.batch(
        (b) => database.proxyChainsDao.setProfileChainsWithBatch(
          profile.id,
          b,
          result.keptChains,
        ),
      );
      final removedChainNames = {
        for (final chain in result.removedChains) chain.name.trim(),
      };
      final removedChainIds = {
        for (final chain in result.removedChains) chain.id,
      };
      if (removedChainNames.isNotEmpty || removedChainIds.isNotEmpty) {
        final latestProfile = ref.read(profilesProvider).getProfile(profile.id);
        if (latestProfile != null) {
          ref
              .read(profilesProvider.notifier)
              .put(
                cleanRemovedProxyChainsFromProfile(
                  latestProfile,
                  removedChainNames,
                  removedChainIds: removedChainIds,
                ),
              );
        }
      }
      final parts = <String>[
        if (removedChainNames.isNotEmpty)
          currentAppLocalizations.proxyChainAutoRemovedTip(
            removedChainNames.join(', '),
          ),
        if (result.removedNodesByChain.isNotEmpty)
          currentAppLocalizations.proxyChainNodesPrunedTip(
            result.removedNodesByChain.entries
                .map((e) => '${e.key}: ${e.value.join(', ')}')
                .join('; '),
          ),
      ];
      if (parts.isNotEmpty) {
        dialogs.showNotifier(parts.join(' '), level: MessageLevel.warning);
      }
      await _warnRulesReferencingRemovedChains(profile.id, removedChainNames);
    }
    if (result.conflicts.isNotEmpty) {
      dialogs.showNotifier(
        currentAppLocalizations.proxyChainNameConflictTip(
          formatProxyChainConflicts(result.conflicts),
        ),
        level: MessageLevel.error,
      );
    }
  }

  Future<void> saveProxyChainDefaults(
    int profileId,
    ProxyChainDefaults defaults, {
    bool applyToExisting = false,
  }) async {
    var shouldReload = false;
    await _runProfileExclusive(profileId, () async {
      final currentProfile = ref.read(profilesProvider).getProfile(profileId);
      if (currentProfile == null) {
        return;
      }
      if (currentProfile.type == ProfileType.custom) {
        throw MessageException(
          currentAppLocalizations.proxyChainCustomUnsupported,
        );
      }
      final fallbackUrl = ref.read(appSettingProvider).testUrl.trim();
      final effectiveFallbackUrl = fallbackUrl.isEmpty
          ? defaultTestUrl
          : fallbackUrl;
      final normalizedDefaults = defaults.copyWith(
        testUrl: defaults.testUrl.trim().isEmpty
            ? effectiveFallbackUrl
            : defaults.testUrl.trim(),
        expectedStatus: defaults.expectedStatus.trim(),
      );
      final validationError = validateProxyChainTestSettings(
        testUrl: normalizedDefaults.testUrl,
        expectedStatus: normalizedDefaults.expectedStatus,
        interval: normalizedDefaults.interval,
        timeout: normalizedDefaults.timeout,
        maxFailedTimes: normalizedDefaults.maxFailedTimes,
        tolerance: normalizedDefaults.tolerance,
        strategy: normalizedDefaults.strategy,
      );
      if (validationError != null) {
        throw MessageException(
          proxyChainValidationErrorMessage(validationError),
        );
      }
      var nextProfile = currentProfile.copyWith(
        proxyChainDefaults: normalizedDefaults,
      );
      if (applyToExisting) {
        final existing = await database.proxyChainsDao.query(profileId).get();
        if (existing.isNotEmpty) {
          final updatedChains = [
            for (final chain in existing)
              normalizedDefaults.applyToChain(
                chain,
                fallbackTestUrl: effectiveFallbackUrl,
              ),
          ];
          await database.batch(
            (b) => database.proxyChainsDao.setProfileChainsWithBatch(
              profileId,
              b,
              updatedChains,
            ),
          );
          Map<String, dynamic>? effectiveConfig;
          try {
            effectiveConfig = await _loadEffectiveBaseConfig(currentProfile);
          } catch (_) {
            effectiveConfig = null;
          }
          if (effectiveConfig != null) {
            for (final chain in updatedChains) {
              final validDerived = computeProxyChainDerivedNames(
                chain,
                effectiveConfig,
              );
              final hopPrefix = '$proxyChainDerivedPrefix${chain.id}_hop_';
              final exposedCount = validDerived
                  .where((name) => !name.startsWith(hopPrefix))
                  .length;
              nextProfile = pruneStaleProxyChainSelections(
                nextProfile,
                chainId: chain.id,
                chainName: chain.name.trim(),
                validDerivedNames: validDerived,
                isSelectGroup: exposedCount == 1,
              );
            }
          }
          shouldReload = true;
        }
      }
      ref.read(profilesProvider.notifier).put(nextProfile);
    });
    if (shouldReload) {
      await _reloadOrRefreshProfile(profileId);
    }
  }

  Future<void> saveProxyChain(ProxyChain chain, {String? previousName}) async {
    final profileId = chain.profileId;
    var mutated = false;
    await _runProfileExclusive(profileId, () async {
      final currentProfile = ref.read(profilesProvider).getProfile(profileId);
      if (currentProfile == null) {
        return;
      }
      if (currentProfile.type == ProfileType.custom) {
        throw MessageException(
          currentAppLocalizations.proxyChainCustomUnsupported,
        );
      }
      final trimmedName = chain.name.trim();
      final trimmedRelays = [
        for (final node in chain.relayNodes)
          if (node.trim().isNotEmpty) node.trim(),
      ];
      final trimmedExtraHops = [
        for (final stage in chain.extraRelayHops)
          [
            for (final node in stage)
              if (node.trim().isNotEmpty) node.trim(),
          ],
      ];
      final trimmedLandings = [
        for (final node in chain.landingNodes)
          if (node.trim().isNotEmpty) node.trim(),
      ];
      final normalizedChain = chain.copyWith(
        name: trimmedName,
        profileId: profileId,
        relayNodes: trimmedRelays,
        extraRelayHops: trimmedExtraHops,
        landingNodes: trimmedLandings,
        testUrl: chain.testUrl.trim(),
        expectedStatus: chain.expectedStatus.trim(),
      );
      final existing = await database.proxyChainsDao.query(profileId).get();
      final existingChainNames = {
        for (final item in existing)
          if (item.id != chain.id) item.name.trim(),
      };
      final Map<String, dynamic> effectiveConfig;
      try {
        effectiveConfig = await _loadEffectiveBaseConfig(currentProfile);
      } catch (error) {
        throw MessageException(compactError(error));
      }
      final validationError = validateProxyChainFields(
        normalizedChain,
        existingChainNames: existingChainNames,
        rawProxyAllNames: extractAllRawProxyNames(effectiveConfig),
        rawGroupNames: extractRawGroupNames(effectiveConfig),
      );
      if (validationError != null) {
        throw MessageException(
          proxyChainValidationErrorMessage(validationError),
        );
      }
      final duplicateProxies = extractDuplicateRawProxyNames(effectiveConfig);
      final dupRef = {
        ...trimmedRelays,
        for (final stage in trimmedExtraHops) ...stage,
        ...trimmedLandings,
      }.intersection(duplicateProxies);
      if (dupRef.isNotEmpty) {
        throw MessageException(
          currentAppLocalizations.proxyChainNameConflictTip(
            formatProxyChainConflicts([
              ProxyChainConflict(
                chainId: chain.id,
                chainName: trimmedName,
                reason: ProxyChainConflictReason.duplicateNormalizedProxy,
                detail: dupRef.join(', '),
              ),
            ]),
          ),
        );
      }
      final matchIndex = existing.indexWhere((item) => item.id == chain.id);
      final order = matchIndex == -1
          ? (existing.isEmpty
                ? 0
                : existing.fold<int>(
                        0,
                        (max, item) =>
                            (item.order ?? 0) > max ? (item.order ?? 0) : max,
                      ) +
                      1)
          : (chain.order ?? existing[matchIndex].order ?? matchIndex);
      final saved = normalizedChain.copyWith(order: order);
      await database.proxyChainsDao.put(saved);
      final oldName = previousName?.trim();
      final renamed =
          oldName != null && oldName.isNotEmpty && oldName != trimmedName;
      if (renamed) {
        await database.rulesDao.renameRuleTarget(
          profileId,
          oldName: oldName,
          newName: trimmedName,
        );
      }
      final latestProfile = ref.read(profilesProvider).getProfile(profileId);
      if (latestProfile != null) {
        var nextProfile = renamed
            ? renameProxyChainInProfile(
                latestProfile,
                oldName: oldName,
                newName: trimmedName,
              )
            : latestProfile;
        final validDerived = computeProxyChainDerivedNames(
          saved,
          effectiveConfig,
        );
        final hopPrefix = '$proxyChainDerivedPrefix${saved.id}_hop_';
        final exposedCount = validDerived
            .where((name) => !name.startsWith(hopPrefix))
            .length;
        nextProfile = pruneStaleProxyChainSelections(
          nextProfile,
          chainId: saved.id,
          chainName: trimmedName,
          validDerivedNames: validDerived,
          isSelectGroup: exposedCount == 1,
        );
        if (nextProfile != latestProfile) {
          ref.read(profilesProvider.notifier).put(nextProfile);
        }
      }
      mutated = true;
    });
    if (mutated) {
      await _reloadOrRefreshProfile(profileId);
    }
  }

  Future<void> deleteProxyChain(ProxyChain chain) async {
    final profileId = chain.profileId;
    final removedNames = {chain.name, chain.name.trim()};
    var mutated = false;
    await _runProfileExclusive(profileId, () async {
      await database.proxyChainsDao.del(chain.id);
      final profile = ref.read(profilesProvider).getProfile(profileId);
      if (profile != null) {
        ref
            .read(profilesProvider.notifier)
            .put(
              cleanRemovedProxyChainsFromProfile(
                profile,
                removedNames,
                removedChainIds: {chain.id},
              ),
            );
      }
      await _warnRulesReferencingRemovedChains(profileId, removedNames);
      mutated = true;
    });
    // Deleting a proxy chain removes derived nodes and always hot-reloads.
    if (mutated) {
      await _reloadOrRefreshProfile(profileId);
    }
  }

  void _markProfileContentChanged(int profileId) {
    ref.read(profileContentVersionProvider.notifier).bump(profileId);
    ref.invalidate(rawProfileConfigProvider(profileId));
    ref.invalidate(clashConfigProvider(profileId));
  }

  Future<bool> _reloadOrRefreshProfile(
    int profileId, {
    bool silence = false,
  }) async {
    final profile = ref.read(profilesProvider).getProfile(profileId);
    if (profile == null) {
      return false;
    }
    if (profileId == ref.read(currentProfileIdProvider)) {
      return ref
          .read(setupActionProvider.notifier)
          .applyProfileNow(silence: silence, force: true);
    }
    final label = ref
        .read(profilesProvider.notifier)
        .labeled(profile)
        .realLabel;
    await ref.read(clashProvidersActionProvider.notifier).applyIfReferenced(
      ProviderKind.proxy,
      {label},
      force: true,
    );
    return true;
  }

  Future<String> _applyProtocolParamOverridesToYaml(
    int profileId,
    String rawYaml,
    List<ProtocolParamOverride> overrides,
  ) async {
    if (overrides.isEmpty) {
      return rawYaml;
    }
    final patched = await tryPatchYamlProtocolParamsTask((
      yaml: rawYaml,
      overrides: overrides,
    ));
    if (patched == null) {
      throw MessageException(currentAppLocalizations.protocolParamsYamlInvalid);
    }
    return patched.yaml;
  }

  Future<void> _validatePatchedProxiesForOverrides(
    String yamlPath,
    List<ProtocolParamOverride> overrides,
  ) async {
    final protocols = {for (final item in overrides) item.protocol.yamlValue};
    if (protocols.isEmpty) {
      return;
    }
    final config = await _core.getConfigAtPath(yamlPath);
    final candidates = <Map<String, dynamic>>[];
    void collect(dynamic rawList) {
      if (rawList is! List) {
        return;
      }
      for (final entry in rawList) {
        if (entry is! Map) {
          continue;
        }
        final map = Map<String, dynamic>.from(entry);
        final typeKey = findProtocolMapKeyNormalized(map, 'type');
        final type = typeKey == null
            ? ''
            : map[typeKey]?.toString().trim().toLowerCase() ?? '';
        if (protocols.contains(type)) {
          candidates.add(map);
        }
      }
    }

    final proxiesKey = findProtocolMapKeyNormalized(config, 'proxies');
    if (proxiesKey != null) {
      collect(config[proxiesKey]);
    }
    final providersKey = findProtocolMapKeyNormalized(
      config,
      'proxy-providers',
    );
    final providers = providersKey == null ? null : config[providersKey];
    if (providers is Map) {
      for (final value in providers.values) {
        if (value is! Map) {
          continue;
        }
        final typeKey = findProtocolMapKeyNormalized(value, 'type');
        final type = typeKey == null
            ? ''
            : value[typeKey]?.toString().trim().toLowerCase() ?? '';
        if (type == 'inline') {
          final payloadKey = findProtocolMapKeyNormalized(value, 'payload');
          if (payloadKey != null) {
            collect(value[payloadKey]);
          }
        }
      }
    }
    if (candidates.isEmpty) {
      return;
    }
    final errors = await _core.validateProxies(candidates);
    for (final error in errors) {
      if (error.isNotEmpty) {
        throw MessageException(error);
      }
    }
  }

  Future<Profile?> replaceProfileContent({
    required Profile profile,
    Uint8List? fileData,
  }) async {
    Profile? savedProfile;
    await _runProfileExclusive(profile.id, () async {
      final latest = ref.read(profilesProvider).getProfile(profile.id);
      if (latest == null) {
        return;
      }
      final merged = latest.copyWith(
        url: profile.url,
        ageSecretKey: profile.ageSecretKey,
        label: profile.label,
        autoUpdate: profile.autoUpdate,
        autoUpdateDuration: profile.autoUpdateDuration,
      );
      if (fileData == null) {
        ref.read(profilesProvider.notifier).put(merged);
        savedProfile = merged;
        return;
      }
      final paramOverrides = await database.protocolParamOverridesDao
          .query(profile.id)
          .get();
      final saved = await merged.saveFile(
        fileData,
        validate: (path, key) => _core.validateProfile(path, key),
        saveRawBaseline: merged.type == ProfileType.file,
        transformYaml: paramOverrides.isEmpty
            ? null
            : (yaml) => _applyProtocolParamOverridesToYaml(
                profile.id,
                yaml,
                paramOverrides,
              ),
        validatePatchedPath: paramOverrides.isEmpty
            ? null
            : (tempPath) =>
                  _validatePatchedProxiesForOverrides(tempPath, paramOverrides),
      );
      if (!_profileExists(profile.id)) {
        return;
      }
      ref.read(profilesProvider.notifier).put(saved);
      _markProfileContentChanged(saved.id);
      await _reconcileProxyChainsLocked(saved, allowTinyReplace: true);
      savedProfile = saved;
    });
    if (savedProfile != null && fileData != null) {
      await _reloadOrRefreshProfile(savedProfile!.id, silence: true);
    }
    return savedProfile;
  }

  Future<ProtocolParamSaveResult> saveProtocolParamOverride(
    ProtocolParamOverride item,
  ) async {
    final profileId = item.profileId;
    var shouldProceed = false;
    var matched = 0;
    var modified = 0;
    String? previousYaml;
    ProtocolParamOverride? previousRule;
    ProtocolParamOverride? savedRule;
    var fileChanged = false;
    var isCurrentAtSave = false;

    await _runProfileExclusive(profileId, () async {
      final profile = ref.read(profilesProvider).getProfile(profileId);
      if (profile == null || profile.type == ProfileType.custom) {
        return;
      }
      final filePath = await appPath.getProfilePath(profileId.toString());
      final profileFile = File(filePath);
      if (!await profileFile.exists()) {
        throw MessageException(
          currentAppLocalizations.protocolParamsFileMissing,
        );
      }
      // Check actual on-disk header rather than profile.ageSecretKey so
      // decrypted URL profiles and plaintext group profiles remain editable.
      if (await profileFile.isAgeEncrypted) {
        throw MessageException(
          currentAppLocalizations.protocolParamsAgeUnsupported,
        );
      }
      final rawYaml = await readTextFileTask(filePath);
      if (rawYaml == null) {
        throw MessageException(
          currentAppLocalizations.protocolParamsFileMissing,
        );
      }
      final patched = await tryPatchYamlProtocolParamsTask((
        yaml: rawYaml,
        overrides: [item],
      ));
      if (patched == null) {
        throw MessageException(
          currentAppLocalizations.protocolParamsYamlInvalid,
        );
      }
      fileChanged = patched.yaml != rawYaml;
      if (fileChanged) {
        final tempPath = await appPath.tempFilePath;
        final tempFile = File(tempPath);
        try {
          await tempFile.safeWriteAsString(patched.yaml);
          final message = await _core.validateConfig(tempPath);
          if (message.isNotEmpty) {
            throw MessageException(message);
          }
          await _validatePatchedProxiesForOverrides(tempPath, [item]);
        } finally {
          await tempFile.safeDelete();
        }
        if (!_profileExists(profileId)) {
          return;
        }
        await profileFile.writeAsStringAtomically(patched.yaml);
      }
      final existing = await database.protocolParamOverridesDao
          .query(profileId)
          .get();
      final matchIndex = existing.indexWhere(
        (row) => row.protocol == item.protocol,
      );
      previousRule = matchIndex == -1 ? null : existing[matchIndex];
      final order = matchIndex == -1
          ? (existing.isEmpty
                ? 0
                : existing.fold<int>(
                        0,
                        (max, row) =>
                            (row.order ?? 0) > max ? (row.order ?? 0) : max,
                      ) +
                      1)
          : (existing[matchIndex].order ?? matchIndex);
      final saved = item.copyWith(
        id: matchIndex == -1 ? item.id : existing[matchIndex].id,
        profileId: profileId,
        order: order,
      );
      try {
        if (!_profileExists(profileId)) {
          if (fileChanged) {
            await profileFile.safeDelete();
          }
          return;
        }
        await database.protocolParamOverridesDao.put(saved);
      } catch (_) {
        if (fileChanged && _profileExists(profileId)) {
          await profileFile.writeAsStringAtomically(rawYaml);
        }
        rethrow;
      }
      previousYaml = rawYaml;
      savedRule = saved;
      matched = patched.matchedProxies;
      modified = patched.modifiedProxies;
      if (fileChanged) {
        _markProfileContentChanged(profileId);
      }
      isCurrentAtSave = profileId == ref.read(currentProfileIdProvider);
      shouldProceed = true;
    });

    if (!shouldProceed || savedRule == null) {
      return (
        status: ProtocolParamSaveStatus.profileUnavailable,
        matched: 0,
        modified: 0,
      );
    }

    if (isCurrentAtSave) {
      final reloaded = await ref
          .read(setupActionProvider.notifier)
          .applyProfileNow(force: true);
      if (reloaded) {
        return (
          status: ProtocolParamSaveStatus.applied,
          matched: matched,
          modified: modified,
        );
      }
      await _runProfileExclusive(profileId, () async {
        if (!_profileExists(profileId)) {
          return;
        }
        if (fileChanged && previousYaml != null) {
          final filePath = await appPath.getProfilePath(profileId.toString());
          await File(filePath).writeAsStringAtomically(previousYaml!);
        }
        if (previousRule != null) {
          await database.protocolParamOverridesDao.put(previousRule!);
        } else {
          await database.protocolParamOverridesDao.del(savedRule!.id);
        }
        _markProfileContentChanged(profileId);
      });
      await _reloadOrRefreshProfile(profileId, silence: true);
      return (
        status: ProtocolParamSaveStatus.rolledBack,
        matched: 0,
        modified: 0,
      );
    }

    final refreshed = await _reloadOrRefreshProfile(profileId, silence: true);
    return (
      status: refreshed
          ? ProtocolParamSaveStatus.providerRefreshed
          : ProtocolParamSaveStatus.profileUnavailable,
      matched: matched,
      modified: modified,
    );
  }

  // Intentional: deleting an override rule only removes the DB row; existing
  // YAML values remain untouched and no hot-reload is triggered.
  Future<void> deleteProtocolParamOverride(ProtocolParamOverride item) {
    return _runProfileExclusive(item.profileId, () async {
      await database.protocolParamOverridesDao.del(item.id);
    });
  }

  Future<Profile?> ensureUrlProfileFile(Profile profile) async {
    if (profile.type != ProfileType.url) {
      return null;
    }
    final file = File(await appPath.getProfilePath(profile.id.toString()));
    if (await file.exists()) {
      return null;
    }
    return _runProfileExclusive(profile.id, () async {
      final latest = ref.read(profilesProvider).getProfile(profile.id);
      if (latest == null ||
          latest.type != ProfileType.url ||
          await file.exists()) {
        return null;
      }
      final updated = await latest.checkAndUpdateAndCopy(
        validate: (path, key) => _core.validateProfile(path, key),
        transformYaml: (yaml) async {
          final paramOverrides = await database.protocolParamOverridesDao
              .query(latest.id)
              .get();
          if (paramOverrides.isEmpty) {
            return yaml;
          }
          return _applyProtocolParamOverridesToYaml(
            latest.id,
            yaml,
            paramOverrides,
          );
        },
        validatePatchedPath: (tempPath) async {
          final paramOverrides = await database.protocolParamOverridesDao
              .query(latest.id)
              .get();
          if (paramOverrides.isNotEmpty) {
            await _validatePatchedProxiesForOverrides(tempPath, paramOverrides);
          }
        },
      );
      if (updated != null && _profileExists(latest.id)) {
        _markProfileContentChanged(latest.id);
      }
      return updated;
    });
  }

  Future<Profile?> ensureGroupConfigFile(Profile profile) async {
    if (!profile.isGroup) {
      return null;
    }
    final mergedPath = await appPath.getProfilePath(profile.id.toString());
    if (await File(mergedPath).exists()) {
      return null;
    }
    return _runProfileExclusive(profile.id, () async {
      final latest = ref.read(profilesProvider).getProfile(profile.id);
      if (latest == null ||
          !latest.isGroup ||
          latest.groupMembers.isEmpty ||
          await File(mergedPath).exists()) {
        return null;
      }
      final mainCacheExists = await File(
        await appPath.getGroupMemberPath(
          latest.id,
          latest.groupMembers.first.id,
        ),
      ).exists();
      if (mainCacheExists) {
        return _rebuildAndSaveGroupConfig(latest, notify: false);
      }
      if (latest.hasRemoteGroupMembers) {
        await _updateGroupProfileLocked(
          latest,
          showLoading: false,
          interactive: false,
          notify: false,
        );
        return ref.read(profilesProvider).getProfile(latest.id);
      }
      return null;
    });
  }

  Future<void> clearEffect(int profileId) async {
    final profilePath = await appPath.getProfilePath(profileId.toString());
    final profileFile = File(profilePath);
    final isExists = await profileFile.exists();
    if (isExists) {
      await profileFile.safeDelete(recursive: true);
    }
    await File(
      await appPath.getRawProfilePath(profileId.toString()),
    ).safeDelete();
    ref.read(profileContentVersionProvider.notifier).remove(profileId);
    final memberDir = Directory(await appPath.getGroupMemberDirPath(profileId));
    if (await memberDir.exists()) {
      await memberDir.safeDelete(recursive: true);
    }
    try {
      final error = await _core.clearEffect(profileId);
      if (error.isNotEmpty) {
        commonPrint.log(error, logLevel: LogLevel.warning);
      }
    } catch (error) {
      commonPrint.log(
        'clearEffect($profileId) failed: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<T> _runProfileExclusive<T>(
    int profileId,
    Future<T> Function() action,
  ) async {
    final previous = _profileLocks[profileId] ?? Future<void>.value();
    final gate = Completer<void>();
    final tail = gate.future;
    _profileLocks[profileId] = tail;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_profileLocks[profileId], tail)) {
        unawaited(_profileLocks.remove(profileId));
      }
    }
  }

  Future<void> createGroupFromProfiles({
    required String label,
    required Profile mainProfile,
    required List<Profile> subProfiles,
  }) async {
    _showProfiles();
    await globalState.loadingRun(
      tag: LoadingTag.profiles,
      title: currentAppLocalizations.addProfile,
      () async {
        final sources = [mainProfile, ...subProfiles];
        final groupId = snowflake.id;
        final members = <ProfileGroupMember>[];
        try {
          for (final source in sources) {
            final member = ProfileGroupMember(
              id: snowflake.id,
              kind: source.type == ProfileType.url
                  ? GroupMemberKind.url
                  : GroupMemberKind.file,
              label: source.realLabel,
              url: source.type == ProfileType.url ? source.url : '',
              ageSecretKey: source.type == ProfileType.url
                  ? source.ageSecretKey
                  : '',
            );
            await _copyProfileSnapshotToGroupMember(groupId, source, member);
            members.add(member);
          }
          final group = Profile(
            id: groupId,
            type: ProfileType.group,
            label: formatGroupProfileLabel(
              label,
              fallback: mainProfile.realLabel,
            ),
            url: mainProfile.type == ProfileType.url ? mainProfile.url : '',
            ageSecretKey: mainProfile.type == ProfileType.url
                ? mainProfile.ageSecretKey
                : '',
            subscriptionInfo: mainProfile.type == ProfileType.url
                ? mainProfile.subscriptionInfo
                : null,
            autoUpdate: members.any((item) => item.kind == GroupMemberKind.url),
            autoUpdateDuration: defaultUpdateDuration,
            groupMembers: members,
          );
          final saved = await _rebuildAndSaveGroupConfig(group, isNew: true);
          putProfile(saved);
        } catch (_) {
          await _deleteGroupMemberDir(groupId);
          rethrow;
        }
      },
    );
  }

  Future<void> createProfileFromLinks({
    required String label,
    required GroupLinkInput main,
    required List<GroupLinkInput> subs,
  }) async {
    final trimmedSubs = [
      for (final item in subs)
        if (item.url.trim().isNotEmpty)
          (url: item.url.trim(), ageSecretKey: item.ageSecretKey.trim()),
    ];
    final trimmedMain = (
      url: main.url.trim(),
      ageSecretKey: main.ageSecretKey.trim(),
    );
    if (trimmedSubs.isEmpty) {
      await addProfileFromLink(
        trimmedMain.url,
        label: label.trim().isEmpty ? null : label.trim(),
        ageSecretKey: trimmedMain.ageSecretKey,
      );
      return;
    }
    _showProfiles();
    await globalState.loadingRun(
      tag: LoadingTag.profiles,
      title: currentAppLocalizations.addProfile,
      () async {
        final appLocalizations = currentAppLocalizations;
        final groupId = snowflake.id;
        final inputs = [trimmedMain, ...trimmedSubs];
        final members = [
          for (final item in inputs)
            ProfileGroupMember(
              id: snowflake.id,
              kind: item.url.isShareLink
                  ? GroupMemberKind.shareLink
                  : GroupMemberKind.url,
              url: item.url,
              ageSecretKey: item.ageSecretKey,
            ),
        ];
        try {
          String? mainFallbackLabel;
          SubscriptionInfo? mainSubscriptionInfo;
          final mainMember = members.first;
          if (mainMember.kind == GroupMemberKind.shareLink) {
            mainFallbackLabel = await _writeShareLinkMemberToCache(
              groupId,
              mainMember,
            );
          } else {
            final results = await _fetchRemoteMembers(groupId, members, const {
              0,
            });
            final mainResult = results[0]!;
            if (mainResult.error != null) {
              Error.throwWithStackTrace(
                mainResult.error!,
                mainResult.stackTrace ?? StackTrace.current,
              );
            }
            members[0] = mainResult.member;
            mainSubscriptionInfo = mainResult.subscriptionInfo;
            mainFallbackLabel =
                mainResult.dispositionName ?? mainMember.url.webUri?.host;
          }

          final remoteSubIndices = <int>{};
          for (var i = 1; i < members.length; i++) {
            final member = members[i];
            if (member.kind == GroupMemberKind.shareLink) {
              final shareLabel = await _writeShareLinkMemberToCache(
                groupId,
                member,
              );
              members[i] = member.copyWith(label: shareLabel);
            } else if (member.kind == GroupMemberKind.url) {
              remoteSubIndices.add(i);
            }
          }

          final failures = <UpdatingMessage>[];
          if (remoteSubIndices.isNotEmpty) {
            final subResults = await _fetchRemoteMembers(
              groupId,
              members,
              remoteSubIndices,
            );
            for (final i in remoteSubIndices.toList()..sort()) {
              final result = subResults[i]!;
              if (result.error != null) {
                final message = userFacingErrorMessage(
                  result.error!,
                  appLocalizations,
                );
                members[i] = members[i].copyWith(lastError: message);
                failures.add(
                  UpdatingMessage(label: members[i].url, message: message),
                );
              } else {
                members[i] = result.member.copyWith(
                  label:
                      result.dispositionName ??
                      result.member.url.webUri?.host ??
                      '',
                  lastError: null,
                );
              }
            }
          }

          final resolvedMain = members.first;
          final group = Profile(
            id: groupId,
            type: ProfileType.group,
            label: formatGroupProfileLabel(
              label,
              fallback: mainFallbackLabel ?? groupId.toString(),
            ),
            url: resolvedMain.kind == GroupMemberKind.url
                ? resolvedMain.url
                : '',
            ageSecretKey: resolvedMain.kind == GroupMemberKind.url
                ? resolvedMain.ageSecretKey
                : '',
            subscriptionInfo: mainSubscriptionInfo,
            autoUpdate: members.any((item) => item.kind == GroupMemberKind.url),
            autoUpdateDuration: defaultUpdateDuration,
            groupMembers: members,
          );
          final saved = await _rebuildAndSaveGroupConfig(group, isNew: true);
          putProfile(saved);
          dialogs.showFailures(failures);
        } catch (_) {
          await _deleteGroupMemberDir(groupId);
          rethrow;
        }
      },
    );
  }

  Future<void> updateGroupProfile(
    Profile profile, {
    bool showLoading = false,
    bool interactive = true,
  }) async {
    await _updateGroupProfile(
      profile,
      showLoading: showLoading,
      interactive: interactive,
    );
  }

  Future<bool> _updateGroupProfile(
    Profile profile, {
    required bool showLoading,
    required bool interactive,
  }) async {
    if (!profile.hasRemoteGroupMembers) {
      return false;
    }
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    try {
      final updatedOk = await _runProfileExclusive(
        profile.id,
        () => _updateGroupProfileLocked(
          profile,
          showLoading: showLoading,
          interactive: interactive,
          deferReload: true,
        ),
      );
      if (updatedOk) {
        await _reloadOrRefreshProfile(profile.id, silence: true);
      }
      return updatedOk;
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(profile.updatingKey, operation);
      }
    }
  }

  Future<bool> _updateGroupProfileLocked(
    Profile profile, {
    required bool showLoading,
    required bool interactive,
    bool notify = true,
    bool deferReload = false,
  }) async {
    final appLocalizations = currentAppLocalizations;
    final latest = ref.read(profilesProvider).getProfile(profile.id);
    if (latest == null || latest.groupMembers.isEmpty) {
      return false;
    }
    final members = List<ProfileGroupMember>.from(latest.groupMembers);
    final remoteIndices = <int>{
      for (var i = 0; i < members.length; i++)
        if (members[i].kind == GroupMemberKind.url) i,
    };
    if (remoteIndices.isEmpty) {
      return false;
    }
    final stagingDir = await _createGroupStagingDir(latest.id);
    try {
      final targetPaths = <int, String>{
        for (final i in remoteIndices)
          i: join(stagingDir.path, '${members[i].id}.yaml'),
      };
      final results = await _fetchRemoteMembers(
        latest.id,
        members,
        remoteIndices,
        interactive: interactive,
        targetPaths: targetPaths,
      );
      if (!_profileExists(latest.id)) {
        return false;
      }
      var anySucceeded = false;
      final mainSucceeded =
          !remoteIndices.contains(0) || results[0]?.error == null;
      final stagedMemberPaths = <int, String>{};
      final failures = <UpdatingMessage>[];
      var nextSubscriptionInfo = latest.subscriptionInfo;
      for (final i in remoteIndices.toList()..sort()) {
        final result = results[i]!;
        if (result.error != null) {
          final message = userFacingErrorMessage(
            result.error!,
            appLocalizations,
          );
          members[i] = members[i].copyWith(lastError: message);
          failures.add(
            UpdatingMessage(label: members[i].url, message: message),
          );
        } else {
          anySucceeded = true;
          members[i] = result.member.copyWith(lastError: null);
          stagedMemberPaths[members[i].id] = targetPaths[i]!;
          if (i == 0 && result.subscriptionInfo != null) {
            nextSubscriptionInfo = result.subscriptionInfo;
          }
        }
      }
      final updated = latest.copyWith(
        groupMembers: members,
        subscriptionInfo: nextSubscriptionInfo,
        url: members.first.kind == GroupMemberKind.url
            ? members.first.url
            : latest.url,
        ageSecretKey: members.first.kind == GroupMemberKind.url
            ? members.first.ageSecretKey
            : latest.ageSecretKey,
      );
      final mainMemberId = members.first.id;
      final mainAvailable =
          stagedMemberPaths.containsKey(mainMemberId) ||
          await File(
            await appPath.getGroupMemberPath(latest.id, mainMemberId),
          ).exists();
      if (!mainAvailable) {
        ref.read(profilesProvider.notifier).put(updated);
        final mainResult = results[0];
        final mainError = mainResult?.error;
        if (mainError != null) {
          Error.throwWithStackTrace(
            mainError,
            mainResult?.stackTrace ?? StackTrace.current,
          );
        }
        return false;
      }
      if (!anySucceeded) {
        ref.read(profilesProvider.notifier).put(updated);
        if (showLoading) {
          dialogs.showFailures(failures);
        }
        return false;
      }
      await _rebuildAndSaveGroupConfig(
        updated,
        reconcileChains: true,
        notify: notify && !deferReload,
        advanceLastUpdate: mainSucceeded,
        stagedMemberPaths: stagedMemberPaths,
      );
      await autoUpdateStateStore.recordSuccess(
        latest.updatingKey,
        DateTime.now(),
      );
      unawaited(autoUpdateStateStore.flush());
      if (showLoading && failures.isNotEmpty) {
        dialogs.showFailures(failures);
      }
      return true;
    } finally {
      await stagingDir.safeDelete(recursive: true);
    }
  }

  Future<void> removeGroupMember(Profile profile, int memberId) async {
    var shouldReload = false;
    await _runProfileExclusive(profile.id, () async {
      final latest = ref.read(profilesProvider).getProfile(profile.id);
      if (latest == null || latest.groupMembers.isEmpty) {
        return;
      }
      final index = latest.groupMembers.indexWhere(
        (member) => member.id == memberId,
      );
      if (index <= 0) {
        return;
      }
      final nextMembers = List<ProfileGroupMember>.from(latest.groupMembers)
        ..removeAt(index);
      final hasRemote = nextMembers.any(
        (member) => member.kind == GroupMemberKind.url,
      );
      final updated = latest.copyWith(
        groupMembers: nextMembers,
        autoUpdate: hasRemote && latest.autoUpdate,
      );
      final mainCacheExists = await File(
        await appPath.getGroupMemberPath(latest.id, nextMembers.first.id),
      ).exists();
      if (!mainCacheExists) {
        await File(
          await appPath.getGroupMemberPath(latest.id, memberId),
        ).safeDelete();
        ref.read(profilesProvider.notifier).put(updated);
        return;
      }
      await _rebuildAndSaveGroupConfig(
        updated,
        reconcileChains: true,
        notify: false,
        deletedMemberIds: [memberId],
      );
      shouldReload = true;
    });
    if (shouldReload) {
      await _reloadOrRefreshProfile(profile.id, silence: true);
    }
  }

  Future<void> updateGroupDefinition({
    required Profile original,
    required String label,
    required bool autoUpdate,
    required Duration autoUpdateDuration,
    required List<ProfileGroupMember> nextMembers,
    Uint8List? uploadedFileData,
  }) async {
    var shouldReload = false;
    await _runProfileExclusive(original.id, () async {
      final appLocalizations = currentAppLocalizations;
      final latest = ref.read(profilesProvider).getProfile(original.id);
      if (latest == null) {
        return;
      }
      if (nextMembers.isEmpty) {
        throw MessageException(appLocalizations.profileGroupMembersEmpty);
      }
      final oldById = {
        for (final member in latest.groupMembers) member.id: member,
      };
      final nextIds = {for (final member in nextMembers) member.id};
      final deletedMemberIds = [
        for (final oldId in oldById.keys)
          if (!nextIds.contains(oldId)) oldId,
      ];

      final members = List<ProfileGroupMember>.from(nextMembers);
      final remoteToFetch = <int>{};
      var membersDirty =
          members.length != latest.groupMembers.length ||
          List.generate(
            members.length,
            (i) =>
                members[i].id != latest.groupMembers[i].id ||
                members[i].kind != latest.groupMembers[i].kind ||
                members[i].url != latest.groupMembers[i].url ||
                members[i].ageSecretKey != latest.groupMembers[i].ageSecretKey,
          ).any((changed) => changed);
      var anyRemoteSucceeded = false;
      var mainSucceeded = true;
      var nextSubscriptionInfo = latest.subscriptionInfo;

      final stagingDir = await _createGroupStagingDir(latest.id);
      final stagedMemberPaths = <int, String>{};
      try {
        for (var i = 0; i < members.length; i++) {
          final member = members[i];
          final previous = oldById[member.id];
          final cacheFile = File(
            await appPath.getGroupMemberPath(latest.id, member.id),
          );
          final cacheExists = await cacheFile.exists();
          final sourceChanged =
              previous == null ||
              previous.kind != member.kind ||
              previous.url != member.url ||
              previous.ageSecretKey != member.ageSecretKey;
          if (i == 0 && uploadedFileData != null) {
            continue;
          }
          if (member.kind == GroupMemberKind.shareLink &&
              (sourceChanged || !cacheExists)) {
            final stagedPath = join(stagingDir.path, '${member.id}.yaml');
            final shareLabel = await _writeShareLinkMemberToCache(
              latest.id,
              member,
              targetPath: stagedPath,
            );
            stagedMemberPaths[member.id] = stagedPath;
            members[i] = member.copyWith(label: shareLabel, lastError: null);
            membersDirty = true;
          } else if (member.kind == GroupMemberKind.url &&
              (sourceChanged || !cacheExists)) {
            members[i] = member.copyWith(lastError: null);
            remoteToFetch.add(i);
          } else if (previous != null) {
            members[i] = member.copyWith(lastError: previous.lastError);
          }
        }

        if (uploadedFileData != null) {
          final mainMember = members.first;
          final stagedMainPath = join(stagingDir.path, '${mainMember.id}.yaml');
          final tempFile = File(stagedMainPath);
          await tempFile.safeWriteAsBytes(uploadedFileData);
          final message = await _core.validateProfile(
            stagedMainPath,
            mainMember.ageSecretKey,
          );
          if (message.isNotEmpty) {
            throw MessageException(message);
          }
          stagedMemberPaths[mainMember.id] = stagedMainPath;
          membersDirty = true;
        }

        if (remoteToFetch.isNotEmpty) {
          final targetPaths = <int, String>{
            for (final i in remoteToFetch)
              i: join(stagingDir.path, '${members[i].id}.yaml'),
          };
          final results = await _fetchRemoteMembers(
            latest.id,
            members,
            remoteToFetch,
            targetPaths: targetPaths,
          );
          if (!_profileExists(latest.id)) {
            return;
          }
          mainSucceeded =
              !remoteToFetch.contains(0) || results[0]?.error == null;
          for (final i in remoteToFetch.toList()..sort()) {
            final result = results[i]!;
            if (result.error != null) {
              members[i] = members[i].copyWith(
                lastError: userFacingErrorMessage(
                  result.error!,
                  appLocalizations,
                ),
              );
            } else {
              anyRemoteSucceeded = true;
              members[i] = result.member.copyWith(lastError: null);
              stagedMemberPaths[members[i].id] = targetPaths[i]!;
              if (i == 0 && result.subscriptionInfo != null) {
                nextSubscriptionInfo = result.subscriptionInfo;
              }
            }
          }
        }

        if (!_profileExists(latest.id)) {
          return;
        }
        final mainMember = members.first;
        final hasRemote = members.any(
          (member) => member.kind == GroupMemberKind.url,
        );
        final updated = latest.copyWith(
          label: formatGroupProfileLabel(label, fallback: latest.realLabel),
          url: mainMember.kind == GroupMemberKind.url ? mainMember.url : '',
          ageSecretKey: mainMember.kind == GroupMemberKind.url
              ? mainMember.ageSecretKey
              : '',
          autoUpdate: hasRemote && autoUpdate,
          autoUpdateDuration: autoUpdateDuration,
          subscriptionInfo: nextSubscriptionInfo,
          groupMembers: members,
        );
        final mainAvailable =
            stagedMemberPaths.containsKey(mainMember.id) ||
            await File(
              await appPath.getGroupMemberPath(latest.id, mainMember.id),
            ).exists();
        if ((membersDirty || anyRemoteSucceeded) && mainAvailable) {
          await _rebuildAndSaveGroupConfig(
            updated,
            reconcileChains: true,
            notify: false,
            advanceLastUpdate: mainSucceeded,
            stagedMemberPaths: stagedMemberPaths,
            deletedMemberIds: deletedMemberIds,
          );
          shouldReload = true;
        } else {
          await _commitStagedMemberFiles(latest.id, stagedMemberPaths);
          ref.read(profilesProvider.notifier).put(updated);
          for (final oldId in deletedMemberIds) {
            await File(
              await appPath.getGroupMemberPath(latest.id, oldId),
            ).safeDelete();
          }
        }
      } finally {
        await stagingDir.safeDelete(recursive: true);
      }
    });
    if (shouldReload) {
      await _reloadOrRefreshProfile(original.id, silence: true);
    }
  }

  Future<void> _copyProfileSnapshotToGroupMember(
    int groupId,
    Profile source,
    ProfileGroupMember member,
  ) async {
    final cachePath = await appPath.getGroupMemberPath(groupId, member.id);
    if (source.type == ProfileType.custom) {
      final (customProxies, groups, dialers) = await (
        database.customProxiesDao.query().get(),
        database.proxyGroupsDao.query(source.id).get(),
        database.proxyDialersDao.query(source.id).get(),
      ).wait;
      final dialerMap = {for (final item in dialers) item.proxyId: item.target};
      final yamlText = await encodeYamlTask({
        'proxies': appProxiesPayload(
          customProxies,
          dialers: dialerMap,
          groups: groups,
        ),
      });
      await File(cachePath).writeAsStringAtomically(yamlText);
      return;
    }
    // Re-fetch or use unpatched baselines so new groups stay independent.
    if (source.type == ProfileType.url) {
      final result = await _fetchSingleRemoteMember(groupId, member);
      if (result.error != null) {
        Error.throwWithStackTrace(
          result.error!,
          result.stackTrace ?? StackTrace.current,
        );
      }
      return;
    }
    if (source.type == ProfileType.group && source.groupMembers.isNotEmpty) {
      final subStaging = await _createGroupStagingDir(groupId);
      try {
        final subMain = source.groupMembers.first;
        final subMainPath = join(subStaging.path, '${subMain.id}.yaml');
        await _populateCleanMemberFile(
          groupId: groupId,
          sourceGroupId: source.id,
          member: subMain,
          targetPath: subMainPath,
        );
        final subMainConfig = await _core.getConfigAtPath(subMainPath);
        final subConfigs = <Map<String, dynamic>?>[];
        final subTags = <String>[];
        for (var i = 1; i < source.groupMembers.length; i++) {
          final subMember = source.groupMembers[i];
          subTags.add(groupMemberTag(subMember.id));
          final subPath = join(subStaging.path, '${subMember.id}.yaml');
          try {
            await _populateCleanMemberFile(
              groupId: groupId,
              sourceGroupId: source.id,
              member: subMember,
              targetPath: subPath,
            );
            subConfigs.add(await _core.getConfigAtPath(subPath));
          } catch (error) {
            subConfigs.add(null);
            commonPrint.log(
              'group $groupId source group member ${subMember.id} skipped: '
              '${compactError(error)}',
              logLevel: LogLevel.warning,
            );
          }
        }
        final merged = await mergeProfileGroupConfigsTask((
          mainConfig: subMainConfig,
          subConfigs: subConfigs,
          subTags: subTags,
        ));
        final mergedYaml = await encodeYamlTask(merged);
        await File(cachePath).writeAsStringAtomically(mergedYaml);
      } finally {
        await subStaging.safeDelete(recursive: true);
      }
      return;
    }
    final rawBaselineFile = File(
      await appPath.getRawProfilePath(source.id.toString()),
    );
    if (await rawBaselineFile.exists()) {
      final content = await rawBaselineFile.readAsString();
      await File(cachePath).writeAsStringAtomically(content);
      return;
    }
    final sourceFile = File(await appPath.getProfilePath(source.id.toString()));
    if (await sourceFile.exists()) {
      commonPrint.log(
        'profile ${source.id} has no raw baseline; copying current file',
        logLevel: LogLevel.warning,
      );
      final bytes = await sourceFile.readAsBytes();
      final tempPath = await appPath.tempFilePath;
      final tempFile = File(tempPath);
      try {
        await tempFile.safeWriteAsBytes(bytes);
        final message = await _core.validateProfile(
          tempPath,
          source.ageSecretKey,
        );
        if (message.isNotEmpty) {
          throw MessageException(message);
        }
        await File(
          cachePath,
        ).writeAsStringAtomically(await tempFile.readAsString());
      } finally {
        await tempFile.safeDelete();
      }
      return;
    }
    throw MessageException(currentAppLocalizations.importConfigInvalid);
  }

  Future<void> _populateCleanMemberFile({
    required int groupId,
    required int sourceGroupId,
    required ProfileGroupMember member,
    required String targetPath,
  }) async {
    if (member.kind == GroupMemberKind.url) {
      final result = await _fetchSingleRemoteMember(
        groupId,
        member,
        targetPath: targetPath,
      );
      if (result.error != null) {
        Error.throwWithStackTrace(
          result.error!,
          result.stackTrace ?? StackTrace.current,
        );
      }
      return;
    }
    if (member.kind == GroupMemberKind.shareLink) {
      await _writeShareLinkMemberToCache(
        groupId,
        member,
        targetPath: targetPath,
      );
      return;
    }
    final cached = File(
      await appPath.getGroupMemberPath(sourceGroupId, member.id),
    );
    if (!await cached.exists()) {
      throw MessageException(currentAppLocalizations.importConfigInvalid);
    }
    await File(targetPath).writeAsStringAtomically(await cached.readAsString());
  }

  Future<String> _writeShareLinkMemberToCache(
    int groupId,
    ProfileGroupMember member, {
    String? targetPath,
  }) async {
    final decoded = await _decodeShareLinkYaml([member.url]);
    final tempPath = await appPath.tempFilePath;
    final tempFile = File(tempPath);
    try {
      await tempFile.safeWriteAsString(decoded.yaml);
      final message = await _core.validateConfig(tempPath);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final cachePath =
          targetPath ?? await appPath.getGroupMemberPath(groupId, member.id);
      await File(cachePath).writeAsStringAtomically(decoded.yaml);
      return decoded.label;
    } finally {
      await tempFile.safeDelete();
    }
  }

  Future<Map<int, _RemoteMemberResult>> _fetchRemoteMembers(
    int groupId,
    List<ProfileGroupMember> members,
    Set<int> indices, {
    bool interactive = true,
    Map<int, String>? targetPaths,
  }) async {
    final pool = TaskPool(maxConcurrentImports);
    final sorted = indices.toList()..sort();
    final rawResults = await Future.wait([
      for (final index in sorted)
        pool.run(() async {
          final result = await _fetchSingleRemoteMember(
            groupId,
            members[index],
            targetPath: targetPaths?[index],
          );
          return (
            index: index,
            member: result.member,
            subscriptionInfo: result.subscriptionInfo,
            dispositionName: result.dispositionName,
            needsAgeKey: result.needsAgeKey,
            error: result.error,
            stackTrace: result.stackTrace,
          );
        }),
    ]);
    final map = <int, _RemoteMemberResult>{
      for (final item in rawResults) item.index: item,
    };
    if (!interactive) {
      return map;
    }
    for (final index in sorted) {
      final current = map[index]!;
      if (!current.needsAgeKey) {
        continue;
      }
      final key = (await dialogs.showAgeSecretKeyInput())?.trim();
      if (key == null || key.isEmpty) {
        continue;
      }
      final retried = await _fetchSingleRemoteMember(
        groupId,
        members[index].copyWith(ageSecretKey: key),
        targetPath: targetPaths?[index],
      );
      map[index] = (
        index: index,
        member: retried.member,
        subscriptionInfo: retried.subscriptionInfo,
        dispositionName: retried.dispositionName,
        needsAgeKey: retried.needsAgeKey,
        error: retried.error,
        stackTrace: retried.stackTrace,
      );
    }
    return map;
  }

  Future<_RemoteMemberResult> _fetchSingleRemoteMember(
    int groupId,
    ProfileGroupMember member, {
    String? targetPath,
  }) async {
    final tempPath = await appPath.tempFilePath;
    final tempFile = File(tempPath);
    try {
      final response = await request.getFileResponseForUrl(member.url);
      final disposition = response.headers.value('content-disposition');
      final userinfo = response.headers.value('subscription-userinfo');
      final bytes = decompressUnlabeled(response.data ?? Uint8List(0));
      await tempFile.safeWriteAsBytes(bytes);
      final message = await _core.validateProfile(
        tempPath,
        member.ageSecretKey,
      );
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final plaintext = await tempFile.readAsString();
      final cachePath =
          targetPath ?? await appPath.getGroupMemberPath(groupId, member.id);
      await File(cachePath).writeAsStringAtomically(plaintext);
      return (
        index: 0,
        member: member,
        subscriptionInfo: SubscriptionInfo.formHString(userinfo),
        dispositionName: getFileNameForDisposition(disposition),
        needsAgeKey: false,
        error: null,
        stackTrace: null,
      );
    } on AgeSecretKeyRequiredException catch (error, stackTrace) {
      return (
        index: 0,
        member: member,
        subscriptionInfo: null,
        dispositionName: null,
        needsAgeKey: true,
        error: error,
        stackTrace: stackTrace,
      );
    } catch (error, stackTrace) {
      return (
        index: 0,
        member: member,
        subscriptionInfo: null,
        dispositionName: null,
        needsAgeKey: false,
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      await tempFile.safeDelete();
    }
  }

  Future<Directory> _createGroupStagingDir(int groupId) async {
    final dir = Directory(
      join(await appPath.tempPath, 'group_stage_${groupId}_$uniqueId'),
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _commitStagedMemberFiles(
    int groupId,
    Map<int, String> stagedMemberPaths,
  ) async {
    for (final entry in stagedMemberPaths.entries) {
      final content = await File(entry.value).readAsString();
      final livePath = await appPath.getGroupMemberPath(groupId, entry.key);
      await File(livePath).writeAsStringAtomically(content);
    }
  }

  Future<Profile> _rebuildAndSaveGroupConfig(
    Profile group, {
    bool isNew = false,
    bool reconcileChains = false,
    bool notify = true,
    bool advanceLastUpdate = true,
    Map<int, String> stagedMemberPaths = const {},
    Iterable<int> deletedMemberIds = const [],
  }) async {
    if (group.groupMembers.isEmpty) {
      throw MessageException(currentAppLocalizations.profileGroupMembersEmpty);
    }
    final mainMemberId = group.groupMembers.first.id;
    final mainPath =
        stagedMemberPaths[mainMemberId] ??
        await appPath.getGroupMemberPath(group.id, mainMemberId);
    final mainConfig = await _core.getConfigAtPath(mainPath);
    final subConfigs = <Map<String, dynamic>?>[];
    final subTags = <String>[];
    for (var i = 1; i < group.groupMembers.length; i++) {
      final member = group.groupMembers[i];
      subTags.add(groupMemberTag(member.id));
      final subPath =
          stagedMemberPaths[member.id] ??
          await appPath.getGroupMemberPath(group.id, member.id);
      if (!await File(subPath).exists()) {
        subConfigs.add(null);
        continue;
      }
      try {
        subConfigs.add(await _core.getConfigAtPath(subPath));
      } catch (error) {
        subConfigs.add(null);
        commonPrint.log(
          'group ${group.id} sub member ${member.id} skipped: '
          '${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
    final mergedConfig = await mergeProfileGroupConfigsTask((
      mainConfig: mainConfig,
      subConfigs: subConfigs,
      subTags: subTags,
    ));
    var mergedYaml = await encodeYamlTask(mergedConfig);
    final paramOverrides = await database.protocolParamOverridesDao
        .query(group.id)
        .get();
    if (paramOverrides.isNotEmpty) {
      final patched = await tryPatchYamlProtocolParamsTask((
        yaml: mergedYaml,
        overrides: paramOverrides,
      ));
      if (patched == null) {
        throw MessageException(
          currentAppLocalizations.protocolParamsYamlInvalid,
        );
      }
      mergedYaml = patched.yaml;
    }
    final tempPath = await appPath.tempFilePath;
    final tempFile = File(tempPath);
    try {
      await tempFile.safeWriteAsString(mergedYaml);
      final message = await _core.validateConfig(tempPath);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      if (paramOverrides.isNotEmpty) {
        await _validatePatchedProxiesForOverrides(tempPath, paramOverrides);
      }
      if (!isNew && !_profileExists(group.id)) {
        return group;
      }
      final targetFile = await group.file;
      await targetFile.writeAsStringAtomically(mergedYaml);
      await _commitStagedMemberFiles(group.id, stagedMemberPaths);
      for (final oldId in deletedMemberIds) {
        await File(
          await appPath.getGroupMemberPath(group.id, oldId),
        ).safeDelete();
      }
    } finally {
      await tempFile.safeDelete();
    }
    final updated = advanceLastUpdate
        ? group.copyWith(lastUpdateDate: DateTime.now())
        : group;
    if (!isNew) {
      ref.read(profilesProvider.notifier).put(updated);
      _markProfileContentChanged(updated.id);
      if (reconcileChains) {
        await _reconcileProxyChainsLocked(updated);
      }
      if (notify) {
        if (updated.id == ref.read(currentProfileIdProvider)) {
          ref
              .read(setupActionProvider.notifier)
              .applyProfileDebounce(force: true, silence: true);
        } else {
          final label = ref
              .read(profilesProvider.notifier)
              .labeled(updated)
              .realLabel;
          unawaited(
            ref.read(clashProvidersActionProvider.notifier).applyIfReferenced(
              ProviderKind.proxy,
              {label},
              force: true,
            ),
          );
        }
      }
    }
    return updated;
  }

  Future<void> _deleteGroupMemberDir(int groupId) async {
    final dir = Directory(await appPath.getGroupMemberDirPath(groupId));
    if (await dir.exists()) {
      await dir.safeDelete(recursive: true);
    }
  }
}
