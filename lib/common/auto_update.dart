import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:rust_api/rust_api.dart';

const autoUpdateMaxWakeupDelay = Duration(minutes: 30);
const autoUpdateClockSkewTolerance = Duration(minutes: 5);
const autoUpdateRetryBackoff = <Duration>[
  Duration(minutes: 2),
  Duration(minutes: 10),
  Duration(minutes: 30),
  Duration(hours: 1),
];

class AutoUpdateEntry {
  const AutoUpdateEntry({
    this.lastCheckedAtSec,
    this.nextRetryAtSec,
    this.failCount = 0,
  });

  final int? lastCheckedAtSec;
  final int? nextRetryAtSec;
  final int failCount;

  static AutoUpdateEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final lastCheckedAtSec = _asInt(raw['lastCheckedAtSec']);
    final nextRetryAtSec = _asInt(raw['nextRetryAtSec']);
    final failCount = _asInt(raw['failCount']) ?? 0;
    if (lastCheckedAtSec == null && nextRetryAtSec == null && failCount <= 0) {
      return null;
    }
    return AutoUpdateEntry(
      lastCheckedAtSec: lastCheckedAtSec,
      nextRetryAtSec: nextRetryAtSec,
      failCount: failCount < 0 ? 0 : failCount,
    );
  }

  Map<String, Object> toJson() {
    return {
      'lastCheckedAtSec': ?lastCheckedAtSec,
      'nextRetryAtSec': ?nextRetryAtSec,
      if (failCount > 0) 'failCount': failCount,
    };
  }

  @override
  bool operator ==(Object other) {
    return other is AutoUpdateEntry &&
        other.lastCheckedAtSec == lastCheckedAtSec &&
        other.nextRetryAtSec == nextRetryAtSec &&
        other.failCount == failCount;
  }

  @override
  int get hashCode => Object.hash(lastCheckedAtSec, nextRetryAtSec, failCount);
}

int? _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num && value.isFinite) {
    return value.toInt();
  }
  return null;
}

int _toUnixSeconds(DateTime time) =>
    time.toUtc().millisecondsSinceEpoch ~/ 1000;

Duration computeAutoUpdateRetryBackoff(int failCount) {
  return Duration(
    seconds: computeAutoUpdateRetryBackoffSecs(failCount: failCount),
  );
}

Duration computeNextAutoUpdateDelay({
  required DateTime now,
  required DateTime? lastSuccess,
  required Duration interval,
  AutoUpdateEntry? entry,
  bool requireSuccessTimestamp = false,
}) {
  final secs = computeNextAutoUpdateDelaySecs(
    nowSec: _toUnixSeconds(now),
    lastSuccessSec: lastSuccess == null ? null : _toUnixSeconds(lastSuccess),
    intervalSecs: interval.inSeconds,
    entryJson: entry == null ? null : json.encode(entry.toJson()),
    requireSuccessTimestamp: requireSuccessTimestamp,
  );
  return Duration(seconds: secs);
}

Duration clampAutoUpdateWakeup(Duration delay) {
  return Duration(
    seconds: clampAutoUpdateWakeupSecs(delaySecs: delay.inSeconds),
  );
}

AutoUpdateEntry recordAutoUpdateSuccess(DateTime now) {
  final raw = recordAutoUpdateSuccessJson(nowSec: _toUnixSeconds(now));
  return AutoUpdateEntry.fromJson(json.decode(raw))!;
}

AutoUpdateEntry recordAutoUpdateFailure(
  DateTime now,
  AutoUpdateEntry? previous,
) {
  final raw = recordAutoUpdateFailureJson(
    nowSec: _toUnixSeconds(now),
    previousJson: previous == null ? null : json.encode(previous.toJson()),
  );
  return AutoUpdateEntry.fromJson(json.decode(raw))!;
}

typedef AutoUpdateStateLoader = Future<Map<String, Object?>> Function();
typedef AutoUpdateStateSaver = Future<void> Function(Map<String, Object?>);

class AutoUpdateStateStore {
  AutoUpdateStateStore({
    AutoUpdateStateLoader? load,
    AutoUpdateStateSaver? save,
    this.saveDebounce = const Duration(milliseconds: 500),
  }) : _loadFn = load ?? preferences.getAutoUpdateStateMap,
       _saveFn = save ?? preferences.saveAutoUpdateStateMap;

  final AutoUpdateStateLoader _loadFn;
  final AutoUpdateStateSaver _saveFn;
  final Duration saveDebounce;

  final Map<String, AutoUpdateEntry> _entries = {};
  bool _loaded = false;
  bool _dirty = false;
  Future<void>? _loadFuture;
  Future<void>? _flushFuture;
  Timer? _saveTimer;

