part of '../action.dart';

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
  final _groupLocks = <int, Future<void>>{};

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

  Future<void> deleteProfile(int id) async {
    await ref.read(profilesProvider.notifier).del(id);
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
  }

  Future<String> validateConfigWithData(String data) async {
    return _core.validateConfigWithData(data);
  }

  Future<void> autoUpdateProfiles() async {
    for (final profile in ref.read(profilesProvider)) {
      if (!profile.autoUpdate) continue;
      final isNotNeedUpdate = profile.lastUpdateDate
          ?.add(profile.autoUpdateDuration)
          .isBeforeNow;
      if (isNotNeedUpdate == false ||
          (profile.type != ProfileType.url &&
              profile.type != ProfileType.group)) {
        continue;
      }
      if (profile.type == ProfileType.group && !profile.hasRemoteGroupMembers) {
        continue;
      }
      try {
        await updateProfile(profile);
      } catch (e) {
        commonPrint.log(compactError(e), logLevel: LogLevel.warning);
      }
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
  }) async {
    if (profile.type == ProfileType.group) {
      await updateGroupProfile(profile, showLoading: showLoading);
      return;
    }
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    try {
      ref.read(profilesProvider.notifier).put(profile);
      final newProfile = await profile.update(
        validate: (path, key) => _core.validateProfile(path, key),
      );
      ref.read(profilesProvider.notifier).put(newProfile);
      await _reconcileProxyChains(newProfile);
      if (profile.id == ref.read(currentProfileIdProvider)) {
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
      } else {
        final label = ref
            .read(profilesProvider.notifier)
            .labeled(newProfile)
            .realLabel;
        unawaited(
          ref.read(clashProvidersActionProvider.notifier).applyIfReferenced(
            ProviderKind.proxy,
            {label},
            force: true,
          ),
        );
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

  Future<void> _reconcileProxyChains(Profile profile) async {
    if (profile.type == ProfileType.custom) {
      return;
    }
    final chains = await database.proxyChainsDao.query(profile.id).get();
    if (chains.isEmpty) {
      return;
    }
    final Map<String, dynamic> rawConfig;
    try {
      rawConfig = await _core.getConfig(profile.id);
    } catch (error) {
      commonPrint.log(
        'reconcileProxyChains(${profile.id}) failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return;
    }
    final availableNames = extractRawProxyNames(rawConfig);
    final ProxyChainReconcileResult result = reconcileProxyChains(
      chains: chains,
      availableProxyNames: availableNames,
    );
    if (result.skippedEmptySubscription) {
      dialogs.showNotifier(
        currentAppLocalizations.proxyChainSkippedEmptyTip,
        level: MessageLevel.warning,
      );
      return;
    }
    if (!result.hasChanges) {
      return;
    }
    await database.batch(
      (b) => database.proxyChainsDao.setProfileChainsWithBatch(
        profile.id,
        b,
        result.keptChains,
      ),
    );
    final removedChainNames = {
      for (final chain in result.removedChains) chain.name,
    };
    if (removedChainNames.isNotEmpty) {
      final latestProfile = ref.read(profilesProvider).getProfile(profile.id);
      if (latestProfile != null) {
        ref
            .read(profilesProvider.notifier)
            .put(
              cleanRemovedProxyChainsFromProfile(
                latestProfile,
                removedChainNames,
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
  }

  void saveProxyChain(ProxyChain chain, {String? previousName}) {
    final profileId = chain.profileId;
    ref.read(proxyChainsProvider(profileId).notifier).put(chain);
    if (previousName != null && previousName != chain.name) {
      final profile = ref.read(profilesProvider).getProfile(profileId);
      if (profile != null) {
        ref
            .read(profilesProvider.notifier)
            .put(
              renameProxyChainInProfile(
                profile,
                oldName: previousName,
                newName: chain.name,
              ),
            );
      }
    }
    if (profileId == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  void deleteProxyChain(ProxyChain chain) {
    final profileId = chain.profileId;
    ref.read(proxyChainsProvider(profileId).notifier).del(chain.id);
    final profile = ref.read(profilesProvider).getProfile(profileId);
    if (profile != null) {
      ref
          .read(profilesProvider.notifier)
          .put(cleanRemovedProxyChainsFromProfile(profile, {chain.name}));
    }
    if (profileId == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  Future<void> clearEffect(int profileId) async {
    final profilePath = await appPath.getProfilePath(profileId.toString());
    final profileFile = File(profilePath);
    final isExists = await profileFile.exists();
    if (isExists) {
      await profileFile.safeDelete(recursive: true);
    }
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

  Future<T> _runGroupExclusive<T>(
    int groupId,
    Future<T> Function() action,
  ) async {
    final previous = _groupLocks[groupId] ?? Future<void>.value();
    final gate = Completer<void>();
    final tail = gate.future;
    _groupLocks[groupId] = tail;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_groupLocks[groupId], tail)) {
        unawaited(_groupLocks.remove(groupId));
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
  }) async {
    if (!profile.hasRemoteGroupMembers) {
      return;
    }
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    try {
      await _runGroupExclusive(profile.id, () async {
        final appLocalizations = currentAppLocalizations;
        final latest =
            ref.read(profilesProvider).getProfile(profile.id) ?? profile;
        final members = List<ProfileGroupMember>.from(latest.groupMembers);
        final remoteIndices = <int>{
          for (var i = 0; i < members.length; i++)
            if (members[i].kind == GroupMemberKind.url) i,
        };
        if (remoteIndices.isEmpty) {
          return;
        }
        final results = await _fetchRemoteMembers(
          latest.id,
          members,
          remoteIndices,
        );
        var anySucceeded = false;
        var nextSubscriptionInfo = latest.subscriptionInfo;
        for (final i in remoteIndices.toList()..sort()) {
          final result = results[i]!;
          if (result.error != null) {
            members[i] = members[i].copyWith(
              lastError: userFacingErrorMessage(
                result.error!,
                appLocalizations,
              ),
            );
          } else {
            anySucceeded = true;
            members[i] = result.member.copyWith(lastError: null);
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
        final mainCacheExists = await File(
          await appPath.getGroupMemberPath(latest.id, members.first.id),
        ).exists();
        if (!mainCacheExists) {
          ref.read(profilesProvider.notifier).put(updated);
          final mainResult = results[0];
          final mainError = mainResult?.error;
          if (mainError != null) {
            Error.throwWithStackTrace(
              mainError,
              mainResult?.stackTrace ?? StackTrace.current,
            );
          }
          return;
        }
        if (!anySucceeded) {
          ref.read(profilesProvider.notifier).put(updated);
          return;
        }
        await _rebuildAndSaveGroupConfig(updated, reconcileChains: true);
      });
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(profile.updatingKey, operation);
      }
    }
  }

  Future<void> removeGroupMember(Profile profile, int memberId) async {
    await _runGroupExclusive(profile.id, () async {
      final latest =
          ref.read(profilesProvider).getProfile(profile.id) ?? profile;
      final index = latest.groupMembers.indexWhere(
        (member) => member.id == memberId,
      );
      if (index <= 0) {
        return;
      }
      final nextMembers = List<ProfileGroupMember>.from(latest.groupMembers)
        ..removeAt(index);
      await File(
        await appPath.getGroupMemberPath(latest.id, memberId),
      ).safeDelete();
      final updated = latest.copyWith(groupMembers: nextMembers);
      final mainCacheExists = await File(
        await appPath.getGroupMemberPath(latest.id, nextMembers.first.id),
      ).exists();
      if (!mainCacheExists) {
        ref.read(profilesProvider.notifier).put(updated);
        return;
      }
      await _rebuildAndSaveGroupConfig(updated, reconcileChains: true);
    });
  }

  Future<void> updateGroupDefinition({
    required Profile original,
    required String label,
    required bool autoUpdate,
    required Duration autoUpdateDuration,
    required List<ProfileGroupMember> nextMembers,
    Uint8List? uploadedFileData,
  }) async {
    await _runGroupExclusive(original.id, () async {
      final appLocalizations = currentAppLocalizations;
      final oldById = {
        for (final member in original.groupMembers) member.id: member,
      };
      final nextIds = {for (final member in nextMembers) member.id};
      for (final oldId in oldById.keys) {
        if (!nextIds.contains(oldId)) {
          await File(
            await appPath.getGroupMemberPath(original.id, oldId),
          ).safeDelete();
        }
      }

      final members = List<ProfileGroupMember>.from(nextMembers);
      final remoteToFetch = <int>{};
      var membersDirty =
          members.length != original.groupMembers.length ||
          List.generate(
            members.length,
            (i) =>
                members[i].id != original.groupMembers[i].id ||
                members[i].url != original.groupMembers[i].url ||
                members[i].ageSecretKey !=
                    original.groupMembers[i].ageSecretKey,
          ).any((changed) => changed);
      var anyRemoteSucceeded = false;
      var nextSubscriptionInfo = original.subscriptionInfo;

      for (var i = 0; i < members.length; i++) {
        final member = members[i];
        final previous = oldById[member.id];
        final cacheFile = File(
          await appPath.getGroupMemberPath(original.id, member.id),
        );
        final cacheExists = await cacheFile.exists();
        final sourceChanged =
            previous == null ||
            previous.kind != member.kind ||
            previous.url != member.url ||
            previous.ageSecretKey != member.ageSecretKey;
        if (member.kind == GroupMemberKind.shareLink &&
            (sourceChanged || !cacheExists)) {
          final shareLabel = await _writeShareLinkMemberToCache(
            original.id,
            member,
          );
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

      if (remoteToFetch.isNotEmpty) {
        final results = await _fetchRemoteMembers(
          original.id,
          members,
          remoteToFetch,
        );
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
            if (i == 0 && result.subscriptionInfo != null) {
              nextSubscriptionInfo = result.subscriptionInfo;
            }
          }
        }
      }

      final mainMember = members.first;
      var updated = original.copyWith(
        label: formatGroupProfileLabel(label, fallback: original.realLabel),
        url: mainMember.kind == GroupMemberKind.url ? mainMember.url : '',
        ageSecretKey: mainMember.kind == GroupMemberKind.url
            ? mainMember.ageSecretKey
            : '',
        autoUpdate: autoUpdate,
        autoUpdateDuration: autoUpdateDuration,
        subscriptionInfo: nextSubscriptionInfo,
        groupMembers: members,
      );

      if (uploadedFileData != null) {
        updated = await updated.saveFile(
          uploadedFileData,
          validate: (path, key) => _core.validateProfile(path, key),
        );
        ref.read(profilesProvider.notifier).put(updated);
        await _reconcileProxyChains(updated);
        if (updated.id == ref.read(currentProfileIdProvider)) {
          ref
              .read(setupActionProvider.notifier)
              .applyProfileDebounce(silence: true);
        }
        return;
      }

      final mainCacheExists = await File(
        await appPath.getGroupMemberPath(original.id, mainMember.id),
      ).exists();
      if ((membersDirty || anyRemoteSucceeded) && mainCacheExists) {
        await _rebuildAndSaveGroupConfig(updated, reconcileChains: true);
      } else {
        ref.read(profilesProvider.notifier).put(updated);
      }
    });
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
    final sourceFile = File(await appPath.getProfilePath(source.id.toString()));
    if (await sourceFile.exists()) {
      await sourceFile.safeCopy(cachePath);
      return;
    }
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
    throw MessageException(currentAppLocalizations.importConfigInvalid);
  }

  Future<String> _writeShareLinkMemberToCache(
    int groupId,
    ProfileGroupMember member,
  ) async {
    final decoded = await _decodeShareLinkYaml([member.url]);
    final tempPath = await appPath.tempFilePath;
    final tempFile = File(tempPath);
    try {
      await tempFile.safeWriteAsString(decoded.yaml);
      final message = await _core.validateConfig(tempPath);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final cachePath = await appPath.getGroupMemberPath(groupId, member.id);
      await File(cachePath).writeAsStringAtomically(decoded.yaml);
      return decoded.label;
    } finally {
      await tempFile.safeDelete();
    }
  }

  Future<Map<int, _RemoteMemberResult>> _fetchRemoteMembers(
    int groupId,
    List<ProfileGroupMember> members,
    Set<int> indices,
  ) async {
    final pool = TaskPool(maxConcurrentImports);
    final sorted = indices.toList()..sort();
    final rawResults = await Future.wait([
      for (final index in sorted)
        pool.run(() async {
          final result = await _fetchSingleRemoteMember(
            groupId,
            members[index],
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
    ProfileGroupMember member,
  ) async {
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
      final cachePath = await appPath.getGroupMemberPath(groupId, member.id);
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

  Future<Profile> _rebuildAndSaveGroupConfig(
    Profile group, {
    bool isNew = false,
    bool reconcileChains = false,
  }) async {
    final mainPath = await appPath.getGroupMemberPath(
      group.id,
      group.groupMembers.first.id,
    );
    final mainConfig = await _core.getConfigAtPath(mainPath);
    final subConfigs = <Map<String, dynamic>?>[];
    for (var i = 1; i < group.groupMembers.length; i++) {
      final member = group.groupMembers[i];
      final subPath = await appPath.getGroupMemberPath(group.id, member.id);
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
    ));
    final mergedYaml = await encodeYamlTask(mergedConfig);
    final tempPath = await appPath.tempFilePath;
    final tempFile = File(tempPath);
    try {
      await tempFile.safeWriteAsString(mergedYaml);
      final message = await _core.validateConfig(tempPath);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final targetFile = await group.file;
      await targetFile.writeAsStringAtomically(mergedYaml);
    } finally {
      await tempFile.safeDelete();
    }
    final updated = group.copyWith(lastUpdateDate: DateTime.now());
    if (!isNew) {
      ref.read(profilesProvider.notifier).put(updated);
      if (reconcileChains) {
        await _reconcileProxyChains(updated);
      }
      if (updated.id == ref.read(currentProfileIdProvider)) {
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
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
    return updated;
  }

  Future<void> _deleteGroupMemberDir(int groupId) async {
    final dir = Directory(await appPath.getGroupMemberDirPath(groupId));
    if (await dir.exists()) {
      await dir.safeDelete(recursive: true);
    }
  }
}
