import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:rust_api/rust_api.dart';

typedef _ReplyNativeCallback =
    ffi.Void Function(
      ffi.Int64 ctx,
      ffi.Uint64 reqId,
      ffi.Pointer<ffi.Uint8> data,
      ffi.Int32 len,
    );

typedef _EventNativeCallback =
    ffi.Void Function(
      ffi.Int64 ctx,
      ffi.Pointer<ffi.Uint8> data,
      ffi.Int32 len,
    );

typedef _InvokeNative =
    ffi.Void Function(
      ffi.Uint64 reqId,
      ffi.Pointer<ffi.Uint8> data,
      ffi.Int32 len,
      ffi.Uint8 binaryMode,
      ffi.Pointer<ffi.NativeFunction<_ReplyNativeCallback>> cb,
      ffi.Int64 ctx,
    );
typedef _InvokeDart =
    void Function(
      int reqId,
      ffi.Pointer<ffi.Uint8> data,
      int len,
      int binaryMode,
      ffi.Pointer<ffi.NativeFunction<_ReplyNativeCallback>> cb,
      int ctx,
    );

typedef _SetEventNative =
    ffi.Void Function(
      ffi.Pointer<ffi.NativeFunction<_EventNativeCallback>> cb,
      ffi.Int64 ctx,
    );
typedef _SetEventDart =
    void Function(
      ffi.Pointer<ffi.NativeFunction<_EventNativeCallback>> cb,
      int ctx,
    );

typedef _SetStatsNative = ffi.Void Function(ffi.IntPtr cb);
typedef _SetStatsDart = void Function(int cb);

typedef _FreeNative = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

typedef _SetHostActiveNative = ffi.Void Function(ffi.Int32 active);
typedef _SetHostActiveDart = void Function(int active);

typedef AndroidRawBuffer = ({int address, int length, int freeFnAddress});

const _scratchBufferSize = 4096;

final class AndroidCoreFfi {
  static AndroidCoreFfi? _instance;
  static bool _attempted = false;

