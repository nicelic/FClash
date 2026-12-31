import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:rust_api/rust_api.dart';

import 'binary_proto.dart';
import 'connection_delta.dart';
import 'event.dart';
import 'method.dart';

final coreFrameDecoder = utf8.decoder.fuse(json.decoder);

const backgroundDecodeThresholdBytes = 16 * 1024;
const _defaultIdleTimeout = Duration(minutes: 5);

enum FrameDecodeKind { raw, connectionsDelta, proxiesGroups, eventBatch }

final class ProxiesGroupsDecodeParams {
  final ProxiesSortType sortType;
  final DelayMap delayMap;
  final Map<String, String> selectedMap;
  final String defaultTestUrl;
  final bool overrideTestUrl;

  const ProxiesGroupsDecodeParams({
    required this.sortType,
    required this.delayMap,
    required this.selectedMap,
    required this.defaultTestUrl,
    this.overrideTestUrl = false,
  });
}

bool looksLikeRpcResponse(Uint8List frame) =>
    looksLikeRpcResponseSync(frame: frame);

String? peekRpcResponseId(Uint8List frame) =>
    peekRpcResponseIdSync(frame: frame);

final class FrameDecodeWorker {
  final void Function(Object? decoded, Object? error)? _onResult;
  final void Function(String reqId, Object error)? _onRequestError;
  final Duration idleTimeout;
  final Map<int, Completer<Object?>?> _waiters = {};
  final Map<int, _PlainFreeDart> _plainFreeCache = {};
  final Map<int, _SizedFreeDart> _sizedFreeCache = {};
  var _nextToken = 0;
  var _closed = false;

  FrameDecodeWorker({
    void Function(Object? decoded, Object? error)? onResult,
    void Function(String reqId, Object error)? onRequestError,
    this.idleTimeout = _defaultIdleTimeout,
  }) : _onResult = onResult,
       _onRequestError = onRequestError;

  bool get hasInFlight => _waiters.isNotEmpty;

  void enqueue(
    Uint8List frame, {
    FrameDecodeKind kind = FrameDecodeKind.raw,
    ProxiesGroupsDecodeParams? groupsParams,
    String? reqId,
  }) {
    if (_closed) {
      return;
    }
    _dispatch(
      frame,
      kind: kind,
      completer: null,
      groupsParams: groupsParams,
      reqId: reqId,
    );
  }

  Future<Object?> decode(
    Uint8List frame, {
    FrameDecodeKind kind = FrameDecodeKind.raw,
    ProxiesGroupsDecodeParams? groupsParams,
  }) {
    if (_closed) {
      return Future.error(StateError('Frame decode worker is closed'));
    }
    final completer = Completer<Object?>();
    _dispatch(
      frame,
      kind: kind,
      completer: completer,
      groupsParams: groupsParams,
    );
    return completer.future;
  }

  void enqueueNativeBuffer({
    required int address,
    required int length,
    int capacity = 0,
    required int freeFnAddress,
    bool isSizedFree = false,
    FrameDecodeKind kind = FrameDecodeKind.raw,
    ProxiesGroupsDecodeParams? groupsParams,
    String? reqId,
  }) {
    final spec = _NativeBufferSpec(
      address: address,
      length: length,
      capacity: capacity,
      freeFnAddress: freeFnAddress,
      isSizedFree: isSizedFree,
    );
    if (_closed) {
      _releaseNativeBuffer(spec, _plainFreeCache, _sizedFreeCache);
      return;
    }
    _dispatchNative(
      spec,
      kind: kind,
      completer: null,
      groupsParams: groupsParams,
      reqId: reqId,
    );
  }

  Future<Object?> decodeNativeBuffer({
    required int address,
    required int length,
    int capacity = 0,
    required int freeFnAddress,
    bool isSizedFree = false,
    FrameDecodeKind kind = FrameDecodeKind.raw,
    ProxiesGroupsDecodeParams? groupsParams,
  }) {
    final spec = _NativeBufferSpec(
      address: address,
      length: length,
      capacity: capacity,
      freeFnAddress: freeFnAddress,
      isSizedFree: isSizedFree,
    );
    if (_closed) {
      _releaseNativeBuffer(spec, _plainFreeCache, _sizedFreeCache);
      return Future.error(StateError('Frame decode worker is closed'));
    }
    final completer = Completer<Object?>();
    _dispatchNative(
      spec,
      kind: kind,
      completer: completer,
      groupsParams: groupsParams,
    );
    return completer.future;
  }

  void _dispatchNative(
    _NativeBufferSpec spec, {
    required FrameDecodeKind kind,
    required Completer<Object?>? completer,
    ProxiesGroupsDecodeParams? groupsParams,
    String? reqId,
  }) {
    final Uint8List bytes;
    try {
      bytes = spec.address == 0 || spec.length <= 0
          ? Uint8List(0)
          : Uint8List.fromList(
              ffi.Pointer<ffi.Uint8>.fromAddress(
                spec.address,
              ).asTypedList(spec.length),
            );
    } finally {
      _releaseNativeBuffer(spec, _plainFreeCache, _sizedFreeCache);
    }
    _dispatch(
      bytes,
      kind: kind,
      completer: completer,
      groupsParams: groupsParams,
      reqId: reqId,
    );
  }

