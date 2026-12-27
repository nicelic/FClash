import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/android_ffi.dart';
import 'package:fl_clash/core/binary_proto.dart';
import 'package:fl_clash/core/decode_worker.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final _requestEncoder = JsonUtf8Encoder();
final _utf8JsonDecoder = utf8.decoder.fuse(json.decoder);

abstract mixin class ServiceListener {
  void onServiceEvent(CoreEvent event) {}

  void onServiceEvents(List<CoreEvent> events) {
    for (final event in events) {
      onServiceEvent(event);
    }
  }

  void onServiceStopped() {}
}

class Service {
  static Service? _instance;
  late MethodChannel methodChannel;

  final ObserverList<ServiceListener> _listeners =
      ObserverList<ServiceListener>();
  final FrameDecodeWorker _decodeWorker = FrameDecodeWorker();

  int _commandRevision = 0;
  bool _startRequested = false;

  factory Service() {
    _instance ??= Service._internal();
    return _instance!;
  }

  Service._internal() {
    methodChannel = const MethodChannel('$packageName/service');
    methodChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'event':
          final raw = call.arguments;
          List<CoreEvent> events;
          if (raw is Uint8List) {
            if (raw.isEmpty) {
              break;
            }
            if (raw.length >= backgroundDecodeThresholdBytes) {
              final decoded = await _decodeWorker.decode(
                raw,
                kind: FrameDecodeKind.eventBatch,
              );
              events = decoded is List<CoreEvent> ? decoded : const [];
            } else {
              final slice = isBinaryCoreFrame(raw)
                  ? Uint8List.sublistView(raw, binFrameHeaderSize)
                  : raw;
              final decoded = _utf8JsonDecoder.convert(slice);
              if (decoded is! Map) {
                break;
              }
              final map = decoded is Map<String, Object?>
                  ? decoded
                  : Map<String, Object?>.from(decoded);
              events = coreEventsFromData(CoreMethodCall.fromJson(map).arguments);
            }
          } else if (raw is String) {
            if (raw.isEmpty) {
              break;
            }
            final decoded = json.decode(raw);
            if (decoded is! Map) {
              break;
            }
            final map = decoded is Map<String, Object?>
                ? decoded
                : Map<String, Object?>.from(decoded);
            events = coreEventsFromData(CoreMethodCall.fromJson(map).arguments);
          } else {
            break;
          }
          if (events.isEmpty) {
            break;
          }
          _dispatch(
            'Core event batch',
            (listener) => listener.onServiceEvents(events),
          );
          break;
        case 'stopped':
          // A report stamped before the newest command no longer describes it.
          if (call.arguments != _commandRevision || !_startRequested) {
            break;
          }
          _startRequested = false;
          _dispatch('stop report', (listener) => listener.onServiceStopped());
          break;
        default:
          throw MissingPluginException();
      }
    });
  }

  Future<Object?> _decodeResponse(
    Uint8List data,
    CoreMethod method, {
    ProxiesGroupsDecodeParams? groupsParams,
  }) async {
    if (isBinaryCoreFrame(data)) {
      final kind = binaryFrameKind(data);
      if (kind == binKindTrafficPair) {
        return decodeBinaryTrafficPairFrame(data);
      }
      if (kind == binKindConnDelta) {
        if (data.length < backgroundDecodeThresholdBytes) {
          return {
            'id': '${binaryFrameReqId(data)}',
            'result': decodeBinaryConnectionsDeltaPayload(
              data,
              binFrameHeaderSize,
              _utf8JsonDecoder,
            ),
          };
        }
        return _decodeWorker.decode(
          data,
          kind: FrameDecodeKind.connectionsDelta,
        );
      }
      if (groupsParams != null) {
        return _decodeWorker.decode(
          data,
          kind: FrameDecodeKind.proxiesGroups,
          groupsParams: groupsParams,
        );
      }
      if (data.length < backgroundDecodeThresholdBytes) {
        return _utf8JsonDecoder.convert(
          Uint8List.sublistView(data, binFrameHeaderSize),
        );
      }
      return _decodeWorker.decode(
        data,
        kind: method == CoreMethod.getConnectionsDelta
            ? FrameDecodeKind.connectionsDelta
            : FrameDecodeKind.raw,
      );
    }
    if (groupsParams != null) {
      return _decodeWorker.decode(
        data,
        kind: FrameDecodeKind.proxiesGroups,
        groupsParams: groupsParams,
      );
    }
    if (data.length < backgroundDecodeThresholdBytes) {
      return _utf8JsonDecoder.convert(data);
    }
    final kind = method == CoreMethod.getConnectionsDelta
        ? FrameDecodeKind.connectionsDelta
        : FrameDecodeKind.raw;
    return _decodeWorker.decode(data, kind: kind);
  }

  Future<CoreMethodResponse?> invokeMethod(
    CoreMethodCall call, {
    ProxiesGroupsDecodeParams? groupsParams,
  }) async {
    final encoded = _requestEncoder.convert(call);
    final payload = encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
    final ffiBridge = AndroidCoreFfi.instance;
    final data = ffiBridge != null
        ? await ffiBridge.invoke(payload)
        : await methodChannel.invokeMethod<Uint8List>('invokeMethod', payload);
    if (data == null || data.isEmpty) {
      return null;
    }
    final dataJson = await _decodeResponse(
      data,
      call.method,
      groupsParams: groupsParams,
    );
    return CoreMethodResponse.fromJson(dataJson as Map<String, dynamic>);
  }

  Future<void> _handleEventBytes(Uint8List raw) async {
    if (raw.isEmpty) {
      return;
    }
    List<CoreEvent> events;
    if (raw.length >= backgroundDecodeThresholdBytes) {
      final decoded = await _decodeWorker.decode(
        raw,
        kind: FrameDecodeKind.eventBatch,
      );
      events = decoded is List<CoreEvent> ? decoded : const [];
    } else {
      final slice = isBinaryCoreFrame(raw)
          ? Uint8List.sublistView(raw, binFrameHeaderSize)
          : raw;
      final decoded = _utf8JsonDecoder.convert(slice);
      if (decoded is! Map) {
        return;
      }
      final map = decoded is Map<String, Object?>
          ? decoded
          : Map<String, Object?>.from(decoded);
      events = coreEventsFromData(CoreMethodCall.fromJson(map).arguments);
    }
    if (events.isEmpty) {
      return;
    }
    _dispatch(
      'Core event batch',
      (listener) => listener.onServiceEvents(events),
    );
  }

  void _dispatch(String label, void Function(ServiceListener) deliver) {
    for (final listener in List.of(_listeners)) {
      try {
        deliver(listener);
      } catch (error) {
        commonPrint.log(
          'Unable to dispatch Android $label: $error',
          logLevel: LogLevel.error,
        );
      }
    }
  }

  Future<bool> start() async {
    _startRequested = true;
    return await methodChannel.invokeMethod<bool>(
          'start',
          ++_commandRevision,
        ) ??
        false;
  }

  Future<bool> stop() async {
    _startRequested = false;
    return await methodChannel.invokeMethod<bool>('stop', ++_commandRevision) ??
        false;
  }

  Future<String> init() async {
    final ffiBridge = AndroidCoreFfi.instance;
    final error =
        await methodChannel.invokeMethod<String>('init', ffiBridge != null) ??
        '';
    if (error.isEmpty && ffiBridge != null) {
      ffiBridge.setEventListener((bytes) {
        unawaited(_handleEventBytes(bytes));
      });
    }
    return error;
  }

  Future<String> syncState(SharedState state) async {
    return await methodChannel.invokeMethod<String>(
          'syncState',
          json.encode(state),
        ) ??
        '';
  }

  Future<bool> shutdown() async {
    AndroidCoreFfi.instance?.clearEventListener();
    return await methodChannel.invokeMethod<bool>('shutdown') ?? true;
  }

  Future<DateTime?> getRunTime() async {
    final ms = await methodChannel.invokeMethod<int>('getRunTime') ?? 0;
    if (ms == 0) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  bool get hasListeners {
    return _listeners.isNotEmpty;
  }

  void addListener(ServiceListener listener) {
    _listeners.add(listener);
  }

  void removeListener(ServiceListener listener) {
    _listeners.remove(listener);
  }
}

Service? get service => system.isAndroid ? Service() : null;
