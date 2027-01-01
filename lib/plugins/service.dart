import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;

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

  void onServiceDecodedBatch(DecodedCoreEventBatch batch) {
    if (batch.otherEvents.isNotEmpty) {
      onServiceEvents(batch.otherEvents);
    }
  }

  void onServiceStopped() {}
}

class Service {
  static Service? _instance;
  late MethodChannel methodChannel;

  final ObserverList<ServiceListener> _listeners =
      ObserverList<ServiceListener>();
  final FrameDecodeWorker _decodeWorker = FrameDecodeWorker(
    idleTimeout: const Duration(seconds: 90),
  );

  void releaseIdleWorker() {
    _decodeWorker.releaseIdle();
  }

  int _commandRevision = 0;
  int _eventDecodeInFlight = 0;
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
          if (raw is Uint8List) {
            await _handleEventBytes(raw);
          } else if (raw is String && raw.isNotEmpty) {
            final decoded = json.decode(raw);
            if (decoded is Map) {
              final map = decoded is Map<String, Object?>
                  ? decoded
                  : Map<String, Object?>.from(decoded);
              final events = coreEventsFromData(
                CoreMethodCall.fromJson(map).arguments,
              );
              if (events.isNotEmpty) {
                _dispatch(
                  'Core event batch',
                  (listener) => listener.onServiceEvents(events),
                );
              }
            }
          }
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

  Future<Object?> _decodeNativeResponse(
    AndroidRawBuffer raw,
    AndroidCoreFfi ffiBridge,
    CoreMethod method, {
    ProxiesGroupsDecodeParams? groupsParams,
  }) async {
    final decodeKind = groupsParams != null
        ? FrameDecodeKind.proxiesGroups
        : method == CoreMethod.getConnectionsDelta
        ? FrameDecodeKind.connectionsDelta
        : FrameDecodeKind.raw;
    if (groupsParams != null || raw.length >= backgroundDecodeThresholdBytes) {
      return _decodeWorker.decodeNativeBuffer(
        address: raw.address,
        length: raw.length,
        freeFnAddress: raw.freeFnAddress,
        isSizedFree: false,
        kind: decodeKind,
        groupsParams: groupsParams,
      );
    }
    try {
      final view = ffi.Pointer<ffi.Uint8>.fromAddress(
        raw.address,
      ).asTypedList(raw.length);
      if (isBinaryCoreFrame(view)) {
        final kind = binaryFrameKind(view);
        if (kind == binKindTrafficPair) {
          return decodeBinaryTrafficPairFrame(view);
        }
        if (kind == binKindConnDelta) {
          return {
            'id': '${binaryFrameReqId(view)}',
            'result': decodeBinaryConnectionsDeltaPayload(
              view,
              binFrameHeaderSize,
              _utf8JsonDecoder,
            ),
          };
        }
        return _utf8JsonDecoder.convert(
          Uint8List.sublistView(view, binFrameHeaderSize),
        );
      }
      return _utf8JsonDecoder.convert(view);
    } finally {
      ffiBridge.freeBuffer(raw.address);
    }
  }

  Future<CoreMethodResponse?> invokeMethod(
    CoreMethodCall call, {
    ProxiesGroupsDecodeParams? groupsParams,
    Duration? timeout,
  }) async {
    final encoded = _requestEncoder.convert(call);
    final payload = encoded is Uint8List
        ? encoded
        : Uint8List.fromList(encoded);
    final ffiBridge = AndroidCoreFfi.instance;
    final Object? dataJson;
    if (ffiBridge != null) {
      final callHandle = ffiBridge.invokeRawCancellable(payload);
      final raw = timeout == null
          ? await callHandle.future
          : await callHandle.future.timeout(
              timeout,
              onTimeout: () {
                ffiBridge.cancelRaw(callHandle.reqId);
                return null;
              },
            );
      if (raw == null || raw.length <= 0) {
        if (raw != null) {
          ffiBridge.freeBuffer(raw.address);
        }
        return null;
      }
      dataJson = await _decodeNativeResponse(
        raw,
        ffiBridge,
        call.method,
        groupsParams: groupsParams,
      );
    } else {
      final data = await methodChannel.invokeMethod<Uint8List>(
        'invokeMethod',
        payload,
      );
      if (data == null || data.isEmpty) {
        return null;
      }
      dataJson = await _decodeResponse(
        data,
        call.method,
        groupsParams: groupsParams,
      );
    }
    return CoreMethodResponse.fromJson(dataJson as Map<String, dynamic>);
  }

  void _dispatchDecodedEvents(List<CoreEvent> events) {
    if (events.isEmpty) {
      return;
    }
    _dispatch(
      'Core event batch',
      (listener) => listener.onServiceEvents(events),
    );
  }

  void _dispatchDecodedEventResult(Object? decoded) {
    if (decoded is DecodedCoreEventBatch) {
      if (decoded.isEmpty) {
        return;
      }
      _dispatch(
        'Core event batch',
        (listener) => listener.onServiceDecodedBatch(decoded),
      );
      return;
    }
    if (decoded is List<CoreEvent>) {
      _dispatchDecodedEvents(decoded);
    }
  }

  List<CoreEvent> _parseInlineEvents(Uint8List raw) {
    final slice = isBinaryCoreFrame(raw)
        ? Uint8List.sublistView(raw, binFrameHeaderSize)
        : raw;
    final decoded = _utf8JsonDecoder.convert(slice);
    if (decoded is! Map) {
      return const [];
    }
    final map = decoded is Map<String, Object?>
        ? decoded
        : Map<String, Object?>.from(decoded);
    return coreEventsFromData(CoreMethodCall.fromJson(map).arguments);
  }

