part of '../action.dart';

enum _SetupTaskResult { completed, handoffToCoreRestart, failed }

enum _TrafficTickerMode { stopped, background, foreground }

typedef _SetupInputs = (
  SetupState,
  PatchClashConfig,
  NetworkProps,
  String,
  AppAccessControlConfig,
  List<ProtocolParamOverride>,
);

class _RunRequest {
  final bool running;
  final bool initialize;
  final DateTime? previousStartTime;

  const _RunRequest({
    required this.running,
    required this.initialize,
    required this.previousStartTime,
  });
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Timer? _runtimeTimer;
  _TrafficTickerMode _trafficTickerModeActive = _TrafficTickerMode.stopped;
  int _trafficSyncId = 0;
  bool _nativeSyncInFlight = false;
  final _dashboardClients = <Object, bool>{};
  final _setupScheduler = SerialTaskScheduler();
  final _listenerScheduler = SerialTaskScheduler();
  _RunRequest? _latestRunRequest;
  DateTime? _startTime;
  _SetupInputs? _appliedInputs;
  var _pendingForceApply = false;
  String? lastApplyError;

  bool get _isRunning => _startTime != null && _startTime!.isBeforeNow;

  @override
  void build() {
    ref.onDispose(() => _stopRuntimeTicker(resetSampler: false));
    ref.listen(appForegroundVisibleProvider, (_, _) => _syncRuntimeTicker());
    ref.listen(currentPageLabelProvider, (_, _) => _syncRuntimeTicker());
    ref.listen(
      appSettingProvider.select((state) => state.showTrayTitle),
      (_, _) => _syncRuntimeTicker(),
    );
  }

  void attachDashboard(Object client, {required bool active}) {
    _dashboardClients[client] = active;
    _scheduleSyncRuntimeTicker();
  }

  void setDashboardActive(Object client, bool active) {
    if (!_dashboardClients.containsKey(client) ||
        _dashboardClients[client] == active) {
      return;
    }
    _dashboardClients[client] = active;
    _scheduleSyncRuntimeTicker();
  }

  void detachDashboard(Object client) {
    if (_dashboardClients.remove(client) != null) {
      _scheduleSyncRuntimeTicker();
    }
  }

  void _scheduleSyncRuntimeTicker() {
    scheduleMicrotask(() {
      if (ref.mounted) {
        _syncRuntimeTicker();
      }
    });
  }

  bool get _macOsTrayTitleShown =>
      system.isMacOS &&
      !ref.read(safeModeProvider) &&
      ref.read(appSettingProvider).showTrayTitle;

  bool get _isDashboardShown => _dashboardClients.isNotEmpty
      ? _dashboardClients.values.any((active) => active)
      : ref.read(currentPageLabelProvider) == PageLabel.dashboard;

  @protected
  bool get usesNativeTrafficHistory => system.isAndroid;

  @protected
  bool get supportsBackgroundTrafficSampling => system.isDesktop;

  @protected
  Future<TrafficHistorySnapshot?> readNativeTrafficHistory() async {
    return service?.getTrafficHistory();
  }

  _TrafficTickerMode get _trafficTickerMode {
    if (_startTime == null) {
      return _TrafficTickerMode.stopped;
    }
    if (_macOsTrayTitleShown ||
        (ref.read(appForegroundVisibleProvider) && _isDashboardShown)) {
      return _TrafficTickerMode.foreground;
    }
    if (supportsBackgroundTrafficSampling) {
      return _TrafficTickerMode.background;
    }
    return _TrafficTickerMode.stopped;
  }

  SetupParams _setupParamsFor(
    ActiveDirectOutboundSnapshot? directOutbound, {
    int? profileId,
  }) {
    final rawSelectedMap =
        ref.read(currentProfileProvider)?.selectedMap ?? const {};
    final selectedMap = translateSelectedMapForDirectOutbound(
      rawSelectedMap,
      directOutbound,
      profileId: profileId,
    );
    final appSetting = ref.read(appSettingProvider);
    return SetupParams(
      selectedMap: selectedMap,
      testUrl: appSetting.testUrl,
      skipCertVerify: !appSetting.checkCertificate,
    );
  }