  static AndroidCoreFfi? get instance {
    if (!Platform.isAndroid) {
      return null;
    }
    if (_attempted) {
      return _instance;
    }
    _attempted = true;
    try {
      final lib = ffi.DynamicLibrary.open('libclash.so');
      _instance = AndroidCoreFfi._(lib);
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }

  final _InvokeDart _invoke;
  final _SetEventDart _setEventListener;
  final _SetStatsDart _setStatsListener;
  final _FreeDart _free;
  final _SetHostActiveDart _setHostActive;
  final int freeFnAddress;
  final Map<int, Completer<AndroidRawBuffer?>> _pendingRaw = {};
  late final ffi.NativeCallable<_ReplyNativeCallback> _replyCallable;
  ffi.NativeCallable<_EventNativeCallback>? _eventCallable;
  ffi.Pointer<ffi.Uint8>? _scratchPtr;
  void Function(int address, int length, int freeFnAddress)? _onRawEvent;
  int _nextReqId = 1;

  AndroidCoreFfi._(ffi.DynamicLibrary lib)
    : _invoke = lib.lookupFunction<_InvokeNative, _InvokeDart>(
        'clash_invoke_method',
      ),
      _setEventListener = lib.lookupFunction<_SetEventNative, _SetEventDart>(
        'clash_set_event_listener',
      ),
      _setStatsListener = lib.lookupFunction<_SetStatsNative, _SetStatsDart>(
        'clash_set_stats_listener',
      ),
      _free = lib.lookupFunction<_FreeNative, _FreeDart>('clash_free'),
      _setHostActive = lib
          .lookupFunction<_SetHostActiveNative, _SetHostActiveDart>(
            'clash_set_host_active',
          ),
      freeFnAddress = lib
          .lookup<ffi.NativeFunction<_FreeNative>>('clash_free')
          .address {
    _replyCallable = ffi.NativeCallable<_ReplyNativeCallback>.listener(
      _handleReply,
    );
    final invokeAddr = lib
        .lookup<ffi.NativeFunction<_InvokeNative>>('clash_invoke_method')
        .address;
    final setEventAddr = lib
        .lookup<ffi.NativeFunction<_SetEventNative>>('clash_set_event_listener')
        .address;
    RustLiveFfi.maybeInstance?.bindAndroidCore(
      invokeAddress: invokeAddr,
      setEventAddress: setEventAddr,
      freeAddress: freeFnAddress,
    );
    _setStatsListener(RustStatsFfi.maybeInstance?.onStatsFrameAddress ?? 0);
  }

  void _handleReply(int ctx, int reqId, ffi.Pointer<ffi.Uint8> data, int len) {
    final rawCompleter = _pendingRaw.remove(reqId);
    if (rawCompleter == null || rawCompleter.isCompleted) {
      if (data != ffi.nullptr) {
        _free(data.cast<ffi.Void>());
      }
      return;
    }
    if (data == ffi.nullptr || len <= 0) {
      if (data != ffi.nullptr) {
        _free(data.cast<ffi.Void>());
      }
      rawCompleter.complete(null);
      return;
    }
    rawCompleter.complete((
      address: data.address,
      length: len,
      freeFnAddress: freeFnAddress,
    ));
  }

  void _handleEvent(int ctx, ffi.Pointer<ffi.Uint8> data, int len) {
    final rawListener = _onRawEvent;
    if (rawListener == null || data == ffi.nullptr || len <= 0) {
      if (data != ffi.nullptr) {
        _free(data.cast<ffi.Void>());
      }
      return;
    }
    rawListener(data.address, len, freeFnAddress);
  }

  void freeBuffer(int address) {
    if (address == 0) {
      return;
    }
    _free(ffi.Pointer<ffi.Void>.fromAddress(address));
  }

  ffi.Pointer<ffi.Uint8> _acquireSendBuffer(int length, bool useScratch) {
    if (length == 0) {
      return ffi.nullptr;
    }
    if (useScratch) {
      return _scratchPtr ??= malloc<ffi.Uint8>(_scratchBufferSize);
    }
    return malloc<ffi.Uint8>(length);
  }

  void _sendInvoke(int reqId, Uint8List payload) {
    final useScratch =
        payload.isNotEmpty && payload.length <= _scratchBufferSize;
    final ptr = _acquireSendBuffer(payload.length, useScratch);
    try {
      if (payload.isNotEmpty) {
        ptr.asTypedList(payload.length).setAll(0, payload);
      }
      _invoke(reqId, ptr, payload.length, 1, _replyCallable.nativeFunction, 0);
    } finally {
      if (!useScratch && ptr != ffi.nullptr) {
        malloc.free(ptr);
      }
    }
  }

  ({int reqId, Future<AndroidRawBuffer?> future}) invokeRawCancellable(
    Uint8List payload,
  ) {
    final reqId = _nextReqId++;
    final completer = Completer<AndroidRawBuffer?>();
    _pendingRaw[reqId] = completer;
    try {
      _sendInvoke(reqId, payload);
    } catch (error) {
      _pendingRaw.remove(reqId);
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    return (reqId: reqId, future: completer.future);
  }

  void cancelRaw(int reqId) {
    final completer = _pendingRaw.remove(reqId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(null);
    }
  }

  Future<AndroidRawBuffer?> invokeRaw(Uint8List payload) {
    return invokeRawCancellable(payload).future;
  }

  void setRawEventListener(
    void Function(int address, int length, int freeFnAddress) onRawEvent,
  ) {
    _onRawEvent = onRawEvent;
    _eventCallable ??= ffi.NativeCallable<_EventNativeCallback>.listener(
      _handleEvent,
    );
    _setEventListener(_eventCallable!.nativeFunction, 0);
  }

  void clearEventListener() {
    _onRawEvent = null;
    _setEventListener(ffi.nullptr, 0);
  }

  void setHostActive(bool active) {
    _setHostActive(active ? 1 : 0);
  }
}
