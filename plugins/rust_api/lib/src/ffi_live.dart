import 'dart:convert';
import 'dart:ffi' as ffi;

import 'ffi_common.dart';

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _ConnNewNative = ffi.Pointer<ffi.Void> Function();
typedef _ConnNewDart = ffi.Pointer<ffi.Void> Function();

typedef _ConnFreeNative = ffi.Void Function(ffi.Pointer<ffi.Void> handle);

typedef _ConnApplyHandleNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Void> handle,
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Int64 nowUs,
      ffi.Int32 rebaseline,
    );
typedef _ConnApplyHandleDart =
    int Function(
      ffi.Pointer<ffi.Void> handle,
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
      int nowUs,
      int rebaseline,
    );

typedef _ConnRankHandleNative =
    FfiSlice Function(ffi.Pointer<ffi.Void> handle, ffi.Uint8 sortCode);
typedef _ConnRankHandleDart =
    FfiSlice Function(ffi.Pointer<ffi.Void> handle, int sortCode);

typedef _ConnVoidHandleNative = ffi.Void Function(ffi.Pointer<ffi.Void> handle);
typedef _ConnVoidHandleDart = void Function(ffi.Pointer<ffi.Void> handle);

typedef _ConnIsEmptyHandleNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Void> handle);
typedef _ConnIsEmptyHandleDart = int Function(ffi.Pointer<ffi.Void> handle);

final class RustRankedCounter {
  final String id;
  final int upload;
  final int download;
  final int uploadSpeed;
  final int downloadSpeed;

  const RustRankedCounter({
    required this.id,
    required this.upload,
    required this.download,
    required this.uploadSpeed,
    required this.downloadSpeed,
  });
}

final class RustLiveConnHandle implements ffi.Finalizable {
  final RustLiveFfi _ffi;
  final ffi.Pointer<ffi.Void> _ptr;

  RustLiveConnHandle._(this._ffi, this._ptr) {
    _ffi._connFinalizer.attach(this, _ptr, detach: this);
  }

  bool get isEmpty => _ffi._connIsEmptyHandle(_ptr) != 0;

  void clear() => _ffi._connClearHandle(_ptr);

  bool applyDeltaJson(
    String jsonPayload, {
    required int nowUs,
    bool rebaseline = false,
  }) {
    if (jsonPayload.isEmpty) {
      return false;
    }
    return _ffi._buf.withUtf8(
      jsonPayload,
      (ptr, len) =>
          _ffi._connApplyHandle(_ptr, ptr, len, nowUs, rebaseline ? 1 : 0) != 0,
    );
  }

  ({bool changed, List<RustRankedCounter> items}) queryRankedCounters(
    int sortCode,
  ) {
    final text = _ffi._buf.takeUtf8(_ffi._connRankHandle(_ptr, sortCode));
    if (text.isEmpty) {
      return const (changed: false, items: []);
    }
    final decoded = json.decode(text) as Map<String, Object?>;
    final rawItems = decoded['items'];
    final items = <RustRankedCounter>[
      if (rawItems is List)
        for (final entry in rawItems)
          if (entry is Map)
            RustRankedCounter(
              id: entry['id'] as String? ?? '',
              upload: (entry['u'] as num?)?.toInt() ?? 0,
              download: (entry['d'] as num?)?.toInt() ?? 0,
              uploadSpeed: (entry['us'] as num?)?.toInt() ?? 0,
              downloadSpeed: (entry['ds'] as num?)?.toInt() ?? 0,
            ),
    ];
    return (changed: decoded['changed'] == true, items: items);
  }
}

final class RustLiveFfi {
  final RustBufPool _buf;
  final _UnarySliceDart _parseLog;
  final _ConnNewDart _connNew;
  final _ConnApplyHandleDart _connApplyHandle;
  final _ConnRankHandleDart _connRankHandle;
  final _ConnVoidHandleDart _connClearHandle;
  final _ConnIsEmptyHandleDart _connIsEmptyHandle;
  final ffi.NativeFinalizer _connFinalizer;

  RustLiveFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _parseLog = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_live_parse_log',
      ),
      _connNew = lib.lookupFunction<_ConnNewNative, _ConnNewDart>(
        'flclash_live_conn_new',
      ),
      _connApplyHandle = lib
          .lookupFunction<_ConnApplyHandleNative, _ConnApplyHandleDart>(
            'flclash_live_conn_apply_delta_handle',
          ),
      _connRankHandle = lib
          .lookupFunction<_ConnRankHandleNative, _ConnRankHandleDart>(
            'flclash_live_conn_rank_counters_handle',
          ),
      _connClearHandle = lib
          .lookupFunction<_ConnVoidHandleNative, _ConnVoidHandleDart>(
            'flclash_live_conn_clear_handle',
          ),
      _connIsEmptyHandle = lib
          .lookupFunction<_ConnIsEmptyHandleNative, _ConnIsEmptyHandleDart>(
            'flclash_live_conn_is_empty_handle',
          ),
      _connFinalizer = ffi.NativeFinalizer(
        lib
            .lookup<ffi.NativeFunction<_ConnFreeNative>>(
              'flclash_live_conn_free',
            )
            .cast(),
      );

  static RustLiveFfi? _cached;
  static bool _attempted = false;

  static RustLiveFfi? get maybeInstance {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = RustLiveFfi._(lib);
    } catch (_) {
      _cached = null;
    }
    return _cached;
  }

  static RustLiveFfi get instance {
    final bridge = maybeInstance;
    if (bridge == null) {
      throw StateError('rust_api live FFI library is unavailable');
    }
    return bridge;
  }

  RustLiveConnHandle createConnectionRanker() {
    final ptr = _connNew();
    if (ptr == ffi.nullptr) {
      throw StateError('Failed to allocate Rust ConnectionStore');
    }
    return RustLiveConnHandle._(this, ptr);
  }

  Map<String, Object?>? parseLogPayload(String payload) {
    if (payload.isEmpty) {
      return null;
    }
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_parseLog(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }
}