  Future<void> _handleRawEvent(
    int address,
    int length,
    int freeFnAddress,
  ) async {
    final ffiBridge = AndroidCoreFfi.instance;
    if (address == 0 || length <= 0 || ffiBridge == null) {
      if (address != 0) {
        ffiBridge?.freeBuffer(address);
      }
      return;
    }
    try {
      if (length < backgroundDecodeThresholdBytes &&
          _eventDecodeInFlight == 0) {
        final List<CoreEvent> events;
        try {
          final view = ffi.Pointer<ffi.Uint8>.fromAddress(
            address,
          ).asTypedList(length);
          events = _parseInlineEvents(view);
        } finally {
          ffiBridge.freeBuffer(address);
        }
        _dispatchDecodedEvents(events);
        return;
      }
      _eventDecodeInFlight++;
      try {
        final decoded = await _decodeWorker.decodeNativeBuffer(
          address: address,
          length: length,
          freeFnAddress: freeFnAddress,
          isSizedFree: false,
          kind: FrameDecodeKind.eventBatch,
        );
        _dispatchDecodedEventResult(decoded);
      } finally {
        _eventDecodeInFlight--;
      }
    } catch (error) {
      commonPrint.log(
        'Failed to parse Android event batch: $error',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> _handleEventBytes(Uint8List raw) async {
    if (raw.isEmpty) {
      return;
    }
    try {
      if (raw.length >= backgroundDecodeThresholdBytes ||
          _eventDecodeInFlight > 0) {
        _eventDecodeInFlight++;
        try {
          final decoded = await _decodeWorker.decode(
            raw,
            kind: FrameDecodeKind.eventBatch,
          );
          _dispatchDecodedEventResult(decoded);
        } finally {
          _eventDecodeInFlight--;
        }
        return;
      }
      _dispatchDecodedEvents(_parseInlineEvents(raw));
    } catch (error) {
      commonPrint.log(
        'Failed to parse Android event batch: $error',
        logLevel: LogLevel.error,
      );
    }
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
      ffiBridge.setRawEventListener((address, length, freeFnAddress) {
        unawaited(_handleRawEvent(address, length, freeFnAddress));
      });
    }
    return error;
  }

  Future<String> initForConcord() async {
    return await methodChannel.invokeMethod<String>('initConcord') ?? '';
  }

  Future<KernelKind?> getActiveKernel() async {
    final raw = await methodChannel.invokeMethod<String>('getActiveKernel');
    if (raw == null || raw.isEmpty) {
      return null;
    }
    if (raw == KernelKind.concord.id || raw == KernelKind.mihomo.id) {
      return KernelKind.parse(raw);
    }
    commonPrint.log(
      'Unexpected Android active kernel identifier: $raw',
      logLevel: LogLevel.warning,
    );
    return null;
  }

  Future<bool> resetActiveKernel() async {
    return await methodChannel.invokeMethod<bool>('resetActiveKernel') ?? false;
  }

  Future<bool> restartAppWithKernel(KernelKind kernel) async {
    return await methodChannel.invokeMethod<bool>(
          'restartAppWithKernel',
          kernel.id,
        ) ??
        false;
  }

  Future<String> syncState(SharedState state) async {
    return await methodChannel.invokeMethod<String>(
          'syncState',
          json.encode(state),
        ) ??
        '';
  }

  Future<bool> shutdown() async {
    if (KernelSelection.active != KernelKind.concord) {
      AndroidCoreFfi.instance?.clearEventListener();
    }
    return await methodChannel.invokeMethod<bool>('shutdown') ?? true;
  }

  Future<DateTime?> getRunTime() async {
    final ms = await methodChannel.invokeMethod<int>('getRunTime') ?? 0;
    if (ms == 0) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<TrafficHistorySnapshot?> getTrafficHistory() async {
    final raw = await methodChannel.invokeMethod<Map<Object?, Object?>>(
      'getTrafficHistory',
    );
    if (raw == null) {
      return null;
    }
    final rawSamples = raw['samples'];
    final samples = <Traffic>[];
    if (rawSamples is List) {
      for (var i = 0; i + 1 < rawSamples.length; i += 2) {
        final up = rawSamples[i];
        final down = rawSamples[i + 1];
        if (up is int && down is int) {
          samples.add(Traffic(up: up, down: down));
        }
      }
    }
    final lastTotalUp = raw['lastTotalUp'];
    final lastTotalDown = raw['lastTotalDown'];
    final ageMillis = raw['ageMillis'];
    final hasBaseline =
        lastTotalUp is int &&
        lastTotalDown is int &&
        lastTotalUp >= 0 &&
        lastTotalDown >= 0 &&
        ageMillis is int &&
        ageMillis >= 0;
    return TrafficHistorySnapshot(
      samples: samples,
      lastTotal: hasBaseline
          ? Traffic(up: lastTotalUp, down: lastTotalDown)
          : null,
      age: hasBaseline ? Duration(milliseconds: ageMillis) : null,
    );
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

class TrafficHistorySnapshot {
  final List<Traffic> samples;
  final Traffic? lastTotal;
  final Duration? age;

  const TrafficHistorySnapshot({
    required this.samples,
    this.lastTotal,
    this.age,
  });
}

Service? get service => system.isAndroid ? Service() : null;
