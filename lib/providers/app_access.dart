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

final seenProcessesProvider =
    NotifierProvider<SeenProcessesStore, List<SeenProcessEntry>>(
      SeenProcessesStore.new,
    );

final appAccessFallbackStatusProvider =
    NotifierProvider<AppAccessFallbackStatusStore, ProxyFallbackResolution?>(
      AppAccessFallbackStatusStore.new,
    );

class AppAccessFallbackStatusStore extends Notifier<ProxyFallbackResolution?> {
  @override
  ProxyFallbackResolution? build() => null;

  void setStatus(ProxyFallbackResolution? resolution) {
    state = resolution;
  }
}

class SeenProcessesStore extends Notifier<List<SeenProcessEntry>> {
  var _loaded = false;
  final Map<String, SeenProcessEntry> _entries = {};

  @override
  List<SeenProcessEntry> build() {
    unawaited(_load());
    return const [];
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final stored = await preferences.getSeenProcesses();
    if (!ref.mounted || stored.isEmpty) return;
    var changed = false;
    for (final entry in stored) {
      if (entry.key.isEmpty) continue;
      final existing = _entries[entry.key];
      if (existing == null) {
        _entries[entry.key] = entry;
        changed = true;
      } else if (entry.lastSeenMillis > existing.lastSeenMillis ||
          entry.manual && !existing.manual) {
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
    if (changed) {
      _emit();
    }
  }

  void recordTrackerInfo(TrackerInfo trackerInfo) {
    if (system.isAndroid) return;
    if (_mergeTrackerInfo(trackerInfo, DateTime.now().millisecondsSinceEpoch)) {
      _emit();
      _scheduleSave();
    }
  }

  void recordTrackerInfos(Iterable<TrackerInfo> trackerInfos) {
    if (system.isAndroid) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    for (final info in trackerInfos) {
      if (_mergeTrackerInfo(info, now)) {
        changed = true;
      }
    }
    if (changed) {
      _emit();
      _scheduleSave();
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
    _emit();
    _scheduleSave();
    return next;
  }

  void removeByKey(String key) {
    if (_entries.remove(key) == null) return;
    _emit();
    _scheduleSave();
  }

  void clearUnconfigured(Set<String> protectedKeys) {
    final before = _entries.length;
    _entries.removeWhere(
      (key, entry) => !entry.manual && !protectedKeys.contains(key),
    );
    if (_entries.length != before) {
      _emit();
      _scheduleSave();
    }
  }

  bool _mergeTrackerInfo(TrackerInfo trackerInfo, int nowMillis) {
    final metadata = trackerInfo.metadata;
    final process = metadata.process.trim();
    final processPath = metadata.processPath.trim();
    if (process.isEmpty && processPath.isEmpty) {
      return false;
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
      return false;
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
      return true;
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
    return true;
  }

  void _trimIfNeeded() {
    final autoEntries =
        _entries.values.where((entry) => !entry.manual).toList()
          ..sort((a, b) => b.lastSeenMillis.compareTo(a.lastSeenMillis));
    if (autoEntries.length <= _maxAutoSeenProcesses) {
      return;
    }
    for (final stale in autoEntries.skip(_maxAutoSeenProcesses)) {
      _entries.remove(stale.key);
    }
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
        await core.closeConnection(info.id);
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
  if (updatedRule != null &&
      (action == AppAccessAction.reject || action == AppAccessAction.direct) &&
      previousRule?.action != action) {
    final core = ref.read(coreHandlerProvider);
    unawaited(
      closeMatchingConnectionsForRule(
        core,
        rule: updatedRule,
        isWindows: platformKey == 'windows',
      ),
    );
  }
}
