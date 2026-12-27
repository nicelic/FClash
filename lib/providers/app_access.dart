import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'action.dart';
import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'database.dart';
import 'state.dart';

const _maxAutoSeenProcesses = 500;
const _maxSeenConnectionIds = 2000;
const _seenEmitInterval = Duration(seconds: 2);
const _seenPersistInterval = Duration(seconds: 30);
const _seenManualPersistDelay = Duration(milliseconds: 500);
const _processTrafficPollInterval = Duration(seconds: 1);

class _SeenProcessesFileStore {
  Future<void> _writeChain = Future.value();

  Future<File?> _file() async {
    if (!AppPath.isInitialized) {
      return null;
    }
    return File(await appPath.seenProcessesPath);
  }

  Future<({List<SeenProcessEntry> entries, bool exists})> load() async {
    final file = await _file();
    if (file == null) {
      return (entries: const <SeenProcessEntry>[], exists: false);
    }
    try {
      if (!await file.exists()) {
        return (entries: const <SeenProcessEntry>[], exists: false);
      }
      final raw = await file.readAsString();
      if (raw.isEmpty) {
        return (entries: const <SeenProcessEntry>[], exists: true);
      }
      final decoded = json.decode(raw);
      if (decoded is! List) {
        return (entries: const <SeenProcessEntry>[], exists: true);
      }
      return (
        entries: [
          for (final item in decoded)
            if (item is Map<String, Object?>)
              SeenProcessEntry.fromJson(item)
            else if (item is Map)
              SeenProcessEntry.fromJson(Map<String, Object?>.from(item)),
        ],
        exists: true,
      );
    } catch (error) {
      commonPrint.log(
        'load seen processes failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return (entries: const <SeenProcessEntry>[], exists: false);
    }
  }

  Future<bool> save(List<SeenProcessEntry> entries) {
    final completer = Completer<bool>();
    final snapshot = [for (final entry in entries) entry.toJson()];
    _writeChain = _writeChain.then((_) async {
      final file = await _file();
      if (file == null) {
        completer.complete(false);
        return;
      }
      try {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(json.encode(snapshot));
        await temp.rename(file.path);
        completer.complete(true);
      } catch (error) {
        commonPrint.log(
          'save seen processes failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
        completer.complete(false);
      }
    });
    return completer.future;
  }
}

typedef _PendingCloseTarget = ({
  AppAccessMatchType matchType,
  String targetKey,
  bool isWindows,
  int revision,
});

var _pendingCloseRevision = 0;
final _pendingCloseRules = <String, _PendingCloseTarget>{};
Future<void> _configSaveChain = Future.value();

class AppAccessFallbackSnapshot {
  final int profileId;
  final String? manualGroup;
  final ProxyFallbackResolution resolution;
  final List<String> candidates;
  final String? autoFallbackGroup;

  const AppAccessFallbackSnapshot({
    required this.profileId,
    required this.manualGroup,
    required this.resolution,
    required this.candidates,
    required this.autoFallbackGroup,
  });

  ProxyFallbackResolution resolveForManualGroup(String? nextManualGroup) {
    final trimmed = nextManualGroup?.trim();
    final normalized = trimmed == null || trimmed.isEmpty ? null : trimmed;
    if (normalized == manualGroup) {
      return resolution;
    }
    if (normalized == null) {
      return ProxyFallbackResolution(
        group: autoFallbackGroup,
        source: autoFallbackGroup != null
            ? ProxyFallbackSource.auto
            : ProxyFallbackSource.none,
      );
    }
    if (candidates.contains(normalized)) {
      return ProxyFallbackResolution(
        group: normalized,
        source: ProxyFallbackSource.manual,
      );
    }
    return ProxyFallbackResolution(
      group: autoFallbackGroup,
      source: autoFallbackGroup != null
          ? ProxyFallbackSource.autoReplaced
          : ProxyFallbackSource.none,
      previousManualGroup: normalized,
    );
  }
}

final seenProcessesProvider =
    NotifierProvider<SeenProcessesStore, List<SeenProcessEntry>>(
      SeenProcessesStore.new,
    );

final processTrafficProvider =
    NotifierProvider<ProcessTrafficStore, ProcessTrafficState>(
      ProcessTrafficStore.new,
    );

class ProcessTrafficState {
  final int rev;
  final int resetDays;
  final int cycleStartMillis;
  final Map<String, ProcessTrafficItem> byKey;
  final Map<String, ProcessTrafficItem> byBasename;

  const ProcessTrafficState({
    this.rev = 0,
    this.resetDays = 0,
    this.cycleStartMillis = 0,
    this.byKey = const {},
    this.byBasename = const {},
  });

  factory ProcessTrafficState.fromSnapshot(ProcessTrafficSnapshot snapshot) {
    final byKey = <String, ProcessTrafficItem>{};
    final byBasename = <String, ProcessTrafficItem>{};
    for (final item in snapshot.items) {
      if (item.key.isEmpty || !item.hasAny) {
        continue;
      }
      byKey[item.key] = item;
      final base = extractProcessBasename(item.key);
      final existing = byBasename[base];
      byBasename[base] = existing == null ? item : existing.add(item);
    }
    return ProcessTrafficState(
      rev: snapshot.rev,
      resetDays: snapshot.resetDays,
      cycleStartMillis: snapshot.cycleStartMillis,
      byKey: byKey,
      byBasename: byBasename,
    );
  }

  ProcessTrafficItem? lookup({
    required String id,
    required String processName,
    required String processPath,
    required AppAccessMatchType matchType,
    required bool isAndroid,
    required bool isWindows,
  }) {
    if (isAndroid) {
      return byKey[id];
    }
    if (matchType == AppAccessMatchType.processName) {
      final rawName = processName.trim().isNotEmpty
          ? processName.trim()
          : (processPath.trim().isNotEmpty
                ? extractProcessBasename(processPath.trim())
                : id);
      final normalized = isWindows ? rawName.toLowerCase() : rawName;
      return byBasename[normalized] ?? byKey[normalized];
    }
    final normalizedPath = normalizeProcessKey(
      process: processName,
      processPath: processPath,
      matchType: AppAccessMatchType.processPath,
      isWindows: isWindows,
    );
    return byKey[normalizedPath] ?? byKey[id];
  }

  int lookupTotal({
    required String id,
    required String processName,
    required String processPath,
    required AppAccessMatchType matchType,
    required bool isAndroid,
    required bool isWindows,
  }) {
    return lookup(
          id: id,
          processName: processName,
          processPath: processPath,
          matchType: matchType,
          isAndroid: isAndroid,
          isWindows: isWindows,
        )?.total ??
        0;
  }
}

class ProcessTrafficStore extends Notifier<ProcessTrafficState>
    with WidgetsBindingObserver {
  final _clients = <Object, ({bool active, bool hibernate})>{};
  Timer? _pollTimer;
  var _pollInFlight = false;
  var _refreshRequested = false;
  var _allowsPolling = true;
  var _pollGeneration = 0;

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  ProcessTrafficState build() {
    WidgetsBinding.instance.addObserver(this);
    _allowsPolling = allowsLivePolling(
      WidgetsBinding.instance.lifecycleState,
      isWindows: system.isDesktop,
    );
    ref.listen(appVisibleProvider, (_, isVisible) {
      _syncPolling(immediate: isVisible);
    });
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _pollTimer?.cancel();
      _pollTimer = null;
    });
    return const ProcessTrafficState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasAllowed = _allowsPolling;
    _allowsPolling = allowsLivePolling(state, isWindows: system.isDesktop);
    _syncPolling(immediate: _allowsPolling && !wasAllowed);
  }