  Future<bool> fullSetup() async {
    if (!ref.read(initProvider)) return true;
    ref.read(proxiesActionProvider.notifier).cancelDelayTests();
    ref.read(delayDataSourceProvider.notifier).value = {};
    final setupResult = applyProfile(force: true);
    ref.read(logsProvider.notifier).value = FixedList(platformMaxLogsLength);
    ref.read(requestsProvider.notifier).value = FixedList(
      platformMaxRequestsLength,
    );
    ref.read(requestCountProvider.notifier).value = 0;
    try {
      return await setupResult;
    } catch (e, s) {
      commonPrint.log('fullSetup ===> ${compactError(e)}, $s');
      return false;
    }
  }

  void _setLocalRunning(bool running) {
    _stopRuntimeTicker();
    if (!running) {
      _startTime = null;
      debouncer.cancel(FunctionTag.applyProfile);
      _pendingForceApply = false;
      _updateRunTime();
      return;
    }

    _startTime ??= DateTime.now();
    _updateRunTime();
    _syncRuntimeTicker();
  }

  void _syncRuntimeTicker() {
    final nextMode = _trafficTickerMode;
    if (nextMode == _TrafficTickerMode.stopped) {
      _stopRuntimeTicker();
      return;
    }
    if (nextMode == _TrafficTickerMode.foreground &&
        _isDashboardShown &&
        ref.read(appForegroundVisibleProvider)) {
      _updateRunTime();
    }
    final previousMode = _trafficTickerModeActive;
    if (previousMode == nextMode &&
        (_runtimeTimer != null || _nativeSyncInFlight)) {
      return;
    }
    final commonAction = ref.read(commonActionProvider.notifier);
    _trafficTickerModeActive = nextMode;
    if (nextMode == _TrafficTickerMode.background) {
      _runtimeTimer?.cancel();
      _runtimeTimer = null;
      commonAction.beginBackgroundTrafficSampling();
      _ensureRuntimeTicker(
        immediate: previousMode == _TrafficTickerMode.stopped,
        interval: const Duration(seconds: 5),
      );
      return;
    }
    if (previousMode == _TrafficTickerMode.background) {
      _runtimeTimer?.cancel();
      _runtimeTimer = null;
      commonAction.flushBackgroundTraffics();
      _updateRunTime();
      _ensureRuntimeTicker(immediate: false);
      return;
    }
    if (usesNativeTrafficHistory) {
      _syncNativeHistoryThenStartTicker();
      return;
    }
    _ensureRuntimeTicker(immediate: true);
  }

  void _ensureRuntimeTicker({
    required bool immediate,
    Duration interval = const Duration(seconds: 1),
  }) {
    if (immediate) {
      _refreshRunningState();
    }
    if (_runtimeTimer != null) {
      return;
    }
    _runtimeTimer = Timer.periodic(interval, (_) => _refreshRunningState());
  }

  void _syncNativeHistoryThenStartTicker() {
    final syncId = ++_trafficSyncId;
    _nativeSyncInFlight = true;
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
    _updateRunTime();
    unawaited(_restoreNativeHistoryAndResume(syncId));
  }

  Future<void> _restoreNativeHistoryAndResume(int syncId) async {
    TrafficHistorySnapshot? snapshot;
    try {
      snapshot = await readNativeTrafficHistory();
    } catch (error) {
      commonPrint.log(
        'readNativeTrafficHistory error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
    if (!ref.mounted ||
        syncId != _trafficSyncId ||
        _trafficTickerModeActive != _TrafficTickerMode.foreground) {
      return;
    }
    _nativeSyncInFlight = false;
    final applied =
        snapshot != null &&
        ref
            .read(commonActionProvider.notifier)
            .applyTrafficHistorySnapshot(snapshot);
    if (!applied) {
      _refreshRunningState();
    } else {
      _updateRunTime();
    }
    _runtimeTimer?.cancel();
    _runtimeTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshRunningState(),
    );
  }

  void _stopRuntimeTicker({bool resetSampler = true}) {
    _trafficSyncId++;
    _nativeSyncInFlight = false;
    _trafficTickerModeActive = _TrafficTickerMode.stopped;
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
    if (resetSampler && ref.mounted) {
      final commonAction = ref.read(commonActionProvider.notifier);
      commonAction.clearBackgroundTraffics();
      commonAction.resetTrafficSampler();
    }
  }

  void _refreshRunningState() {
    if (_trafficTickerModeActive == _TrafficTickerMode.background) {
      unawaited(
        ref.read(commonActionProvider.notifier).sampleBackgroundTraffic(),
      );
      return;
    }
    final needsStateFlip =
        (ref.read(runTimeProvider) == null) != (_startTime == null);
    if (needsStateFlip ||
        (_isDashboardShown && ref.read(appForegroundVisibleProvider))) {
      _updateRunTime();
    }
    unawaited(ref.read(commonActionProvider.notifier).updateTraffic());
  }

  void _updateRunTime() {
    final startTime = _startTime;
    ref.read(runTimeProvider.notifier).value = startTime == null
        ? null
        : DateTime.now().millisecondsSinceEpoch -
              startTime.millisecondsSinceEpoch;
  }

  Future<void> _updateStartTime() async {
    _startTime = await service?.getRunTime();
  }

  Future<void> initStatus() async {
    if (!globalState.needInitStatus) {
      return;
    }
    if (system.isAndroid) {
      await _updateStartTime();
    }
    final shouldRun = _isRunning || ref.read(appSettingProvider).autoRun;
    if (shouldRun) {
      await setRunning(true, initialize: true);
    } else {
      await globalState.safeRun(() => applyProfile(force: true));
    }
  }

  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (running && !initialize && !ref.read(initProvider)) {
      return Future.value(true);
    }

    final request = _RunRequest(
      running: running,
      initialize: running && initialize,
      previousStartTime: _startTime,
    );
    _latestRunRequest = request;
    _setLocalRunning(running);
    if (request.initialize) {
      globalState.needInitStatus = false;
    }
    return running ? _start(request) : _stop(request);
  }

