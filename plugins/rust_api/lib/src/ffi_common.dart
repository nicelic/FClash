import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

final class FfiAlloc extends ffi.Struct {
  external ffi.Pointer<ffi.Uint8> ptr;

  @ffi.Size()
  external int cap;
}

final class FfiSlice extends ffi.Struct {
  external ffi.Pointer<ffi.Uint8> ptr;

  @ffi.Size()
  external int len;

  @ffi.Size()
  external int cap;
}

typedef FfiAllocBufNative = FfiAlloc Function(ffi.Size len);
typedef FfiAllocBufDart = FfiAlloc Function(int len);

typedef FfiFreeBufNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len, ffi.Size cap);
typedef FfiFreeBufDart =
    void Function(ffi.Pointer<ffi.Uint8> ptr, int len, int cap);

typedef FfiAllocI32Native = ffi.Pointer<ffi.Int32> Function();
typedef FfiAllocI32Dart = ffi.Pointer<ffi.Int32> Function();

typedef FfiFreeI32Native = ffi.Void Function(ffi.Pointer<ffi.Int32> ptr);
typedef FfiFreeI32Dart = void Function(ffi.Pointer<ffi.Int32> ptr);

ffi.DynamicLibrary? _cachedLibrary;

ffi.DynamicLibrary? openRustApiLibrary() {
  final cached = _cachedLibrary;
  if (cached != null) {
    return cached;
  }
  final fileName = Platform.isWindows
      ? 'rust_api.dll'
      : Platform.isMacOS
      ? 'librust_api.dylib'
      : 'librust_api.so';
  final dir =
      Platform.environment['FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR'];
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final sep = Platform.pathSeparator;
  final osDir = Platform.isWindows
      ? 'windows'
      : Platform.isMacOS
      ? 'macos'
      : Platform.isLinux
      ? 'linux'
      : null;
  final candidates = <String>[
    if (dir != null) '$dir$sep$fileName',
    if (osDir != null)
      '${Directory.current.path}${sep}build${sep}native_assets$sep$osDir$sep$fileName',
    '${Directory.current.path}$sep.dart_tool${sep}lib$sep$fileName',
    '$exeDir$sep$fileName',
    if (Platform.isMacOS)
      '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks/$fileName',
    if (Platform.isLinux) '$exeDir/lib/$fileName',
    fileName,
  ];
  for (final path in candidates) {
    try {
      final lib = ffi.DynamicLibrary.open(path);
      if (_hasRustApiSymbols(lib)) {
        _cachedLibrary = lib;
        return lib;
      }
    } catch (_) {}
  }
  try {
    final lib = ffi.DynamicLibrary.process();
    if (_hasRustApiSymbols(lib)) {
      _cachedLibrary = lib;
      return lib;
    }
  } catch (_) {}
  return null;
}

bool _hasRustApiSymbols(ffi.DynamicLibrary lib) {
  try {
    lib.lookup<ffi.NativeFunction<FfiAllocBufNative>>('flclash_buf_alloc');
    return true;
  } catch (_) {
    return false;
  }
}

final class RustBufPool {
  final FfiAllocBufDart allocBuf;
  final FfiFreeBufDart freeBuf;
  final FfiAllocI32Dart allocI32;
  final FfiFreeI32Dart freeI32;

  RustBufPool(ffi.DynamicLibrary lib)
    : allocBuf = lib.lookupFunction<FfiAllocBufNative, FfiAllocBufDart>(
        'flclash_buf_alloc',
      ),
      freeBuf = lib.lookupFunction<FfiFreeBufNative, FfiFreeBufDart>(
        'flclash_buf_free',
      ),
      allocI32 = lib.lookupFunction<FfiAllocI32Native, FfiAllocI32Dart>(
        'flclash_i32_alloc',
      ),
      freeI32 = lib.lookupFunction<FfiFreeI32Native, FfiFreeI32Dart>(
        'flclash_i32_free',
      );

  R withI32<R>(R Function(ffi.Pointer<ffi.Int32> ptr) body) {
    final ptr = allocI32();
    if (ptr == ffi.nullptr) {
      throw StateError('Failed to allocate Rust FFI i32 slot');
    }
    try {
      return body(ptr);
    } finally {
      freeI32(ptr);
    }
  }

  R withBytes<R>(
    Uint8List bytes,
    R Function(ffi.Pointer<ffi.Uint8> ptr, int len) body,
  ) {
    if (bytes.isEmpty) {
      return body(ffi.nullptr, 0);
    }
    final alloc = allocBuf(bytes.length);
    if (alloc.ptr == ffi.nullptr) {
      throw StateError('Failed to allocate Rust FFI input buffer');
    }
    try {
      alloc.ptr.asTypedList(bytes.length).setAll(0, bytes);
      return body(alloc.ptr, bytes.length);
    } finally {
      freeBuf(alloc.ptr, 0, alloc.cap);
    }
  }

  R withUtf8<R>(
    String text,
    R Function(ffi.Pointer<ffi.Uint8> ptr, int len) body,
  ) {
    return withBytes(utf8.encode(text), body);
  }

  Uint8List takeBytes(FfiSlice slice) {
    if (slice.ptr == ffi.nullptr || slice.len == 0) {
      if (slice.ptr != ffi.nullptr && slice.cap > 0) {
        freeBuf(slice.ptr, slice.len, slice.cap);
      }
      return Uint8List(0);
    }
    try {
      return Uint8List.fromList(slice.ptr.asTypedList(slice.len));
    } finally {
      if (slice.cap > 0) {
        freeBuf(slice.ptr, slice.len, slice.cap);
      }
    }
  }

  String takeUtf8(FfiSlice slice) {
    final bytes = takeBytes(slice);
    return bytes.isEmpty ? '' : utf8.decode(bytes);
  }
}