  void attach(Object client, {required bool active, bool hibernate = false}) {
    final wasActive = _clients[client]?.active ?? false;
    _clients[client] = (active: active, hibernate: hibernate);
    _syncPolling(immediate: active && !wasActive);
  }

  void setClientActive(Object client, bool active, {bool hibernate = false}) {
    final previous = _clients[client];
    if (previous == null ||
        (previous.active == active && previous.hibernate == hibernate)) {
      return;
    }
    _clients[client] = (active: active, hibernate: hibernate);
    _syncPolling(immediate: active && !previous.active);
  }

  void detach(Object client) {
    _clients.remove(client);
    _syncPolling();
  }

  Future<bool> setResetDays(int days) async {
    try {
      final snapshot = await _core.setProcessTrafficConfig(days);
      if (snapshot == null || !ref.mounted) {
        return false;
      }
      _pollGeneration++;
      state = ProcessTrafficState.fromSnapshot(snapshot);
      return true;
    } catch (error) {
      commonPrint.log(
        'setProcessTrafficConfig error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return false;
    }
  }

  Future<bool> clearStats() async {
    try {
      final snapshot = await _core.resetProcessTraffic();
      if (snapshot == null || !ref.mounted) {
        return false;
      }
      _pollGeneration++;
      state = ProcessTrafficState.fromSnapshot(snapshot);
      return true;
    } catch (error) {
      commonPrint.log(
        'resetProcessTraffic error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return false;
    }
  }

  bool get _shouldPoll =>
      _allowsPolling &&
      ref.read(appVisibleProvider) &&
      _clients.values.any((entry) => entry.active);

  bool get _shouldReclaim =>
      !_allowsPolling ||
      !ref.read(appVisibleProvider) ||
      _clients.isEmpty ||
      _clients.values.every((entry) => entry.hibernate);

  void _syncPolling({bool immediate = false}) {
    if (!_shouldPoll) {
      _pollGeneration++;
      _pollTimer?.cancel();
      _pollTimer = null;
      _refreshRequested = false;
      if (_shouldReclaim) {
        _scheduleReclaimState();
      }
      return;
    }
    if (immediate && !_pollInFlight && _pollTimer == null) {
      unawaited(_runPoll());
      return;
    }
    if (!_pollInFlight && _pollTimer == null) {
      _schedulePoll();
    }
  }

  void _scheduleReclaimState() {
    if (state.rev == 0 && state.byKey.isEmpty && state.byBasename.isEmpty) {
      return;
    }
    scheduleMicrotask(() {
      if (!ref.mounted || _shouldPoll || !_shouldReclaim) {
        return;
      }
      if (state.rev == 0 && state.byKey.isEmpty && state.byBasename.isEmpty) {
        return;
      }
      state = ProcessTrafficState(
        resetDays: state.resetDays,
        cycleStartMillis: state.cycleStartMillis,
      );
    });
  }

  void _schedulePoll({Duration elapsed = Duration.zero}) {
    _pollTimer?.cancel();
    final remaining = _processTrafficPollInterval - elapsed;
    final delay = remaining < const Duration(milliseconds: 50)
        ? const Duration(milliseconds: 50)
        : remaining > _processTrafficPollInterval
        ? _processTrafficPollInterval
        : remaining;
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      unawaited(_runPoll());
    });
  }

