part of '../state.dart';

@riverpod
ProfilesState profilesState(Ref ref) {
  final currentProfileId = ref.watch(currentProfileIdProvider);
  final profiles = ref.watch(profilesProvider);
  return ProfilesState(profiles: profiles, currentProfileId: currentProfileId);
}

@riverpod
Profile? currentProfile(Ref ref) {
  final profileId = ref.watch(currentProfileIdProvider);
  return ref.watch(
    profilesProvider.select((state) => state.getProfile(profileId)),
  );
}

@riverpod
Profile? profile(Ref ref, int? profileId) {
  return ref.watch(
    profilesProvider.select((state) => state.getProfile(profileId)),
  );
}

@riverpod
ExtendType extendType(Ref ref, int? profileId) {
  return ref.watch(
    profileProvider(
      profileId,
    ).select((state) => state?.extendType ?? ExtendType.standard),
  );
}

@riverpod
Future<ClashConfig> clashConfig(Ref ref, int profileId) async {
  final info = ref.watch(
    profileProvider(profileId).select(
      (state) => (
        type: state?.type,
        updatedAt: state?.lastUpdateDate?.millisecondsSinceEpoch,
      ),
    ),
  );
  if (info.type == ProfileType.custom) {
    return const ClashConfig();
  }
  final configMap = await ref.read(coreHandlerProvider).getConfig(profileId);
  return clashConfigTask(configMap);
}

/// Tracks content writes per profile without advancing `lastUpdateDate`.
class ProfileContentVersionStore extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void bump(int profileId) {
    state = {...state, profileId: (state[profileId] ?? 0) + 1};
  }

  void remove(int profileId) {
    if (!state.containsKey(profileId)) {
      return;
    }
    state = Map<int, int>.from(state)..remove(profileId);
  }
}

final profileContentVersionProvider =
    NotifierProvider<ProfileContentVersionStore, Map<int, int>>(
      ProfileContentVersionStore.new,
    );

class ScriptContentVersionStore extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void bump(int scriptId) {
    state = {...state, scriptId: (state[scriptId] ?? 0) + 1};
  }

  void remove(int scriptId) {
    if (!state.containsKey(scriptId)) {
      return;
    }
    state = Map<int, int>.from(state)..remove(scriptId);
  }
}

final scriptContentVersionProvider =
    NotifierProvider<ScriptContentVersionStore, Map<int, int>>(
      ScriptContentVersionStore.new,
    );

@riverpod
Future<Map<String, dynamic>> rawProfileConfig(Ref ref, int profileId) async {
  ref.watch(
    profileContentVersionProvider.select((state) => state[profileId] ?? 0),
  );
  final info = ref.watch(
    profileProvider(profileId).select(
      (state) => (
        type: state?.type,
        updatedAt: state?.lastUpdateDate?.millisecondsSinceEpoch,
        memberKey: state == null || !state.isGroup
            ? ''
            : state.groupMembers
                  .map((m) => '${m.id}:${m.kind.name}:${m.url}')
                  .join('|'),
      ),
    ),
  );
  if (info.type == null || info.type == ProfileType.custom) {
    return const {};
  }
  return ref.read(coreHandlerProvider).getConfig(profileId);
}

/// Evaluates the active JS script and trims proxy/group names so chain UI
/// matches the config built during profile setup.
@riverpod
Future<Map<String, dynamic>> effectiveProfileConfig(
  Ref ref,
  int profileId,
) async {
  final rawConfig = await ref.watch(rawProfileConfigProvider(profileId).future);
  if (rawConfig.isEmpty) {
    return const {};
  }
  final scriptSelection = ref.watch(
    profileProvider(profileId).select(
      (state) => (
        type: state?.type,
        extendType: state?.extendType ?? ExtendType.standard,
        scriptId: state?.scriptId,
      ),
    ),
  );
  var normalized = normalizeConfigNames(rawConfig);
  final scriptId = scriptSelection.scriptId;
  if (scriptSelection.type != ProfileType.custom &&
      scriptSelection.extendType == ExtendType.script &&
      scriptId != null) {
    ref.watch(
      scriptContentVersionProvider.select((state) => state[scriptId] ?? 0),
    );
    final script = await database.scriptsDao.get(scriptId).getSingleOrNull();
    final content = await script?.content;
    if (content != null && content.isNotEmpty) {
      normalized = normalizeConfigNames(
        await handleEvaluate(content, normalized),
      );
    }
  }
  return normalized;
}

