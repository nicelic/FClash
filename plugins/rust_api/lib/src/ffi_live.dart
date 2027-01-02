import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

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

  bool applyCounterDeltaBinary({
    required int epoch,
    required int elapsedUs,
    required List<({String id, int upload, int download})> updates,
    required List<String> closed,
    required int nowUs,
    bool rebaseline = false,
  }) {
    final encodedUpdates = <(Uint8List, int, int)>[
      for (final u in updates) (utf8.encode(u.id), u.upload, u.download),
    ];
    final encodedClosed = <Uint8List>[for (final id in closed) utf8.encode(id)];
    var totalLen = 8 + 8 + 8 + 4 + 4;
    for (final (idBytes, _, _) in encodedUpdates) {
      totalLen += 4 + idBytes.length + 16;
    }
    for (final idBytes in encodedClosed) {
      totalLen += 4 + idBytes.length;
    }
    final buf = Uint8List(totalLen);
    final bd = ByteData.sublistView(buf);
    buf[0] = 0xF1;
    buf[1] = 1;
    buf[2] = 7;
    var offset = 8;
    bd.setUint64(offset, epoch, Endian.little);
    offset += 8;
    bd.setInt64(offset, elapsedUs, Endian.little);
    offset += 8;
    bd.setUint32(offset, encodedUpdates.length, Endian.little);
    offset += 4;
    for (final (idBytes, up, down) in encodedUpdates) {
      bd.setUint32(offset, idBytes.length, Endian.little);
      offset += 4;
      buf.setRange(offset, offset + idBytes.length, idBytes);
      offset += idBytes.length;
      bd.setInt64(offset, up, Endian.little);
      offset += 8;
      bd.setInt64(offset, down, Endian.little);
      offset += 8;
    }
    bd.setUint32(offset, encodedClosed.length, Endian.little);
    offset += 4;
    for (final idBytes in encodedClosed) {
      bd.setUint32(offset, idBytes.length, Endian.little);
      offset += 4;
      buf.setRange(offset, offset + idBytes.length, idBytes);
      offset += idBytes.length;
    }
    return _ffi._buf.withBytes(
      buf,
      (ptr, len) =>
          _ffi._connApplyHandle(_ptr, ptr, len, nowUs, rebaseline ? 1 : 0) != 0,
    );
  }

  bool applyTrackerDeltaBinary({
    required int epoch,
    required bool full,
    required int elapsedUs,
    required List<({String id, int upload, int download, int startUs})> added,
    required List<({String id, int upload, int download})> updates,
    required List<String> closed,
    required int nowUs,
    bool rebaseline = false,
  }) {
    final encodedAdded = <(Uint8List, int, int, int)>[
      for (final a in added)
        (utf8.encode(a.id), a.upload, a.download, a.startUs),
    ];
    final encodedUpdates = <(Uint8List, int, int)>[
      for (final u in updates) (utf8.encode(u.id), u.upload, u.download),
    ];
    final encodedClosed = <Uint8List>[for (final id in closed) utf8.encode(id)];
    var totalLen = 8 + 8 + 8 + 4 + 4 + 4;
    for (final (idBytes, _, _, _) in encodedAdded) {
      totalLen += 4 + idBytes.length + 24;
    }
    for (final (idBytes, _, _) in encodedUpdates) {
      totalLen += 4 + idBytes.length + 16;
    }
    for (final idBytes in encodedClosed) {
      totalLen += 4 + idBytes.length;
    }
    final buf = Uint8List(totalLen);
    final bd = ByteData.sublistView(buf);
    buf[0] = 0xF1;
    buf[1] = 1;
    buf[2] = 8;
    buf[3] = full ? 1 : 0;
    var offset = 8;
    bd.setUint64(offset, epoch, Endian.little);
    offset += 8;
    bd.setInt64(offset, elapsedUs, Endian.little);
    offset += 8;
    bd.setUint32(offset, encodedAdded.length, Endian.little);
    offset += 4;
    for (final (idBytes, up, down, startUs) in encodedAdded) {
      bd.setUint32(offset, idBytes.length, Endian.little);
      offset += 4;
      buf.setRange(offset, offset + idBytes.length, idBytes);
      offset += idBytes.length;
      bd.setInt64(offset, up, Endian.little);
      offset += 8;
      bd.setInt64(offset, down, Endian.little);
      offset += 8;
      bd.setInt64(offset, startUs, Endian.little);
      offset += 8;
    }
    bd.setUint32(offset, encodedUpdates.length, Endian.little);
    offset += 4;
    for (final (idBytes, up, down) in encodedUpdates) {
      bd.setUint32(offset, idBytes.length, Endian.little);
      offset += 4;
      buf.setRange(offset, offset + idBytes.length, idBytes);
      offset += idBytes.length;
      bd.setInt64(offset, up, Endian.little);
      offset += 8;
      bd.setInt64(offset, down, Endian.little);
      offset += 8;
    }
    bd.setUint32(offset, encodedClosed.length, Endian.little);
    offset += 4;
    for (final idBytes in encodedClosed) {
      bd.setUint32(offset, idBytes.length, Endian.little);
      offset += 4;
      buf.setRange(offset, offset + idBytes.length, idBytes);
      offset += idBytes.length;
    }
    return _ffi._buf.withBytes(
      buf,
      (ptr, len) =>
          _ffi._connApplyHandle(_ptr, ptr, len, nowUs, rebaseline ? 1 : 0) != 0,
    );
  }

  ({bool changed, List<RustRankedCounter> items}) queryRankedCounters(
    int sortCode,
  ) {
    final bytes = _ffi._buf.takeBytes(_ffi._connRankBinHandle(_ptr, sortCode));
    if (bytes.length < 5) {
      return const (changed: false, items: []);
    }
    final bd = ByteData.sublistView(bytes);
    final changed = bytes[0] != 0;
    final count = bd.getUint32(1, Endian.little);
    var offset = 5;
    final items = <RustRankedCounter>[];
    for (var i = 0; i < count; i++) {
      if (offset + 4 > bytes.length) {
        break;
      }
      final idLen = bd.getUint32(offset, Endian.little);
      offset += 4;
      if (offset + idLen + 32 > bytes.length) {
        break;
      }
      final id = utf8.decode(
        Uint8List.sublistView(bytes, offset, offset + idLen),
      );
      offset += idLen;
      final upload = bd.getInt64(offset, Endian.little);
      offset += 8;
      final download = bd.getInt64(offset, Endian.little);
      offset += 8;
      final uploadSpeed = bd.getInt64(offset, Endian.little);
      offset += 8;
      final downloadSpeed = bd.getInt64(offset, Endian.little);
      offset += 8;
      items.add(
        RustRankedCounter(
          id: id,
          upload: upload,
          download: download,
          uploadSpeed: uploadSpeed,
          downloadSpeed: downloadSpeed,
        ),
      );
    }
    return (changed: changed, items: items);
  }
}

final class RustLiveFfi {
  final RustBufPool _buf;
  final _UnarySliceDart _parseLog;
  final _ConnNewDart _connNew;
  final _ConnApplyHandleDart _connApplyHandle;
  final _ConnRankHandleDart _connRankBinHandle;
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
      _connRankBinHandle = lib
          .lookupFunction<_ConnRankHandleNative, _ConnRankHandleDart>(
            'flclash_live_conn_rank_counters_bin_handle',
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