  Future<void> _runPoll() async {
    if (!_shouldPoll) {
      return;
    }
    if (_pollInFlight) {
      _refreshRequested = true;
      return;
    }
    _pollInFlight = true;
    final generation = _pollGeneration;
    final watch = Stopwatch()..start();
    try {
      final snapshot = await _core.getProcessTraffic(
        ProcessTrafficRequest(sinceRev: state.rev),
      );
      if (snapshot != null &&
          !snapshot.unchanged &&
          ref.mounted &&
          generation == _pollGeneration) {
        state = ProcessTrafficState.fromSnapshot(snapshot);
      }
    } catch (error) {
      commonPrint.log(
        'getProcessTraffic error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      watch.stop();
      _pollInFlight = false;
      final runAgain = _refreshRequested && _shouldPoll;
      _refreshRequested = false;
      if (runAgain) {
        unawaited(_runPoll());
      } else if (_shouldPoll) {
        _schedulePoll(elapsed: watch.elapsed);
      }
    }
  }
}

final appAccessFallbackStatusProvider =
    NotifierProvider<AppAccessFallbackStatusStore, AppAccessFallbackSnapshot?>(
      AppAccessFallbackStatusStore.new,
    );

class AppAccessFallbackStatusStore
    extends Notifier<AppAccessFallbackSnapshot?> {
  @override
  AppAccessFallbackSnapshot? build() => null;

  void setStatus(AppAccessFallbackSnapshot? snapshot) {
    state = snapshot;
  }
}

class SeenProcessesStore extends Notifier<List<SeenProcessEntry>>
    with WidgetsBindingObserver {
  final _fileStore = _SeenProcessesFileStore();
  var _loaded = false;
  var _loading = false;
  var _clearedBeforeLoad = false;
  var _dirtyDisk = false;
  var _migratingLegacy = false;
  var _dirtyEmit = false;
  final _clients = <Object, bool>{};
  Timer? _emitTimer;
  Timer? _persistTimer;
  final Map<String, SeenProcessEntry> _entries = {};
  final LinkedHashMap<String, String> _seenConnectionIds = LinkedHashMap();
  final Set<String> _removedBeforeLoad = {};
  final Set<String> _protectedOnClear = {};

  @override
  List<SeenProcessEntry> build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _emitTimer?.cancel();
      _emitTimer = null;
      _persistTimer?.cancel();
      _persistTimer = null;
      if (_dirtyDisk) {
        _dirtyDisk = false;
        unawaited(_fileStore.save(_entries.values.toList()));
      }
    });
    unawaited(_load());
    return const [];
  }

  bool get _hasActiveClient => _clients.values.any((active) => active);

  void attach(Object client, {required bool active}) {
    _clients[client] = active;
    if (active) {
      _scheduleWakeEmit();
    }
  }

  void setClientActive(Object client, bool active) {
    if (!_clients.containsKey(client) || _clients[client] == active) {
      return;
    }
    _clients[client] = active;
    if (active) {
      _scheduleWakeEmit();
    } else if (!_hasActiveClient) {
      _emitTimer?.cancel();
      _emitTimer = null;
    }
  }

  void detach(Object client) {
    _clients.remove(client);
    if (!_hasActiveClient) {
      _emitTimer?.cancel();
      _emitTimer = null;
    }
  }

  void _scheduleWakeEmit() {
    if (!_dirtyEmit) {
      return;
    }
    scheduleMicrotask(() {
      if (!ref.mounted || !_hasActiveClient || !_dirtyEmit) {
        return;
      }
      _emitNow();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _flushPersist();
    }
  }

  Future<void> _load() async {
    if (_loaded || _loading) return;
    _loading = true;
    final loaded = await _fileStore.load();
    List<SeenProcessEntry> stored;
    if (loaded.exists) {
      stored = loaded.entries;
    } else {
      stored = await preferences.getSeenProcesses();
      if (stored.isNotEmpty) {
        _migratingLegacy = true;
        _dirtyDisk = true;
      }
    }
    _loading = false;
    _loaded = true;
    if (!ref.mounted || stored.isEmpty) {
      _removedBeforeLoad.clear();
      _protectedOnClear.clear();
      return;
    }
    var changed = false;
    for (final entry in stored) {
      if (entry.key.isEmpty) continue;
      if (_removedBeforeLoad.contains(entry.key)) continue;
      if (_clearedBeforeLoad &&
          !entry.manual &&
          !_protectedOnClear.contains(entry.key)) {
        continue;
      }
      final existing = _entries[entry.key];
      if (existing == null) {
        _entries[entry.key] = entry;
        changed = true;
      } else {
        _entries[entry.key] = existing.copyWith(
          process: existing.process.isNotEmpty
              ? existing.process
              : entry.process,
          processPath: existing.processPath.isNotEmpty
              ? existing.processPath
              : entry.processPath,
          lastSeenMillis: existing.lastSeenMillis > entry.lastSeenMillis
              ? existing.lastSeenMillis
              : entry.lastSeenMillis,
          hitCount: existing.hitCount + entry.hitCount,
          manual: existing.manual || entry.manual,
        );
        changed = true;
      }
    }
    _removedBeforeLoad.clear();
    _protectedOnClear.clear();
    _trimIfNeeded();
    if (changed) {
      _emitIfActive(immediate: true);
    }
    if (_migratingLegacy) {
      _schedulePersist(delay: _seenManualPersistDelay);
    }
  }

  void recordTrackerInfo(TrackerInfo trackerInfo) {
    if (system.isAndroid) return;
    final result = _mergeTrackerInfo(
      trackerInfo,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!result.changed) return;
    _emitIfActive(immediate: result.isNew);
    _schedulePersist();
  }

  void recordTrackerInfos(Iterable<TrackerInfo> trackerInfos) {
    if (system.isAndroid) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    var hasNew = false;
    for (final info in trackerInfos) {
      final result = _mergeTrackerInfo(info, now);
      if (result.changed) {
        changed = true;
        if (result.isNew) {
          hasNew = true;
        }
      }
    }
    if (!changed) return;
    _emitIfActive(immediate: hasNew);
    _schedulePersist();
  }

  SeenProcessEntry? addManualProcess({
    required String process,
    required String processPath,
  }) {
    final trimmedProcess = process.trim();
    final trimmedPath = processPath.trim();
    final resolvedProcess = trimmedProcess.isNotEmpty
        ? trimmedProcess
        : trimmedPath.isNotEmpty
        ? extractProcessBasename(trimmedPath)
        : '';
    final key = normalizeProcessKey(
      process: resolvedProcess,
      processPath: trimmedPath,
      matchType: trimmedPath.isNotEmpty
          ? AppAccessMatchType.processPath
          : AppAccessMatchType.processName,
      isWindows: system.isWindows,
    );
    if (key.isEmpty) {
      return null;
    }
    _removedBeforeLoad.remove(key);
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _entries[key];
    final next = SeenProcessEntry(
      key: key,
      process: resolvedProcess.isNotEmpty
          ? resolvedProcess
          : existing?.process ?? '',
      processPath: trimmedPath.isNotEmpty
          ? trimmedPath
          : existing?.processPath ?? '',
      lastSeenMillis: now,
      hitCount: existing?.hitCount ?? 1,
      manual: true,
    );
    _entries[key] = next;
    _emitNow();
    _schedulePersist(delay: _seenManualPersistDelay);
    return next;
  }

  void removeByKey(String key) {
    if (_loading) {
      _removedBeforeLoad.add(key);
    }
    if (_entries.remove(key) == null) return;
    _emitNow();
    _schedulePersist(delay: _seenManualPersistDelay);
  }

  void clearUnconfigured(Set<String> protectedKeys) {
    if (_loading) {
      _clearedBeforeLoad = true;
      _protectedOnClear
        ..clear()
        ..addAll(protectedKeys);
      _removedBeforeLoad.clear();
    }
    final before = _entries.length;
    _entries.removeWhere(
      (key, entry) => !entry.manual && !protectedKeys.contains(key),
    );
    if (_entries.length != before) {
      _emitNow();
      _schedulePersist(delay: _seenManualPersistDelay);
    }
  }

  ({bool changed, bool isNew}) _mergeTrackerInfo(
    TrackerInfo trackerInfo,
    int nowMillis,
  ) {
    final connectionId = trackerInfo.id;
    if (connectionId.isNotEmpty &&
        _seenConnectionIds.containsKey(connectionId)) {
      return (changed: false, isNew: false);
    }
    final metadata = trackerInfo.metadata;
    final process = metadata.process.trim();
    final processPath = metadata.processPath.trim();
    if (process.isEmpty && processPath.isEmpty) {
      return (changed: false, isNew: false);
    }
    final key = normalizeProcessKey(
      process: process,
      processPath: processPath,
      matchType: processPath.isNotEmpty
          ? AppAccessMatchType.processPath
          : AppAccessMatchType.processName,
      isWindows: system.isWindows,
    );
    if (key.isEmpty) {
      return (changed: false, isNew: false);
    }
    if (connectionId.isNotEmpty) {
      while (_seenConnectionIds.length >= _maxSeenConnectionIds) {
        _seenConnectionIds.remove(_seenConnectionIds.keys.first);
      }
      _seenConnectionIds[connectionId] = key;
    }
    final existing = _entries[key];
    if (existing == null) {
      _entries[key] = SeenProcessEntry(
        key: key,
        process: process.isNotEmpty
            ? process
            : extractProcessBasename(processPath),
        processPath: processPath,
        lastSeenMillis: nowMillis,
      );
      _trimIfNeeded();
      return (changed: true, isNew: true);
    }
    _entries[key] = existing.copyWith(
      process: existing.process.isNotEmpty
          ? existing.process
          : process.isNotEmpty
          ? process
          : extractProcessBasename(processPath),
      processPath: existing.processPath.isNotEmpty
          ? existing.processPath
          : processPath,
      lastSeenMillis: nowMillis,
      hitCount: existing.hitCount + 1,
    );
    return (changed: true, isNew: false);
  }

  void _trimIfNeeded() {
    if (_entries.length <= _maxAutoSeenProcesses) {
      return;
    }
    final autoEntries = _entries.values.where((entry) => !entry.manual).toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    if (autoEntries.length <= _maxAutoSeenProcesses) {
      return;
    }
    for (final stale in autoEntries.skip(_maxAutoSeenProcesses)) {
      _entries.remove(stale.key);
    }
  }

  void _emitIfActive({required bool immediate}) {
    if (!_hasActiveClient) {
      _dirtyEmit = true;
      _emitTimer?.cancel();
      _emitTimer = null;
      return;
    }
    if (immediate) {
      _emitNow();
    } else {
      _scheduleEmit();
    }
  }

  void _scheduleEmit() {
    if (_emitTimer != null) return;
    _emitTimer = Timer(_seenEmitInterval, () {
      _emitTimer = null;
      if (!ref.mounted || !_hasActiveClient) {
        if (!_hasActiveClient) {
          _dirtyEmit = true;
        }
        return;
      }
      _emit();
    });
  }

  void _emitNow() {
    _emitTimer?.cancel();
    _emitTimer = null;
    _emit();
  }

  void _emit() {
    _dirtyEmit = false;
    final list = _entries.values.toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    state = list;
  }

  void _schedulePersist({Duration delay = _seenPersistInterval}) {
    _dirtyDisk = true;
    if (delay == _seenManualPersistDelay) {
      _persistTimer?.cancel();
      _persistTimer = Timer(delay, _flushPersist);
      return;
    }
    _persistTimer ??= Timer(delay, _flushPersist);
  }

  void _flushPersist() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (!ref.mounted || !_dirtyDisk) {
      return;
    }
    _dirtyDisk = false;
    final clearLegacy = _migratingLegacy;
    _migratingLegacy = false;
    unawaited(
      _fileStore.save(_entries.values.toList()).then((saved) {
        if (!saved) {
          _dirtyDisk = true;
          if (clearLegacy) {
            _migratingLegacy = true;
          }
          return;
        }
        if (clearLegacy) {
          unawaited(preferences.clearSeenProcesses());
        }
      }),
    );
  }
}

