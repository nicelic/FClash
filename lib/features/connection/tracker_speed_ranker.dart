import 'dart:convert';

import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

final class ConnectionRankUpdate {
  final List<TrackerInfo> trackerInfos;
  final bool changed;

  const ConnectionRankUpdate({
    required this.trackerInfos,
    required this.changed,
  });
}

/// Delegates speed derivation, idle decay, epoch handling, and sorting to a
/// per-instance Rust [ConnectionStore], while reusing unchanged [TrackerInfo]
/// references so downstream lists and search caches remain stable.
class TrackerSpeedRanker {
  final RustLiveConnHandle _handle = RustLiveFfi.instance
      .createConnectionRanker();
  final Map<String, TrackerInfo> _infoById = {};
  List<TrackerInfo>? _lastList;
  ConnectionSortOrder? _lastSortOrder;

  List<TrackerInfo> get current => _lastList ?? const [];

  bool get isEmpty => _handle.isEmpty;

  void clear() {
    _handle.clear();
    _infoById.clear();
    _lastList = null;
    _lastSortOrder = null;
  }

  List<TrackerInfo> rank(
    List<TrackerInfo> trackerInfos,
    DateTime now, {
    ConnectionSortOrder sortOrder = ConnectionSortOrder.timeDesc,
  }) {
    return rankFull(trackerInfos, now, sortOrder: sortOrder).trackerInfos;
  }

  ConnectionRankUpdate rankFull(
    List<TrackerInfo> trackerInfos,
    DateTime now, {
    ConnectionSortOrder sortOrder = ConnectionSortOrder.timeDesc,
    bool rebaseline = false,
    int epoch = 0,
  }) {
    var localMetaChanged = false;
    final added = <Map<String, Object?>>[];
    final presentIds = <String>{};
    for (final info in trackerInfos) {
      presentIds.add(info.id);
      final prev = _infoById[info.id];
      if (prev == null) {
        final normalized = (info.uploadSpeed == 0 && info.downloadSpeed == 0)
            ? info
            : info.copyWith(uploadSpeed: 0, downloadSpeed: 0);
        _infoById[info.id] = normalized;
        localMetaChanged = true;
      } else if (!_sameMetadata(prev, info)) {
        _infoById[info.id] = info.copyWith(
          uploadSpeed: prev.uploadSpeed,
          downloadSpeed: prev.downloadSpeed,
        );
        localMetaChanged = true;
      }
      added.add(_encodeItem(info));
    }
    if (_infoById.length != presentIds.length) {
      _infoById.removeWhere((id, _) => !presentIds.contains(id));
      localMetaChanged = true;
    }

    final payload = json.encode({
      if (epoch != 0) 'epoch': epoch,
      'full': true,
      'added': added,
    });
    final rustChanged = _handle.applyDeltaJson(
      payload,
      nowUs: now.microsecondsSinceEpoch,
      rebaseline: rebaseline,
    );
    if (!rustChanged &&
        !localMetaChanged &&
        _lastSortOrder == sortOrder &&
        _lastList != null) {
      return ConnectionRankUpdate(trackerInfos: _lastList!, changed: false);
    }
    return _publish(sortOrder, forceChanged: localMetaChanged);
  }

