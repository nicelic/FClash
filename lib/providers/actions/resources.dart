part of '../action.dart';

@Riverpod(keepAlive: true)
class ResourcesAction extends _$ResourcesAction {
  var _autoUpdating = false;
  var _cacheDirty = true;
  var _cacheVersion = 0;
  List<_ScheduledResource>? _cachedResources;

  @override
  void build() {}

  void invalidateAutoUpdateCache() {
    _cacheVersion++;
    _cacheDirty = true;
  }

  Future<void> updateIconSet(IconSet iconSet) async {
    await _track(
      iconSet.updatingKey,
      () => ref.read(iconSetsActionProvider.notifier).sync(iconSet),
    );
    _cacheDirty = true;
    await autoUpdateStateStore.recordSuccess(
      iconSet.updatingKey,
      DateTime.now(),
    );
    unawaited(autoUpdateStateStore.flush());
  }

  Future<void> updateRuleProvider(ClashProvider provider) async {
    await _track(
      provider.updatingKey,
      () => ref
          .read(clashProvidersActionProvider.notifier)
          .putProvider(provider, previous: provider, refresh: true),
    );
    _cacheDirty = true;
    await autoUpdateStateStore.recordSuccess(
      provider.updatingKey,
      DateTime.now(),
    );
    unawaited(autoUpdateStateStore.flush());
  }

  Future<void> updateScript(Script script) async {
    await ref.read(scriptsActionProvider.notifier).updateScript(script);
    _cacheDirty = true;
    await autoUpdateStateStore.recordSuccess(
      script.updatingKey,
      DateTime.now(),
    );
    unawaited(autoUpdateStateStore.flush());
  }

  Future<void> _track(String key, Future<Object?> Function() task) async {
    final updatingKeys = ref.read(updatingKeysProvider.notifier);
    final operation = updatingKeys.start(key);
    try {
      await task();
    } finally {
      updatingKeys.stop(key, operation);
    }
  }

  /// A geo file fails here only when the Core turns the request down; a
  /// download that fails later reaches the user from [GeoResourceAction].
  Future<List<UpdatingMessage>> updateAll() async {
    final appLocalizations = currentAppLocalizations;
    final geoResourceAction = ref.read(geoResourceActionProvider.notifier);
    final failures = <UpdatingMessage>[];
    Future<void> update(
      String key,
      String label,
      Future<void> Function() task,
    ) async {
      if (ref.read(updatingKeysProvider).contains(key)) {
        return;
      }
      try {
        await task();
      } catch (e) {
        failures.add(
          UpdatingMessage(
            label: label,
            message: userFacingErrorMessage(e, appLocalizations),
          ),
        );
      }
    }

    final supportsGeoIp = ref.read(kernelCapabilitiesProvider).supportsGeoIpDat;
    final (iconSets, scripts, providers) = await (
      database.iconSetsDao.query().get(),
      database.scriptsDao.query().get(),
      database.clashProvidersDao.query().get(),
    ).wait;
    await Future.wait([
      for (final geoResource in GeoResource.values)
        if (supportsGeoIp || geoResource != GeoResource.GEOIP)
          update(
            geoResource.updatingKey,
            geoResource.name,
            () => geoResourceAction.updateGeoResource(
              geoResource,
              announceSuccess: false,
            ),
          ),
      for (final iconSet in iconSets)
        if (iconSet.isRemote)
          update(
            iconSet.updatingKey,
            iconSet.name,
            () => updateIconSet(iconSet),
          ),
      for (final provider in providers)
        if (provider.isRemote)
          update(
            provider.updatingKey,
            provider.label,
            () => updateRuleProvider(provider),
          ),
      for (final script in scripts)
        if (script.url != null)
          update(script.updatingKey, script.label, () => updateScript(script)),
    ]);
    return failures;
  }

  /// Geo files are left to the Core, which reads the same two settings.
  Future<Duration?> autoUpdate({bool forceRefresh = false}) async {
    final setting = ref.read(patchClashConfigProvider);
    if (!setting.geoAutoUpdate) {
      _cachedResources = null;
      _cacheDirty = true;
      return null;
    }
    if (_autoUpdating) {
      return const Duration(seconds: 15);
    }
    _autoUpdating = true;
    try {
      if (forceRefresh || _cacheDirty || _cachedResources == null) {
        final loadVersion = _cacheVersion;
        _cachedResources = await _loadScheduledResources();
        if (_cacheVersion == loadVersion) {
          _cacheDirty = false;
        }
      }
      final resources = _cachedResources!;
      if (resources.isEmpty) {
        return null;
      }
      await autoUpdateStateStore.ensureLoaded();
      final interval = Duration(
        hours: setting.geoUpdateInterval > 0 ? setting.geoUpdateInterval : 24,
      );
      final now = DateTime.now();
      final coreConnected =
          ref.read(coreStatusProvider) == CoreStatus.connected;
      final updatingKeys = ref.read(updatingKeysProvider);
      final due = <int>[];
      for (var i = 0; i < resources.length; i++) {
        final item = resources[i];
        if (updatingKeys.contains(item.key)) {
          continue;
        }
        if (item.kind == _ScheduledResourceKind.ruleProvider &&
            !coreConnected) {
          continue;
        }
        final delay = computeNextAutoUpdateDelay(
          now: now,
          lastSuccess: item.lastSuccess,
          interval: interval,
          entry: autoUpdateStateStore.entryFor(item.key),
          requireSuccessTimestamp:
              item.kind == _ScheduledResourceKind.ruleProvider,
        );
        if (delay == Duration.zero) {
          due.add(i);
        }
      }
      if (due.isNotEmpty) {
        var mutated = false;
        for (final index in due) {
          final item = resources[index];
          if (ref.read(updatingKeysProvider).contains(item.key)) {
            continue;
          }
          if (item.kind == _ScheduledResourceKind.ruleProvider &&
              ref.read(coreStatusProvider) != CoreStatus.connected) {
            continue;
          }
          final succeeded = await _tryUpdate(item.label, () async {
            switch (item.kind) {
              case _ScheduledResourceKind.iconSet:
                await updateIconSet(item.iconSet!);
              case _ScheduledResourceKind.script:
                await updateScript(item.script!);
              case _ScheduledResourceKind.ruleProvider:
                await updateRuleProvider(item.provider!);
            }
          });
          mutated = true;
          final finishedAt = DateTime.now();
          if (succeeded) {
            final lastSuccess = item.kind == _ScheduledResourceKind.ruleProvider
                ? (await item.provider!.fileInfo)?.lastModified ?? finishedAt
                : finishedAt;
            resources[index] = item.withLastSuccess(lastSuccess);
          } else {
            await autoUpdateStateStore.recordFailure(item.key, finishedAt);
          }
        }
        if (mutated) {
          await autoUpdateStateStore.flush();
        }
      }
      return _nextResourcesAutoUpdateDelay(
        resources: resources,
        interval: interval,
        now: DateTime.now(),
        coreConnected: ref.read(coreStatusProvider) == CoreStatus.connected,
        updatingKeys: ref.read(updatingKeysProvider),
      );
    } finally {
      _autoUpdating = false;
    }
  }