void setProfileProxyFallbackGroup(
  WidgetRef ref, {
  required int profileId,
  required String? groupName,
}) {
  final profile = ref.read(profileProvider(profileId));
  if (profile == null) return;
  final trimmed = groupName?.trim();
  final nextGroup = trimmed == null || trimmed.isEmpty ? null : trimmed;
  if (profile.proxyFallbackGroup == nextGroup) return;
  ref.read(profilesProvider.notifier).updateProfile(profileId, (state) {
    return state.copyWith(proxyFallbackGroup: nextGroup);
  });
}

AppAccessMatchType _effectiveMatchTypeForRule(AppAccessRule rule) {
  return rule.matchType == AppAccessMatchType.processPath &&
          rule.processPath.trim().isNotEmpty
      ? AppAccessMatchType.processPath
      : AppAccessMatchType.processName;
}

int currentPendingCloseRevision() => _pendingCloseRevision;

void _queueConnectionClose(AppAccessRule rule, {required bool isWindows}) {
  final matchType = _effectiveMatchTypeForRule(rule);
  final targetKey = processKeyForRuleMatching(
    process: rule.processName,
    processPath: rule.processPath,
    matchType: matchType,
    isWindows: isWindows,
  );
  if (targetKey.isEmpty) {
    return;
  }
  _pendingCloseRevision++;
  final mapKey = '${isWindows ? 'w' : 'o'}:${matchType.name}:$targetKey';
  _pendingCloseRules[mapKey] = (
    matchType: matchType,
    targetKey: targetKey,
    isWindows: isWindows,
    revision: _pendingCloseRevision,
  );
}