  ConnectionRankUpdate rankDelta(
    ConnectionsDelta delta,
    DateTime now, {
    ConnectionSortOrder sortOrder = ConnectionSortOrder.timeDesc,
    bool rebaseline = false,
  }) {
    if (delta.full) {
      return rankFull(
        delta.added,
        now,
        sortOrder: sortOrder,
        rebaseline: rebaseline,
        epoch: delta.epoch,
      );
    }

    for (final id in delta.closed) {
      _infoById.remove(id);
    }
    for (final info in delta.added) {
      final normalized = (info.uploadSpeed == 0 && info.downloadSpeed == 0)
          ? info
          : info.copyWith(uploadSpeed: 0, downloadSpeed: 0);
      _infoById[info.id] = normalized;
    }
    final bool rustChanged;
    if (delta.added.isEmpty && !rebaseline) {
      rustChanged = _handle.applyCounterDeltaBinary(
        epoch: delta.epoch,
        elapsedUs: delta.elapsedUs,
        updates: [
          for (final upd in delta.updates)
            (id: upd.id, upload: upd.upload, download: upd.download),
        ],
        closed: delta.closed,
        nowUs: now.microsecondsSinceEpoch,
      );
    } else {
      final payload = json.encode({
        'epoch': delta.epoch,
        'full': false,
        'elapsedUs': delta.elapsedUs,
        'added': [for (final item in delta.added) _encodeItem(item)],
        'updates': [
          for (final upd in delta.updates)
            {'id': upd.id, 'upload': upd.upload, 'download': upd.download},
        ],
        'closed': delta.closed,
      });
      rustChanged = _handle.applyDeltaJson(
        payload,
        nowUs: now.microsecondsSinceEpoch,
        rebaseline: rebaseline,
      );
    }
    if (!rustChanged && _lastSortOrder == sortOrder && _lastList != null) {
      return ConnectionRankUpdate(trackerInfos: _lastList!, changed: false);
    }
    return _publish(sortOrder);
  }

  ConnectionRankUpdate resort(ConnectionSortOrder sortOrder) {
    if (_lastSortOrder == sortOrder && _lastList != null) {
      return ConnectionRankUpdate(trackerInfos: _lastList!, changed: false);
    }
    return _publish(sortOrder);
  }

  ConnectionRankUpdate _publish(
    ConnectionSortOrder sortOrder, {
    bool forceChanged = false,
  }) {
    final res = _handle.queryRankedCounters(_sortCode(sortOrder));
    final ranked = <TrackerInfo>[];
    final seen = <String>{};
    for (final row in res.items) {
      final prev = _infoById[row.id];
      if (prev == null) {
        continue;
      }
      seen.add(row.id);
      if (prev.upload == row.upload &&
          prev.download == row.download &&
          (prev.uploadSpeed ?? 0) == row.uploadSpeed &&
          (prev.downloadSpeed ?? 0) == row.downloadSpeed) {
        ranked.add(prev);
      } else {
        final updated = prev.copyWith(
          upload: row.upload,
          download: row.download,
          uploadSpeed: row.uploadSpeed,
          downloadSpeed: row.downloadSpeed,
        );
        _infoById[row.id] = updated;
        ranked.add(updated);
      }
    }
    if (_infoById.length != seen.length) {
      _infoById.removeWhere((id, _) => !seen.contains(id));
    }
    final previous = _lastList;
    _lastSortOrder = sortOrder;
    if (!forceChanged && previous != null && _sameItems(previous, ranked)) {
      return ConnectionRankUpdate(trackerInfos: previous, changed: false);
    }
    final next = List<TrackerInfo>.unmodifiable(ranked);
    _lastList = next;
    return ConnectionRankUpdate(trackerInfos: next, changed: true);
  }

  static Map<String, Object?> _encodeItem(TrackerInfo info) => {
    'id': info.id,
    'upload': info.upload,
    'download': info.download,
    'start': info.start.toUtc().toIso8601String(),
    'startUs': info.start.microsecondsSinceEpoch,
    'rule': info.rule,
    'rulePayload': info.rulePayload,
  };

  static int _sortCode(ConnectionSortOrder sortOrder) => switch (sortOrder) {
    ConnectionSortOrder.timeDesc => 0,
    ConnectionSortOrder.timeAsc => 1,
    ConnectionSortOrder.speedDesc => 2,
    ConnectionSortOrder.speedAsc => 3,
    ConnectionSortOrder.trafficDesc => 4,
    ConnectionSortOrder.trafficAsc => 5,
  };

  static bool _sameMetadata(TrackerInfo a, TrackerInfo b) {
    return a.start == b.start &&
        a.rule == b.rule &&
        a.rulePayload == b.rulePayload &&
        a.metadata == b.metadata &&
        _sameChains(a.chains, b.chains);
  }

  static bool _sameItems(List<TrackerInfo> a, List<TrackerInfo> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }

  static bool _sameChains(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}