@riverpod
Future<SetupState> setupState(Ref ref, int? profileId) async {
  final profile = ref.watch(profileProvider(profileId));
  final scriptId = profile?.scriptId;
  final profileLastUpdateDate = profile?.lastUpdateDate?.millisecondsSinceEpoch;
  final profileType = profile?.type ?? ProfileType.file;
  final extendType = profile?.extendType ?? ExtendType.standard;
  final outboundOverride =
      profile?.overrides.outbound ?? const OutboundOverride();
  final overrides = profileType == ProfileType.custom
      ? profile?.overrides ?? const ProfileOverrides()
      : ref.watch(
          patchClashConfigProvider.select(
            (state) => ProfileOverrides(
              dns: state.dns,
              dnsOverrideKeys: state.dnsOverrideKeys.intersection(
                DnsOverrideKey.normalProfileKeys,
              ),
              outbound: outboundOverride,
            ),
          ),
        );
  final allProfileProviders = ref.watch(profileProvidersProvider);
  List<ProxyGroup> proxyGroups = [];
  List<Rule> rules = [];
  List<Rule> addedRules = [];
  List<ClashProvider> clashProviders = [];
  Map<String, int> profileProviders = const {};
  List<CustomProxy> appProxies = [];
  Map<int, String> proxyDialers = const {};
  List<ProxyChain> proxyChains = const [];
  Script? script;
  if (profileId != null) {
    if (profileType == ProfileType.custom) {
      rules = await database.rulesDao.queryProfileRules(profileId).get();
      proxyGroups = await database.proxyGroupsDao.query(profileId).get();
      clashProviders = await database.clashProvidersDao.query().get();
      profileProviders = allProfileProviders;
      appProxies = await database.customProxiesDao.query().get();
      proxyDialers = {
        for (final dialer
            in await database.proxyDialersDao.query(profileId).get())
          dialer.proxyId: dialer.target,
      };
    } else {
      proxyChains = await database.proxyChainsDao.query(profileId).get();
      if (extendType == ExtendType.standard) {
        addedRules = await database.rulesDao.queryAddedRules(profileId).get();
      } else if (extendType == ExtendType.script) {
        script = scriptId == null
            ? null
            : await database.scriptsDao.get(scriptId).getSingleOrNull();
      }
    }
  }
  return SetupState(
    clashProviders: clashProviders,
    profileProviders: profileProviders,
    appProxies: appProxies,
    proxyDialers: proxyDialers,
    proxyChains: proxyChains,
    rules: rules,
    proxyGroups: proxyGroups,
    profileId: profileId,
    profileLastUpdateDate: profileLastUpdateDate,
    profileType: profileType,
    extendType: extendType,
    addedRules: addedRules,
    script: script,
    overrides: overrides,
    matchTarget:
        profileType != ProfileType.custom && extendType == ExtendType.standard
        ? profile?.matchTarget
        : null,
    proxyFallbackGroup: profile?.proxyFallbackGroup,
  );
}

/// Subscription profiles double as proxy providers for custom profiles.
@riverpod
Map<String, int> profileProviders(Ref ref) {
  final profiles = ref.watch(profilesProvider);
  return {
    for (final profile in profiles)
      if (profile.type != ProfileType.custom) profile.realLabel: profile.id,
  };
}
