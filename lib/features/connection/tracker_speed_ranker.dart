import 'dart:math';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

class _SpeedSample {
  final int upload;
  final int download;
  final DateTime at;
  final int uploadSpeed;
  final int downloadSpeed;

  const _SpeedSample({
    required this.upload,
    required this.download,
    required this.at,
    required this.uploadSpeed,
    required this.downloadSpeed,
  });
}

/// Derives per-connection speed from successive cumulative snapshots and
/// applies the shared connection sort order to the resulting rows.
class TrackerSpeedRanker {
  static const _minSampleGap = Duration(milliseconds: 500);

  final _samples = <String, _SpeedSample>{};

  List<TrackerInfo> rank(
    List<TrackerInfo> trackerInfos,
    DateTime now, {
    ConnectionSortOrder sortOrder = ConnectionSortOrder.timeDesc,
  }) {
    final samples = <String, _SpeedSample>{
      for (final trackerInfo in trackerInfos)
        trackerInfo.id: _sample(trackerInfo, now),
    };
    _samples
      ..clear()
      ..addAll(samples);

    final ranked = [
      for (final trackerInfo in trackerInfos)
        trackerInfo.copyWith(
          uploadSpeed: samples[trackerInfo.id]!.uploadSpeed,
          downloadSpeed: samples[trackerInfo.id]!.downloadSpeed,
        ),
    ];
    ranked.sort((a, b) => _compare(a, b, sortOrder));
    return ranked;
  }

  int _compare(
    TrackerInfo a,
    TrackerInfo b,
    ConnectionSortOrder sortOrder,
  ) {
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

  _SpeedSample _sample(TrackerInfo trackerInfo, DateTime now) {
    final previous = _samples[trackerInfo.id];
    if (previous == null) {
      return _SpeedSample(
        upload: trackerInfo.upload,
        download: trackerInfo.download,
        at: now,
        uploadSpeed: 0,
        downloadSpeed: 0,
      );
    }
    final elapsed = now.difference(previous.at);
    if (elapsed < _minSampleGap) {
      return previous;
    }
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final uploadSpeed = max(0, trackerInfo.upload - previous.upload) / seconds;
    final downloadSpeed =
        max(0, trackerInfo.download - previous.download) / seconds;
    return _SpeedSample(
      upload: trackerInfo.upload,
      download: trackerInfo.download,
      at: now,
      uploadSpeed: uploadSpeed.round(),
      downloadSpeed: downloadSpeed.round(),
    );
  }
}
