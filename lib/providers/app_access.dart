import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/database/database.dart' as db;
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

const _maxAutoSeenProcesses = 65535;
const _maxRecentConnHashes = 4096;
const _seenEmitInterval = Duration(seconds: 1);
const _seenPersistInterval = Duration(seconds: 30);
const _seenManualPersistDelay = Duration(milliseconds: 500);
const _processTrafficPollInterval = Duration(seconds: 1);

typedef _SeenProcessesDiskState = ({
  List<SeenProcessEntry> entries,
  int suppressedCycleStartMillis,
  Map<String, int> suppressedTotals,
  bool exists,
});

const _seenProcessesSuppressedKey = 'seen_processes_suppressed';

class _SeenProcessesDbStore {
  final _writeQueue = SerialQueue();

  Future<_SeenProcessesDiskState> load() async {
    if (!AppPath.isInitialized) {
      return (
        entries: const <SeenProcessEntry>[],
        suppressedCycleStartMillis: 0,
        suppressedTotals: const <String, int>{},
        exists: false,
      );
    }
    try {
      final rows = await db.database.seenProcessesListAll();
      final entries = <SeenProcessEntry>[];
      for (final row in rows) {
        final payloadJson = row['payloadJson'];
        if (payloadJson is! String || payloadJson.isEmpty) continue;
        final decoded = json.decode(payloadJson);
        if (decoded is Map) {
          entries.add(
            SeenProcessEntry.fromJson(Map<String, Object?>.from(decoded)),
          );
        }
      }
      var cycleStartMillis = 0;
      final suppressedTotals = <String, int>{};
      final suppressedText = await db.database.kvGet(
        _seenProcessesSuppressedKey,
      );
      if (suppressedText != null && suppressedText.isNotEmpty) {
        final suppressedRaw = json.decode(suppressedText);
        if (suppressedRaw is Map) {
          final cycleRaw = suppressedRaw['cycleStartMillis'];
          if (cycleRaw is num && cycleRaw > 0) {
            cycleStartMillis = cycleRaw.toInt();
          }
          final totalsRaw = suppressedRaw['totals'];
          if (totalsRaw is Map) {
            totalsRaw.forEach((key, value) {
              if (key is String &&
                  key.isNotEmpty &&
                  value is num &&
                  value > 0) {
                suppressedTotals[key] = value.toInt();
              }
            });
          }
        }
      }
      return (
        entries: entries,
        suppressedCycleStartMillis: cycleStartMillis,
        suppressedTotals: suppressedTotals,
        exists: entries.isNotEmpty || suppressedTotals.isNotEmpty,
      );
    } catch (error) {
      commonPrint.log(
        'load seen processes failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return (
        entries: const <SeenProcessEntry>[],
        suppressedCycleStartMillis: 0,
        suppressedTotals: const <String, int>{},
        exists: false,
      );
    }
  }

