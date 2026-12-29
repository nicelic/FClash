import 'dart:math';

import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

class _TrackedEntry {
  TrackerInfo info;
  int upload;
  int download;
  DateTime at;
  int uploadSpeed;
  int downloadSpeed;
  int stamp;

  _TrackedEntry({
    required this.info,
    required this.upload,
    required this.download,
    required this.at,
    required this.uploadSpeed,
    required this.downloadSpeed,
    required this.stamp,
  });
}

final class ConnectionRankUpdate {
  final List<TrackerInfo> trackerInfos;
  final bool changed;

  const ConnectionRankUpdate({
    required this.trackerInfos,
    required this.changed,
  });
}

/// Derives per-connection speed from cumulative snapshots or deltas, reusing
/// unchanged [TrackerInfo] instances so downstream lists and search caches stay
/// stable across ticks.
class TrackerSpeedRanker {
  static const _minSampleGap = Duration(milliseconds: 500);

  final _entries = <String, _TrackedEntry>{};
  final _activeSpeedIds = <String>{};
  final _touchedIds = <String>{};
  final _idleSpeedIds = <String>[];
  List<TrackerInfo>? _lastList;
  ConnectionSortOrder? _lastSortOrder;
  DateTime? _lastDeltaAt;
  int _stamp = 0;

  List<TrackerInfo> get current => _lastList ?? const [];

  bool get isEmpty => _entries.isEmpty;

