import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'core.dart';
import 'database.dart';
import 'state.dart';

const _maxAutoSeenProcesses = 500;
const _seenEmitInterval = Duration(milliseconds: 500);

var _pendingCloseRevision = 0;
final _pendingCloseRules =
    <String, ({AppAccessRule rule, bool isWindows, int revision})>{};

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

class SeenProcessesStore extends Notifier<List<SeenProcessEntry>> {
  var _loaded = false;
  var _loading = false;
  var _clearedBeforeLoad = false;
  Timer? _emitTimer;
  final Map<String, SeenProcessEntry> _entries = {};
  final Set<String> _removedBeforeLoad = {};
  final Set<String> _protectedOnClear = {};

  @override
  List<SeenProcessEntry> build() {
    ref.onDispose(() {
      _emitTimer?.cancel();
      _emitTimer = null;
    });
    unawaited(_load());
    return const [];
  }

  Future<void> _load() async {
    if (_loaded || _loading) return;
    _loading = true;
    final stored = await preferences.getSeenProcesses();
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
      _emitNow();
    }
  }

  void recordTrackerInfo(TrackerInfo trackerInfo) {
    if (system.isAndroid) return;
    final result = _mergeTrackerInfo(
      trackerInfo,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!result.changed) return;
    if (result.isNew) {
      _emitNow();
    } else {
      _scheduleEmit();
    }
    _scheduleSave();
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
    if (hasNew) {
      _emitNow();
    } else {
      _scheduleEmit();
    }
    _scheduleSave();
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
    _scheduleSave();
    return next;
  }

  void removeByKey(String key) {
    if (_loading) {
      _removedBeforeLoad.add(key);
    }
    if (_entries.remove(key) == null) return;
    _emitNow();
    _scheduleSave();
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
      _scheduleSave();
    }
  }

  ({bool changed, bool isNew}) _mergeTrackerInfo(
    TrackerInfo trackerInfo,
    int nowMillis,
  ) {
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
    final autoEntries = _entries.values.where((entry) => !entry.manual).toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    if (autoEntries.length <= _maxAutoSeenProcesses) {
      return;
    }
    for (final stale in autoEntries.skip(_maxAutoSeenProcesses)) {
      _entries.remove(stale.key);
    }
  }

  void _scheduleEmit() {
    if (_emitTimer != null) return;
    _emitTimer = Timer(_seenEmitInterval, () {
      _emitTimer = null;
      if (!ref.mounted) return;
      _emit();
    });
  }

  void _emitNow() {
    _emitTimer?.cancel();
    _emitTimer = null;
    _emit();
  }

  void _emit() {
    final list = _entries.values.toList()
      ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    state = list;
  }

  void _scheduleSave() {
    debouncer.call(FunctionTag.saveSeenProcesses, () async {
      if (!ref.mounted) return;
      await preferences.saveSeenProcesses(_entries.values.toList());
    }, duration: const Duration(seconds: 2));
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
  _pendingCloseRevision++;
  _pendingCloseRules[rule.id] = (
    rule: rule,
    isWindows: isWindows,
    revision: _pendingCloseRevision,
  );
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
  final pending = <({AppAccessRule rule, bool isWindows})>[];
  _pendingCloseRules.removeWhere((_, item) {
    final shouldTake = upToRevision == null || item.revision <= upToRevision;
    if (shouldTake) {
      pending.add((rule: item.rule, isWindows: item.isWindows));
    }
    return shouldTake;
  });
  for (final item in pending) {
    await closeMatchingConnectionsForRule(
      core,
      rule: item.rule,
      isWindows: item.isWindows,
    );
  }
}

Future<void> closeMatchingConnectionsForRule(
  CoreController core, {
  required AppAccessRule rule,
  required bool isWindows,
}) async {
  try {
    final targetKey = normalizeProcessKey(
      process: rule.processName,
      processPath: rule.processPath,
      matchType: rule.matchType,
      isWindows: isWindows,
    );
    if (targetKey.isEmpty) return;
    final connections = await core.getConnections();
    for (final info in connections) {
      final candidateKey = normalizeProcessKey(
        process: info.metadata.process,
        processPath: info.metadata.processPath,
        matchType: rule.matchType,
        isWindows: isWindows,
      );
      if (candidateKey == targetKey) {
        try {
          await core.closeConnection(info.id);
        } catch (error) {
          commonPrint.log(
            'closeConnection failed: ${compactError(error)}',
            logLevel: LogLevel.warning,
          );
        }
      }
    }
  } catch (error) {
    commonPrint.log(
      'closeMatchingConnectionsForRule failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

Future<void> applyAppAccessRuleChange(
  WidgetRef ref, {
  required String platformKey,
  required String id,
  required AppAccessAction? action,
  required AppAccessMatchType matchType,
  required String displayName,
  required String processName,
  required String processPath,
  bool ensureEnabled = false,
}) async {
  final notifier = ref.read(appAccessControlSettingProvider.notifier);
  final current = ref.read(appAccessControlSettingProvider);
  final previousRule = current.ruleForId(platformKey, id);
  AppAccessControlConfig next;
  AppAccessRule? updatedRule;
  if (action == null) {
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
    next = current.withRule(platformKey, updatedRule);
    if (ensureEnabled && !next.enable) {
      next = next.copyWith(enable: true);
    }
  }
  notifier.value = next;
  if (!(next.enable || current.enable)) {
    return;
  }
  // Close only after Core applies the new rules so reconnects hit the updated rule.
  if (updatedRule != null && previousRule?.action != action) {
    _queueConnectionClose(
      updatedRule,
      isWindows: platformKey == 'windows',
    );
  } else if (updatedRule == null && previousRule != null) {
    _queueConnectionClose(
      previousRule,
      isWindows: platformKey == 'windows',
    );
  }
}
