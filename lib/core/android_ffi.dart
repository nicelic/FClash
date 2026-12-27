import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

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

typedef _FreeNative = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

typedef _SetHostActiveNative = ffi.Void Function(ffi.Int32 active);
typedef _SetHostActiveDart = void Function(int active);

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
  final _FreeDart _free;
  final _SetHostActiveDart _setHostActive;
  final Map<int, Completer<Uint8List?>> _pending = {};
  late final ffi.NativeCallable<_ReplyNativeCallback> _replyCallable;
  ffi.NativeCallable<_EventNativeCallback>? _eventCallable;
  void Function(Uint8List data)? _onEvent;
  int _nextReqId = 1;

  AndroidCoreFfi._(ffi.DynamicLibrary lib)
    : _invoke = lib.lookupFunction<_InvokeNative, _InvokeDart>(
        'clash_invoke_method',
      ),
      _setEventListener = lib.lookupFunction<_SetEventNative, _SetEventDart>(
        'clash_set_event_listener',
      ),
      _free = lib.lookupFunction<_FreeNative, _FreeDart>('clash_free'),
        _setHostActive = lib
          .lookupFunction<_SetHostActiveNative, _SetHostActiveDart>(
            'clash_set_host_active',
          ) {
    _replyCallable = ffi.NativeCallable<_ReplyNativeCallback>.listener(
      _handleReply,
    );
  }

  void _handleReply(
    int ctx,
    int reqId,
    ffi.Pointer<ffi.Uint8> data,
    int len,
  ) {
    Uint8List? bytes;
    if (data != ffi.nullptr && len > 0) {
      bytes = Uint8List.fromList(data.asTypedList(len));
    }
    if (data != ffi.nullptr) {
      _free(data.cast<ffi.Void>());
    }
    final completer = _pending.remove(reqId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(bytes);
    }
  }

  void _handleEvent(int ctx, ffi.Pointer<ffi.Uint8> data, int len) {
    Uint8List? bytes;
    if (data != ffi.nullptr && len > 0) {
      bytes = Uint8List.fromList(data.asTypedList(len));
    }
    if (data != ffi.nullptr) {
      _free(data.cast<ffi.Void>());
    }
    if (bytes != null) {
      _onEvent?.call(bytes);
    }
  }

  Future<Uint8List?> invoke(Uint8List payload) {
    final reqId = _nextReqId++;
    final completer = Completer<Uint8List?>();
    _pending[reqId] = completer;
    final ptr = payload.isEmpty
        ? ffi.nullptr
        : calloc<ffi.Uint8>(payload.length);
    try {
      if (payload.isNotEmpty) {
        ptr.asTypedList(payload.length).setAll(0, payload);
      }
      _invoke(
        reqId,
        ptr,
        payload.length,
        1,
        _replyCallable.nativeFunction,
        0,
      );
    } catch (error) {
      _pending.remove(reqId);
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    } finally {
      if (ptr != ffi.nullptr) {
        calloc.free(ptr);
      }
    }
    return completer.future;
  }

  void setEventListener(void Function(Uint8List data) onEvent) {
    _onEvent = onEvent;
    _eventCallable ??= ffi.NativeCallable<_EventNativeCallback>.listener(
      _handleEvent,
    );
    _setEventListener(_eventCallable!.nativeFunction, 0);
  }

  void clearEventListener() {
    _onEvent = null;
    _setEventListener(ffi.nullptr, 0);
  }

  void setHostActive(bool active) {
    _setHostActive(active ? 1 : 0);
  }
}
