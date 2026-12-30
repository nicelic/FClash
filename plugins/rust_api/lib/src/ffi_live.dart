import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'ffi_common.dart';

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _ApplyDeltaNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Int64 nowUs,
      ffi.Int32 rebaseline,
    );
typedef _ApplyDeltaDart =
    int Function(
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
      int nowUs,
      int rebaseline,
    );

typedef _VoidNative = ffi.Void Function();
typedef _VoidDart = void Function();

typedef _Int0Native = ffi.Int32 Function();
typedef _Int0Dart = int Function();

typedef _SetFlagNative = ffi.Void Function(ffi.Int32 enabled);
typedef _SetFlagDart = void Function(int enabled);

typedef _BindAndroidNative =
    ffi.Void Function(
      ffi.IntPtr invoke,
      ffi.IntPtr setEvent,
      ffi.IntPtr freeFn,
    );
typedef _BindAndroidDart = void Function(int invoke, int setEvent, int freeFn);

final class RustLiveFfi {
  final RustBufPool _buf;
  final _UnarySliceDart _parseLog;
  final _ApplyDeltaDart _applyDelta;
  final _UnarySliceDart _queryConnections;
  final _VoidDart _clearConnections;
  final _SetFlagDart _setConnObserver;
  final _BindAndroidDart _bindAndroid;
  final _VoidDart _unbindAndroid;
  final _Int0Dart _androidIsBound;

  RustLiveFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _parseLog = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_live_parse_log',
      ),
      _applyDelta = lib.lookupFunction<_ApplyDeltaNative, _ApplyDeltaDart>(
        'flclash_live_conn_apply_delta',
      ),
      _queryConnections = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_live_conn_query',
          ),
      _clearConnections = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_live_conn_clear',
      ),
      _setConnObserver = lib.lookupFunction<_SetFlagNative, _SetFlagDart>(
        'flclash_live_conn_set_observer',
      ),
      _bindAndroid = lib.lookupFunction<_BindAndroidNative, _BindAndroidDart>(
        'flclash_core_bind_android',
      ),
      _unbindAndroid = lib.lookupFunction<_VoidNative, _VoidDart>(
        'flclash_core_unbind_android',
      ),
      _androidIsBound = lib.lookupFunction<_Int0Native, _Int0Dart>(
        'flclash_core_android_is_bound',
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

  bool get isAndroidCoreBound => _androidIsBound() != 0;

  void bindAndroidCore({
    required int invokeAddress,
    required int setEventAddress,
    required int freeAddress,
  }) {
    _bindAndroid(invokeAddress, setEventAddress, freeAddress);
  }

  void unbindAndroidCore() => _unbindAndroid();

  void setConnectionObserver(bool enabled) => _setConnObserver(enabled ? 1 : 0);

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

  bool applyConnectionsDelta(
    Uint8List frameOrJson, {
    required int nowUs,
    bool rebaseline = false,
  }) {
    if (frameOrJson.isEmpty) {
      return false;
    }
    return _buf.withBytes(
      frameOrJson,
      (ptr, len) => _applyDelta(ptr, len, nowUs, rebaseline ? 1 : 0) != 0,
    );
  }

  Map<String, Object?>? queryConnections({
    String sort = 'timeDesc',
    String query = '',
    int offset = 0,
    int limit = 100,
  }) {
    final payload = json.encode({
      'sort': sort,
      'query': query,
      'offset': offset,
      'limit': limit,
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_queryConnections(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  void clearConnections() => _clearConnections();
}
