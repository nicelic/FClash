import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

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

typedef _NullarySliceNative = FfiSlice Function();
typedef _NullarySliceDart = FfiSlice Function();

typedef _VoidNative = ffi.Void Function();
typedef _VoidDart = void Function();

typedef _ResetEpNative = ffi.Int64 Function();
typedef _ResetEpDart = int Function();

typedef _ResetTrNative = ffi.Int32 Function(ffi.Int64 nowMillis);
typedef _ResetTrDart = int Function(int nowMillis);

final class RustStatsFfi {
  final RustBufPool _buf;
  final _UnaryIntDart _open;
  final _VoidDart _close;
  final _IngestEpDart _ingestEndpoints;
  final _UnarySliceDart _queryEndpoints;
  final _ResetEpDart _resetEndpoints;
  final _IngestTrDart _ingestTraffic;
  final _NullarySliceDart _queryTraffic;
  final _ResetTrDart _resetTraffic;
  final _UnaryIntDart _importTrafficJson;

  RustStatsFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _open = lib.lookupFunction<_UnaryIntNative, _UnaryIntDart>(
        'flclash_stats_open',
      ),
      _close = lib.lookupFunction<_VoidNative, _VoidDart>('flclash_stats_close'),
      _ingestEndpoints = lib.lookupFunction<_IngestEpNative, _IngestEpDart>(
        'flclash_stats_endpoints_ingest',
      ),
      _queryEndpoints = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_stats_endpoints_query',
          ),
      _resetEndpoints = lib.lookupFunction<_ResetEpNative, _ResetEpDart>(
        'flclash_stats_endpoints_reset',
      ),
      _ingestTraffic = lib.lookupFunction<_IngestTrNative, _IngestTrDart>(
        'flclash_stats_traffic_ingest',
      ),
      _queryTraffic = lib
          .lookupFunction<_NullarySliceNative, _NullarySliceDart>(
            'flclash_stats_traffic_query',
          ),
      _resetTraffic = lib.lookupFunction<_ResetTrNative, _ResetTrDart>(
        'flclash_stats_traffic_reset',
      ),
      _importTrafficJson = lib.lookupFunction<_UnaryIntNative, _UnaryIntDart>(
        'flclash_stats_traffic_import_json',
      );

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

  Map<String, Object?>? queryEndpoints({
    required String processKey,
    required int kind,
    String sort = 'countDesc',
    String filter = '',
    int offset = 0,
    int limit = 100,
    bool windowsCaseInsensitive = false,
  }) {
    final payload = json.encode({
      'processKey': processKey,
      'kind': kind,
      'sort': sort,
      'filter': filter,
      'offset': offset,
      'limit': limit,
      'windowsCaseInsensitive': windowsCaseInsensitive,
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_queryEndpoints(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  int resetEndpoints() => _resetEndpoints();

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

  Map<String, Object?>? queryTraffic() {
    final text = _buf.takeUtf8(_queryTraffic());
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  bool resetTraffic(int nowMillis) => _resetTraffic(nowMillis) == 0;

  int importLegacyTrafficJson(Uint8List rawJson) {
    return _buf.withBytes(
      rawJson,
      (ptr, len) => _importTrafficJson(ptr, len),
    );
  }
}
