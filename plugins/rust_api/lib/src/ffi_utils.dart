import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'ffi_common.dart';

final class RustDefaultRoute {
  final String interfaceName;
  final String gateway;
  final int metric;

  const RustDefaultRoute({
    required this.interfaceName,
    required this.gateway,
    required this.metric,
  });
}

typedef _UnaryBoolNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnaryBoolDart = int Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _DecompressNative =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Pointer<ffi.Int32> outOk,
    );
typedef _DecompressDart =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> ptr,
      int len,
      ffi.Pointer<ffi.Int32> outOk,
    );

typedef _BackupExtractNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> archivePtr,
      ffi.Size archiveLen,
      ffi.Pointer<ffi.Uint8> stagingPtr,
      ffi.Size stagingLen,
    );
typedef _BackupExtractDart =
    int Function(
      ffi.Pointer<ffi.Uint8> archivePtr,
      int archiveLen,
      ffi.Pointer<ffi.Uint8> stagingPtr,
      int stagingLen,
    );

typedef _ProcessAliveNative = ffi.Int32 Function(ffi.Int32 pid);
typedef _ProcessAliveDart = int Function(int pid);

typedef _NullarySliceNative = FfiSlice Function();
typedef _NullarySliceDart = FfiSlice Function();

final class RustUtilsFfi {
  final RustBufPool _buf;
  final _UnaryBoolDart _cidrIsValid;
  final _UnarySliceDart _cidrSubtract;
  final _DecompressDart _decompressUnlabeled;
  final _UnaryBoolDart _backupWrite;
  final _BackupExtractDart _backupExtract;
  final _UnarySliceDart _parseIpRisk;
  final _ProcessAliveDart _processAlive;
  final _NullarySliceDart _defaultRoutes;
  final _UnarySliceDart _parseAndroidFontsXml;

  RustUtilsFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _cidrIsValid = lib.lookupFunction<_UnaryBoolNative, _UnaryBoolDart>(
        'flclash_cidr_is_valid',
      ),
      _cidrSubtract = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_cidr_subtract',
      ),
      _decompressUnlabeled = lib
          .lookupFunction<_DecompressNative, _DecompressDart>(
            'flclash_decompress_unlabeled',
          ),
      _backupWrite = lib.lookupFunction<_UnaryBoolNative, _UnaryBoolDart>(
        'flclash_backup_write',
      ),
      _backupExtract = lib
          .lookupFunction<_BackupExtractNative, _BackupExtractDart>(
            'flclash_backup_extract',
          ),
      _parseIpRisk = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_parse_ip_risk',
      ),
      _processAlive = lib
          .lookupFunction<_ProcessAliveNative, _ProcessAliveDart>(
            'flclash_process_alive',
          ),
      _defaultRoutes = lib
          .lookupFunction<_NullarySliceNative, _NullarySliceDart>(
            'flclash_default_routes',
          ),
      _parseAndroidFontsXml = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_parse_android_fonts_xml',
          );

  static RustUtilsFfi? _cached;
  static bool _attempted = false;

  static RustUtilsFfi? get maybeInstance {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = RustUtilsFfi._(lib);
    } catch (_) {
      _cached = null;
    }
    return _cached;
  }

  static RustUtilsFfi get instance {
    final ffiBridge = maybeInstance;
    if (ffiBridge == null) {
      throw StateError('rust_api utils FFI library is unavailable');
    }
    return ffiBridge;
  }

  bool isValidCidr(String value) {
    if (value.isEmpty) {
      return false;
    }
    return _buf.withUtf8(value, (ptr, len) => _cidrIsValid(ptr, len) != 0);
  }

  List<String> subtractCidrs(
    Iterable<String> include,
    Iterable<String> exclude, {
    bool wholeWhenEmpty = false,
  }) {
    final payload = json.encode({
      'include': include.toList(),
      'exclude': exclude.toList(),
      'whole_when_empty': wholeWhenEmpty,
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_cidrSubtract(ptr, len)),
    );
    if (text.isEmpty) {
      return const [];
    }
    return (json.decode(text) as List<Object?>).cast<String>();
  }

  /// Returns `null` when [bytes] is not gzip/zlib or fails/exceeds the cap.
  Uint8List? decompressUnlabeled(Uint8List bytes) {
    if (bytes.length < 2) {
      return null;
    }
    final okAlloc = _buf.allocBuf(4);
    if (okAlloc.ptr == ffi.nullptr) {
      throw StateError('Failed to allocate Rust FFI status slot');
    }
    final okPtr = okAlloc.ptr.cast<ffi.Int32>();
    okPtr.value = 0;
    try {
      final out = _buf.withBytes(
        bytes,
        (ptr, len) => _buf.takeBytes(_decompressUnlabeled(ptr, len, okPtr)),
      );
      return okPtr.value == 1 ? out : null;
    } finally {
      _buf.freeBuf(okAlloc.ptr, 0, okAlloc.cap);
    }
  }

  int writeBackupZip({
    required String archivePath,
    required String configEntryName,
    required String configJson,
    required List<({String sourcePath, String archiveName})> entries,
  }) {
    final payload = json.encode({
      'archive_path': archivePath,
      'config_entry_name': configEntryName,
      'config_json': configJson,
      'entries': [
        for (final entry in entries)
          {'source_path': entry.sourcePath, 'archive_name': entry.archiveName},
      ],
    });
    return _buf.withUtf8(payload, (ptr, len) => _backupWrite(ptr, len));
  }

  int extractBackupZip(String archivePath, String stagingDirPath) {
    return _buf.withUtf8(
      archivePath,
      (archivePtr, archiveLen) => _buf.withUtf8(
        stagingDirPath,
        (stagingPtr, stagingLen) =>
            _backupExtract(archivePtr, archiveLen, stagingPtr, stagingLen),
      ),
    );
  }

  Map<String, Object?>? parseIpRisk(Uint8List bytes) {
    if (bytes.isEmpty) {
      return null;
    }
    final text = _buf.withBytes(
      bytes,
      (ptr, len) => _buf.takeUtf8(_parseIpRisk(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  bool isProcessAlive(int pid) => _processAlive(pid) != 0;

  List<RustDefaultRoute> defaultRoutes() {
    final text = _buf.takeUtf8(_defaultRoutes());
    if (text.isEmpty) {
      return const [];
    }
    final decoded = json.decode(text) as List<Object?>;
    return [
      for (final item in decoded)
        if (item is Map<String, Object?>)
          RustDefaultRoute(
            interfaceName: item['interfaceName'] as String? ?? '',
            gateway: item['gateway'] as String? ?? '',
            metric: (item['metric'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  List<String> parseAndroidFontsXml(String xml) {
    if (xml.isEmpty) {
      return const [];
    }
    final text = _buf.withUtf8(
      xml,
      (ptr, len) => _buf.takeUtf8(_parseAndroidFontsXml(ptr, len)),
    );
    if (text.isEmpty) {
      return const [];
    }
    return (json.decode(text) as List<Object?>).cast<String>();
  }
}
