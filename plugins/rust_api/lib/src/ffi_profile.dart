import 'dart:convert';
import 'dart:ffi' as ffi;

import 'ffi_common.dart';

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

final class RustProfileFfi {
  final RustBufPool _buf;
  final _UnarySliceDart _md5;
  final _UnarySliceDart _countProviderCaches;
  final _UnarySliceDart _writeYaml;
  final _UnarySliceDart _sanitizeConfig;

  RustProfileFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _md5 = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_profile_md5',
      ),
      _countProviderCaches = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_profile_count_provider_caches',
          ),
      _writeYaml = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_profile_write_yaml',
      ),
      _sanitizeConfig = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_profile_sanitize_config',
      );

  static RustProfileFfi? _cached;
  static bool _attempted = false;

  static RustProfileFfi? get maybeInstance {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = RustProfileFfi._(lib);
    } catch (_) {
      _cached = null;
    }
    return _cached;
  }

  static RustProfileFfi get instance {
    final bridge = maybeInstance;
    if (bridge == null) {
      throw StateError('rust_api profile FFI library is unavailable');
    }
    return bridge;
  }

  String md5Hex(String text) {
    return _buf.withUtf8(text, (ptr, len) => _buf.takeUtf8(_md5(ptr, len)));
  }

  ({Map<String, int> counts, int uncachedCount}) countProviderCaches({
    required String providersDirPath,
    required List<({String name, String url, String? rawPath})> providers,
  }) {
    final payload = json.encode({
      'providersDirPath': providersDirPath,
      'providers': [
        for (final item in providers)
          {
            'name': item.name,
            'url': item.url,
            if (item.rawPath != null) 'rawPath': item.rawPath,
          },
      ],
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_countProviderCaches(ptr, len)),
    );
    if (text.isEmpty) {
      return (counts: const {}, uncachedCount: providers.length);
    }
    final decoded = json.decode(text) as Map<String, Object?>;
    final rawCounts = decoded['counts'];
    final counts = <String, int>{
      if (rawCounts is Map<String, Object?>)
        for (final entry in rawCounts.entries)
          entry.key: (entry.value as num).toInt(),
    };
    return (
      counts: counts,
      uncachedCount: (decoded['uncachedCount'] as num?)?.toInt() ?? 0,
    );
  }

  String writeYamlFromJson(String jsonPayload) {
    return _buf.withUtf8(
      jsonPayload,
      (ptr, len) => _buf.takeUtf8(_writeYaml(ptr, len)),
    );
  }

  String sanitizeConfigJson(String jsonPayload) {
    return _buf.withUtf8(
      jsonPayload,
      (ptr, len) => _buf.takeUtf8(_sanitizeConfig(ptr, len)),
    );
  }
}
