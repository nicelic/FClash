import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:isolate';
import 'dart:typed_data';

import 'ffi_common.dart';

typedef _UnaryIntNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnaryIntDart = int Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _QueryTrNative = FfiSlice Function(ffi.Uint64 sinceRev);
typedef _QueryTrDart = FfiSlice Function(int sinceRev);

typedef _SetConfigTrNative =
    FfiSlice Function(ffi.Int32 resetDays, ffi.Int64 nowMillis);
typedef _SetConfigTrDart = FfiSlice Function(int resetDays, int nowMillis);

typedef _ResetTrNative = FfiSlice Function(ffi.Int64 nowMillis);
typedef _ResetTrDart = FfiSlice Function(int nowMillis);

typedef _ResetEpNative =
    ffi.Int64 Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _ResetEpDart = int Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _VoidNative = ffi.Void Function();
typedef _VoidDart = void Function();

typedef _OnStatsFrameNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);

final class RustStatsFfi {
  final RustBufPool _buf;
  final _UnaryIntDart _open;
  final _VoidDart _close;
  final _VoidDart _flush;
  final _VoidDart _releaseEndpointsSession;
  final _UnarySliceDart _queryEndpoints;
  final _ResetEpDart _resetEndpoints;
  final _QueryTrDart _queryTraffic;
  final _SetConfigTrDart _setTrafficConfig;
  final _ResetTrDart _resetTraffic;
  final void Function(ffi.Pointer<ffi.Uint8> ptr, int len) _onStatsFrame;
  final int onStatsFrameAddress;

  RustStatsFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _open = lib.lookupFunction<_UnaryIntNative, _UnaryIntDart>(
        'flclash_stats_open',
      ),
      _close = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_stats_close',
      ),
      _flush = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_stats_flush',
      ),
      _releaseEndpointsSession = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_stats_endpoints_release_session',
      ),
      _queryEndpoints = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_stats_endpoints_query',
      ),
      _resetEndpoints = lib.lookupFunction<_ResetEpNative, _ResetEpDart>(
        'flclash_stats_endpoints_reset',
      ),
      _queryTraffic = lib.lookupFunction<_QueryTrNative, _QueryTrDart>(
        'flclash_stats_traffic_query',
      ),
      _setTrafficConfig = lib
          .lookupFunction<_SetConfigTrNative, _SetConfigTrDart>(
            'flclash_stats_traffic_set_config',
          ),
      _resetTraffic = lib.lookupFunction<_ResetTrNative, _ResetTrDart>(
        'flclash_stats_traffic_reset',
      ),
      _onStatsFrame = lib
          .lookupFunction<
            _OnStatsFrameNative,
            void Function(ffi.Pointer<ffi.Uint8> ptr, int len)
          >('flclash_core_on_stats_frame'),
      onStatsFrameAddress = lib
          .lookup<ffi.NativeFunction<_OnStatsFrameNative>>(
            'flclash_core_on_stats_frame',
          )
          .address;

  static RustStatsFfi? _cached;
  static bool _attempted = false;

  static RustStatsFfi? get maybeInstance {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = RustStatsFfi._(lib);
    } catch (_) {
      _cached = null;
    }
    return _cached;
  }

  static RustStatsFfi get instance {
    final bridge = maybeInstance;
    if (bridge == null) {
      throw StateError('rust_api stats FFI library is unavailable');
    }
    return bridge;
  }

  Isolate? _endpointIsolate;
  ReceivePort? _endpointReplyPort;
  StreamSubscription<Object?>? _endpointReplySub;
  SendPort? _endpointSendPort;
  Future<SendPort?>? _endpointStarting;
  int _endpointReqId = 0;
  final Map<int, Completer<Map<String, Object?>?>> _endpointPending = {};

  bool open(String dbPath) {
    return _buf.withUtf8(dbPath, (ptr, len) => _open(ptr, len) == 0);
  }

  void flush() => _flush();

  void close() {
    releaseEndpointsSession();
    _close();
  }

  void releaseEndpointsSession() {
    _stopEndpointWorker();
    _releaseEndpointsSession();
  }

  Future<Map<String, Object?>?> queryEndpointsSnapshotAsync(
    Map<String, Object?> request,
  ) async {
    final port = await _ensureEndpointWorker();
    if (port == null) {
      return queryEndpointsSnapshot(request);
    }
    final id = ++_endpointReqId;
    final completer = Completer<Map<String, Object?>?>();
    _endpointPending[id] = completer;
    port.send((id, request));
    return completer.future;
  }

  Future<SendPort?> _ensureEndpointWorker() {
    final active = _endpointSendPort;
    if (active != null) {
      return Future.value(active);
    }
    final starting = _endpointStarting;
    if (starting != null) {
      return starting;
    }
    final future = _spawnEndpointWorker();
    _endpointStarting = future;
    return future;
  }

  Future<SendPort?> _spawnEndpointWorker() async {
    final readyPort = ReceivePort();
    final replyPort = ReceivePort();
    try {
      final isolate = await Isolate.spawn<_StatsWorkerInit>(
        _statsEndpointWorkerMain,
        (readyPort.sendPort, replyPort.sendPort),
        debugName: 'fc-stats-reader',
      );
      final sendPort = await readyPort.first as SendPort;
      readyPort.close();
      _endpointIsolate = isolate;
      _endpointReplyPort = replyPort;
      _endpointSendPort = sendPort;
      _endpointReplySub = replyPort.listen((message) {
        if (message is (int, Map<String, Object?>?)) {
          _endpointPending.remove(message.$1)?.complete(message.$2);
        }
      });
      return sendPort;
    } catch (_) {
      readyPort.close();
      replyPort.close();
      return null;
    } finally {
      _endpointStarting = null;
    }
  }

  void _stopEndpointWorker() {
    _endpointStarting = null;
    _endpointSendPort = null;
    _endpointReplySub?.cancel();
    _endpointReplySub = null;
    _endpointReplyPort?.close();
    _endpointReplyPort = null;
    _endpointIsolate?.kill(priority: Isolate.immediate);
    _endpointIsolate = null;
    if (_endpointPending.isNotEmpty) {
      for (final completer in _endpointPending.values) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }
      _endpointPending.clear();
    }
  }

  Map<String, Object?>? queryEndpointsSnapshot(Map<String, Object?> request) {
    final text = _buf.withUtf8(
      json.encode(request),
      (ptr, len) => _buf.takeUtf8(_queryEndpoints(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  bool resetEndpoints(Map<String, Object?> request) {
    return _buf.withUtf8(
      json.encode(request),
      (ptr, len) => _resetEndpoints(ptr, len) >= 0,
    );
  }

  Map<String, Object?>? queryTraffic({int sinceRev = 0}) {
    final text = _buf.takeUtf8(_queryTraffic(sinceRev));
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  Map<String, Object?>? setTrafficConfig(int resetDays, int nowMillis) {
    final text = _buf.takeUtf8(_setTrafficConfig(resetDays, nowMillis));
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  Map<String, Object?>? resetTraffic(int nowMillis) {
    final text = _buf.takeUtf8(_resetTraffic(nowMillis));
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  void ingestStatsJson(Map<String, Object?> payload) {
    final body = utf8.encode(json.encode(payload));
    final frame = Uint8List(8 + body.length);
    frame[0] = 0xF1;
    frame[1] = 1;
    frame[2] = 6;
    frame.setRange(8, 8 + body.length, body);
    _buf.withBytes(frame, (ptr, len) => _onStatsFrame(ptr, len));
  }
}

typedef _StatsWorkerInit = (SendPort ready, SendPort replies);

void _statsEndpointWorkerMain(_StatsWorkerInit init) {
  final commands = ReceivePort();
  init.$1.send(commands.sendPort);
  commands.listen((message) {
    if (message is (int, Map<String, Object?>)) {
      final result = RustStatsFfi.maybeInstance?.queryEndpointsSnapshot(
        message.$2,
      );
      init.$2.send((message.$1, result));
    }
  });
}
