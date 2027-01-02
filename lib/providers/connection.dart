import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/tracker_speed_ranker.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final requestsStreamActiveProvider =
    NotifierProvider<RequestsStreamActiveStore, bool>(
      RequestsStreamActiveStore.new,
    );

class RequestsStreamActiveStore extends Notifier<bool> {
  final _clients = <Object>{};

  @override
  bool build() => false;

  void setActive(Object client, bool active) {
    if (!ref.mounted) {
      return;
    }
    final changed = active ? _clients.add(client) : _clients.remove(client);
    if (!changed) {
      return;
    }
    final next = _clients.isNotEmpty;
    if (state != next) {
      state = next;
    }
  }

  void release(Object client) {
    setActive(client, false);
  }
}

final connectionStoreProvider =
    NotifierProvider<ConnectionStore, ConnectionStoreState>(
      ConnectionStore.new,
    );

class ConnectionStoreState {
  final List<TrackerInfo> trackerInfos;
  final ConnectionSortOrder sortOrder;
  final bool isFocused;

  const ConnectionStoreState({
    this.trackerInfos = const [],
    this.sortOrder = ConnectionSortOrder.timeDesc,
    this.isFocused = true,
  });

  ConnectionStoreState copyWith({
    List<TrackerInfo>? trackerInfos,
    ConnectionSortOrder? sortOrder,
    bool? isFocused,
  }) {
    return ConnectionStoreState(
      trackerInfos: trackerInfos ?? this.trackerInfos,
      sortOrder: sortOrder ?? this.sortOrder,
      isFocused: isFocused ?? this.isFocused,
    );
  }
}