  Future<bool> _start(_RunRequest request) async {
    if (request.initialize) {
      var applied = false;
      try {
        applied = await applyProfile(
          force: true,
          preloadInvoke: () => _setCoreRunning(request),
        );
      } catch (_) {
        applied = false;
      }
      if (!applied && _isCurrent(request)) {
        await globalState.safeRun(() => setRunning(false));
      }
      return applied;
    }

    try {
      await _setCoreRunning(request);
    } catch (_) {
      _rollbackRunning(request);
      rethrow;
    }
    if (_isCurrent(request)) {
      applyProfileDebounce(force: true, silence: true);
    }
    return true;
  }

  Future<bool> _stop(_RunRequest request) async {
    try {
      await _setCoreRunning(request);
    } catch (_) {
      _rollbackRunning(request);
      rethrow;
    }
    if (!_isCurrent(request)) {
      return true;
    }
    resetCoreTraffic();
    ref.read(commonActionProvider.notifier).resetTrafficSampler();
    ref.read(trafficsProvider.notifier).clear();
    ref.read(totalTrafficProvider.notifier).value = const Traffic();
    return true;
  }

  Future<void> _setCoreRunning(_RunRequest request) {
    return _listenerScheduler.run(() async {
      if (!_isCurrent(request)) {
        return;
      }
      if (request.running && ref.read(suspendProvider)) {
        return;
      }
      if (ref.read(safeModeProvider)) {
        return;
      }
      await _setListening(request.running);
    });
  }

  Future<void> _setListening(bool running) async {
    final vpnOptions = await ref.read(vpnOptionsProvider.future);
    await setCoreRunning(running);
    ref.read(runningVpnOptionsProvider.notifier).value = running
        ? vpnOptions
        : null;
  }

  /// An excluded SSID parks the listener without ending the run.
  void syncSuspend() {
    debouncer.call(FunctionTag.suspend, () {
      return _listenerScheduler.run(() async {
        if (!ref.read(isStartProvider) || ref.read(safeModeProvider)) {
          return;
        }
        await _setListening(!ref.read(suspendProvider));
      });
    });
  }

  Future<void> restartVpn() async {
    if (!ref.read(isStartProvider)) {
      return;
    }
    await setRunning(false);
    await setRunning(true);
  }

  void _rollbackRunning(_RunRequest request) {
    if (!_isCurrent(request)) {
      return;
    }
    _startTime = request.previousStartTime;
    _setLocalRunning(!request.running);
  }