void _queueConnectionCloses(
  Iterable<AppAccessRule> rules, {
  required bool isWindows,
}) {
  for (final rule in rules) {
    _queueConnectionClose(rule, isWindows: isWindows);
  }
}

void clearPendingConnectionCloses({int? upToRevision}) {
  if (upToRevision == null) {
    _pendingCloseRules.clear();
    return;
  }
  _pendingCloseRules.removeWhere((_, item) => item.revision <= upToRevision);
}

Future<void> flushPendingConnectionCloses(
  CoreController core, {
  int? upToRevision,
}) async {
  if (_pendingCloseRules.isEmpty) return;
  final pending = <_PendingCloseTarget>[];
  _pendingCloseRules.removeWhere((_, item) {
    final shouldTake = upToRevision == null || item.revision <= upToRevision;
    if (shouldTake) {
      pending.add(item);
    }
    return shouldTake;
  });
  if (pending.isEmpty) return;
  await _closeConnectionsMatchingTargets(core, pending);
}

Future<void> _closeConnectionSafely(CoreController core, String id) async {
  try {
    await core.closeConnection(id);
  } catch (error) {
    commonPrint.log(
      'closeConnection failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

Future<void> _closeConnectionsMatchingTargets(
  CoreController core,
  List<_PendingCloseTarget> targets,
) async {
  try {
    final byMatchBucket = <(AppAccessMatchType, bool), Set<String>>{};
    for (final target in targets) {
      byMatchBucket
          .putIfAbsent((target.matchType, target.isWindows), () => <String>{})
          .add(target.targetKey);
    }
    final connections = await core.getConnections();
    final idsToClose = <String>{};
    for (final info in connections) {
      if (info.id.isEmpty) continue;
      for (final entry in byMatchBucket.entries) {
        final (matchType, isWindows) = entry.key;
        final candidateKey = processKeyForRuleMatching(
          process: info.metadata.process,
          processPath: info.metadata.processPath,
          matchType: matchType,
          isWindows: isWindows,
        );
        if (candidateKey.isNotEmpty && entry.value.contains(candidateKey)) {
          idsToClose.add(info.id);
          break;
        }
      }
    }
    if (idsToClose.isEmpty) return;
    await Future.wait([
      for (final id in idsToClose) _closeConnectionSafely(core, id),
    ]);
  } catch (error) {
    commonPrint.log(
      'closeMatchingConnections failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

Future<void> _persistConfigNow(WidgetRef ref) {
  debouncer.cancel(FunctionTag.savePreferences);
  final snapshot = ref.read(configProvider);
  final completer = Completer<void>();
  _configSaveChain = _configSaveChain.then((_) async {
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

void _applyProfileNow(WidgetRef ref) {
  debouncer.cancel(FunctionTag.applyProfile);
  unawaited(
    ref.read(setupActionProvider.notifier).applyProfile(silence: true),
  );
}

Future<void> setAppAccessControlEnabled(
  WidgetRef ref, {
  required String platformKey,
  required bool enable,
}) async {
  final notifier = ref.read(appAccessControlSettingProvider.notifier);
  final current = ref.read(appAccessControlSettingProvider);
  if (current.enable == enable) {
    return;
  }
  final next = current.copyWith(enable: enable);
  final rules = current.rulesFor(platformKey);
  final effectiveChanged = current.isEffective != next.isEffective;
  notifier.value = next;
  final saveFuture = _persistConfigNow(ref);
  if (effectiveChanged && rules.isNotEmpty) {
    // Close only after Core applies the new rules so reconnects hit the updated rule.
    _queueConnectionCloses(rules, isWindows: platformKey == 'windows');
    _applyProfileNow(ref);
  }
  await saveFuture;
}

Future<void> setAppAccessControlPaused(
  WidgetRef ref, {
  required String platformKey,
  required bool paused,
}) async {
  final notifier = ref.read(appAccessControlSettingProvider.notifier);
  final current = ref.read(appAccessControlSettingProvider);
  if (!current.enable || current.paused == paused) {
    return;
  }
  final next = current.copyWith(paused: paused);
  final rules = current.rulesFor(platformKey);
  notifier.value = next;
  final saveFuture = _persistConfigNow(ref);
  if (rules.isNotEmpty) {
    _queueConnectionCloses(rules, isWindows: platformKey == 'windows');
    _applyProfileNow(ref);
  }
  await saveFuture;
}

Future<int> resetAppAccessRulesForPlatform(
  WidgetRef ref, {
  required String platformKey,
}) async {
  final notifier = ref.read(appAccessControlSettingProvider.notifier);
  final current = ref.read(appAccessControlSettingProvider);
  final previousRules = current.rulesFor(platformKey);
  if (previousRules.isEmpty) {
    return 0;
  }
  notifier.value = current.withoutRulesFor(platformKey);
  final saveFuture = _persistConfigNow(ref);
  if (current.isEffective) {
    _queueConnectionCloses(previousRules, isWindows: platformKey == 'windows');
    _applyProfileNow(ref);
  }
  await saveFuture;
  return previousRules.length;
}

Future<({bool changed, bool isEffective})> applyAppAccessRuleChange(
  WidgetRef ref, {
  required String platformKey,
  required String id,
  required AppAccessAction? action,
  required AppAccessMatchType matchType,
  required String displayName,
  required String processName,
  required String processPath,
}) async {
  final notifier = ref.read(appAccessControlSettingProvider.notifier);
  final current = ref.read(appAccessControlSettingProvider);
  final previousRule = current.ruleForId(platformKey, id);
  AppAccessControlConfig next;
  AppAccessRule? updatedRule;
  if (action == null) {
    if (previousRule == null) {
      return (changed: false, isEffective: current.isEffective);
    }
    next = current.withoutRule(platformKey, id);
  } else {
    updatedRule = AppAccessRule(
      id: id,
      action: action,
      matchType: matchType,
      displayName: displayName,
      processName: processName,
      processPath: processPath,
    );
    if (previousRule == updatedRule) {
      return (changed: false, isEffective: current.isEffective);
    }
    next = current.withRule(platformKey, updatedRule);
  }
  notifier.value = next;
  final saveFuture = _persistConfigNow(ref);
  if (current.isEffective) {
    final previousEffectiveMatch = previousRule == null
        ? null
        : _effectiveMatchTypeForRule(previousRule);
    final updatedEffectiveMatch = updatedRule == null
        ? null
        : _effectiveMatchTypeForRule(updatedRule);
    final routingChanged =
        previousRule?.action != updatedRule?.action ||
        previousEffectiveMatch != updatedEffectiveMatch;
    if (routingChanged) {
      final isWindows = platformKey == 'windows';
      if (previousRule != null) {
        _queueConnectionClose(previousRule, isWindows: isWindows);
      }
      if (updatedRule != null) {
        _queueConnectionClose(updatedRule, isWindows: isWindows);
      }
      _applyProfileNow(ref);
    }
  }
  await saveFuture;
  return (changed: true, isEffective: current.isEffective);
}
