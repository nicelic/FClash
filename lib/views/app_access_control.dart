import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/process_endpoints.dart';
import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/app_access_endpoints.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _autoFallbackOptionValue = '__flclash_auto_proxy_fallback__';
const _customResetDaysOption = -1;
const _trafficResetPresetDays = [0, 1, 7, 30, _customResetDaysOption];
const _maxTrafficResetDays = 3650;

class _AccessEntry {
  final String id;
  final String displayName;
  final String subtitle;
  final String processName;
  final String processPath;
  final AppAccessMatchType defaultMatchType;
  final bool isAndroid;
  final Package? androidPackage;
  final SeenProcessEntry? seenEntry;
  final AppAccessRule? rule;
  late final String lowerDisplayName = displayName.toLowerCase();
  late final String trafficLookupKey = _resolveTrafficLookupKey();
  late final bool lookupByBasename =
      !isAndroid && effectiveMatchType == AppAccessMatchType.processName;

  String _resolveTrafficLookupKey() {
    if (isAndroid) {
      return id;
    }
    if (effectiveMatchType == AppAccessMatchType.processName) {
      final rawName = processName.trim().isNotEmpty
          ? processName.trim()
          : (processPath.trim().isNotEmpty
                ? extractProcessBasename(processPath.trim())
                : id);
      return isWindows ? rawName.toLowerCase() : rawName;
    }
    return normalizeProcessKey(
      process: processName,
      processPath: processPath,
      matchType: AppAccessMatchType.processPath,
      isWindows: isWindows,
    );
  }

  final bool isWindows;

  _AccessEntry({
    required this.id,
    required this.displayName,
    required this.subtitle,
    required this.processName,
    required this.processPath,
    required this.defaultMatchType,
    this.isAndroid = false,
    this.isWindows = false,
    this.androidPackage,
    this.seenEntry,
    this.rule,
  });

  AppAccessAction? get action => rule?.action;

  AppAccessMatchType get effectiveMatchType =>
      rule?.matchType ?? defaultMatchType;

  bool get canToggleMatchType =>
      !isAndroid &&
      androidPackage == null &&
      processPath.isNotEmpty &&
      processName.isNotEmpty;
}

class AppAccessControlView extends ConsumerStatefulWidget {
  final String? platformKeyOverride;

  const AppAccessControlView({super.key, this.platformKeyOverride});

  @override
  ConsumerState<AppAccessControlView> createState() =>
      _AppAccessControlViewState();
}