  void clear() {
    _entries.clear();
    _activeSpeedIds.clear();
    _touchedIds.clear();
    _idleSpeedIds.clear();
    _lastList = null;
    _lastSortOrder = null;
    _lastDeltaAt = null;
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
  }) {
    _stamp++;
    _lastDeltaAt = now;
    final stamp = _stamp;
    var changed = false;

    for (final trackerInfo in trackerInfos) {
      if (_upsertFull(trackerInfo, now, stamp, rebaseline: rebaseline)) {
        changed = true;
      }
    }

    _entries.removeWhere((id, entry) {
      if (entry.stamp == stamp) {
        return false;
      }
      _activeSpeedIds.remove(id);
      changed = true;
      return true;
    });

    if (!changed && _lastSortOrder == sortOrder && _lastList != null) {
      return ConnectionRankUpdate(trackerInfos: _lastList!, changed: false);
    }
    return _publish(sortOrder);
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
      );
    }

    final sampleAt = delta.elapsedUs > 0 && _lastDeltaAt != null
        ? _lastDeltaAt!.add(Duration(microseconds: delta.elapsedUs))
        : now;
    _lastDeltaAt = sampleAt;

    var changed = false;
    final trackTouched = _activeSpeedIds.isNotEmpty && delta.updates.isNotEmpty;
    if (trackTouched) {
      _touchedIds.clear();
    }

    for (final id in delta.closed) {
      if (_entries.remove(id) != null) {
        _activeSpeedIds.remove(id);
        changed = true;
      }
    }

    for (final trackerInfo in delta.added) {
      final normalized =
          (trackerInfo.uploadSpeed == 0 && trackerInfo.downloadSpeed == 0)
          ? trackerInfo
          : trackerInfo.copyWith(uploadSpeed: 0, downloadSpeed: 0);
      _entries[trackerInfo.id] = _TrackedEntry(
        info: normalized,
        upload: trackerInfo.upload,
        download: trackerInfo.download,
        at: sampleAt,
        uploadSpeed: 0,
        downloadSpeed: 0,
        stamp: _stamp,
      );
      _activeSpeedIds.remove(trackerInfo.id);
      changed = true;
    }

    for (final update in delta.updates) {
      final entry = _entries[update.id];
      if (entry == null) {
        continue;
      }
      if (trackTouched) {
        _touchedIds.add(update.id);
      }
      if (_applyCounters(entry, update.upload, update.download, sampleAt)) {
        changed = true;
      }
    }

    if (_activeSpeedIds.isNotEmpty) {
      _idleSpeedIds.clear();
      for (final id in _activeSpeedIds) {
        if (trackTouched && _touchedIds.contains(id)) {
          continue;
        }
        final entry = _entries[id];
        if (entry == null) {
          _idleSpeedIds.add(id);
          continue;
        }
        if (sampleAt.difference(entry.at) < _minSampleGap) {
          continue;
        }
        entry
          ..uploadSpeed = 0
          ..downloadSpeed = 0
          ..at = sampleAt
          ..info = entry.info.copyWith(uploadSpeed: 0, downloadSpeed: 0);
        _idleSpeedIds.add(id);
        changed = true;
      }
      if (_idleSpeedIds.isNotEmpty) {
        _activeSpeedIds.removeAll(_idleSpeedIds);
        _idleSpeedIds.clear();
      }
    }
    if (trackTouched) {
      _touchedIds.clear();
    }

    if (!changed && _lastSortOrder == sortOrder && _lastList != null) {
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

  bool _upsertFull(
    TrackerInfo trackerInfo,
    DateTime now,
    int stamp, {
    bool rebaseline = false,
  }) {
    final previous = _entries[trackerInfo.id];
    if (previous == null) {
      final normalized =
          (trackerInfo.uploadSpeed == 0 && trackerInfo.downloadSpeed == 0)
          ? trackerInfo
          : trackerInfo.copyWith(uploadSpeed: 0, downloadSpeed: 0);
      _entries[trackerInfo.id] = _TrackedEntry(
        info: normalized,
        upload: trackerInfo.upload,
        download: trackerInfo.download,
        at: now,
        uploadSpeed: 0,
        downloadSpeed: 0,
        stamp: stamp,
      );
      _activeSpeedIds.remove(trackerInfo.id);
      return true;
    }

    previous.stamp = stamp;
    var uploadSpeed = previous.uploadSpeed;
    var downloadSpeed = previous.downloadSpeed;
    var at = previous.at;
    // Preserve prior speed on resume instead of averaging over the pause gap.
    if (rebaseline) {
      at = now;
    } else {
      final elapsed = now.difference(previous.at);
      if (elapsed >= _minSampleGap) {
        final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
        uploadSpeed = (max(0, trackerInfo.upload - previous.upload) / seconds)
            .round();
        downloadSpeed =
            (max(0, trackerInfo.download - previous.download) / seconds)
                .round();
        at = now;
      }
    }

    final metadataSame =
        previous.info.start == trackerInfo.start &&
        previous.info.rule == trackerInfo.rule &&
        previous.info.rulePayload == trackerInfo.rulePayload &&
        previous.info.metadata == trackerInfo.metadata &&
        _sameChains(previous.info.chains, trackerInfo.chains);
    final countersSame =
        previous.upload == trackerInfo.upload &&
        previous.download == trackerInfo.download &&
        previous.uploadSpeed == uploadSpeed &&
        previous.downloadSpeed == downloadSpeed;

    previous
      ..upload = trackerInfo.upload
      ..download = trackerInfo.download
      ..at = at
      ..uploadSpeed = uploadSpeed
      ..downloadSpeed = downloadSpeed;
    _syncActiveSpeed(trackerInfo.id, uploadSpeed, downloadSpeed);

    if (metadataSame && countersSame) {
      return false;
    }
    previous.info = trackerInfo.copyWith(
      uploadSpeed: uploadSpeed,
      downloadSpeed: downloadSpeed,
    );
    return true;
  }

  bool _applyCounters(
    _TrackedEntry entry,
    int upload,
    int download,
    DateTime now,
  ) {
    final elapsed = now.difference(entry.at);
    var uploadSpeed = entry.uploadSpeed;
    var downloadSpeed = entry.downloadSpeed;
    var at = entry.at;
    if (elapsed >= _minSampleGap) {
      final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
      uploadSpeed = (max(0, upload - entry.upload) / seconds).round();
      downloadSpeed = (max(0, download - entry.download) / seconds).round();
      at = now;
    }

    final changed =
        entry.upload != upload ||
        entry.download != download ||
        entry.uploadSpeed != uploadSpeed ||
        entry.downloadSpeed != downloadSpeed;
    entry
      ..upload = upload
      ..download = download
      ..at = at
      ..uploadSpeed = uploadSpeed
      ..downloadSpeed = downloadSpeed;
    _syncActiveSpeed(entry.info.id, uploadSpeed, downloadSpeed);
    if (!changed) {
      return false;
    }
    entry.info = entry.info.copyWith(
      upload: upload,
      download: download,
      uploadSpeed: uploadSpeed,
      downloadSpeed: downloadSpeed,
    );
    return true;
  }

  void _syncActiveSpeed(String id, int uploadSpeed, int downloadSpeed) {
    if (uploadSpeed > 0 || downloadSpeed > 0) {
      _activeSpeedIds.add(id);
    } else {
      _activeSpeedIds.remove(id);
    }
  }

  ConnectionRankUpdate _publish(ConnectionSortOrder sortOrder) {
    final ranked = [for (final entry in _entries.values) entry.info];
    if (!_isSorted(ranked, sortOrder)) {
      ranked.sort((a, b) => _compare(a, b, sortOrder));
    }
    final previous = _lastList;
    _lastSortOrder = sortOrder;
    if (previous != null && _sameItems(previous, ranked)) {
      return ConnectionRankUpdate(trackerInfos: previous, changed: false);
    }
    final next = List<TrackerInfo>.unmodifiable(ranked);
    _lastList = next;
    return ConnectionRankUpdate(trackerInfos: next, changed: true);
  }

  bool _isSorted(List<TrackerInfo> items, ConnectionSortOrder sortOrder) {
    for (var i = 1; i < items.length; i++) {
      if (_compare(items[i - 1], items[i], sortOrder) > 0) {
        return false;
      }
    }
    return true;
  }

  bool _sameItems(List<TrackerInfo> a, List<TrackerInfo> b) {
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

  bool _sameChains(List<String> a, List<String> b) {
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

  int _compare(TrackerInfo a, TrackerInfo b, ConnectionSortOrder sortOrder) {
    final primary = switch (sortOrder) {
      ConnectionSortOrder.timeDesc => b.start.compareTo(a.start),
      ConnectionSortOrder.timeAsc => a.start.compareTo(b.start),
      ConnectionSortOrder.speedDesc => _speedOf(b).compareTo(_speedOf(a)),
      ConnectionSortOrder.speedAsc => _speedOf(a).compareTo(_speedOf(b)),
      ConnectionSortOrder.trafficDesc => _trafficOf(b).compareTo(_trafficOf(a)),
      ConnectionSortOrder.trafficAsc => _trafficOf(a).compareTo(_trafficOf(b)),
    };
    if (primary != 0) {
      return primary;
    }
    final traffic = _trafficOf(b).compareTo(_trafficOf(a));
    if (traffic != 0) {
      return traffic;
    }
    final start = b.start.compareTo(a.start);
    return start != 0 ? start : a.id.compareTo(b.id);
  }

  int _speedOf(TrackerInfo trackerInfo) {
    return (trackerInfo.uploadSpeed ?? 0) + (trackerInfo.downloadSpeed ?? 0);
  }

  int _trafficOf(TrackerInfo trackerInfo) {
    return trackerInfo.upload + trackerInfo.download;
  }
}