  Future<List<_ScheduledResource>> _loadScheduledResources() async {
    final (iconSets, scripts, providers) = await (
      database.iconSetsDao.query().get(),
      database.scriptsDao.query().get(),
      database.clashProvidersDao.query().get(),
    ).wait;
    final remoteProviders = [
      for (final provider in providers)
        if (provider.isRemote) provider,
    ];
    final providerInfos = await Future.wait([
      for (final provider in remoteProviders) provider.fileInfo,
    ]);
    final iconKeys = <String>{};
    final scriptKeys = <String>{};
    final providerKeys = <String>{};
    final scheduled = <_ScheduledResource>[
      for (final iconSet in iconSets)
        if (iconSet.isRemote)
          () {
            iconKeys.add(iconSet.updatingKey);
            return _ScheduledResource(
              key: iconSet.updatingKey,
              label: iconSet.name,
              kind: _ScheduledResourceKind.iconSet,
              lastSuccess: iconSet.lastUpdateTime,
              iconSet: iconSet,
            );
          }(),
      for (final script in scripts)
        if (script.url != null)
          () {
            scriptKeys.add(script.updatingKey);
            return _ScheduledResource(
              key: script.updatingKey,
              label: script.label,
              kind: _ScheduledResourceKind.script,
              lastSuccess: script.lastUpdateTime,
              script: script,
            );
          }(),
      for (var i = 0; i < remoteProviders.length; i++)
        () {
          final provider = remoteProviders[i];
          providerKeys.add(provider.updatingKey);
          return _ScheduledResource(
            key: provider.updatingKey,
            label: provider.label,
            kind: _ScheduledResourceKind.ruleProvider,
            lastSuccess: providerInfos[i]?.lastModified,
            provider: provider,
          );
        }(),
    ];
    await autoUpdateStateStore.ensureLoaded();
    await autoUpdateStateStore.prunePrefix('icon_set_', iconKeys);
    await autoUpdateStateStore.prunePrefix('script_', scriptKeys);
    await autoUpdateStateStore.prunePrefix('rule_provider_', providerKeys);
    return scheduled;
  }

  Duration? _nextResourcesAutoUpdateDelay({
    required List<_ScheduledResource> resources,
    required Duration interval,
    required DateTime now,
    required bool coreConnected,
    required Set<String> updatingKeys,
  }) {
    Duration? minDelay;
    for (final item in resources) {
      if (item.kind == _ScheduledResourceKind.ruleProvider && !coreConnected) {
        continue;
      }
      final delay = updatingKeys.contains(item.key)
          ? const Duration(seconds: 15)
          : computeNextAutoUpdateDelay(
              now: now,
              lastSuccess: item.lastSuccess,
              interval: interval,
              entry: autoUpdateStateStore.entryFor(item.key),
              requireSuccessTimestamp:
                  item.kind == _ScheduledResourceKind.ruleProvider,
            );
      if (minDelay == null || delay < minDelay) {
        minDelay = delay;
      }
    }
    return minDelay;
  }

  Future<bool> _tryUpdate(String label, Future<void> Function() update) async {
    try {
      await update();
      return true;
    } catch (e) {
      commonPrint.log(
        'auto update $label: ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }
}

enum _ScheduledResourceKind { iconSet, script, ruleProvider }

class _ScheduledResource {
  const _ScheduledResource({
    required this.key,
    required this.label,
    required this.kind,
    required this.lastSuccess,
    this.iconSet,
    this.script,
    this.provider,
  });

  final String key;
  final String label;
  final _ScheduledResourceKind kind;
  final DateTime? lastSuccess;
  final IconSet? iconSet;
  final Script? script;
  final ClashProvider? provider;

  _ScheduledResource withLastSuccess(DateTime value) {
    return _ScheduledResource(
      key: key,
      label: label,
      kind: kind,
      lastSuccess: value,
      iconSet: iconSet,
      script: script,
      provider: provider,
    );
  }
}
