import 'dart:convert';
import 'dart:ffi' as ffi;

import 'ffi_common.dart';

typedef _UnaryIntNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnaryIntDart = int Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _IngestEpNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Int32 windowsCi,
    );
typedef _IngestEpDart =
    int Function(ffi.Pointer<ffi.Uint8> ptr, int len, int windowsCi);

typedef _IngestTrNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Int64 nowMillis,
      ffi.Int32 windowsCi,
    );
typedef _IngestTrDart =
    int Function(
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
      int nowMillis,
      int windowsCi,
    );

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
  final _IngestEpDart _ingestEndpoints;
  final _UnarySliceDart _queryEndpoints;
  final _ResetEpDart _resetEndpoints;
  final _IngestTrDart _ingestTraffic;
  final _QueryTrDart _queryTraffic;
  final _SetConfigTrDart _setTrafficConfig;
  final _ResetTrDart _resetTraffic;
  final int onStatsFrameAddress;

  RustStatsFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _open = lib.lookupFunction<_UnaryIntNative, _UnaryIntDart>(
        'flclash_stats_open',
      ),
      _close = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_stats_close',
      ),
      _ingestEndpoints = lib.lookupFunction<_IngestEpNative, _IngestEpDart>(
        'flclash_stats_endpoints_ingest',
      ),
      _queryEndpoints = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_stats_endpoints_query',
      ),
      _resetEndpoints = lib.lookupFunction<_ResetEpNative, _ResetEpDart>(
        'flclash_stats_endpoints_reset',
      ),
      _ingestTraffic = lib.lookupFunction<_IngestTrNative, _IngestTrDart>(
        'flclash_stats_traffic_ingest',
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

  bool open(String dbPath) {
    return _buf.withUtf8(dbPath, (ptr, len) => _open(ptr, len) == 0);
  }

  void close() => _close();

  int ingestEndpoints(
    List<Map<String, Object?>> deltas, {
    bool windowsCaseInsensitive = false,
  }) {
    if (deltas.isEmpty) {
      return 0;
    }
    return _buf.withUtf8(
      json.encode(deltas),
      (ptr, len) => _ingestEndpoints(ptr, len, windowsCaseInsensitive ? 1 : 0),
    );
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

  int ingestTraffic(
    List<Map<String, Object?>> deltas, {
    required int nowMillis,
    bool windowsCaseInsensitive = false,
  }) {
    if (deltas.isEmpty) {
      return 0;
    }
    return _buf.withUtf8(
      json.encode(deltas),
      (ptr, len) =>
          _ingestTraffic(ptr, len, nowMillis, windowsCaseInsensitive ? 1 : 0),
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
}
