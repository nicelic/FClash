import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

final class DecodedCoreEventBatch {
  final List<Log> logs;
  final List<TrackerInfo> requests;
  final List<DnsQuery> dnsQueries;
  final List<Delay> delays;
  final List<CoreEvent> otherEvents;

  const DecodedCoreEventBatch({
    this.logs = const [],
    this.requests = const [],
    this.dnsQueries = const [],
    this.delays = const [],
    this.otherEvents = const [],
  });

  bool get isEmpty =>
      logs.isEmpty &&
      requests.isEmpty &&
      dnsQueries.isEmpty &&
      delays.isEmpty &&
      otherEvents.isEmpty;
}

List<CoreEvent> coreEventsFromData(Object? data) {
  final items = data is List ? data : [data];
  final events = <CoreEvent>[];
  for (final item in items) {
    if (item is! Map) {
      continue;
    }
    try {
      final map = item is Map<String, Object?>
          ? item
          : Map<String, Object?>.from(item);
      events.add(CoreEvent.fromJson(map));
    } catch (error) {
      commonPrint.log(
        'Unable to parse Core event: $error',
        logLevel: LogLevel.error,
      );
    }
  }
  return events;
}

abstract mixin class CoreEventListener {
  void onLog(Log log) {}

  void onLogBatch(List<Log> logs) {
    for (final log in logs) {
      onLog(log);
    }
  }

  void onDelay(Delay delay) {}

  void onRequest(TrackerInfo connection) {}

  void onRequestBatch(List<TrackerInfo> requests) {
    for (final request in requests) {
      onRequest(request);
    }
  }

  void onDns(DnsQuery dnsQuery) {}

  void onDnsBatch(List<DnsQuery> queries) {
    for (final query in queries) {
      onDns(query);
    }
  }

  void onLoaded(String providerName) {}

  void onCrash(String message) {}

  void onGeoUpdate(
    String geoType,
    bool updating,
    bool skipped,
    String? error,
  ) {}

  void onRouteChanged(RouteSnapshot snapshot) {}

  void onDialerLoop(String proxyName) {}
}

class CoreEventManager {
  final _controller = StreamController<Object>();

  CoreEventManager._() {
    _controller.stream.listen(_onQueued);
  }

  void _onQueued(Object item) {
    if (item is DecodedCoreEventBatch) {
      _dispatchDecodedBatch(item);
    } else if (item is List<CoreEvent>) {
      _dispatchBatch(item);
    } else if (item is CoreEvent) {
      _dispatchEvent(item);
    }
  }

  void _dispatchEvent(CoreEvent event) {
    if (_listeners.isEmpty) {
      return;
    }
    final deliver = _parseDeliverer(event);
    if (deliver == null) {
      return;
    }
    if (_listeners.length == 1) {
      _deliverTo(deliver, _listeners.first, event.type);
      return;
    }
    for (final listener in List<CoreEventListener>.of(_listeners)) {
      _deliverTo(deliver, listener, event.type);
    }
  }

  void _deliverTo(
    void Function(CoreEventListener listener) deliver,
    CoreEventListener listener,
    CoreEventType eventType,
  ) {
    try {
      deliver(listener);
    } catch (error) {
      commonPrint.log(
        'Unable to dispatch Core event ${eventType.name}: $error',
        logLevel: LogLevel.error,
      );
    }
  }

  void Function(CoreEventListener listener)? _parseDeliverer(CoreEvent event) {
    try {
      switch (event.type) {
        case CoreEventType.log:
          final log = Log.fromJson(event.data);
          return (listener) => listener.onLog(log);
        case CoreEventType.delay:
          final delay = Delay.fromJson(event.data);
          return (listener) => listener.onDelay(delay);
        case CoreEventType.request:
          final request = TrackerInfo.fromJson(event.data);
          return (listener) => listener.onRequest(request);
        case CoreEventType.dns:
          final query = DnsQuery.fromJson(event.data);
          return (listener) => listener.onDns(query);
        case CoreEventType.loaded:
          final providerName = event.data;
          return (listener) => listener.onLoaded(providerName);
        case CoreEventType.crash:
          final message = event.data;
          return (listener) => listener.onCrash(message);
        case CoreEventType.geoUpdate:
          final data = event.data as Map<String, dynamic>;
          final geoType = data['type'] as String;
          final updating = data['updating'] as bool;
          final skipped = data['skipped'] as bool? ?? false;
          final error = data['error'] as String?;
          return (listener) =>
              listener.onGeoUpdate(geoType, updating, skipped, error);
        case CoreEventType.routeChanged:
          final rawData = event.data;
          final snapshot = RouteSnapshot.fromJson(
            rawData is Map<String, Object?>
                ? rawData
                : Map<String, Object?>.from(rawData as Map),
          );
          return (listener) => listener.onRouteChanged(snapshot);
        case CoreEventType.dialerLoop:
          final proxyName = event.data as String;
          return (listener) => listener.onDialerLoop(proxyName);
      }
    } catch (error) {
      commonPrint.log(
        'Unable to dispatch Core event ${event.type.name}: $error',
        logLevel: LogLevel.error,
      );
      return null;
    }
  }

