import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/tracker_speed_ranker.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _tracker(
  String id, {
  int upload = 0,
  int download = 0,
  DateTime? start,
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime.utc(2026),
    metadata: const Metadata(),
    chains: const [],
    rule: 'MATCH',
    rulePayload: '',
  );
}

void main() {
  final t0 = DateTime.utc(2026, 1, 1, 12);
  DateTime at(double seconds) =>
      t0.add(Duration(milliseconds: (seconds * 1000).round()));
  List<String> ids(List<TrackerInfo> trackerInfos) =>
      trackerInfos.map((trackerInfo) => trackerInfo.id).toList();

  test('defaults to newest connections and reports no first-sample speed', () {
    final ranked = TrackerSpeedRanker().rank([
      _tracker('old', start: DateTime.utc(2026, 1)),
      _tracker('new', start: DateTime.utc(2026, 2)),
    ], t0);

    expect(ids(ranked), ['new', 'old']);
    expect(ranked.map((trackerInfo) => trackerInfo.downloadSpeed), [0, 0]);
  });

  test('sorts by cumulative traffic in either direction', () {
    final ranker = TrackerSpeedRanker();
    final connections = [
      _tracker('a', download: 100),
      _tracker('b', upload: 300, download: 300),
    ];

    expect(
      ids(
        ranker.rank(
          connections,
          t0,
          sortOrder: ConnectionSortOrder.trafficDesc,
        ),
      ),
      ['b', 'a'],
    );
    expect(
      ids(
        ranker.rank(connections, t0, sortOrder: ConnectionSortOrder.trafficAsc),
      ),
      ['a', 'b'],
    );
  });

  test('derives speed from the delta over the elapsed time', () {
    final ranker = TrackerSpeedRanker();
    ranker.rank([_tracker('a', upload: 100, download: 1000)], t0);

    final ranked = ranker.rank(
      [_tracker('a', upload: 1100, download: 5000)],
      at(2),
      sortOrder: ConnectionSortOrder.speedDesc,
    );

    expect(ranked.single.uploadSpeed, 500);
    expect(ranked.single.downloadSpeed, 2000);
  });

  test('puts the fastest active connection first', () {
    final ranker = TrackerSpeedRanker();
    ranker.rank([_tracker('idle', download: 1 << 30), _tracker('active')], t0);

    final ranked = ranker.rank(
      [_tracker('idle', download: 1 << 30), _tracker('active', download: 4096)],
      at(1),
      sortOrder: ConnectionSortOrder.speedDesc,
    );

    expect(ids(ranked), ['active', 'idle']);
  });

  test('ignores a sample taken too soon after the previous one', () {
    final ranker = TrackerSpeedRanker();
    ranker.rank([_tracker('a')], t0);
    ranker.rank([_tracker('a', download: 1000)], at(1));

    final ranked = ranker.rank([_tracker('a', download: 1100)], at(1.05));

    expect(ranked.single.downloadSpeed, 1000);
  });
}