  bool _isCurrent(_RunRequest request) => identical(_latestRunRequest, request);

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, updateConfig);
  }

  @protected
  Future<bool> setCoreRunning(bool running) {
    return running ? _core.startListener() : _core.stopListener();
  }

  @protected
  void resetCoreTraffic() {
    _core.resetTraffic();
  }

  @visibleForTesting
  Future<void> updateConfig() async {
    await globalState.safeRun(() async {
      final patchConfig = ref.read(patchClashConfigProvider);
      final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
      if (!shouldContinueSetup) {
        await _restartCoreAfterAuthorization();
        return;
      }
      final networkSetting = ref.read(networkSettingProvider);
      final updateParams = _effectivePatchConfig(patchConfig).toUpdateParams(
        bypassPrivateRoute: networkSetting.bypassPrivateRoute,
        authentication: networkSetting.authentication.credentials,
        skipCertVerify: !ref.read(appSettingProvider).checkCertificate,
      );
      if (_core.needsFullReapplyForUpdate(updateParams)) {
        await applyProfileNow(force: true, silence: true);
        return;
      }
      final message = await _core.updateConfig(updateParams);
      if (message.isNotEmpty) throw MessageException(message);
    });
  }

  void applyProfileDebounce({bool silence = false, bool force = false}) {
    _pendingForceApply |= force;
    debouncer.call(FunctionTag.applyProfile, (silence) {
      final force = _pendingForceApply;
      _pendingForceApply = false;
      applyProfile(silence: silence, force: force);
    }, args: [silence]);
  }

  Future<bool> applyProfileNow({bool silence = true, bool force = false}) {
    debouncer.cancel(FunctionTag.applyProfile);
    final effectiveForce = force || _pendingForceApply;
    _pendingForceApply = false;
    return applyProfile(silence: silence, force: effectiveForce);
  }

  void changeMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
    if (mode == Mode.global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
    }
  }

  /// For leaving an editor: a profile whose inputs match the config the Core
  /// already runs is not rebuilt, which on a large profile takes a while.
  void autoApplyProfile() {
    runAfterFrame(() async {
      if (!await _inputsApplied()) {
        await applyProfile();
      }
    });
  }

  Future<bool> _inputsApplied() async {
    final applied = _appliedInputs;
    if (applied == null) {
      return false;
    }
    final profileId = ref.read(currentProfileIdProvider);
    final SetupState setupState;
    final List<ProtocolParamOverride> protocolOverrides;
    try {
      setupState = await ref.read(setupStateProvider(profileId).future);
      protocolOverrides = profileId == null
          ? const []
          : await database.protocolParamOverridesDao.query(profileId).get();
    } catch (_) {
      return false;
    }
    return applied.$1 == setupState &&
        applied.$2 ==
            _effectivePatchConfig(ref.read(patchClashConfigProvider)) &&
        applied.$3 == ref.read(networkSettingProvider) &&
        applied.$4 == _testUrlOverride &&
        applied.$5 == ref.read(appAccessControlSettingProvider) &&
        listEquals(applied.$6, protocolOverrides);
  }

  String get _testUrlOverride => ref.read(
    appSettingProvider.select(
      (state) => state.overrideTestUrl ? state.testUrl : '',
    ),
  );

  // False means building the profile, the config write, or the Core setup
  // step failed; a profile that fails to build is still pushed to the Core
  // as the empty config so it never keeps serving the previous one.
  // authorizeCore failures still throw.
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    final result = await _runSetup(
      force: force,
      silence: silence,
      preloadInvoke: preloadInvoke,
    );
    return result != _SetupTaskResult.failed;
  }

  Future<_SetupTaskResult> _runSetup({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    final result = await _setupScheduler.run(() {
      return _setupConfig(
        force: force,
        silence: silence,
        preloadInvoke: preloadInvoke,
        onUpdated: () async {
          await ref.read(proxiesActionProvider.notifier).updateGroups();
          await ref.read(providersProvider.notifier).syncProviders();
          ref
              .read(proxiesActionProvider.notifier)
              .consumePendingAutoDelayTest(ref.read(currentProfileIdProvider));
        },
      );
    });
    if (result != _SetupTaskResult.handoffToCoreRestart) {
      return result;
    }
    // Release the current serial task before restartCore reapplies the profile.
    final restarted = await _restartCoreAfterAuthorization();
    return restarted ? _SetupTaskResult.completed : _SetupTaskResult.failed;
  }

  Future<bool> _restartCoreAfterAuthorization() async {
    try {
      return await ref.read(coreActionProvider.notifier).restartCore();
    } catch (_) {
      ref.read(authorizedTunEnableProvider.notifier).value =
          TunAuthorizationState.none;
      rethrow;
    }
  }

  Future<
    ({
      String yaml,
      String md5,
      ProxyFallbackResolution? accessResolution,
      bool hasProxyAccessEntries,
      List<String> accessCandidates,
      String? accessAutoGroup,
      ActiveDirectOutboundSnapshot? directOutbound,
    })
  >
  getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
    String? testUrlOverride,
    List<ProtocolParamOverride>? protocolParamOverrides,
  }) async {
    final profileId = setupState.profileId;
    if (profileId == null) {
      return (
        yaml: '',
        md5: '',
        accessResolution: null,
        hasProxyAccessEntries: false,
        accessCandidates: const <String>[],
        accessAutoGroup: null,
        directOutbound: null,
      );
    }
    final defaultUA = globalState.packageInfo.ua;
    final networkSetting = ref.read(
      networkSettingProvider.select(
        (state) => (
          appendSystemDns: state.appendSystemDns,
          bypassPrivateRoute: state.bypassPrivateRoute,
          authentication: state.authentication,
        ),
      ),
    );
    final appendSystemDns = networkSetting.appendSystemDns;
    final isCustom = setupState.profileType == ProfileType.custom;
    Map<String, dynamic> rawConfig = isCustom
        ? {
            'proxies': appProxiesPayload(
              setupState.appProxies,
              dialers: setupState.proxyDialers,
              groups: setupState.proxyGroups,
            ),
          }
        : await _core.getConfig(profileId);
    final paramOverrides =
        protocolParamOverrides ??
        await database.protocolParamOverridesDao.query(profileId).get();
    final outboundOverride = setupState.overrides.outbound;
    // Apply node overrides before script/chain expansion so derived chains
    // inherit modified fields and deleting a rule restores the pure source.
    rawConfig = (await applyNodeOverridesToConfigTask((
      rawConfig: rawConfig,
      protocolOverrides: paramOverrides,
      outboundOverride: outboundOverride,
    ))).config;
    final proxyGroups = isCustom ? setupState.proxyGroups : <ProxyGroup>[];
    final rules = isCustom ? setupState.rules : <Rule>[];
    final scriptContent =
        !isCustom && setupState.extendType == ExtendType.script
        ? await setupState.script?.content
        : null;
    if (scriptContent?.isNotEmpty == true) {
      rawConfig = normalizeConfigNames(
        await handleEvaluate(scriptContent!, normalizeConfigNames(rawConfig)),
      );
    } else {
      rawConfig = normalizeConfigNames(rawConfig);
    }
    final realPatchConfig = patchConfig.copyWith(
      tun: patchConfig.tun.getRealTun(
        bypassPrivateRoute: networkSetting.bypassPrivateRoute,
      ),
    );
    final directory = await appPath.profilesPath;
    final injected = await _resolveInjectedProviders(
      setupState,
      proxyGroups: proxyGroups,
      rules: rules,
    );
    final patchedInjectedProxies = applyNodeOverridesToProvidersMap(
      injected.proxies,
      protocolOverrides: paramOverrides,
      outboundOverride: outboundOverride,
    );
    final appAccessControlConfig = ref.read(appAccessControlSettingProvider);
    final res = await makeRealProfileWithAccessTask(
      MakeRealProfileState(
        rules: rules,
        proxyGroups: proxyGroups,
        proxyChains: isCustom ? const [] : setupState.proxyChains,
        injectedProxyProviders: patchedInjectedProxies,
        injectedRuleProviders: injected.rules,
        profilesPath: directory,
        profileId: profileId,
        rawConfig: rawConfig,
        realPatchConfig: realPatchConfig,
        overrides: setupState.overrides,
        keepEmptyDnsOverrides: setupState.profileType != ProfileType.custom,
        appendSystemDns: appendSystemDns,
        addedRules: setupState.addedRules,
        defaultUA: defaultUA,
        authentication: networkSetting.authentication.credentials,
        matchTarget: setupState.matchTarget,
        proxyFallbackGroup: setupState.proxyFallbackGroup,
        appAccessControlConfig: appAccessControlConfig,
        accessControlPlatformKey: currentAccessControlPlatformKey(),
        safeMode: ref.read(safeModeProvider),
        testUrlOverride: testUrlOverride ?? _testUrlOverride,
      ),
    );
    if (res.chainConflicts.isNotEmpty) {
      throw MessageException(
        currentAppLocalizations.proxyChainNameConflictTip(
          formatProxyChainConflicts(res.chainConflicts),
        ),
      );
    }
    return (
      yaml: res.yaml,
      md5: res.md5,
      accessResolution: res.accessResolution,
      hasProxyAccessEntries: res.hasProxyAccessEntries,
      accessCandidates: res.accessCandidates,
      accessAutoGroup: res.accessAutoGroup,
      directOutbound: res.directOutbound,
    );
  }

  /// Only what the custom profile actually references is injected, so an
  /// app-level provider costs nothing in the profiles that never name it.
  Future<({Map<String, dynamic> proxies, Map<String, dynamic> rules})>
  _resolveInjectedProviders(
    SetupState setupState, {
    required List<ProxyGroup> proxyGroups,
    required List<Rule> rules,
  }) async {
    final usedProxyProviders = <String>{
      for (final proxyGroup in proxyGroups) ...?proxyGroup.use,
    };
    final usedRuleProviders = <String>{
      for (final rule in rules) ...rule.ruleSets,
      if (setupState.profileType == ProfileType.custom)
        ...setupState.overrides.ruleSets,
    };
    if (usedProxyProviders.isEmpty && usedRuleProviders.isEmpty) {
      return (
        proxies: const <String, dynamic>{},
        rules: const <String, dynamic>{},
      );
    }
    final options = setupState.overrides.proxyProviders;
    final proxies = <String, dynamic>{};
    for (final entry in setupState.profileProviders.entries) {
      if (!usedProxyProviders.contains(entry.key)) {
        continue;
      }
      proxies[entry.key] = {
        'type': 'file',
        'path': await appPath.getProfilePath(entry.value.toString()),
        ...?options[entry.key]?.definition,
      };
    }
    final clashProvidersAction = ref.read(
      clashProvidersActionProvider.notifier,
    );
    final ruleProviders = <String, dynamic>{};
    for (final provider in setupState.clashProviders) {
      if (!usedRuleProviders.contains(provider.label)) {
        continue;
      }
      final prepared = await clashProvidersAction.prepare(provider);
      ruleProviders[prepared.label] = prepared.definition(
        await prepared.corePath,
      );
    }
    return (proxies: proxies, rules: ruleProviders);
  }

  Future<String> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final res = await getProfile(
        setupState: setupState,
        patchConfig: patchClashConfig,
      );
      return res.yaml;
    } catch (e) {
      dialogs.showNotifier(e.toString(), level: MessageLevel.error);
    }
    return '';
  }

  PatchClashConfig _effectivePatchConfig(PatchClashConfig patchConfig) {
    if (ref.read(safeModeProvider)) {
      return patchConfig.copyWith(
        tun: patchConfig.tun.copyWith(enable: false),
        externalController: ExternalControllerStatus.close,
      );
    }
    final authorized =
        ref.read(authorizedTunEnableProvider) ==
        TunAuthorizationState.authorized;
    return patchConfig.copyWith(
      tun: patchConfig.tun.copyWith(
        enable: patchConfig.tun.enable && authorized,
      ),
      externalController: patchConfig.secret.isEmpty
          ? ExternalControllerStatus.close
          : patchConfig.externalController,
    );
  }

  @protected
  Future<AuthorizeCode> authorizeCore() {
    return system.authorizeCore();
  }

  @visibleForTesting
  Future<bool> requestAdmin(bool enableTun) async {
    if (!enableTun || ref.read(safeModeProvider)) {
      return true;
    }
    final authorizationState = ref.read(authorizedTunEnableProvider);
    if (authorizationState != TunAuthorizationState.none) {
      return true;
    }

    final authorizationNotifier = ref.read(
      authorizedTunEnableProvider.notifier,
    );
    authorizationNotifier.value = TunAuthorizationState.unauthorized;

    final code = await authorizeCore();

    switch (code) {
      case AuthorizeCode.success:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return false;
      case AuthorizeCode.none:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return true;
      case AuthorizeCode.error:
        authorizationNotifier.value = TunAuthorizationState.none;
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        dialogs.showNotifier(
          currentAppLocalizations.tunAuthorizationFailed,
          level: MessageLevel.error,
        );
        return true;
    }
  }

  /// An empty profile list is left alone: it is the first-run state, and it is
  /// what the profile stream holds before its first emission.
  @visibleForTesting
  Profile? recoverMissingProfile() {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) return null;
    final profiles = ref.read(profilesProvider);
    if (profiles.isEmpty) return null;
    final fallback = profiles.first;
    commonPrint.log(
      'profile $profileId is missing, falling back to ${fallback.id}',
      logLevel: LogLevel.warning,
    );
    ref.read(currentProfileIdProvider.notifier).value = fallback.id;
    return fallback;
  }

  Future<_SetupTaskResult> _setupConfig({
    bool force = false,
    bool silence = false,
    Future<void> Function()? preloadInvoke,
    FutureOr Function()? onUpdated,
  }) async {
    var profile = ref.read(currentProfileProvider) ?? recoverMissingProfile();
    lastApplyError = null;
    // A refresh failure is surfaced by safeRun; setup keeps the old profile.
    final nextProfile = await globalState.safeRun(() {
      final active = profile;
      if (active == null) {
        return Future<Profile?>.value(null);
      }
      final profilesAction = ref.read(profilesActionProvider.notifier);
      return active.isGroup
          ? profilesAction.ensureGroupConfigFile(active)
          : profilesAction.ensureUrlProfileFile(active);
    });
    if (nextProfile != null) {
      profile = nextProfile;
      ref.read(profilesProvider.notifier).put(nextProfile);
    }
    commonPrint.log('setup ===> ${profile?.realLabel}');
    final patchConfig = ref.read(patchClashConfigProvider);
    final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
    if (!shouldContinueSetup) {
      return _SetupTaskResult.handoffToCoreRestart;
    }
    final realPatchConfig = _effectivePatchConfig(patchConfig);
    final networkSetting = ref.read(networkSettingProvider);
    final appAccessControlConfig = ref.read(appAccessControlSettingProvider);
    final closeRevision = currentPendingCloseRevision();
    final testUrlOverride = _testUrlOverride;
    SetupState? setupState;
    List<ProtocolParamOverride> protocolOverrides = const [];
    final setupWatch = Stopwatch()..start();
    Object? buildError;
    final realProfile = await globalState.safeRun(() async {
      try {
        final state = await ref.read(setupStateProvider(profile?.id).future);
        setupState = state;
        final id = state.profileId;
        protocolOverrides = id == null
            ? const []
            : await database.protocolParamOverridesDao.query(id).get();
        return await getProfile(
          setupState: state,
          patchConfig: realPatchConfig,
          testUrlOverride: testUrlOverride,
          protocolParamOverrides: protocolOverrides,
        );
      } catch (error) {
        buildError = error;
        rethrow;
      }
    }, title: 'build profile');
    final buildMs = setupWatch.elapsedMilliseconds;
    final profileFailed = realProfile == null;
    if (profileFailed && buildError != null) {
      lastApplyError = buildError.toString();
    }
    if (!profileFailed) {
      _notifyAppAccessFallback(
        realProfile.accessResolution,
        profileId: setupState?.profileId,
        manualGroup: setupState?.proxyFallbackGroup,
        candidates: realProfile.accessCandidates,
        autoFallbackGroup: realProfile.accessAutoGroup,
        enabled: appAccessControlConfig.isEffective,
        hasProxyEntries: realProfile.hasProxyAccessEntries,
      );
    } else {
      clearPendingConnectionCloses(upToRevision: closeRevision);
    }
    final inputs = switch (setupState) {
      final state? when !profileFailed => (
        state,
        realPatchConfig,
        networkSetting,
        testUrlOverride,
        appAccessControlConfig,
        protocolOverrides,
      ),
      _ => null,
    };
    final yamlString = realProfile?.yaml ?? '';
    final yamlMd5 = realProfile?.md5 ?? '';
    if (!profileFailed && yamlMd5 == globalState.lastConfigMd5 && !force) {
      ref
          .read(activeDirectOutboundProvider.notifier)
          .setSnapshot(realProfile.directOutbound);
      _appliedInputs = inputs;
      unawaited(
        flushPendingConnectionCloses(_core, upToRevision: closeRevision),
      );
      return _SetupTaskResult.completed;
    }
    // Go answers a config it rejects by running its built-in default, which
    // has no proxies, so until this push succeeds no applied config is known.
    _appliedInputs = null;
    globalState.lastConfigMd5 = null;
    final setupParams = _setupParamsFor(
      realProfile?.directOutbound,
      profileId: setupState?.profileId ?? profile?.id,
    );
    if (system.isAndroid) {
      await ref.read(vpnOptionsProvider.future);
      await preferences.saveShareState(
        ref.read(sharedStateProvider).copyWith(setupParams: setupParams),
      );
    }
    // Recaptured so _start's catch can roll back after safeRun swallows it.
    (Object, StackTrace)? handoffFailure;
    var setupFailed = false;
    await globalState.loadingRun(
      () async {
        try {
          final coreReady = await ref
              .read(coreActionProvider.notifier)
              .waitForCoreInit();
          if (!coreReady) {
            setupFailed = true;
            lastApplyError = 'Core initialization failed';
            return;
          }
          final configFilePath = await appPath.configFilePath;
          await File(configFilePath).writeAsStringAtomically(yamlString);
          final profileId = profile?.id;
          if (profileId != null) {
            await appPath.ensureProviderDirs(profileId);
          }
          final coreWatch = Stopwatch()..start();
          final message = await _core.setupConfig(
            params: setupParams,
            preloadInvoke: preloadInvoke,
          );
          final totalMs = setupWatch.elapsedMilliseconds;
          if (totalMs >= 300) {
            commonPrint.log(
              'setupConfig slow: build=${buildMs}ms core=${coreWatch.elapsedMilliseconds}ms total=${totalMs}ms',
              logLevel: LogLevel.info,
            );
          }
          if (message.isNotEmpty) {
            lastApplyError = message;
            await globalState.safeRun(() => onUpdated?.call());
            throw MessageException(message);
          }
          if (KernelSelection.active == KernelKind.concord) {
            final patchMessage = await _core.updateConfig(
              realPatchConfig.toUpdateParams(
                bypassPrivateRoute: networkSetting.bypassPrivateRoute,
                authentication: networkSetting.authentication.credentials,
                skipCertVerify: !ref.read(appSettingProvider).checkCertificate,
              ),
            );
            if (patchMessage.isNotEmpty) {
              lastApplyError = patchMessage;
              await globalState.safeRun(() => onUpdated?.call());
              throw MessageException(patchMessage);
            }
          }
          ref
              .read(activeDirectOutboundProvider.notifier)
              .setSnapshot(realProfile?.directOutbound);
        } catch (e, s) {
          setupFailed = true;
          lastApplyError ??= e.toString();
          ref.read(activeDirectOutboundProvider.notifier).setSnapshot(null);
          if (preloadInvoke != null) {
            handoffFailure = (e, s);
          }
          rethrow;
        }
        globalState.lastConfigMd5 = yamlMd5;
        _appliedInputs = inputs;
        unawaited(
          flushPendingConnectionCloses(_core, upToRevision: closeRevision),
        );
        await onUpdated?.call();
      },
      silence: true,
      tag: !silence ? LoadingTag.proxies : null,
    );
    if (handoffFailure != null) {
      Error.throwWithStackTrace(handoffFailure!.$1, handoffFailure!.$2);
    }
    if (setupFailed || profileFailed) {
      clearPendingConnectionCloses(upToRevision: closeRevision);
      return _SetupTaskResult.failed;
    }
    return _SetupTaskResult.completed;
  }

  void _notifyAppAccessFallback(
    ProxyFallbackResolution? resolution, {
    required int? profileId,
    required String? manualGroup,
    required List<String> candidates,
    required String? autoFallbackGroup,
    required bool enabled,
    required bool hasProxyEntries,
  }) {
    final trimmedManual = manualGroup?.trim();
    final normalizedManual = trimmedManual == null || trimmedManual.isEmpty
        ? null
        : trimmedManual;
    final snapshot = profileId == null || resolution == null
        ? null
        : AppAccessFallbackSnapshot(
            profileId: profileId,
            manualGroup: normalizedManual,
            resolution: resolution,
            candidates: candidates,
            autoFallbackGroup: autoFallbackGroup,
          );
    ref.read(appAccessFallbackStatusProvider.notifier).setStatus(snapshot);
    if (!enabled || !hasProxyEntries || resolution == null) {
      return;
    }
    final l10n = currentAppLocalizations;
    final String? message = switch (resolution.source) {
      ProxyFallbackSource.autoReplaced => l10n.accessControlFallbackReplaced(
        resolution.previousManualGroup ?? '',
        resolution.group ?? '',
      ),
      ProxyFallbackSource.none =>
        resolution.previousManualGroup != null
            ? l10n.accessControlFallbackMissingWithPrevious(
                resolution.previousManualGroup!,
              )
            : l10n.accessControlFallbackMissing,
      _ => null,
    };
    if (message == null) {
      return;
    }
    throttler.call(
      FunctionTag.appAccessFallbackNotifier,
      () => dialogs.showNotifier(message, level: MessageLevel.warning),
      duration: const Duration(seconds: 3),
      fire: true,
    );
  }
}