  static final CoreEventManager instance = CoreEventManager._();

  final ObserverList<CoreEventListener> _listeners =
      ObserverList<CoreEventListener>();

  bool get hasListeners {
    return _listeners.isNotEmpty;
  }

  void sendEvent(CoreEvent event) {
    _controller.add(event);
  }

  void sendEvents(List<CoreEvent> events) {
    if (events.isEmpty || _listeners.isEmpty) {
      return;
    }
    if (events.length == 1) {
      _controller.add(events.first);
      return;
    }
    _controller.add(events);
  }

  void sendDecodedBatch(DecodedCoreEventBatch batch) {
    if (batch.isEmpty || _listeners.isEmpty) {
      return;
    }
    _controller.add(batch);
  }

  void _fanOutBatch(
    List<CoreEventListener>? listeners,
    CoreEventListener? singleListener,
    CoreEventType type,
    void Function(CoreEventListener listener) deliver,
  ) {
    if (singleListener != null) {
      _deliverTo(deliver, singleListener, type);
      return;
    }
    for (final listener in listeners!) {
      _deliverTo(deliver, listener, type);
    }
  }

  void _dispatchDecodedBatch(DecodedCoreEventBatch batch) {
    if (_listeners.isEmpty) {
      return;
    }
    final listeners = _listeners.length == 1
        ? null
        : List<CoreEventListener>.of(_listeners);
    final singleListener = listeners == null ? _listeners.first : null;
    for (final event in batch.otherEvents) {
      final deliver = _parseDeliverer(event);
      if (deliver != null) {
        _fanOutBatch(listeners, singleListener, event.type, deliver);
      }
    }
    for (final delay in batch.delays) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.delay,
        (listener) => listener.onDelay(delay),
      );
    }
    if (batch.logs.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.log,
        (listener) => listener.onLogBatch(batch.logs),
      );
    }
    if (batch.requests.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.request,
        (listener) => listener.onRequestBatch(batch.requests),
      );
    }
    if (batch.dnsQueries.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.dns,
        (listener) => listener.onDnsBatch(batch.dnsQueries),
      );
    }
  }

  void _dispatchBatch(List<CoreEvent> events) {
    if (_listeners.isEmpty) {
      return;
    }
    final logs = <Log>[];
    final requests = <TrackerInfo>[];
    final dnsQueries = <DnsQuery>[];
    final listeners = _listeners.length == 1
        ? null
        : List<CoreEventListener>.of(_listeners);
    final singleListener = listeners == null ? _listeners.first : null;

    for (final event in events) {
      try {
        switch (event.type) {
          case CoreEventType.log:
            logs.add(Log.fromJson(event.data));
          case CoreEventType.request:
            requests.add(TrackerInfo.fromJson(event.data));
          case CoreEventType.dns:
            dnsQueries.add(DnsQuery.fromJson(event.data));
          default:
            final deliver = _parseDeliverer(event);
            if (deliver != null) {
              _fanOutBatch(listeners, singleListener, event.type, deliver);
            }
        }
      } catch (error) {
        commonPrint.log(
          'Unable to dispatch Core event ${event.type.name}: $error',
          logLevel: LogLevel.error,
        );
      }
    }
    if (logs.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.log,
        (listener) => listener.onLogBatch(logs),
      );
    }
    if (requests.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.request,
        (listener) => listener.onRequestBatch(requests),
      );
    }
    if (dnsQueries.isNotEmpty) {
      _fanOutBatch(
        listeners,
        singleListener,
        CoreEventType.dns,
        (listener) => listener.onDnsBatch(dnsQueries),
      );
    }
  }

  void addListener(CoreEventListener listener) {
    _listeners.add(listener);
  }

  void removeListener(CoreEventListener listener) {
    _listeners.remove(listener);
  }
}

final coreEventManager = CoreEventManager.instance;