String _nextDeltaSessionId() {
  final random = Random.secure();
  return List.generate(
    8,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class ConnectionStore extends Notifier<ConnectionStoreState>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(seconds: 1);
  static const _minPollDelay = Duration(milliseconds: 50);

  final _ranker = TrackerSpeedRanker();
  final _reclaimer = DeferredReclaimer();
  final _clients = <Object, ({bool active, bool hibernate})>{};
  final _sessionId = _nextDeltaSessionId();
  final _clock = Stopwatch()..start();
  late final DateTime _clockBase = DateTime.now();
  Timer? _pollTimer;
  DateTime? _lastPollFinishedAt;
  Future<List<TrackerInfo>> Function()? _reader;
  bool _pollInFlight = false;
  bool _refreshRequested = false;
  bool _needsSpeedRebaseline = false;
  bool _allowsPolling = true;
  bool _isFocused = true;
  bool _deltaSupported = true;
  int _deltaEpoch = 0;
  int _pollGeneration = 0;

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  ConnectionStoreState build() {
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _allowsPolling = allowsLivePolling(
      lifecycleState,
      isWindows: system.isDesktop,
    );
    _isFocused = isWindowFocused(lifecycleState);
    ref.listen(appVisibleProvider, (_, isVisible) {
      _syncPolling(immediate: isVisible);
    });
    ref.listen(
      appSettingProvider.select((settings) => settings.connectionSortOrder),
      (_, sortOrder) => _applySortOrder(sortOrder),
    );
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _pollTimer?.cancel();
      _pollTimer = null;
      _reclaimer.cancel();
      _releaseDeltaSession();
      _ranker.clear();
    });
    return ConnectionStoreState(
      sortOrder: ref.read(appSettingProvider).connectionSortOrder,
      isFocused: _isFocused,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasPollingAllowed = _allowsPolling;
    _allowsPolling = allowsLivePolling(state, isWindows: system.isDesktop);
    final nextFocused = isWindowFocused(state);
    if (_isFocused != nextFocused) {
      _isFocused = nextFocused;
      this.state = this.state.copyWith(isFocused: nextFocused);
    }
    _syncPolling(immediate: _allowsPolling && !wasPollingAllowed);
  }

  void attach(
    Object client, {
    required bool active,
    bool hibernate = false,
    Future<List<TrackerInfo>> Function()? reader,
  }) {
    _reader ??= reader;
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
    if (_clients.isEmpty) {
      _reader = null;
    }
    _syncPolling();
  }

  void setSortOrder(ConnectionSortOrder sortOrder) {
    if (state.sortOrder == sortOrder) {
      return;
    }
    ref
        .read(appSettingProvider.notifier)
        .update(
          (settings) => settings.copyWith(connectionSortOrder: sortOrder),
        );
  }

  Future<void> refresh() => _runPoll();

  bool get _shouldPoll {
    return _allowsPolling &&
        ref.read(appVisibleProvider) &&
        _clients.values.any((entry) => entry.active);
  }

  bool get _shouldReclaim {
    return !_allowsPolling ||
        !ref.read(appVisibleProvider) ||
        _clients.isEmpty ||
        _clients.values.every((entry) => entry.hibernate);
  }

  void _syncPolling({bool immediate = false}) {
    if (!_shouldPoll) {
      _pollGeneration++;
      final hadTimer = _pollTimer != null;
      _pollTimer?.cancel();
      _pollTimer = null;
      _refreshRequested = false;
      if (!_ranker.isEmpty) {
        _needsSpeedRebaseline = true;
      }
      if (hadTimer || _deltaEpoch != 0) {
        _releaseDeltaSession();
      }
      if (_shouldReclaim) {
        if (!_ranker.isEmpty || state.trackerInfos.isNotEmpty) {
          _reclaimer.schedule(_reclaimUiState);
        }
      } else {
        _reclaimer.cancel();
      }
      return;
    }
    _reclaimer.cancel();
    if (_pollInFlight || _pollTimer != null) {
      return;
    }
    if (immediate) {
      final lastFinishedAt = _lastPollFinishedAt;
      if (state.trackerInfos.isNotEmpty && lastFinishedAt != null) {
        final elapsed = _monotonicNow().difference(lastFinishedAt);
        if (elapsed < _pollInterval) {
          _schedulePoll(elapsed: elapsed);
          return;
        }
      }
      unawaited(_runPoll());
      return;
    }
    _schedulePoll();
  }

  void _reclaimUiState() {
    if (!ref.mounted || _shouldPoll || !_shouldReclaim) {
      return;
    }
    _ranker.clear();
    _needsSpeedRebaseline = false;
    _lastPollFinishedAt = null;
    if (state.trackerInfos.isNotEmpty) {
      state = state.copyWith(trackerInfos: const []);
    }
  }

  void _releaseDeltaSession() {
    if (_deltaEpoch == 0) {
      return;
    }
    _deltaEpoch = 0;
    if (_reader != null || !_deltaSupported) {
      return;
    }
    unawaited(
      _core
          .getConnectionsDelta(
            ConnectionsDeltaRequest(sessionId: _sessionId, release: true),
          )
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  @protected
  Duration readClockElapsed() => _clock.elapsed;

  DateTime _monotonicNow() => _clockBase.add(readClockElapsed());

  void _schedulePoll({Duration elapsed = Duration.zero}) {
    _pollTimer?.cancel();
    // Desktop unfocused stays at 1s; _isFocused only gates list animations.
    final remaining = _pollInterval - elapsed;
    final delay = remaining < _minPollDelay
        ? _minPollDelay
        : remaining > _pollInterval
        ? _pollInterval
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
    final pollWatch = Stopwatch()..start();
    try {
      final update = await _fetchUpdate(generation);
      if (update != null && _shouldPoll && generation == _pollGeneration) {
        _lastPollFinishedAt = _monotonicNow();
        _needsSpeedRebaseline = false;
        if (update.changed) {
          state = state.copyWith(trackerInfos: update.trackerInfos);
        }
      }
    } catch (error) {
      commonPrint.log(
        'updateConnections error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      pollWatch.stop();
      _pollInFlight = false;
      final runAgain = _refreshRequested && _shouldPoll;
      _refreshRequested = false;
      if (runAgain) {
        unawaited(_runPoll());
      } else if (_shouldPoll) {
        _schedulePoll(elapsed: pollWatch.elapsed);
      }
    }
  }

  Future<ConnectionRankUpdate?> _fetchUpdate(int generation) async {
    final reader = _reader;
    if (reader != null) {
      final trackerInfos = await reader();
      if (generation != _pollGeneration || !_shouldPoll) {
        return null;
      }
      return _ranker.rankFull(
        trackerInfos,
        _monotonicNow(),
        sortOrder: state.sortOrder,
        rebaseline: _needsSpeedRebaseline,
      );
    }
    if (_deltaSupported) {
      try {
        final delta = await _core.getConnectionsDelta(
          ConnectionsDeltaRequest(
            sessionId: _sessionId,
            epoch: _deltaEpoch,
            full: _deltaEpoch == 0,
          ),
        );
        if (generation != _pollGeneration || !_shouldPoll) {
          return null;
        }
        if (delta == null) {
          commonPrint.log(
            'getConnectionsDelta returned null, resetting delta session',
            logLevel: LogLevel.debug,
          );
          _deltaEpoch = 0;
          return null;
        }
        _deltaEpoch = delta.epoch;
        return _ranker.rankDelta(
          delta,
          _monotonicNow(),
          sortOrder: state.sortOrder,
          rebaseline: _needsSpeedRebaseline,
        );
      } on CoreMethodException catch (error) {
        if (error.code != 'not_implemented') {
          rethrow;
        }
        _deltaSupported = false;
        _deltaEpoch = 0;
      }
    }
    final trackerInfos = await _core.getConnections();
    if (generation != _pollGeneration || !_shouldPoll) {
      return null;
    }
    return _ranker.rankFull(
      trackerInfos,
      _monotonicNow(),
      sortOrder: state.sortOrder,
      rebaseline: _needsSpeedRebaseline,
    );
  }

  void _applySortOrder(ConnectionSortOrder sortOrder) {
    if (state.sortOrder == sortOrder) {
      return;
    }
    final update = _ranker.resort(sortOrder);
    state = state.copyWith(
      sortOrder: sortOrder,
      trackerInfos: update.changed ? update.trackerInfos : state.trackerInfos,
    );
  }
}
