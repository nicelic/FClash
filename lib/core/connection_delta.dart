import 'package:fl_clash/models/models.dart';

final class ConnectionsDeltaRequest {
  final String sessionId;
  final int epoch;
  final bool full;
  final bool release;

  const ConnectionsDeltaRequest({
    required this.sessionId,
    this.epoch = 0,
    this.full = false,
    this.release = false,
  });

  Map<String, Object?> toJson() {
    return {
      'sessionId': sessionId,
      'epoch': epoch,
      'full': full,
      if (release) 'release': true,
    };
  }
}

final class ConnectionCounterDelta {
  final String id;
  final int upload;
  final int download;

  const ConnectionCounterDelta({
    required this.id,
    required this.upload,
    required this.download,
  });

  factory ConnectionCounterDelta.fromJson(Map<String, Object?> json) {
    return ConnectionCounterDelta(
      id: json['id'] as String? ?? '',
      upload: (json['u'] as num?)?.toInt() ?? 0,
      download: (json['d'] as num?)?.toInt() ?? 0,
    );
  }
}

final class ConnectionsDelta {
  final int epoch;
  final bool full;
  final int total;
  final int elapsedUs;
  final List<TrackerInfo> added;
  final List<ConnectionCounterDelta> updates;
  final List<String> closed;

  const ConnectionsDelta({
    this.epoch = 0,
    this.full = false,
    this.total = 0,
    this.elapsedUs = 0,
    this.added = const [],
    this.updates = const [],
    this.closed = const [],
  });

  factory ConnectionsDelta.fromJson(Map<String, Object?> json) {
    final rawAdded = json['added'];
    final rawUpdates = json['updates'];
    final rawClosed = json['closed'];
    return ConnectionsDelta(
      epoch: (json['epoch'] as num?)?.toInt() ?? 0,
      full: json['full'] as bool? ?? false,
      total: (json['total'] as num?)?.toInt() ?? 0,
      elapsedUs: (json['elapsedUs'] as num?)?.toInt() ?? 0,
      added: rawAdded is List
          ? [
              for (final item in rawAdded)
                if (item is Map<String, Object?>)
                  TrackerInfo.fromJson(item)
                else if (item is Map)
                  TrackerInfo.fromJson(Map<String, Object?>.from(item)),
            ]
          : const [],
      updates: rawUpdates is List
          ? [
              for (final item in rawUpdates)
                if (item is Map<String, Object?>)
                  ConnectionCounterDelta.fromJson(item)
                else if (item is Map)
                  ConnectionCounterDelta.fromJson(
                    Map<String, Object?>.from(item),
                  ),
            ]
          : const [],
      closed: rawClosed is List
          ? [
              for (final item in rawClosed)
                if (item is String) item,
            ]
          : const [],
    );
  }
}
