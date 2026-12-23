import 'dart:async';

import 'package:fl_clash/common/common.dart';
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

final connectionStoreProvider =
    NotifierProvider<ConnectionStore, ConnectionStoreState>(
      ConnectionStore.new,
    );

class ConnectionStoreState {
  final List<TrackerInfo> trackerInfos;
  final ConnectionSortOrder sortOrder;

  const ConnectionStoreState({
    this.trackerInfos = const [],
    this.sortOrder = ConnectionSortOrder.timeDesc,
  });

  ConnectionStoreState copyWith({
    List<TrackerInfo>? trackerInfos,
    ConnectionSortOrder? sortOrder,
  }) {
    return ConnectionStoreState(
      trackerInfos: trackerInfos ?? this.trackerInfos,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

class ConnectionStore extends Notifier<ConnectionStoreState>
    with WidgetsBindingObserver {
  final _ranker = TrackerSpeedRanker();
  final _clients = <Object, bool>{};
  Timer? _pollTimer;
  Future<List<TrackerInfo>> Function()? _reader;
  List<TrackerInfo> _rawTrackerInfos = const [];
  bool _pollInFlight = false;
  bool _isForeground = true;

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  ConnectionStoreState build() {
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _isForeground =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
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
    });
    return ConnectionStoreState(
      sortOrder: ref.read(appSettingProvider).connectionSortOrder,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    _syncPolling(immediate: _isForeground);
  }

  void attach(
    Object client, {
    required bool active,
    Future<List<TrackerInfo>> Function()? reader,
  }) {
    _reader ??= reader;
    _clients[client] = active;
    _syncPolling(immediate: active);
  }

  void setClientActive(Object client, bool active) {
    if (!_clients.containsKey(client)) {
      return;
    }
    _clients[client] = active;
    _syncPolling(immediate: active);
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
    return _isForeground &&
        ref.read(appVisibleProvider) &&
        _clients.values.any((active) => active);
  }

  void _syncPolling({bool immediate = false}) {
    if (!_shouldPoll) {
      _pollTimer?.cancel();
      _pollTimer = null;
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

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer(const Duration(seconds: 1), () {
      _pollTimer = null;
      unawaited(_runPoll());
    });
  }

  Future<void> _runPoll() async {
    if (_pollInFlight || !_shouldPoll) {
      return;
    }
    _pollInFlight = true;
    try {
      final reader = _reader;
      final trackerInfos = reader != null
          ? await reader()
          : await _core.getConnections();
      _rawTrackerInfos = List.unmodifiable(trackerInfos);
      _publishRanked(DateTime.now());
    } catch (error) {
      commonPrint.log(
        'updateConnections error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      _pollInFlight = false;
      if (_shouldPoll) {
        _schedulePoll();
      }
    }
  }

  void _applySortOrder(ConnectionSortOrder sortOrder) {
    if (state.sortOrder == sortOrder) {
      return;
    }
    state = state.copyWith(sortOrder: sortOrder);
    if (_rawTrackerInfos.isNotEmpty) {
      _publishRanked(DateTime.now());
    }
  }

  void _publishRanked(DateTime now) {
    state = state.copyWith(
      trackerInfos: _ranker.rank(
        _rawTrackerInfos,
        now,
        sortOrder: state.sortOrder,
      ),
    );
  }
}