  Future<bool> upsertBatch(List<SeenProcessEntry> entries) {
    final completer = Completer<bool>();
    final rows = [
      for (final entry in entries)
        <String, dynamic>{
          'processKey': entry.key,
          'payloadJson': json.encode(entry.toJson()),
          'lastSeenMs': entry.lastSeenMillis,
        },
    ];
    _writeQueue.run(() async {
      if (!AppPath.isInitialized) {
        completer.complete(false);
        return;
      }
      try {
        await db.database.seenProcessesUpsertBatch(
          rows,
          maxEntries: _maxAutoSeenProcesses,
        );
        completer.complete(true);
      } catch (error) {
        commonPrint.log(
          'upsert seen processes failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
        completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> save(
    List<SeenProcessEntry> entries, {
    required int suppressedCycleStartMillis,
    required Map<String, int> suppressedTotals,
  }) {
    final completer = Completer<bool>();
    final rows = [
      for (final entry in entries)
        <String, dynamic>{
          'processKey': entry.key,
          'payloadJson': json.encode(entry.toJson()),
          'lastSeenMs': entry.lastSeenMillis,
        },
    ];
    final suppressedCopy = Map<String, int>.from(suppressedTotals);
    _writeQueue.run(() async {
      if (!AppPath.isInitialized) {
        completer.complete(false);
        return;
      }
      try {
        await db.database.seenProcessesReplaceAll(
          rows,
          maxEntries: _maxAutoSeenProcesses,
          suppressedKey: _seenProcessesSuppressedKey,
          suppressedJson: suppressedCopy.isEmpty
              ? null
              : json.encode({
                  'cycleStartMillis': suppressedCycleStartMillis,
                  'totals': suppressedCopy,
                }),
        );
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

const _maxConcurrentCloses = 16;

typedef _QueuedCloseTarget = ({AppAccessCloseTarget target, int revision});

var _pendingCloseRevision = 0;
final _pendingCloseRules = <String, _QueuedCloseTarget>{};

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
  final _reclaimer = DeferredReclaimer();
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
      _reclaimer.cancel();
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
      ref
          .read(seenProcessesProvider.notifier)
          .syncFromTrafficSnapshot(snapshot);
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
      ref
          .read(seenProcessesProvider.notifier)
          .clearSuppressedTraffic(cycleStartMillis: snapshot.cycleStartMillis);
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
      } else {
        _reclaimer.cancel();
      }
      return;
    }
    _reclaimer.cancel();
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
    _reclaimer.schedule(() {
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
        ref
            .read(seenProcessesProvider.notifier)
            .syncFromTrafficSnapshot(snapshot);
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

final appAccessDisplayFilterProvider =
    NotifierProvider<AppAccessDisplayFilterStore, AppAccessDisplayFilter>(
      AppAccessDisplayFilterStore.new,
    );

class AppAccessDisplayFilterStore extends Notifier<AppAccessDisplayFilter> {
  var _loaded = false;
  var _loading = false;
  var _userSelected = false;

  @override
  AppAccessDisplayFilter build() {
    _loaded = false;
    _loading = false;
    _userSelected = false;
    return AppAccessDisplayFilter.all;
  }

  Future<({AppAccessDisplayFilter filter, bool needsRepair})>
  readPersisted() async {
    if (!AppPath.isInitialized) {
      return (filter: AppAccessDisplayFilter.all, needsRepair: false);
    }
    return preferences.readAppAccessDisplayFilter();
  }

  Future<bool> writePersisted(AppAccessDisplayFilter filter) async {
    if (!AppPath.isInitialized) {
      return false;
    }
    return preferences.setAppAccessDisplayFilter(filter);
  }

  Future<void> ensureLoaded() async {
    if (_loaded || _loading) {
      return;
    }
    _loading = true;
    try {
      final result = await readPersisted();
      _loaded = true;
      if (!ref.mounted || _userSelected) {
        return;
      }
      state = result.filter;
      if (result.needsRepair) {
        await writePersisted(AppAccessDisplayFilter.all);
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> select(AppAccessDisplayFilter next) async {
    _userSelected = true;
    _loaded = true;
    if (state != next) {
      state = next;
    }
    await writePersisted(next);
  }
}

int _hashConnectionId(String value) {
  var h1 = 0x811c9dc5;
  var h2 = 0x01000193;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    h1 = ((h1 ^ unit) * 0x01000193) & 0xffffffff;
    h2 = ((h2 ^ (unit + i)) * 0x85ebca6b) & 0xffffffff;
  }
  return (h1 << 32) | h2;
}

// Keep Dart off the full 65k table when Access Control is closed: background
// flushes persist dirty keys only and evict them once written.
class SeenProcessesStore extends Notifier<List<SeenProcessEntry>>
    with WidgetsBindingObserver {
  final _dbStore = _SeenProcessesDbStore();
  final _reclaimer = DeferredReclaimer();
  var _loaded = false;
  var _loading = false;
  var _clearedBeforeLoad = false;
  var _dirtyDisk = false;
  var _dirtyEmit = false;
  var _needsFullReplace = false;
  final _clients = <Object, bool>{};
  Timer? _emitTimer;
  Timer? _persistTimer;
  final Map<String, SeenProcessEntry> _entries = {};
  final Map<String, ({int delta, int lastSeen, String process, String path})>
  _pendingHits = {};
  final Set<int> _recentConnHashes = {};
  final Set<String> _dirtyUpsertKeys = {};
  List<SeenProcessEntry> _lastEmitted = const [];
  var _entriesOrderDirty = true;
  final Set<String> _removedBeforeLoad = {};
  final Set<String> _protectedOnClear = {};
  final Map<String, int> _suppressedTotals = {};
  var _suppressedCycleStartMillis = 0;
  var _persistFastScheduled = false;

  @override
  List<SeenProcessEntry> build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _reclaimer.cancel();
      _emitTimer?.cancel();
      _emitTimer = null;
      _persistTimer?.cancel();
      _persistTimer = null;
      _persistFastScheduled = false;
      if (_dirtyDisk) {
        _flushPersistSync();
      }
    });
    return const [];
  }

  bool get _hasActiveClient => _clients.values.any((active) => active);

  void attach(Object client, {required bool active}) {
    _clients[client] = active;
    if (active) {
      _reclaimer.cancel();
      unawaited(_ensureLoaded());
      _scheduleWakeEmit();
    }
  }

  void setClientActive(Object client, bool active) {
    if (!_clients.containsKey(client) || _clients[client] == active) {
      return;
    }
    _clients[client] = active;
    if (active) {
      _reclaimer.cancel();
      unawaited(_ensureLoaded());
      _scheduleWakeEmit();
    } else if (!_hasActiveClient) {
      _emitTimer?.cancel();
      _emitTimer = null;
      _scheduleReclaim();
    }
  }

  void detach(Object client) {
    _clients.remove(client);
    if (!_hasActiveClient) {
      _emitTimer?.cancel();
      _emitTimer = null;
      _scheduleReclaim();
    }
  }

  void _scheduleReclaim() {
    if (!_loaded && _recentConnHashes.isEmpty) {
      return;
    }
    _reclaimer.schedule(() {
      if (!ref.mounted || _hasActiveClient || _loading) {
        return;
      }
      _recentConnHashes.clear();
      if (_dirtyDisk) {
        _flushPersist();
        if (!_hasActiveClient) {
          _scheduleReclaim();
        }
        return;
      }
      if (_loaded) {
        _entries.clear();
        _pendingHits.clear();
        _dirtyUpsertKeys.clear();
        _lastEmitted = const [];
        _entriesOrderDirty = true;
        _loaded = false;
        _dirtyEmit = false;
        state = const [];
      }
    });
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

  Future<void> _ensureLoaded() {
    if (_loaded || _loading) {
      return Future.value();
    }
    return _load();
  }

  Future<void> _load() async {
    if (_loaded || _loading) return;
    _loading = true;
    final loaded = await _dbStore.load();
    final stored = loaded.entries;
    _loading = false;
    _loaded = true;
    if (!ref.mounted) {
      _removedBeforeLoad.clear();
      _protectedOnClear.clear();
      return;
    }
    if (loaded.exists) {
      if (_suppressedCycleStartMillis == 0 &&
          loaded.suppressedCycleStartMillis > 0) {
        _suppressedCycleStartMillis = loaded.suppressedCycleStartMillis;
      }
      if (loaded.suppressedTotals.isNotEmpty &&
          (loaded.suppressedCycleStartMillis == 0 ||
              loaded.suppressedCycleStartMillis ==
                  _suppressedCycleStartMillis)) {
        loaded.suppressedTotals.forEach((key, value) {
          final current = _suppressedTotals[key] ?? 0;
          if (value > current) {
            _suppressedTotals[key] = value;
          }
        });
      }
    }
    if (stored.isEmpty) {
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
  }

  void recordTrackerInfo(TrackerInfo trackerInfo) {
    final result = _mergeTrackerInfo(
      trackerInfo,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!result.changed) return;
    if (result.isNew) {
      _trimIfNeeded();
    }
    _emitIfActive(immediate: result.isNew);
    if (result.isNew) {
      _schedulePersist(delay: _seenManualPersistDelay);
    } else {
      _schedulePersist();
    }
  }

  void recordTrackerInfos(Iterable<TrackerInfo> trackerInfos) {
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
    if (hasNew) {
      _trimIfNeeded();
    }
    _emitIfActive(immediate: hasNew);
    if (hasNew) {
      _schedulePersist(delay: _seenManualPersistDelay);
    } else {
      _schedulePersist();
    }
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
    _suppressedTotals.remove(key);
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
    _pendingHits.remove(key);
    _dirtyUpsertKeys.add(key);
    _entriesOrderDirty = true;
    _emitNow();
    _schedulePersist(delay: _seenManualPersistDelay);
    return next;
  }

  void _recordSuppressedTotal(String key, ProcessTrafficState traffic) {
    if (traffic.cycleStartMillis > 0 && _suppressedCycleStartMillis == 0) {
      _suppressedCycleStartMillis = traffic.cycleStartMillis;
    }
    final total = traffic.byKey[key]?.total ?? 0;
    if (total > 0) {
      final previous = _suppressedTotals[key] ?? 0;
      if (total > previous) {
        _suppressedTotals[key] = total;
      }
    }
  }

  void removeByKey(String key) {
    if (!_loaded) {
      _removedBeforeLoad.add(key);
      unawaited(_ensureLoaded());
    }
    if (_entries.remove(key) == null) return;
    _pendingHits.remove(key);
    _dirtyUpsertKeys.remove(key);
    _entriesOrderDirty = true;
    _needsFullReplace = true;
    _recordSuppressedTotal(key, ref.read(processTrafficProvider));
    _emitNow();
    _schedulePersist(delay: _seenManualPersistDelay);
  }

  void clearUnconfigured(Set<String> protectedKeys) {
    if (!_loaded) {
      _clearedBeforeLoad = true;
      _protectedOnClear
        ..clear()
        ..addAll(protectedKeys);
      _removedBeforeLoad.clear();
      unawaited(_ensureLoaded());
    }
    final traffic = ref.read(processTrafficProvider);
    final removedKeys = <String>[
      for (final entry in _entries.entries)
        if (!entry.value.manual && !protectedKeys.contains(entry.key))
          entry.key,
    ];
    if (removedKeys.isEmpty) {
      return;
    }
    for (final key in removedKeys) {
      _recordSuppressedTotal(key, traffic);
      _entries.remove(key);
      _pendingHits.remove(key);
      _dirtyUpsertKeys.remove(key);
    }
    _entriesOrderDirty = true;
    _needsFullReplace = true;
    _emitNow();
    _schedulePersist(delay: _seenManualPersistDelay);
  }

  void clearSuppressedTraffic({int cycleStartMillis = 0}) {
    final hadSuppressed = _suppressedTotals.isNotEmpty;
    final cycleChanged =
        cycleStartMillis > 0 && cycleStartMillis != _suppressedCycleStartMillis;
    if (!hadSuppressed && !cycleChanged) {
      return;
    }
    _suppressedTotals.clear();
    if (cycleStartMillis > 0) {
      _suppressedCycleStartMillis = cycleStartMillis;
    } else {
      _suppressedCycleStartMillis = 0;
    }
    _needsFullReplace = true;
    _schedulePersist(delay: _seenManualPersistDelay);
  }

  void syncFromTrafficSnapshot(
    ProcessTrafficSnapshot snapshot, {
    bool? isAndroid,
    bool? isWindows,
  }) {
    final effectiveAndroid = isAndroid ?? system.isAndroid;
    final effectiveWindows = isWindows ?? system.isWindows;
    var suppressedChanged = false;
    if (snapshot.cycleStartMillis > 0) {
      if (_suppressedCycleStartMillis == 0) {
        _suppressedCycleStartMillis = snapshot.cycleStartMillis;
      } else if (snapshot.cycleStartMillis != _suppressedCycleStartMillis) {
        _suppressedCycleStartMillis = snapshot.cycleStartMillis;
        if (_suppressedTotals.isNotEmpty) {
          _suppressedTotals.clear();
          suppressedChanged = true;
        }
      }
    }
    final nowMillis = DateTime.now().millisecondsSinceEpoch;
    var added = false;
    for (final item in snapshot.items) {
      if (!item.hasAny || item.key.isEmpty) {
        continue;
      }
      final hasPath =
          !effectiveAndroid &&
          (item.key.contains('/') || item.key.contains(r'\'));
      final processPath = hasPath ? item.key : '';
      final process = hasPath ? extractProcessBasename(item.key) : item.key;
      final key = normalizeProcessKey(
        process: process,
        processPath: processPath,
        matchType: hasPath
            ? AppAccessMatchType.processPath
            : AppAccessMatchType.processName,
        isWindows: effectiveWindows,
      );
      if (key.isEmpty || _entries.containsKey(key)) {
        continue;
      }
      final suppressed = _suppressedTotals[key];
      if (suppressed != null) {
        if (item.total <= suppressed) {
          continue;
        }
        _suppressedTotals.remove(key);
        suppressedChanged = true;
      }
      _entries[key] = SeenProcessEntry(
        key: key,
        process: process,
        processPath: processPath,
        lastSeenMillis: nowMillis,
      );
      _dirtyUpsertKeys.add(key);
      added = true;
    }
    if (added) {
      _trimIfNeeded();
      _emitIfActive(immediate: true);
      _schedulePersist(delay: _seenManualPersistDelay);
    } else if (suppressedChanged) {
      _needsFullReplace = true;
      _schedulePersist();
    }
  }

  ({bool changed, bool isNew}) _mergeTrackerInfo(
    TrackerInfo trackerInfo,
    int nowMillis,
  ) {
    final connectionId = trackerInfo.id;
    int? connHash;
    if (connectionId.isNotEmpty) {
      connHash = _hashConnectionId(connectionId);
      if (_recentConnHashes.contains(connHash)) {
        return (changed: false, isNew: false);
      }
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
      matchType: !system.isAndroid && processPath.isNotEmpty
          ? AppAccessMatchType.processPath
          : AppAccessMatchType.processName,
      isWindows: system.isWindows,
    );
    if (key.isEmpty) {
      return (changed: false, isNew: false);
    }
    if (connHash != null) {
      while (_recentConnHashes.length >= _maxRecentConnHashes) {
        _recentConnHashes.remove(_recentConnHashes.first);
      }
      _recentConnHashes.add(connHash);
    }
    final existing = _entries[key];
    if (existing == null) {
      _suppressedTotals.remove(key);
      _entries[key] = SeenProcessEntry(
        key: key,
        process: process.isNotEmpty
            ? process
            : extractProcessBasename(processPath),
        processPath: system.isAndroid ? '' : processPath,
        lastSeenMillis: nowMillis,
      );
      _dirtyUpsertKeys.add(key);
      _entriesOrderDirty = true;
      return (changed: true, isNew: true);
    }
    final pending = _pendingHits[key];
    _pendingHits[key] = (
      delta: (pending?.delta ?? 0) + 1,
      lastSeen: nowMillis >= (pending?.lastSeen ?? existing.lastSeenMillis)
          ? nowMillis
          : (pending?.lastSeen ?? existing.lastSeenMillis),
      process: pending != null && pending.process.isNotEmpty
          ? pending.process
          : process,
      path: system.isAndroid
          ? ''
          : (pending != null && pending.path.isNotEmpty
                ? pending.path
                : processPath),
    );
    _entriesOrderDirty = true;
    return (changed: true, isNew: false);
  }

  void _materializePendingHits() {
    if (_pendingHits.isEmpty) {
      return;
    }
    for (final item in _pendingHits.entries) {
      final key = item.key;
      final existing = _entries[key];
      if (existing == null) {
        continue;
      }
      final hit = item.value;
      _entries[key] = existing.copyWith(
        process: existing.process.isNotEmpty
            ? existing.process
            : hit.process.isNotEmpty
            ? hit.process
            : extractProcessBasename(hit.path),
        processPath: system.isAndroid
            ? ''
            : (existing.processPath.isNotEmpty
                  ? existing.processPath
                  : hit.path),
        lastSeenMillis: hit.lastSeen,
        hitCount: existing.hitCount + hit.delta,
      );
      _dirtyUpsertKeys.add(key);
    }
    _pendingHits.clear();
  }

  void _trimIfNeeded() {
    if (_entries.length <= _maxAutoSeenProcesses) {
      return;
    }
    _materializePendingHits();
    final autoEntries = _entries.values.where((entry) => !entry.manual).toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    if (autoEntries.length <= _maxAutoSeenProcesses) {
      return;
    }
    for (final stale in autoEntries.skip(_maxAutoSeenProcesses)) {
      _entries.remove(stale.key);
      _pendingHits.remove(stale.key);
      _dirtyUpsertKeys.remove(stale.key);
    }
    _entriesOrderDirty = true;
    _needsFullReplace = true;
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
    final hadPending = _pendingHits.isNotEmpty;
    _materializePendingHits();
    if (!hadPending &&
        !_entriesOrderDirty &&
        _lastEmitted.length == _entries.length) {
      return;
    }
    _entriesOrderDirty = false;
    final list = _entries.values.toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    _lastEmitted = list;
    state = list;
  }

  void _schedulePersist({Duration delay = _seenPersistInterval}) {
    _dirtyDisk = true;
    if (delay == _seenManualPersistDelay) {
      if (_persistFastScheduled) {
        return;
      }
      _persistFastScheduled = true;
      _persistTimer?.cancel();
      _persistTimer = Timer(delay, _flushPersist);
      return;
    }
    _persistTimer ??= Timer(delay, _flushPersist);
  }

  void _flushPersistSync() {
    _materializePendingHits();
    _dirtyDisk = false;
    if (_needsFullReplace) {
      if (!_loaded) {
        _dirtyDisk = true;
        return;
      }
      _needsFullReplace = false;
      _dirtyUpsertKeys.clear();
      unawaited(
        _dbStore.save(
          _entries.values.toList(),
          suppressedCycleStartMillis: _suppressedCycleStartMillis,
          suppressedTotals: _suppressedTotals,
        ),
      );
      return;
    }
    if (_dirtyUpsertKeys.isEmpty) {
      return;
    }
    final batch = <SeenProcessEntry>[
      for (final key in _dirtyUpsertKeys)
        if (_entries[key] != null) _entries[key]!,
    ];
    _dirtyUpsertKeys.clear();
    if (batch.isNotEmpty) {
      unawaited(_dbStore.upsertBatch(batch));
    }
  }

  void _flushPersist() {
    _persistTimer?.cancel();
    _persistTimer = null;
    _persistFastScheduled = false;
    if (!ref.mounted || !_dirtyDisk) {
      return;
    }
    _materializePendingHits();
    if (_needsFullReplace) {
      if (!_loaded) {
        unawaited(_ensureLoaded());
        return;
      }
      _dirtyDisk = false;
      _needsFullReplace = false;
      _dirtyUpsertKeys.clear();
      unawaited(
        _dbStore
            .save(
              _entries.values.toList(),
              suppressedCycleStartMillis: _suppressedCycleStartMillis,
              suppressedTotals: _suppressedTotals,
            )
            .then((saved) {
              if (!saved) {
                _dirtyDisk = true;
                _needsFullReplace = true;
              }
            }),
      );
      return;
    }
    if (_dirtyUpsertKeys.isEmpty) {
      _dirtyDisk = false;
      return;
    }
    _dirtyDisk = false;
    final batch = <SeenProcessEntry>[
      for (final key in _dirtyUpsertKeys)
        if (_entries[key] != null) _entries[key]!,
    ];
    _dirtyUpsertKeys.clear();
    if (batch.isEmpty) {
      return;
    }
    final sentTimestamps = <String, int>{
      for (final entry in batch) entry.key: entry.lastSeenMillis,
    };
    unawaited(
      _dbStore.upsertBatch(batch).then((saved) {
        if (!saved) {
          _dirtyDisk = true;
          for (final entry in batch) {
            if (_entries.containsKey(entry.key)) {
              _dirtyUpsertKeys.add(entry.key);
            }
          }
          return;
        }
        if (!ref.mounted || _hasActiveClient || _loaded) {
          return;
        }
        for (final item in sentTimestamps.entries) {
          if (_dirtyUpsertKeys.contains(item.key)) {
            continue;
          }
          final current = _entries[item.key];
          if (current != null &&
              !current.manual &&
              current.lastSeenMillis == item.value) {
            _entries.remove(item.key);
          }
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

int currentPendingCloseRevision() => _pendingCloseRevision;

void _queueConnectionClose(AppAccessRule rule, {required bool isWindows}) {
  final target = resolveAppAccessCloseTarget(rule, isWindows: isWindows);
  if (target == null) {
    return;
  }
  final revision = ++_pendingCloseRevision;
  final platformTag = target.isWindows ? 'w' : 'o';
  final mapKey = '$platformTag:${target.matchType.name}:${target.targetKey}';
  _pendingCloseRules[mapKey] = (target: target, revision: revision);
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
  final pending = <AppAccessCloseTarget>[];
  _pendingCloseRules.removeWhere((_, item) {
    final shouldTake = upToRevision == null || item.revision <= upToRevision;
    if (shouldTake) {
      pending.add(item.target);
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
  List<AppAccessCloseTarget> targets,
) async {
  try {
    final connections = await core.getConnections();
    final idsToClose = selectMatchingConnectionIds(connections, targets);
    for (var i = 0; i < idsToClose.length; i += _maxConcurrentCloses) {
      final end = i + _maxConcurrentCloses < idsToClose.length
          ? i + _maxConcurrentCloses
          : idsToClose.length;
      await Future.wait([
        for (var j = i; j < end; j++)
          _closeConnectionSafely(core, idsToClose[j]),
      ]);
    }
  } catch (error) {
    commonPrint.log(
      'closeMatchingConnections failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

Future<void> _commitAppAccessChange(
  WidgetRef ref, {
  required AppAccessControlConfig next,
  required bool isWindows,
  Iterable<AppAccessRule> rulesToClose = const [],
}) async {
  ref.read(appAccessControlSettingProvider.notifier).value = next;
  final saveFuture = ref
      .read(storeActionProvider.notifier)
      .savePreferencesNow();
  if (rulesToClose.isNotEmpty) {
    // Close only after Core applies the new rules so reconnects hit the updated rule.
    _queueConnectionCloses(rulesToClose, isWindows: isWindows);
    unawaited(ref.read(setupActionProvider.notifier).applyProfileNow());
  }
  await saveFuture;
}

Future<void> setAppAccessControlEnabled(
  WidgetRef ref, {
  required String platformKey,
  required bool enable,
}) async {
  final current = ref.read(appAccessControlSettingProvider);
  if (current.enable == enable) {
    return;
  }
  final next = current.copyWith(enable: enable);
  final effectiveChanged = current.isEffective != next.isEffective;
  await _commitAppAccessChange(
    ref,
    next: next,
    isWindows: platformKey == 'windows',
    rulesToClose: effectiveChanged ? current.rulesFor(platformKey) : const [],
  );
}

Future<void> setAppAccessControlPaused(
  WidgetRef ref, {
  required String platformKey,
  required bool paused,
}) async {
  final current = ref.read(appAccessControlSettingProvider);
  if (!current.enable || current.paused == paused) {
    return;
  }
  await _commitAppAccessChange(
    ref,
    next: current.copyWith(paused: paused),
    isWindows: platformKey == 'windows',
    rulesToClose: current.rulesFor(platformKey),
  );
}

Future<int> resetAppAccessRulesForPlatform(
  WidgetRef ref, {
  required String platformKey,
}) async {
  final current = ref.read(appAccessControlSettingProvider);
  final previousRules = current.rulesFor(platformKey);
  if (previousRules.isEmpty) {
    return 0;
  }
  await _commitAppAccessChange(
    ref,
    next: current.withoutRulesFor(platformKey),
    isWindows: platformKey == 'windows',
    rulesToClose: current.isEffective ? previousRules : const [],
  );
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
  final rulesToClose = <AppAccessRule>[];
  if (current.isEffective) {
    final previousMatch = previousRule == null
        ? null
        : effectiveAppAccessMatchType(previousRule);
    final updatedMatch = updatedRule == null
        ? null
        : effectiveAppAccessMatchType(updatedRule);
    final routingChanged =
        previousRule?.action != updatedRule?.action ||
        previousMatch != updatedMatch;
    if (routingChanged) {
      if (previousRule != null) {
        rulesToClose.add(previousRule);
      }
      if (updatedRule != null) {
        rulesToClose.add(updatedRule);
      }
    }
  }
  await _commitAppAccessChange(
    ref,
    next: next,
    isWindows: platformKey == 'windows',
    rulesToClose: rulesToClose,
  );
  return (changed: true, isEffective: current.isEffective);
}
