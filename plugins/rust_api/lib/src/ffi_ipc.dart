import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'rust/api/ipc.dart';

typedef _FfiIpcNativeCallback =
    ffi.Void Function(
      ffi.Int64 ctx,
      ffi.Uint32 kind,
      ffi.Uint32 pid,
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Size cap,
    );

typedef _BindNative =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Uint8> addrPtr,
      ffi.Size addrLen,
      ffi.Pointer<ffi.NativeFunction<_FfiIpcNativeCallback>> cb,
      ffi.Int64 ctx,
    );
typedef _BindDart =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Uint8> addrPtr,
      int addrLen,
      ffi.Pointer<ffi.NativeFunction<_FfiIpcNativeCallback>> cb,
      int ctx,
    );

typedef _SendNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Void> server,
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
    );
typedef _SendDart =
    int Function(
      ffi.Pointer<ffi.Void> server,
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
    );

typedef _CloseNative = ffi.Void Function(ffi.Pointer<ffi.Void> server);
typedef _CloseDart = void Function(ffi.Pointer<ffi.Void> server);

typedef _AllocNative = ffi.Pointer<ffi.Uint8> Function(ffi.Size len);
typedef _AllocDart = ffi.Pointer<ffi.Uint8> Function(int len);

typedef _FreeBufNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len, ffi.Size cap);
typedef _FreeBufDart =
    void Function(ffi.Pointer<ffi.Uint8> ptr, int len, int cap);

final class _FfiIpcBindings {
  final _BindDart bind;
  final _SendDart send;
  final _CloseDart close;
  final _AllocDart alloc;
  final _FreeBufDart freeBuf;

  _FfiIpcBindings._(
    this.bind,
    this.send,
    this.close,
    this.alloc,
    this.freeBuf,
  );

  static _FfiIpcBindings? _cached;
  static bool _attempted = false;

  static _FfiIpcBindings? load() {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = _openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = _FfiIpcBindings._(
        lib.lookupFunction<_BindNative, _BindDart>('flclash_ipc_bind'),
        lib.lookupFunction<_SendNative, _SendDart>('flclash_ipc_send'),
        lib.lookupFunction<_CloseNative, _CloseDart>('flclash_ipc_close'),
        lib.lookupFunction<_AllocNative, _AllocDart>('flclash_ipc_alloc'),
        lib.lookupFunction<_FreeBufNative, _FreeBufDart>(
          'flclash_ipc_free_buf',
        ),
      );
      return _cached;
    } catch (_) {
      return null;
    }
  }

  static ffi.DynamicLibrary? _openRustApiLibrary() {
    final fileName = Platform.isWindows
        ? 'rust_api.dll'
        : Platform.isMacOS
        ? 'librust_api.dylib'
        : 'librust_api.so';
    final dir =
        Platform.environment['FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR'];
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    final candidates = <String>[
      if (dir != null) '$dir$sep$fileName',
      '$exeDir$sep$fileName',
      if (Platform.isMacOS)
        '${File(Platform.resolvedExecutable).parent.parent.path}'
            '/Frameworks/$fileName',
      if (Platform.isLinux) '$exeDir/lib/$fileName',
      fileName,
    ];
    for (final path in candidates) {
      try {
        return ffi.DynamicLibrary.open(path);
      } catch (_) {}
    }
    try {
      return ffi.DynamicLibrary.process();
    } catch (_) {
      return null;
    }
  }
}

final class FfiIpcServer {
  final _FfiIpcBindings _bindings;
  ffi.Pointer<ffi.Void> _handle;
  ffi.NativeCallable<_FfiIpcNativeCallback>? _callable;
  final StreamController<IpcEvent> _events = StreamController<IpcEvent>();
  bool _closed = false;

  FfiIpcServer._(this._bindings, this._handle, this._callable);

  static bool get isAvailable =>
      !Platform.isAndroid && _FfiIpcBindings.load() != null;

  static FfiIpcServer? tryBind({required String address}) {
    if (Platform.isAndroid) {
      return null;
    }
    final bindings = _FfiIpcBindings.load();
    if (bindings == null) {
      return null;
    }
    final addrBytes = utf8.encode(address);
    final addrPtr = bindings.alloc(addrBytes.length);
    if (addrPtr == ffi.nullptr) {
      return null;
    }
    addrPtr.asTypedList(addrBytes.length).setAll(0, addrBytes);

    FfiIpcServer? instance;
    final callable = ffi.NativeCallable<_FfiIpcNativeCallback>.listener((
      int ctx,
      int kind,
      int pid,
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
      int cap,
    ) {
      Uint8List bytes;
      if (ptr != ffi.nullptr && len > 0) {
        bytes = Uint8List.fromList(ptr.asTypedList(len));
      } else {
        bytes = Uint8List(0);
      }
      if (ptr != ffi.nullptr && cap > 0) {
        bindings.freeBuf(ptr, len, cap);
      }
      instance?._onEvent(kind, pid, bytes);
    });

    final handle = bindings.bind(
      addrPtr,
      addrBytes.length,
      callable.nativeFunction,
      0,
    );
    bindings.freeBuf(addrPtr, 0, addrBytes.length);
    if (handle == ffi.nullptr) {
      callable.close();
      return null;
    }
    instance = FfiIpcServer._(bindings, handle, callable);
    return instance;
  }

  Stream<IpcEvent> events() => _events.stream;

  void _onEvent(int kind, int pid, Uint8List bytes) {
    if (_closed || _events.isClosed) {
      return;
    }
    switch (kind) {
      case 0:
        _events.add(
          IpcEvent(
            kind: IpcEventKind.connected,
            pid: pid == 0 ? null : pid,
            payload: Uint8List(0),
          ),
        );
      case 1:
        _events.add(IpcEvent(kind: IpcEventKind.message, payload: bytes));
      case 2:
        _events.add(
          IpcEvent(
            kind: IpcEventKind.disconnected,
            payload: Uint8List(0),
            error: bytes.isEmpty
                ? null
                : utf8.decode(bytes, allowMalformed: true),
          ),
        );
      case 3:
        _events.add(
          IpcEvent(
            kind: IpcEventKind.failed,
            payload: Uint8List(0),
            error: bytes.isEmpty
                ? null
                : utf8.decode(bytes, allowMalformed: true),
          ),
        );
    }
  }

  void send({required List<int> message}) {
    if (_closed || _handle == ffi.nullptr) {
      throw StateError('IPC peer is not connected');
    }
    final len = message.length;
    final ptr = len == 0 ? ffi.nullptr : _bindings.alloc(len);
    if (len > 0 && ptr == ffi.nullptr) {
      throw StateError('Failed to allocate IPC send buffer');
    }
    if (len > 0) {
      ptr.asTypedList(len).setAll(0, message);
    }
    final code = _bindings.send(_handle, ptr, len);
    if (len > 0) {
      _bindings.freeBuf(ptr, 0, len);
    }
    if (code == 1) {
      throw StateError('IPC peer is not connected');
    }
    if (code == 2) {
      throw StateError('IPC send queue is full');
    }
    if (code != 0) {
      throw StateError('IPC send failed');
    }
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    final handle = _handle;
    _handle = ffi.nullptr;
    if (handle != ffi.nullptr) {
      _bindings.close(handle);
    }
    _callable?.close();
    _callable = null;
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}