class _AppAccessControlViewState extends ConsumerState<AppAccessControlView>
    with RouteSettledMixin<AppAccessControlView>, WidgetsBindingObserver {
  String _searchQuery = '';
  var _filterSystemApps = true;
  var _filterNonInternetApps = true;
  var _loadingAndroidApps = false;
  var _installedAppsPermissionGranted = true;
  var _permissionChecked = false;
  var _checkingAndroidPermission = false;
  var _iconCacheEpoch = 0;
  Object? _cachedEntriesKey;
  List<_AccessEntry> _cachedFilteredEntries = const [];
  ProcessTrafficState? _cachedSortedTrafficState;
  List<_AccessEntry> _cachedSortedEntries = const [];
  List<int> _cachedTotals = const [];
  final _packagesReclaimer = DeferredReclaimer();
  final _trafficClient = Object();
  final _seenClient = Object();
  late final ProcessTrafficStore _trafficStore;
  late final SeenProcessesStore _seenStore;
  var _registered = false;
  var _isRouteVisible = true;
  var _isTabActive = true;

  String get _platformKey =>
      widget.platformKeyOverride ?? currentAccessControlPlatformKey();

  bool get _isAndroid => _platformKey == 'android';

  bool get _isCurrentAndroidAppListMode =>
      _isAndroid &&
      ref.read(appAccessControlSettingProvider).androidSourceMode ==
          AndroidAccessControlSource.appList;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _trafficStore = ref.read(processTrafficProvider.notifier);
    _seenStore = ref.read(seenProcessesProvider.notifier);
    unawaited(ref.read(appAccessDisplayFilterProvider.notifier).ensureLoaded());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isTabActive = PageActivityScope.isActiveOf(context);
    _isRouteVisible = PageActivityScope.isRouteVisibleOf(context);
    if (routeSettled) {
      _syncStores();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        routeSettled &&
        _isRouteVisible &&
        _isTabActive &&
        _isCurrentAndroidAppListMode) {
      unawaited(_refreshAndroidAppListPermission());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _packagesReclaimer.cancel();
    if (_registered) {
      _trafficStore.detach(_trafficClient);
      _seenStore.detach(_seenClient);
    }
    super.dispose();
  }

  @override
  void didSettleRoute() {
    _isTabActive = PageActivityScope.isActiveOf(context);
    _isRouteVisible = PageActivityScope.isRouteVisibleOf(context);
    _syncStores();
    if (_isCurrentAndroidAppListMode) {
      unawaited(_refreshAndroidAppListPermission());
    }
  }

  void _syncStores() {
    final hibernate = !_isTabActive;
    if (_isTabActive && _isRouteVisible) {
      _packagesReclaimer.cancel();
    } else if (_isAndroid && hibernate) {
      _packagesReclaimer.schedule(() {
        if (!mounted || _isTabActive || !_isAndroid) {
          return;
        }
        ref.read(packagesProvider.notifier).value = const [];
      });
    }
    if (!_registered) {
      _registered = true;
      _trafficStore.attach(
        _trafficClient,
        active: _isRouteVisible,
        hibernate: hibernate,
      );
      _seenStore.attach(_seenClient, active: _isRouteVisible);
    } else {
      _trafficStore.setClientActive(
        _trafficClient,
        _isRouteVisible,
        hibernate: hibernate,
      );
      _seenStore.setClientActive(_seenClient, _isRouteVisible);
    }
  }

  Future<void> _refreshAndroidAppListPermission({
    bool allowClearIconCache = false,
  }) async {
    if (!_isAndroid || !mounted || !_isCurrentAndroidAppListMode) {
      return;
    }
    if (_checkingAndroidPermission) {
      return;
    }
    _checkingAndroidPermission = true;
    final wasGranted = _permissionChecked && _installedAppsPermissionGranted;
    setState(() {
      _loadingAndroidApps = true;
    });
    try {
      final action = ref.read(systemActionProvider.notifier);
      final granted = await action.isInstalledAppsPermissionGranted();
      if (!mounted || !_isCurrentAndroidAppListMode) {
        return;
      }
      var shouldBumpIconEpoch = false;
      if (granted) {
        if (allowClearIconCache || (_permissionChecked && !wasGranted)) {
          app?.clearPackageIconCache();
          shouldBumpIconEpoch = true;
        }
        await action.getPackages();
      } else {
        ref.read(packagesProvider.notifier).value = const [];
      }
      if (!mounted || !_isCurrentAndroidAppListMode) {
        return;
      }
      setState(() {
        _permissionChecked = true;
        _installedAppsPermissionGranted = granted;
        if (shouldBumpIconEpoch) {
          _iconCacheEpoch++;
        }
      });
    } finally {
      _checkingAndroidPermission = false;
      if (mounted) {
        setState(() {
          _loadingAndroidApps = false;
        });
      }
    }
  }

  void _handleSetAndroidSourceMode(AndroidAccessControlSource mode) {
    final current = ref.read(appAccessControlSettingProvider).androidSourceMode;
    if (current != mode) {
      ref
          .read(appAccessControlSettingProvider.notifier)
          .update((state) => state.copyWith(androidSourceMode: mode));
      unawaited(ref.read(storeActionProvider.notifier).savePreferencesNow());
    }
    if (mode == AndroidAccessControlSource.appList) {
      unawaited(_refreshAndroidAppListPermission());
    } else if (_loadingAndroidApps) {
      setState(() {
        _loadingAndroidApps = false;
      });
    }
  }

  Future<void> _handleGrantInstalledAppsPermission() async {
    final appLocalizations = context.appLocalizations;
    final granted = await ref
        .read(systemActionProvider.notifier)
        .requestInstalledAppsPermission();
    if (!mounted) {
      return;
    }
    if (!granted) {
      final res = await dialogs.showMessage(
        message: TextSpan(
          text: appLocalizations.installedAppsPermissionDeniedMessage,
        ),
        confirmText: appLocalizations.settings,
      );
      if (res == true) {
        await app?.openAppSettings();
      }
      return;
    }
    if (_isCurrentAndroidAppListMode) {
      await _refreshAndroidAppListPermission(allowClearIconCache: true);
    }
  }

  void _handleSearch(String value) {
    setState(() {
      _searchQuery = value;
    });
  }

  void _toggleEnable(bool enable) {
    unawaited(
      setAppAccessControlEnabled(
        ref,
        platformKey: _platformKey,
        enable: enable,
      ),
    );
  }

  void _setPaused(bool paused) {
    unawaited(
      setAppAccessControlPaused(ref, platformKey: _platformKey, paused: paused),
    );
  }

  Future<void> _handleResetRules() async {
    final count = ref
        .read(appAccessControlSettingProvider)
        .rulesFor(_platformKey)
        .length;
    if (count == 0) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.accessControlResetRules,
      message: TextSpan(
        text: appLocalizations.accessControlResetRulesConfirm(count),
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    final resetCount = await resetAppAccessRulesForPlatform(
      ref,
      platformKey: _platformKey,
    );
    if (resetCount > 0 && mounted) {
      context.showNotifier(
        appLocalizations.accessControlRulesReset(resetCount),
      );
    }
  }

  void _toggleKeepPrivateDirect(bool value) {
    ref
        .read(appAccessControlSettingProvider.notifier)
        .update((state) => state.copyWith(keepPrivateDirect: value));
  }

  Future<void> _handleSelectFallbackGroup({
    required int? profileId,
    required String? currentManualGroup,
    required List<String> candidates,
  }) async {
    final appLocalizations = context.appLocalizations;
    if (profileId == null) {
      return;
    }
    if (candidates.isEmpty) {
      await dialogs.showMessage(
        title: appLocalizations.accessControlFallbackGroup,
        message: TextSpan(text: appLocalizations.accessControlFallbackMissing),
        cancelable: false,
      );
      return;
    }
    final options = <String>[_autoFallbackOptionValue, ...candidates];
    final initial =
        currentManualGroup != null && candidates.contains(currentManualGroup)
        ? currentManualGroup
        : _autoFallbackOptionValue;
    final selected = await dialogs.showCommonDialog<String>(
      child: OptionsDialog<String>(
        title: appLocalizations.accessControlFallbackGroup,
        options: options,
        textBuilder: (value) => value == _autoFallbackOptionValue
            ? appLocalizations.accessControlFallbackAuto
            : value,
        value: initial,
      ),
    );
    if (!mounted || selected == null) {
      return;
    }
    final nextGroup = selected == _autoFallbackOptionValue ? null : selected;
    setProfileProxyFallbackGroup(
      ref,
      profileId: profileId,
      groupName: nextGroup,
    );
    ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
  }

  Future<void> _handlePickExecutable() async {
    final appLocalizations = context.appLocalizations;
    final file = await picker.pickerFile();
    final path = file?.path?.trim() ?? '';
    if (!mounted || path.isEmpty) {
      return;
    }
    final entry = ref
        .read(seenProcessesProvider.notifier)
        .addManualProcess(
          process: extractProcessBasename(path),
          processPath: path,
        );
    if (entry != null && mounted) {
      context.showNotifier(
        appLocalizations.accessControlAddedProcess(entry.displayName),
      );
    }
  }

  Future<void> _handleAddProcessName() async {
    final appLocalizations = context.appLocalizations;
    final input = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: appLocalizations.accessControlAddProcessName,
        value: '',
        labelText: appLocalizations.process,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.process);
          }
          return null;
        },
      ),
    );
    if (!mounted || input == null) {
      return;
    }
    final name = input.trim();
    if (name.isEmpty) {
      return;
    }
    final entry = ref
        .read(seenProcessesProvider.notifier)
        .addManualProcess(process: name, processPath: '');
    if (entry != null && mounted) {
      context.showNotifier(
        appLocalizations.accessControlAddedProcess(entry.displayName),
      );
    }
  }

  void _handleClearHistory() {
    final rules = ref
        .read(appAccessControlSettingProvider)
        .rulesFor(_platformKey);
    final protectedKeys = {
      for (final rule in rules) ...[
        rule.id,
        normalizeProcessKey(
          process: rule.processName,
          processPath: rule.processPath,
          matchType: rule.processPath.isNotEmpty
              ? AppAccessMatchType.processPath
              : AppAccessMatchType.processName,
          isWindows: _platformKey == 'windows',
        ),
      ],
    };
    ref.read(seenProcessesProvider.notifier).clearUnconfigured(protectedKeys);
  }

  Future<void> _handleOpenLegacyVpnBypass() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AccessView()));
    if (mounted && _isCurrentAndroidAppListMode) {
      unawaited(_refreshAndroidAppListPermission());
    }
  }

  String _formatResetCycle(AppLocalizations appLocalizations, int days) {
    if (days <= 0) {
      return appLocalizations.accessControlTrafficResetNever;
    }
    return appLocalizations.accessControlTrafficResetDays(days);
  }

  Future<void> _handleSelectTrafficResetCycle(int currentDays) async {
    final appLocalizations = context.appLocalizations;
    final initial = _trafficResetPresetDays.contains(currentDays)
        ? currentDays
        : _customResetDaysOption;
    final selected = await dialogs.showCommonDialog<int>(
      child: OptionsDialog<int>(
        title: appLocalizations.accessControlTrafficResetCycle,
        options: _trafficResetPresetDays,
        textBuilder: (value) => value == _customResetDaysOption
            ? appLocalizations.accessControlTrafficResetCustom
            : _formatResetCycle(appLocalizations, value),
        value: initial,
      ),
    );
    if (!mounted || selected == null) {
      return;
    }
    var nextDays = selected;
    if (selected == _customResetDaysOption) {
      final input = await dialogs.showCommonDialog<String>(
        child: InputDialog(
          title: appLocalizations.accessControlTrafficResetCustom,
          value: currentDays > 0 ? '$currentDays' : '',
          labelText: appLocalizations.accessControlTrafficResetDaysLabel,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          selectAll: true,
          validator: (value) {
            final parsed = int.tryParse(value?.trim() ?? '');
            if (parsed == null || parsed < 1 || parsed > _maxTrafficResetDays) {
              return appLocalizations.accessControlTrafficResetInvalidDays;
            }
            return null;
          },
        ),
      );
      if (!mounted || input == null) {
        return;
      }
      final parsed = int.tryParse(input.trim());
      if (parsed == null || parsed < 1 || parsed > _maxTrafficResetDays) {
        return;
      }
      nextDays = parsed;
    }
    if (nextDays == currentDays) {
      return;
    }
    await _trafficStore.setResetDays(nextDays);
  }

  Future<void> _handleClearTrafficStats() async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.accessControlClearTrafficStats,
      message: TextSpan(
        text: appLocalizations.accessControlClearTrafficStatsConfirm,
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    final cleared = await _trafficStore.clearStats();
    if (cleared && mounted) {
      context.showNotifier(appLocalizations.accessControlTrafficStatsCleared);
    }
  }

  Future<void> _handleClearEndpointStats() async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.accessControlClearEndpointStats,
      message: TextSpan(
        text: appLocalizations.accessControlClearEndpointStatsConfirm,
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    try {
      final cleared = await ref
          .read(coreHandlerProvider)
          .resetProcessEndpoints(const ResetProcessEndpointsRequest.all());
      if (cleared && mounted) {
        context.showNotifier(
          appLocalizations.accessControlEndpointStatsCleared,
        );
      }
    } catch (error) {
      commonPrint.log(
        'resetProcessEndpoints error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  void _handleOpenEndpoints(_AccessEntry entry) {
    final isWindows = _platformKey == 'windows';
    final matchType = entry.effectiveMatchType;
    final targetKey = _isAndroid
        ? entry.id
        : processKeyForRuleMatching(
            process: entry.processName,
            processPath: entry.processPath,
            matchType: matchType,
            isWindows: isWindows,
          );
    if (targetKey.isEmpty) {
      return;
    }
    unawaited(
      BaseNavigator.push<void>(
        context,
        AppAccessEndpointsView(
          targetKey: targetKey,
          displayName: entry.displayName,
          subtitle: entry.subtitle,
          matchType: matchType,
          isAndroid: _isAndroid,
          isWindows: isWindows,
        ),
      ),
    );
  }

  Future<void> _handleActionChange(
    _AccessEntry entry,
    AppAccessAction? nextAction, {
    required int? profileId,
    required String? currentManualGroup,
    required List<String> candidates,
    required ProxyFallbackResolution resolution,
    required bool fallbackLoading,
  }) async {
    final nextId = entry.rule?.id ?? entry.id;
    await applyAppAccessRuleChange(
      ref,
      platformKey: _platformKey,
      id: nextId,
      action: nextAction,
      matchType: entry.effectiveMatchType,
      displayName: entry.displayName,
      processName: entry.processName,
      processPath: entry.processPath,
    );
    if (!mounted) {
      return;
    }
    if (!fallbackLoading &&
        nextAction == AppAccessAction.proxy &&
        resolution.needsSelection) {
      await _handleSelectFallbackGroup(
        profileId: profileId,
        currentManualGroup: currentManualGroup,
        candidates: candidates,
      );
    }
  }

  void _handleToggleMatchType(_AccessEntry entry) {
    final rule = entry.rule;
    if (rule == null || !entry.canToggleMatchType) {
      return;
    }
    final nextMatchType = rule.matchType == AppAccessMatchType.processPath
        ? AppAccessMatchType.processName
        : AppAccessMatchType.processPath;
    unawaited(
      applyAppAccessRuleChange(
        ref,
        platformKey: _platformKey,
        id: rule.id,
        action: rule.action,
        matchType: nextMatchType,
        displayName: rule.displayName,
        processName: rule.processName,
        processPath: rule.processPath,
      ),
    );
  }

  ({
    ProxyFallbackResolution resolution,
    List<String> candidates,
    String? manualGroup,
    bool loading,
  })
  _resolveProfileFallback(int? profileId) {
    final snapshot = ref.watch(appAccessFallbackStatusProvider);
    if (profileId == null) {
      return (
        resolution: const ProxyFallbackResolution(
          group: null,
          source: ProxyFallbackSource.none,
        ),
        candidates: const [],
        manualGroup: null,
        loading: false,
      );
    }
    final profile = ref.watch(profileProvider(profileId));
    final manualGroup = profile?.proxyFallbackGroup;
    if (snapshot != null && snapshot.profileId == profileId) {
      return (
        resolution: snapshot.resolveForManualGroup(manualGroup),
        candidates: snapshot.candidates,
        manualGroup: manualGroup,
        loading: false,
      );
    }
    final setupStateAsync = ref.watch(setupStateProvider(profileId));
    final rawConfigAsync = ref.watch(rawProfileConfigProvider(profileId));
    final setupState = setupStateAsync.value;
    final rawConfig = rawConfigAsync.value;
    if (setupState == null && rawConfig == null) {
      return (
        resolution: const ProxyFallbackResolution(
          group: null,
          source: ProxyFallbackSource.none,
        ),
        candidates: const [],
        manualGroup: manualGroup,
        loading: true,
      );
    }
    final isCustom = setupState?.profileType == ProfileType.custom;
    final configMap = isCustom
        ? <String, dynamic>{
            'proxies': [
              for (final proxy in setupState!.appProxies) {'name': proxy.name},
            ],
          }
        : (rawConfig ?? const <String, dynamic>{});
    final groupDefs = extractProxyGroupDefs(
      configMap,
      customProxyGroups: isCustom ? setupState!.proxyGroups : const [],
    );
    final proxyNames = extractProxyNames(configMap);
    final effectiveRules = isCustom
        ? [for (final rule in setupState!.rules) rule.rawValue]
        : [
            if (setupState != null &&
                setupState.extendType == ExtendType.standard)
              for (final rule in setupState.addedRules) rule.rawValue,
            if (configMap['rules'] is List)
              for (final item in configMap['rules'] as List) item.toString(),
          ];
    final resolution = resolveProxyFallbackGroup(
      proxyGroupDefs: groupDefs,
      proxyNames: proxyNames,
      rules: effectiveRules,
      manualGroup: manualGroup,
      overrideMatchTarget: setupState?.matchTarget,
    );
    final candidates = listUsableProxyFallbackCandidates(
      proxyGroupDefs: groupDefs,
      proxyNames: proxyNames,
    );
    return (
      resolution: resolution,
      candidates: candidates,
      manualGroup: manualGroup,
      loading: false,
    );
  }

  void _handleSelectDisplayFilter(AppAccessDisplayFilter filter) {
    unawaited(ref.read(appAccessDisplayFilterProvider.notifier).select(filter));
  }

  String _displayFilterLabel(
    AppLocalizations appLocalizations,
    AppAccessDisplayFilter filter,
  ) {
    return switch (filter) {
      AppAccessDisplayFilter.all =>
        appLocalizations.accessControlFilterTotalTraffic,
      AppAccessDisplayFilter.defaultAction => appLocalizations.defaultText,
      AppAccessDisplayFilter.direct => appLocalizations.direct,
      AppAccessDisplayFilter.proxy => appLocalizations.proxies,
      AppAccessDisplayFilter.reject => appLocalizations.accessControlReject,
    };
  }

  List<_AccessEntry> _buildEntries(
    AppAccessControlConfig config,
    AppAccessDisplayFilter displayFilter,
  ) {
    final isAndroidAppListMode =
        _isAndroid &&
        config.androidSourceMode == AndroidAccessControlSource.appList;
    final seenEntries = isAndroidAppListMode
        ? null
        : ref.watch(seenProcessesProvider);
    final packages = _isAndroid ? ref.watch(packagesProvider) : null;
    final cacheKey = (
      config,
      _platformKey,
      isAndroidAppListMode,
      _permissionChecked,
      _installedAppsPermissionGranted,
      _filterSystemApps,
      _filterNonInternetApps,
      seenEntries,
      packages,
      _searchQuery,
      displayFilter,
    );
    final List<_AccessEntry> filtered;
    final trafficState = ref.watch(processTrafficProvider);
    if (cacheKey == _cachedEntriesKey) {
      if (identical(trafficState, _cachedSortedTrafficState)) {
        return _cachedSortedEntries;
      }
      final cachedSorted = _cachedSortedEntries;
      if (_cachedTotals.length == cachedSorted.length) {
        for (var i = 0; i < cachedSorted.length; i++) {
          _cachedTotals[i] = _lookupEntryTotal(trafficState, cachedSorted[i]);
        }
        var ordered = true;
        for (var i = 0; i < cachedSorted.length - 1; i++) {
          if (_compareEntries(
                cachedSorted[i],
                _cachedTotals[i],
                cachedSorted[i + 1],
                _cachedTotals[i + 1],
                isAndroidAppListMode,
              ) >
              0) {
            ordered = false;
            break;
          }
        }
        if (ordered) {
          _cachedSortedTrafficState = trafficState;
          return cachedSorted;
        }
      }
      filtered = List<_AccessEntry>.of(_cachedFilteredEntries);
    } else {
      final configuredRules = config.rulesFor(_platformKey);
      final rulesById = {for (final rule in configuredRules) rule.id: rule};
      final matchedRuleIds = <String>{};
      final entries = <_AccessEntry>[];

      if (isAndroidAppListMode) {
        if (_permissionChecked && _installedAppsPermissionGranted) {
          final visiblePackages = packages!.whereVisible(
            isFilterSystemApp: _filterSystemApps,
            isFilterNonInternetApp: _filterNonInternetApps,
          );
          for (final package in visiblePackages) {
            final rule = rulesById[package.packageName];
            if (rule != null) {
              matchedRuleIds.add(rule.id);
            }
            entries.add(
              _AccessEntry(
                id: package.packageName,
                displayName: package.label,
                subtitle: package.packageName,
                processName: package.packageName,
                processPath: '',
                defaultMatchType: AppAccessMatchType.processName,
                isAndroid: true,
                androidPackage: package,
                rule: rule,
              ),
            );
          }
        }
      } else if (_isAndroid) {
        final packagesByName = packages!.isEmpty
            ? const <String, Package>{}
            : {for (final package in packages) package.packageName: package};
        for (final seen in seenEntries!) {
          final rule = rulesById[seen.key];
          if (rule != null) {
            matchedRuleIds.add(rule.id);
          }
          final package = packagesByName[seen.process];
          final fallbackName = rule != null && rule.displayName.isNotEmpty
              ? rule.displayName
              : seen.displayName;
          entries.add(
            _AccessEntry(
              id: seen.key,
              displayName: package != null && package.label.isNotEmpty
                  ? package.label
                  : fallbackName,
              subtitle: seen.process,
              processName: seen.process,
              processPath: '',
              defaultMatchType: AppAccessMatchType.processName,
              isAndroid: true,
              androidPackage: package,
              seenEntry: seen,
              rule: rule,
            ),
          );
        }
      } else {
        for (final seen in seenEntries!) {
          final rule = rulesById[seen.key];
          if (rule != null) {
            matchedRuleIds.add(rule.id);
          }
          entries.add(
            _AccessEntry(
              id: seen.key,
              displayName: seen.displayName,
              subtitle: seen.processPath.isNotEmpty
                  ? seen.processPath
                  : seen.process,
              processName: seen.process,
              processPath: seen.processPath,
              defaultMatchType: seen.processPath.isNotEmpty
                  ? AppAccessMatchType.processPath
                  : AppAccessMatchType.processName,
              isWindows: _platformKey == 'windows',
              seenEntry: seen,
              rule: rule,
            ),
          );
        }
      }

      for (final rule in configuredRules) {
        if (matchedRuleIds.contains(rule.id)) {
          continue;
        }
        entries.add(
          _AccessEntry(
            id: rule.id,
            displayName: rule.displayName.isNotEmpty
                ? rule.displayName
                : (rule.processName.isNotEmpty
                      ? rule.processName
                      : rule.processPath),
            subtitle: rule.processPath.isNotEmpty
                ? rule.processPath
                : rule.processName,
            processName: rule.processName,
            processPath: rule.processPath,
            defaultMatchType: rule.matchType,
            isAndroid: _isAndroid,
            isWindows: _platformKey == 'windows',
            rule: rule,
          ),
        );
      }

      final query = _searchQuery.trim().toLowerCase();
      final hasActionFilter = displayFilter != AppAccessDisplayFilter.all;
      final nextFiltered = query.isEmpty && !hasActionFilter
          ? entries
          : [
              for (final entry in entries)
                if (displayFilter.matches(entry.action) &&
                    (query.isEmpty ||
                        entry.displayName.toLowerCase().contains(query) ||
                        entry.subtitle.toLowerCase().contains(query) ||
                        entry.processName.toLowerCase().contains(query)))
                  entry,
            ];
      _cachedEntriesKey = cacheKey;
      _cachedFilteredEntries = nextFiltered;
      filtered = List<_AccessEntry>.of(nextFiltered);
    }

    final totalsById = <String, int>{
      for (final entry in filtered)
        entry.id: _lookupEntryTotal(trafficState, entry),
    };
    filtered.sort(
      (a, b) => _compareEntries(
        a,
        totalsById[a.id] ?? 0,
        b,
        totalsById[b.id] ?? 0,
        isAndroidAppListMode,
      ),
    );
    _cachedTotals = [
      for (final entry in filtered) totalsById[entry.id] ?? 0,
    ];
    _cachedSortedTrafficState = trafficState;
    _cachedSortedEntries = filtered;
    return filtered;
  }

  int _lookupEntryTotal(ProcessTrafficState state, _AccessEntry entry) {
    final stats = entry.isAndroid
        ? state.byKey[entry.id]
        : entry.lookupByBasename
        ? (state.byBasename[entry.trafficLookupKey] ??
              state.byKey[entry.trafficLookupKey])
        : (state.byKey[entry.trafficLookupKey] ?? state.byKey[entry.id]);
    return stats?.total ?? 0;
  }

  int _compareEntries(
    _AccessEntry a,
    int aTotal,
    _AccessEntry b,
    int bTotal,
    bool isAndroidAppListMode,
  ) {
    if (aTotal != bTotal) {
      return bTotal.compareTo(aTotal);
    }
    final aHasRule = a.action != null;
    final bHasRule = b.action != null;
    if (aHasRule != bHasRule) {
      return aHasRule ? -1 : 1;
    }
    if (!isAndroidAppListMode) {
      final aTime = a.seenEntry?.lastSeenMillis ?? 0;
      final bTime = b.seenEntry?.lastSeenMillis ?? 0;
      if (aTime != bTime) {
        return bTime.compareTo(aTime);
      }
    }
    return a.lowerDisplayName.compareTo(b.lowerDisplayName);
  }

  List<CommonPopupMenuItem> _buildMenuItems(
    BuildContext context,
    AppAccessControlConfig config,
    AppAccessDisplayFilter displayFilter,
  ) {
    final appLocalizations = context.appLocalizations;
    final isAndroidAppListMode =
        _isAndroid &&
        config.androidSourceMode == AndroidAccessControlSource.appList;
    final resetDays = ref.watch(
      processTrafficProvider.select((state) => state.resetDays),
    );
    return [
      CommonPopupMenuItem(
        glyph: AppGlyphs.toggle,
        label: appLocalizations.accessControl,
        subItems: [
          CommonPopupMenuItem(
            label: appLocalizations.turnOn,
            checked: config.enable,
            onPressed: () => _toggleEnable(true),
          ),
          CommonPopupMenuItem(
            label: appLocalizations.turnOff,
            checked: !config.enable,
            onPressed: () => _toggleEnable(false),
          ),
        ],
      ),
      if (_isAndroid)
        CommonPopupMenuItem(
          glyph: AppGlyphs.appsList,
          label: appLocalizations.accessControlSource,
          subItems: [
            CommonPopupMenuItem(
              label: appLocalizations.accessControlSourceFindProcess,
              checked:
                  config.androidSourceMode ==
                  AndroidAccessControlSource.findProcess,
              onPressed: () => _handleSetAndroidSourceMode(
                AndroidAccessControlSource.findProcess,
              ),
            ),
            CommonPopupMenuItem(
              label: appLocalizations.accessControlSourceAppList,
              checked:
                  config.androidSourceMode ==
                  AndroidAccessControlSource.appList,
              onPressed: () => _handleSetAndroidSourceMode(
                AndroidAccessControlSource.appList,
              ),
            ),
          ],
        ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.filter,
        label: appLocalizations.accessControlDisplayFilter,
        subItems: [
          for (final filter in AppAccessDisplayFilter.values)
            CommonPopupMenuItem(
              label: _displayFilterLabel(appLocalizations, filter),
              checked: displayFilter == filter,
              onPressed: () => _handleSelectDisplayFilter(filter),
            ),
        ],
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.sliders,
        label: appLocalizations.accessControlKeepPrivateDirect,
        checked: config.keepPrivateDirect,
        onPressed: () => _toggleKeepPrivateDirect(!config.keepPrivateDirect),
      ),
      if (!_isAndroid) ...[
        CommonPopupMenuItem(
          glyph: AppGlyphs.file,
          label: appLocalizations.accessControlAddExecutable,
          onPressed: _handlePickExecutable,
        ),
        CommonPopupMenuItem(
          glyph: AppGlyphs.edit,
          label: appLocalizations.accessControlAddProcessName,
          onPressed: _handleAddProcessName,
        ),
      ],
      if (!isAndroidAppListMode)
        CommonPopupMenuItem(
          glyph: AppGlyphs.delete,
          label: appLocalizations.accessControlClearHistory,
          onPressed: _handleClearHistory,
        ),
      if (_isAndroid) ...[
        if (isAndroidAppListMode) ...[
          CommonPopupMenuItem(
            glyph: AppGlyphs.filter,
            label: appLocalizations.accessControlFilterSystemApps,
            checked: _filterSystemApps,
            onPressed: () => setState(() {
              _filterSystemApps = !_filterSystemApps;
            }),
          ),
          CommonPopupMenuItem(
            glyph: AppGlyphs.filter,
            label: appLocalizations.accessControlFilterNonInternetApps,
            checked: _filterNonInternetApps,
            onPressed: () => setState(() {
              _filterNonInternetApps = !_filterNonInternetApps;
            }),
          ),
        ],
        CommonPopupMenuItem(
          glyph: AppGlyphs.swapHorizontal,
          label: appLocalizations.accessControlLegacyVpnBypass,
          onPressed: _handleOpenLegacyVpnBypass,
        ),
      ],
      CommonPopupMenuItem(
        glyph: AppGlyphs.clock,
        label:
            '${appLocalizations.accessControlTrafficResetCycle}: '
            '${_formatResetCycle(appLocalizations, resetDays)}',
        onPressed: () => _handleSelectTrafficResetCycle(resetDays),
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.reset,
        label: appLocalizations.accessControlClearTrafficStats,
        onPressed: _handleClearTrafficStats,
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.clearAll,
        label: appLocalizations.accessControlClearEndpointStats,
        onPressed: _handleClearEndpointStats,
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.playPause(config.paused ? 0 : 1),
        label: config.paused
            ? appLocalizations.accessControlResume
            : appLocalizations.accessControlPause,
        onPressed: config.enable ? () => _setPaused(!config.paused) : null,
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.delete,
        label: appLocalizations.accessControlResetRules,
        danger: true,
        onPressed: config.hasRulesFor(_platformKey) ? _handleResetRules : null,
      ),
    ];
  }

  Widget _buildPrerequisiteBanners(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final findProcessMode = ref.watch(
      patchClashConfigProvider.select((state) => state.findProcessMode),
    );
    final vpnEnable = _isAndroid
        ? ref.watch(vpnSettingProvider.select((state) => state.enable))
        : true;
    final banners = <Widget>[];
    if (mode != Mode.rule) {
      banners.add(
        MaterialBanner(
          leading: GlyphIcon(
            AppGlyphs.warning,
            color: context.colorScheme.error,
          ),
          content: Text(appLocalizations.accessControlRequiresRuleMode),
          actions: [
            CommonMinFilledButtonTheme(
              child: FilledButton.tonal(
                onPressed: () => ref
                    .read(setupActionProvider.notifier)
                    .changeMode(Mode.rule),
                child: Text(appLocalizations.rule),
              ),
            ),
          ],
        ),
      );
    }
    if (findProcessMode != FindProcessMode.always) {
      banners.add(
        MaterialBanner(
          leading: GlyphIcon(
            AppGlyphs.warning,
            color: context.colorScheme.error,
          ),
          content: Text(appLocalizations.accessControlRequiresFindProcess),
          actions: [
            CommonMinFilledButtonTheme(
              child: FilledButton.tonal(
                onPressed: () => ref
                    .read(patchClashConfigProvider.notifier)
                    .update(
                      (state) => state.copyWith(
                        findProcessMode: FindProcessMode.always,
                      ),
                    ),
                child: Text(appLocalizations.turnOn),
              ),
            ),
          ],
        ),
      );
    }
    if (_isAndroid && !vpnEnable) {
      banners.add(
        MaterialBanner(
          leading: GlyphIcon(
            AppGlyphs.info,
            color: context.colorScheme.outline,
          ),
          content: Text(appLocalizations.accessControlAndroidVpnHint),
          actions: const [SizedBox.shrink()],
        ),
      );
    }
    if (banners.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(children: banners);
  }

  Widget _buildFallbackCard(
    BuildContext context, {
    required int? profileId,
    required ProxyFallbackResolution resolution,
    required String? manualGroup,
    required List<String> candidates,
    required bool loading,
  }) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final statusText = loading
        ? appLocalizations.accessControlFallbackAuto
        : switch (resolution.source) {
            ProxyFallbackSource.manual =>
              appLocalizations.accessControlFallbackManual,
            ProxyFallbackSource.auto =>
              appLocalizations.accessControlFallbackAutoTag,
            ProxyFallbackSource.autoReplaced =>
              appLocalizations.accessControlFallbackReplaced(
                resolution.previousManualGroup ?? '',
                resolution.group ?? '',
              ),
            ProxyFallbackSource.none =>
              resolution.previousManualGroup != null
                  ? appLocalizations.accessControlFallbackMissingWithPrevious(
                      resolution.previousManualGroup!,
                    )
                  : appLocalizations.accessControlFallbackMissing,
          };
    final isWarning =
        !loading &&
        (resolution.source == ProxyFallbackSource.autoReplaced ||
            resolution.source == ProxyFallbackSource.none);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: isWarning
              ? colorScheme.errorContainer.withValues(alpha: 0.45)
              : colorScheme.surfaceContainerLow,
          shape: AppShape.xl,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              GlyphIcon(
                isWarning ? AppGlyphs.warning : AppGlyphs.link,
                color: isWarning ? colorScheme.error : colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      resolution.group == null
                          ? appLocalizations.accessControlFallbackGroup
                          : '${appLocalizations.accessControlFallbackGroup}: '
                                '${resolution.group}',
                      style: context.textTheme.titleSmall,
                    ),
                    Text(
                      statusText,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: isWarning
                            ? colorScheme.error
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (resolution.source == ProxyFallbackSource.manual &&
                  profileId != null)
                IconButton(
                  tooltip: appLocalizations.accessControlFallbackAuto,
                  onPressed: () {
                    setProfileProxyFallbackGroup(
                      ref,
                      profileId: profileId,
                      groupName: null,
                    );
                    ref
                        .read(setupActionProvider.notifier)
                        .applyProfileDebounce(silence: true);
                  },
                  icon: const GlyphIcon(AppGlyphs.reset),
                ),
              TextButton(
                onPressed: profileId == null || loading
                    ? null
                    : () => _handleSelectFallbackGroup(
                        profileId: profileId,
                        currentManualGroup: manualGroup,
                        candidates: candidates,
                      ),
                child: Text(appLocalizations.accessControlSelect),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnableBanner(
    BuildContext context,
    AppAccessControlConfig config,
  ) {
    if (config.isEffective) {
      return const SizedBox.shrink();
    }
    final appLocalizations = context.appLocalizations;
    if (!config.enable) {
      return MaterialBanner(
        leading: GlyphIcon(AppGlyphs.info, color: context.colorScheme.outline),
        content: Text(
          config.paused
              ? appLocalizations.accessControlDisabledAndPausedDesc
              : appLocalizations.accessControlDisabledDesc,
        ),
        actions: [
          CommonMinFilledButtonTheme(
            child: FilledButton.tonal(
              onPressed: () => _toggleEnable(true),
              child: Text(appLocalizations.turnOn),
            ),
          ),
        ],
      );
    }
    return MaterialBanner(
      leading: GlyphIcon(AppGlyphs.info, color: context.colorScheme.primary),
      content: Text(appLocalizations.accessControlPausedDesc),
      actions: [
        CommonMinFilledButtonTheme(
          child: FilledButton.tonal(
            onPressed: () => _setPaused(false),
            child: Text(appLocalizations.accessControlResume),
          ),
        ),
      ],
    );
  }

  Widget _buildInstalledAppsPermissionBanner(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return MaterialBanner(
      leading: GlyphIcon(AppGlyphs.info, color: context.colorScheme.primary),
      content: Text(appLocalizations.installedAppsPermissionRequired),
      actions: [
        CommonMinFilledButtonTheme(
          child: FilledButton.tonal(
            onPressed: _handleGrantInstalledAppsPermission,
            child: Text(appLocalizations.authorize),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final config = ref.watch(appAccessControlSettingProvider);
    final displayFilter = ref.watch(appAccessDisplayFilterProvider);
    final isAndroidAppListMode =
        _isAndroid &&
        config.androidSourceMode == AndroidAccessControlSource.appList;
    final showInstalledAppsPermissionBanner =
        isAndroidAppListMode &&
        _permissionChecked &&
        !_installedAppsPermissionGranted;
    final profileId = ref.watch(currentProfileIdProvider);
    final fallbackInfo = _resolveProfileFallback(profileId);
    final entries = _buildEntries(config, displayFilter);
    return CommonScaffold(
      isLoading: isAndroidAppListMode && _loadingAndroidApps,
      title: appLocalizations.accessControl,
      searchState: AppBarSearchState(onSearch: _handleSearch),
      iconActions: [
        if (!_isAndroid)
          IconButtonData(
            glyph: AppGlyphs.add,
            tooltip: appLocalizations.accessControlAddExecutable,
            onPressed: _handlePickExecutable,
          ),
      ],
      menuItems: _buildMenuItems(context, config, displayFilter),
      body: AppBarClearance(
        child: Column(
          children: [
            _buildEnableBanner(context, config),
            if (showInstalledAppsPermissionBanner)
              _buildInstalledAppsPermissionBanner(context),
            _buildPrerequisiteBanners(context),
            _buildFallbackCard(
              context,
              profileId: profileId,
              resolution: fallbackInfo.resolution,
              manualGroup: fallbackInfo.manualGroup,
              candidates: fallbackInfo.candidates,
              loading: fallbackInfo.loading,
            ),
            const SizedBox(height: 4),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          isAndroidAppListMode
                              ? appLocalizations.accessControlEmptyAndroid
                              : _isAndroid
                              ? appLocalizations
                                    .accessControlEmptyAndroidFindProcess
                              : appLocalizations.accessControlEmptyDesktop,
                          textAlign: TextAlign.center,
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : Builder(
                      builder: (context) => ListView.builder(
                        controller: sheetScrollController(context),
                        padding: EdgeInsets.only(
                          bottom: 20 + BottomInsetScope.of(context),
                        ),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return _AppAccessListItem(
                            key: ValueKey(entry.id),
                            entry: entry,
                            isAndroid: _isAndroid,
                            isWindows: _platformKey == 'windows',
                            iconCacheEpoch: _iconCacheEpoch,
                            onActionSelected: (action) => _handleActionChange(
                              entry,
                              action,
                              profileId: profileId,
                              currentManualGroup: fallbackInfo.manualGroup,
                              candidates: fallbackInfo.candidates,
                              resolution: fallbackInfo.resolution,
                              fallbackLoading: fallbackInfo.loading,
                            ),
                            onToggleMatchType:
                                entry.canToggleMatchType && entry.rule != null
                                ? () => _handleToggleMatchType(entry)
                                : null,
                            onOpen: () => _handleOpenEndpoints(entry),
                            onRemove:
                                !isAndroidAppListMode && entry.rule == null
                                ? () => ref
                                      .read(seenProcessesProvider.notifier)
                                      .removeByKey(entry.id)
                                : null,
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppAccessListItem extends StatelessWidget {
  final _AccessEntry entry;
  final bool isAndroid;
  final bool isWindows;
  final int iconCacheEpoch;
  final ValueChanged<AppAccessAction?> onActionSelected;
  final VoidCallback? onToggleMatchType;
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;

  const _AppAccessListItem({
    super.key,
    required this.entry,
    required this.isAndroid,
    required this.isWindows,
    required this.iconCacheEpoch,
    required this.onActionSelected,
    this.onToggleMatchType,
    this.onOpen,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final seen = entry.seenEntry;
    final packageName = entry.androidPackage?.packageName ?? entry.processName;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colorScheme.surfaceContainerLow,
          shape: AppShape.xl,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: AppShape.xl,
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      if (isAndroid && packageName.isNotEmpty) ...[
                        PackageIcon(
                          key: ValueKey('$packageName:$iconCacheEpoch'),
                          packageName: packageName,
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              entry.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodyLarge,
                            ),
                            if (entry.subtitle.isNotEmpty &&
                                entry.subtitle != entry.displayName)
                              Text(
                                entry.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            if (seen != null)
                              Text(
                                seen.manual
                                    ? appLocalizations.accessControlManualEntry
                                    : appLocalizations.accessControlSeenCount(
                                        seen.hitCount,
                                      ),
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.outline,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (onToggleMatchType != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TonalChip(
                            label:
                                entry.effectiveMatchType ==
                                    AppAccessMatchType.processPath
                                ? appLocalizations.accessControlMatchPath
                                : appLocalizations.accessControlMatchName,
                            color: colorScheme.secondaryContainer,
                            foregroundColor: colorScheme.onSecondaryContainer,
                            onPressed: onToggleMatchType,
                          ),
                        ),
                      if (onRemove != null)
                        IconButton(
                          tooltip: appLocalizations.delete,
                          onPressed: onRemove,
                          icon: const GlyphIcon(AppGlyphs.delete, size: 18),
                        ),
                    ],
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        _ActionPillGroup(
                          selected: entry.action,
                          onSelected: onActionSelected,
                        ),
                        _ProcessTrafficStats(entry: entry),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProcessTrafficStats extends ConsumerWidget {
  final _AccessEntry entry;

  const _ProcessTrafficStats({required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(
      processTrafficProvider.select(
        (state) => entry.isAndroid
            ? state.byKey[entry.id]
            : entry.lookupByBasename
            ? (state.byBasename[entry.trafficLookupKey] ??
                  state.byKey[entry.trafficLookupKey])
            : (state.byKey[entry.trafficLookupKey] ?? state.byKey[entry.id]),
      ),
    );
    if (stats == null || !stats.hasAny) {
      return const SizedBox.shrink();
    }
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final textStyle = context.textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 2,
      children: [
        if (stats.hasDirect)
          _TrafficDirectionRow(
            label: appLocalizations.direct,
            upload: stats.directUp,
            download: stats.directDown,
            textStyle: textStyle,
            iconColor: colorScheme.outline,
          ),
        if (stats.hasProxy)
          _TrafficDirectionRow(
            label: appLocalizations.proxies,
            upload: stats.proxyUp,
            download: stats.proxyDown,
            textStyle: textStyle,
            iconColor: colorScheme.primary,
          ),
      ],
    );
  }
}

class _TrafficDirectionRow extends StatelessWidget {
  final String label;
  final int upload;
  final int download;
  final TextStyle? textStyle;
  final Color iconColor;

  const _TrafficDirectionRow({
    required this.label,
    required this.upload,
    required this.download,
    required this.textStyle,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: textStyle),
          const SizedBox(width: 6),
          GlyphIcon(AppGlyphs.arrowUp, size: 12, color: iconColor),
          const SizedBox(width: 2),
          Text(formatProcessTrafficBytes(upload), style: textStyle),
          const SizedBox(width: 8),
          GlyphIcon(AppGlyphs.arrowDown, size: 12, color: iconColor),
          const SizedBox(width: 2),
          Text(formatProcessTrafficBytes(download), style: textStyle),
        ],
      ),
    );
  }
}

class _ActionPillGroup extends StatelessWidget {
  final AppAccessAction? selected;
  final ValueChanged<AppAccessAction?> onSelected;

  const _ActionPillGroup({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return PillChoiceGroup<AppAccessAction?>(
      selected: selected,
      onSelected: onSelected,
      options: [
        PillChoiceOption(value: null, label: appLocalizations.defaultText),
        PillChoiceOption(
          value: AppAccessAction.direct,
          label: appLocalizations.direct,
        ),
        PillChoiceOption(
          value: AppAccessAction.proxy,
          label: appLocalizations.proxies,
        ),
        PillChoiceOption(
          value: AppAccessAction.reject,
          label: appLocalizations.accessControlReject,
          isDestructive: true,
        ),
      ],
    );
  }
}