  Future<void> ensureLoaded() {
    if (_loaded) {
      return Future.value();
    }
    return _loadFuture ??= _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _loadFn();
      for (final item in raw.entries) {
        final parsed = AutoUpdateEntry.fromJson(item.value);
        if (parsed != null) {
          _entries.putIfAbsent(item.key, () => parsed);
        }
      }
    } catch (e) {
      commonPrint.log(
        'load auto update state failed: ${e.toString()}',
        logLevel: LogLevel.warning,
      );
    } finally {
      _loaded = true;
      _loadFuture = null;
    }
  }

  AutoUpdateEntry? entryFor(String key) => _entries[key];

  Future<void> recordSuccess(String key, DateTime now) async {
    await ensureLoaded();
    _entries[key] = recordAutoUpdateSuccess(now);
    _markDirty();
  }

  Future<void> recordFailure(String key, DateTime now) async {
    await ensureLoaded();
    _entries[key] = recordAutoUpdateFailure(now, _entries[key]);
    _markDirty();
  }

  Future<void> remove(String key) async {
    await ensureLoaded();
    if (_entries.remove(key) != null) {
      _markDirty();
    }
  }

  Future<void> prunePrefix(String prefix, Set<String> keepKeys) async {
    await ensureLoaded();
    final staleKeys = [
      for (final key in _entries.keys)
        if (key.startsWith(prefix) && !keepKeys.contains(key)) key,
    ];
    if (staleKeys.isEmpty) {
      return;
    }
    for (final key in staleKeys) {
      _entries.remove(key);
    }
    _markDirty();
  }

  void _markDirty() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () {
      unawaited(flush());
    });
  }

  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_dirty) {
      return _flushFuture ?? Future.value();
    }
    return _flushFuture ??= _drainFlush();
  }

  Future<void> _drainFlush() async {
    try {
      while (_dirty) {
        _dirty = false;
        final snapshot = <String, Object?>{
          for (final item in _entries.entries) item.key: item.value.toJson(),
        };
        try {
          await _saveFn(snapshot);
        } catch (e) {
          _dirty = true;
          commonPrint.log(
            'save auto update state failed: ${e.toString()}',
            logLevel: LogLevel.warning,
          );
          return;
        }
      }
    } finally {
      _flushFuture = null;
    }
  }

  void resetForTesting() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _entries.clear();
    _loaded = false;
    _dirty = false;
    _loadFuture = null;
    _flushFuture = null;
  }
}

final autoUpdateStateStore = AutoUpdateStateStore();

typedef AutoUpdateTaskRunner = Future<Duration?> Function();
typedef AutoUpdateTimerFactory =
    Timer Function(Duration duration, void Function() callback);

class AutoUpdateScheduler {
  AutoUpdateScheduler({
    required this.runDueProfiles,
    required this.runDueResources,
    this.onInvalidateResources,
    DateTime Function()? now,
    AutoUpdateTimerFactory? createTimer,
    this.debounceDelay = const Duration(milliseconds: 300),
    this.resumeCooldown = const Duration(seconds: 10),
  }) : _now = now ?? DateTime.now,
       _createTimer = createTimer ?? Timer.new;

  final AutoUpdateTaskRunner runDueProfiles;
  final AutoUpdateTaskRunner runDueResources;
  final void Function()? onInvalidateResources;
  final DateTime Function() _now;
  final AutoUpdateTimerFactory _createTimer;
  final Duration debounceDelay;
  final Duration resumeCooldown;

  bool _started = false;
  bool _disposed = false;
  bool _running = false;
  bool _pendingImmediate = false;
  Timer? _timer;
  DateTime? _lastResumeAt;

  void start() {
    if (_disposed || _started) {
      return;
    }
    _started = true;
    reschedule(delay: Duration.zero);
  }

  void reschedule({
    Duration delay = Duration.zero,
    bool markResourcesDirty = false,
  }) {
    if (markResourcesDirty) {
      onInvalidateResources?.call();
    }
    if (!_started || _disposed) {
      return;
    }
    if (_running) {
      _pendingImmediate = true;
      return;
    }
    _timer?.cancel();
    final effectiveDelay = delay <= Duration.zero
        ? Duration.zero
        : clampAutoUpdateWakeup(delay);
    _timer = _createTimer(effectiveDelay, () {
      unawaited(_run());
    });
  }

  void onResumed() {
    final current = _now();
    if (_lastResumeAt != null &&
        current.difference(_lastResumeAt!) < resumeCooldown) {
      return;
    }
    _lastResumeAt = current;
    reschedule(delay: Duration.zero, markResourcesDirty: true);
  }

  Future<void> _run() async {
    if (!_started || _disposed) {
      return;
    }
    if (_running) {
      _pendingImmediate = true;
      return;
    }
    _running = true;
    _timer = null;
    Duration? nextDelay;
    try {
      final results = await Future.wait<Duration?>([
        runDueProfiles(),
        runDueResources(),
      ]);
      for (final candidate in results) {
        if (candidate == null) {
          continue;
        }
        if (nextDelay == null || candidate < nextDelay) {
          nextDelay = candidate;
        }
      }
    } catch (e) {
      commonPrint.log(
        'auto update scheduler failed: ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      nextDelay = const Duration(minutes: 5);
    } finally {
      _running = false;
    }
    if (_disposed) {
      return;
    }
    if (_pendingImmediate) {
      _pendingImmediate = false;
      _timer = _createTimer(debounceDelay, () {
        unawaited(_run());
      });
      return;
    }
    if (nextDelay != null) {
      _timer = _createTimer(clampAutoUpdateWakeup(nextDelay), () {
        unawaited(_run());
      });
    }
  }

  void dispose() {
    _disposed = true;
    _started = false;
    _timer?.cancel();
    _timer = null;
  }
}

void Function({Duration delay, bool markResourcesDirty})?
_autoUpdateRescheduleCallback;
void Function()? _autoUpdateResumeCallback;

void bindAutoUpdateScheduler({
  required void Function({Duration delay, bool markResourcesDirty})
  onReschedule,
  required void Function() onResume,
}) {
  _autoUpdateRescheduleCallback = onReschedule;
  _autoUpdateResumeCallback = onResume;
}

void unbindAutoUpdateScheduler() {
  _autoUpdateRescheduleCallback = null;
  _autoUpdateResumeCallback = null;
}

void requestAutoUpdateReschedule({
  Duration delay = const Duration(milliseconds: 300),
  bool markResourcesDirty = false,
}) {
  _autoUpdateRescheduleCallback?.call(
    delay: delay,
    markResourcesDirty: markResourcesDirty,
  );
}

void notifyAutoUpdateAppResumed() {
  _autoUpdateResumeCallback?.call();
}
