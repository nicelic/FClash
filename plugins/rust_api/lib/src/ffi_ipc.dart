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

final class _FfiAlloc extends ffi.Struct {
  external ffi.Pointer<ffi.Uint8> ptr;

  @ffi.Size()
  external int cap;
}

typedef _AllocBufNative = _FfiAlloc Function(ffi.Size len);
typedef _AllocBufDart = _FfiAlloc Function(int len);

typedef _FreeBufNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len, ffi.Size cap);
typedef _FreeBufDart =
    void Function(ffi.Pointer<ffi.Uint8> ptr, int len, int cap);

final class _FfiIpcBindings {
  final _BindDart bind;
  final _SendDart send;
  final _CloseDart close;
  final _AllocBufDart allocBuf;
  final _FreeBufDart freeBuf;
  final int freeBufFnAddress;

  _FfiIpcBindings._(
    this.bind,
    this.send,
    this.close,
    this.allocBuf,
    this.freeBuf,
    this.freeBufFnAddress,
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
        lib.lookupFunction<_AllocBufNative, _AllocBufDart>(
          'flclash_ipc_alloc_buf',
        ),
        lib.lookupFunction<_FreeBufNative, _FreeBufDart>(
          'flclash_ipc_free_buf',
        ),
        lib
            .lookup<ffi.NativeFunction<_FreeBufNative>>('flclash_ipc_free_buf')
            .address,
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

typedef FfiRawMessageHandler =
    bool Function(int address, int length, int capacity, int freeFnAddress);

const _sendScratchSize = 4096;

final class FfiIpcServer {
  final _FfiIpcBindings _bindings;
  ffi.Pointer<ffi.Void> _handle;
  ffi.NativeCallable<_FfiIpcNativeCallback>? _callable;
  ffi.Pointer<ffi.Uint8> _sendScratch = ffi.nullptr;
  int _sendScratchCap = 0;
  final StreamController<IpcEvent> _events = StreamController<IpcEvent>();
  Completer<void>? _drainCompleter;
  FfiRawMessageHandler? onRawMessage;
  bool _closed = false;

  FfiIpcServer._(this._bindings, this._handle, this._callable);

  int get freeBufFnAddress => _bindings.freeBufFnAddress;

  void freeBuffer(int address, int length, int capacity) {
    if (address == 0 || capacity <= 0) {
      return;
    }
    _bindings.freeBuf(
      ffi.Pointer<ffi.Uint8>.fromAddress(address),
      length,
      capacity,
    );
  }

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
    final addrAlloc = bindings.allocBuf(addrBytes.length);
    final addrPtr = addrAlloc.ptr;
    final addrCap = addrAlloc.cap;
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
      final server = instance;
      if (kind == 4) {
        final drain = server?._drainCompleter;
        if (drain != null && !drain.isCompleted) {
          drain.complete();
        }
        return;
      }
      if (server == null || server._closed) {
        if (ptr != ffi.nullptr && cap > 0) {
          bindings.freeBuf(ptr, len, cap);
        }
        return;
      }
      if (kind == 1 && ptr != ffi.nullptr && len > 0) {
        final rawHandler = server.onRawMessage;
        if (rawHandler != null &&
            rawHandler(ptr.address, len, cap, bindings.freeBufFnAddress)) {
          return;
        }
      }
      Uint8List bytes;
      if (ptr != ffi.nullptr && len > 0) {
        bytes = Uint8List.fromList(ptr.asTypedList(len));
      } else {
        bytes = Uint8List(0);
      }
      if (ptr != ffi.nullptr && cap > 0) {
        bindings.freeBuf(ptr, len, cap);
      }
      server._onEvent(kind, pid, bytes);
    });

    final handle = bindings.bind(
      addrPtr,
      addrBytes.length,
      callable.nativeFunction,
      0,
    );
    bindings.freeBuf(addrPtr, 0, addrCap);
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
    final useScratch = len > 0 && len <= _sendScratchSize;
    final ffi.Pointer<ffi.Uint8> ptr;
    var allocCap = 0;
    if (len == 0) {
      ptr = ffi.nullptr;
    } else if (useScratch) {
      if (_sendScratch == ffi.nullptr) {
        final alloc = _bindings.allocBuf(_sendScratchSize);
        _sendScratch = alloc.ptr;
        _sendScratchCap = alloc.cap;
      }
      ptr = _sendScratch;
    } else {
      final alloc = _bindings.allocBuf(len);
      ptr = alloc.ptr;
      allocCap = alloc.cap;
    }
    if (len > 0 && ptr == ffi.nullptr) {
      throw StateError('Failed to allocate IPC send buffer');
    }
    final int code;
    try {
      if (len > 0) {
        ptr.asTypedList(len).setAll(0, message);
      }
      code = _bindings.send(_handle, ptr, len);
    } finally {
      if (!useScratch && len > 0) {
        _bindings.freeBuf(ptr, 0, allocCap);
      }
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
    onRawMessage = null;
    final handle = _handle;
    _handle = ffi.nullptr;
    if (handle != ffi.nullptr) {
      final drain = Completer<void>();
      _drainCompleter = drain;
      _bindings.close(handle);
      await drain.future.timeout(
        const Duration(milliseconds: 250),
        onTimeout: () {},
      );
      _drainCompleter = null;
    }
    _callable?.close();
    _callable = null;
    if (_sendScratch != ffi.nullptr && _sendScratchCap > 0) {
      _bindings.freeBuf(_sendScratch, 0, _sendScratchCap);
      _sendScratch = ffi.nullptr;
      _sendScratchCap = 0;
    }
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}
