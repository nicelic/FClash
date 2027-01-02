import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:isolate';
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

  ProxiesGroupsDecodeParams _detached() {
    return ProxiesGroupsDecodeParams(
      sortType: sortType,
      delayMap: {
        for (final entry in delayMap.entries)
          entry.key: Map<String, int?>.of(entry.value),
      },
      selectedMap: Map<String, String>.of(selectedMap),
      defaultTestUrl: defaultTestUrl,
      overrideTestUrl: overrideTestUrl,
    );
  }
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
  final Map<int, String?> _requestIds = {};
  final Map<int, _PlainFreeDart> _plainFreeCache = {};
  final Map<int, _SizedFreeDart> _sizedFreeCache = {};
  final List<_WorkerJob> _pendingJobs = [];
  ReceivePort? _receivePort;
  StreamSubscription<Object?>? _portSub;
  Isolate? _isolate;
  SendPort? _workerPort;
  Future<void>? _spawnFuture;
  Timer? _idleTimer;
  var _nextToken = 0;
  var _generation = 0;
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
    _submit(
      bytes: TransferableTypedData.fromList([frame]),
      nativeSpec: null,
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
    _submit(
      bytes: TransferableTypedData.fromList([frame]),
      nativeSpec: null,
      kind: kind,
      completer: completer,
      groupsParams: groupsParams,
      reqId: null,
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
    _submit(
      bytes: null,
      nativeSpec: spec,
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
    _submit(
      bytes: null,
      nativeSpec: spec,
      kind: kind,
      completer: completer,
      groupsParams: groupsParams,
      reqId: null,
    );
    return completer.future;
  }

  void _submit({
    required TransferableTypedData? bytes,
    required _NativeBufferSpec? nativeSpec,
    required FrameDecodeKind kind,
    required Completer<Object?>? completer,
    required ProxiesGroupsDecodeParams? groupsParams,
    required String? reqId,
  }) {
    _idleTimer?.cancel();
    _idleTimer = null;
    final token = ++_nextToken;
    _waiters[token] = completer;
    if (reqId != null) {
      _requestIds[token] = reqId;
    }
    final job = _WorkerJob(
      token: token,
      bytes: bytes,
      nativeSpec: nativeSpec,
      kind: kind,
      groupsParams: groupsParams?._detached(),
    );
    final port = _workerPort;
    if (port != null) {
      port.send(job);
      return;
    }
    _pendingJobs.add(job);
    _spawnFuture ??= _spawnWorker(_generation);
  }

  Future<void> _spawnWorker(int generation) async {
    final receivePort = ReceivePort();
    _receivePort = receivePort;
    final ready = Completer<SendPort>();
    _portSub = receivePort.listen((message) {
      if (!ready.isCompleted && message is SendPort) {
        ready.complete(message);
        return;
      }
      if (message is _WorkerResult) {
        _handleWorkerResult(message);
      }
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<SendPort>(
        _decodeWorkerEntry,
        receivePort.sendPort,
        debugName: 'fc-frame-decode',
      );
      if (_closed || generation != _generation) {
        isolate.kill(priority: Isolate.immediate);
        return;
      }
      _isolate = isolate;
      final workerPort = await ready.future;
      if (_closed || generation != _generation) {
        return;
      }
      _workerPort = workerPort;
      _spawnFuture = null;
      if (_pendingJobs.isNotEmpty) {
        final queued = List<_WorkerJob>.of(_pendingJobs);
        _pendingJobs.clear();
        for (final job in queued) {
          workerPort.send(job);
        }
      }
    } catch (error) {
      isolate?.kill(priority: Isolate.immediate);
      if (generation == _generation) {
        _failPendingAndReset(error);
      }
    }
  }

  void _handleWorkerResult(_WorkerResult message) {
    final completer = _waiters.remove(message.token);
    final reqId = _requestIds.remove(message.token);
    final error = message.error;
    if (completer != null) {
      if (error != null) {
        completer.completeError(FormatException(error));
      } else {
        completer.complete(message.decoded);
      }
    } else if (error != null && reqId != null && _onRequestError != null) {
      _onRequestError(reqId, FormatException(error));
    } else {
      _onResult?.call(message.decoded, error);
    }
    if (!_closed && _waiters.isEmpty) {
      _idleTimer?.cancel();
      _idleTimer = Timer(idleTimeout, releaseIdle);
    }
  }

  void _failPendingAndReset(Object error) {
    final pending = List<_WorkerJob>.of(_pendingJobs);
    _pendingJobs.clear();
    for (final job in pending) {
      final spec = job.nativeSpec;
      if (spec != null) {
        _releaseNativeBuffer(spec, _plainFreeCache, _sizedFreeCache);
      }
      final completer = _waiters.remove(job.token);
      final reqId = _requestIds.remove(job.token);
      if (completer != null && !completer.isCompleted) {
        completer.completeError(error);
      } else if (reqId != null && _onRequestError != null) {
        _onRequestError(reqId, error);
      }
    }
    _shutdownIsolate();
  }

  void releaseIdle() {
    if (_waiters.isNotEmpty || _pendingJobs.isNotEmpty) {
      return;
    }
    _shutdownIsolate();
  }

  void _shutdownIsolate() {
    _generation++;
    _idleTimer?.cancel();
    _idleTimer = null;
    _spawnFuture = null;
    _workerPort?.send(null);
    _workerPort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    unawaited(_portSub?.cancel());
    _portSub = null;
    _receivePort?.close();
    _receivePort = null;
    _plainFreeCache.clear();
    _sizedFreeCache.clear();
  }

  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    final pendingJobs = List<_WorkerJob>.of(_pendingJobs);
    _pendingJobs.clear();
    for (final job in pendingJobs) {
      final spec = job.nativeSpec;
      if (spec != null) {
        _releaseNativeBuffer(spec, _plainFreeCache, _sizedFreeCache);
      }
    }
    final pendingWaiters = _waiters.values.toList(growable: false);
    _waiters.clear();
    _requestIds.clear();
    _shutdownIsolate();
    final error = StateError('Frame decode worker is closed');
    for (final completer in pendingWaiters) {
      if (completer != null && !completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }
}

final class _WorkerJob {
  const _WorkerJob({
    required this.token,
    required this.bytes,
    required this.nativeSpec,
    required this.kind,
    required this.groupsParams,
  });

  final int token;
  final TransferableTypedData? bytes;
  final _NativeBufferSpec? nativeSpec;
  final FrameDecodeKind kind;
  final ProxiesGroupsDecodeParams? groupsParams;
}

final class _WorkerResult {
  const _WorkerResult({
    required this.token,
    required this.decoded,
    required this.error,
  });

  final int token;
  final Object? decoded;
  final String? error;
}

void _decodeWorkerEntry(SendPort replyPort) {
  final commandPort = ReceivePort();
  final decoder = utf8.decoder.fuse(json.decoder);
  final plainFreeCache = <int, _PlainFreeDart>{};
  final sizedFreeCache = <int, _SizedFreeDart>{};
  replyPort.send(commandPort.sendPort);
  commandPort.listen((message) {
    if (message == null) {
      commandPort.close();
      return;
    }
    if (message is! _WorkerJob) {
      return;
    }
    Object? decoded;
    String? error;
    final spec = message.nativeSpec;
    try {
      final Uint8List bytes;
      if (spec != null) {
        bytes = spec.address == 0 || spec.length <= 0
            ? Uint8List(0)
            : ffi.Pointer<ffi.Uint8>.fromAddress(
                spec.address,
              ).asTypedList(spec.length);
      } else {
        bytes = message.bytes?.materialize().asUint8List() ?? Uint8List(0);
      }
      decoded = _decodeFramePayload(
        bytes,
        decoder,
        message.kind,
        message.groupsParams,
      );
    } catch (err) {
      error = err.toString();
    } finally {
      if (spec != null) {
        _releaseNativeBuffer(spec, plainFreeCache, sizedFreeCache);
      }
    }
    replyPort.send(
      _WorkerResult(token: message.token, decoded: decoded, error: error),
    );
  });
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

Map<String, Object?> _decodeTrafficPairPureDart(Uint8List bytes) {
  if (bytes.length < binFrameHeaderSize + 16) {
    throw const FormatException('Truncated binary traffic frame');
  }
  final data = ByteData.sublistView(bytes);
  final reqId = data.getUint32(4, Endian.little);
  final up = data.getInt64(8, Endian.little);
  final down = data.getInt64(16, Endian.little);
  return {
    'id': '$reqId',
    'result': {'up': up, 'down': down},
  };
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
      return _decodeTrafficPairPureDart(bytes);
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