  void _dispatch(
    Uint8List frame, {
    required FrameDecodeKind kind,
    required Completer<Object?>? completer,
    ProxiesGroupsDecodeParams? groupsParams,
    String? reqId,
  }) {
    final token = ++_nextToken;
    _waiters[token] = completer;
    scheduleMicrotask(() {
      if (_closed) {
        return;
      }
      final active = _waiters.remove(token);
      Object? decoded;
      String? error;
      try {
        decoded = _decodeFramePayload(
          frame,
          coreFrameDecoder,
          kind,
          groupsParams,
        );
      } catch (err) {
        error = err.toString();
      }
      if (active != null) {
        if (error != null) {
          active.completeError(FormatException(error));
        } else {
          active.complete(decoded);
        }
      } else if (error != null && reqId != null && _onRequestError != null) {
        _onRequestError(reqId, FormatException(error));
      } else {
        _onResult?.call(decoded, error);
      }
    });
  }

  void releaseIdle() {}

  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    final pending = _waiters.values.toList(growable: false);
    _waiters.clear();
    final error = StateError('Frame decode worker is closed');
    for (final completer in pending) {
      if (completer != null && !completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }
}

typedef _PlainFreeNative = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _PlainFreeDart = void Function(ffi.Pointer<ffi.Void> ptr);
typedef _SizedFreeNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len, ffi.Size cap);
typedef _SizedFreeDart =
    void Function(ffi.Pointer<ffi.Uint8> ptr, int len, int cap);

final class _NativeBufferSpec {
  final int address;
  final int length;
  final int capacity;
  final int freeFnAddress;
  final bool isSizedFree;

  const _NativeBufferSpec({
    required this.address,
    required this.length,
    required this.capacity,
    required this.freeFnAddress,
    required this.isSizedFree,
  });
}

void _releaseNativeBuffer(
  _NativeBufferSpec spec,
  Map<int, _PlainFreeDart> plainCache,
  Map<int, _SizedFreeDart> sizedCache,
) {
  if (spec.address == 0 || spec.freeFnAddress == 0) {
    return;
  }
  if (spec.isSizedFree) {
    if (spec.capacity <= 0) {
      return;
    }
    final freeFn = sizedCache[spec.freeFnAddress] ??=
        ffi.Pointer<ffi.NativeFunction<_SizedFreeNative>>.fromAddress(
          spec.freeFnAddress,
        ).asFunction<_SizedFreeDart>();
    freeFn(
      ffi.Pointer<ffi.Uint8>.fromAddress(spec.address),
      spec.length,
      spec.capacity,
    );
    return;
  }
  final freeFn = plainCache[spec.freeFnAddress] ??=
      ffi.Pointer<ffi.NativeFunction<_PlainFreeNative>>.fromAddress(
        spec.freeFnAddress,
      ).asFunction<_PlainFreeDart>();
  freeFn(ffi.Pointer<ffi.Void>.fromAddress(spec.address));
}

Object? _decodeFramePayload(
  Uint8List bytes,
  Converter<List<int>, Object?> decoder,
  FrameDecodeKind kind,
  ProxiesGroupsDecodeParams? groupsParams,
) {
  Object? decoded;
  if (isBinaryCoreFrame(bytes)) {
    final frameKind = binaryFrameKind(bytes);
    if (frameKind == binKindTrafficPair) {
      return decodeBinaryTrafficPairFrame(bytes);
    }
    if (frameKind == binKindConnDelta) {
      final reqId = binaryFrameReqId(bytes);
      final delta = decodeBinaryConnectionsDeltaPayload(
        bytes,
        binFrameHeaderSize,
        decoder,
      );
      return {'id': '$reqId', 'result': delta};
    }
    final slice = Uint8List.sublistView(bytes, binFrameHeaderSize);
    decoded = decoder.convert(slice);
  } else {
    decoded = decoder.convert(bytes);
  }

  if (decoded is! Map<String, Object?>) {
    return decoded;
  }
  if (kind == FrameDecodeKind.connectionsDelta && decoded['error'] == null) {
    final result = decoded['result'];
    if (result is Map<String, Object?>) {
      decoded['result'] = ConnectionsDelta.fromJson(result);
    }
  } else if (kind == FrameDecodeKind.proxiesGroups &&
      groupsParams != null &&
      decoded['error'] == null) {
    final result = decoded['result'];
    if (result is Map<String, Object?>) {
      final proxiesData = ProxiesData.fromJson(result);
      decoded['result'] = buildGroupsSync(
        ComputeGroupsState(
          proxiesData: proxiesData,
          sortType: groupsParams.sortType,
          delayMap: groupsParams.delayMap,
          selectedMap: groupsParams.selectedMap,
          defaultTestUrl: groupsParams.defaultTestUrl,
          overrideTestUrl: groupsParams.overrideTestUrl,
        ),
      );
    }
  } else if (kind == FrameDecodeKind.eventBatch && decoded['method'] != null) {
    final call = CoreMethodCall.fromJson(decoded);
    return _decodeCoreEventBatch(call.arguments);
  }
  return decoded;
}

DecodedCoreEventBatch _decodeCoreEventBatch(Object? data) {
  final items = data is List ? data : [data];
  final logs = <Log>[];
  final requests = <TrackerInfo>[];
  final delays = <Delay>[];
  final otherEvents = <CoreEvent>[];
  for (final item in items) {
    final event = parseCoreEvent(
      item,
      onError: (error) => debugPrint('Unable to parse Core event: $error'),
    );
    if (event == null) {
      continue;
    }
    try {
      switch (event.type) {
        case CoreEventType.log:
          logs.add(Log.fromJson(event.data));
        case CoreEventType.request:
          requests.add(TrackerInfo.fromJson(event.data));
        case CoreEventType.delay:
          delays.add(Delay.fromJson(event.data));
        default:
          otherEvents.add(event);
      }
    } catch (error) {
      debugPrint('Unable to decode Core event ${event.type.name}: $error');
    }
  }
  return DecodedCoreEventBatch(
    logs: logs,
    requests: requests,
    delays: delays,
    otherEvents: otherEvents,
  );
}
