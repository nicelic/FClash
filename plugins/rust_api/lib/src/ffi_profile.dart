import 'dart:convert';
import 'dart:ffi' as ffi;

import 'ffi_common.dart';

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _WriteYamlExNative =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> ptr,
      ffi.Size len,
      ffi.Int32 sanitize,
    );
typedef _WriteYamlExDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len, int sanitize);

final class RustProfileFfi {
  final RustBufPool _buf;
  final _UnarySliceDart _md5;
  final _UnarySliceDart _countProviderCaches;
  final _WriteYamlExDart _writeYamlEx;
  final _WriteYamlExDart _writeYamlWithMd5;
  final _UnarySliceDart _mergeGroup;
  final _UnarySliceDart _extractNodeServers;

  RustProfileFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _md5 = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_profile_md5',
      ),
      _countProviderCaches = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_profile_count_provider_caches',
          ),
      _writeYamlEx = lib.lookupFunction<_WriteYamlExNative, _WriteYamlExDart>(
        'flclash_profile_write_yaml_ex',
      ),
      _writeYamlWithMd5 = lib
          .lookupFunction<_WriteYamlExNative, _WriteYamlExDart>(
            'flclash_profile_write_yaml_with_md5',
          ),
      _mergeGroup = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_profile_merge_group',
      ),
      _extractNodeServers = lib
          .lookupFunction<_UnarySliceNative, _UnarySliceDart>(
            'flclash_profile_extract_node_servers',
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

  String writeYamlFromJson(String jsonPayload, {bool sanitize = false}) {
    return _buf.withUtf8(
      jsonPayload,
      (ptr, len) => _buf.takeUtf8(_writeYamlEx(ptr, len, sanitize ? 1 : 0)),
    );
  }

  ({String yaml, String md5}) writeYamlWithMd5FromJson(
    String jsonPayload, {
    bool sanitize = false,
  }) {
    final result = _buf.withUtf8(
      jsonPayload,
      (ptr, len) => _buf.takePrefixedUtf8(
        _writeYamlWithMd5(ptr, len, sanitize ? 1 : 0),
        32,
      ),
    );
    return (yaml: result.body, md5: result.prefix);
  }

  Map<String, dynamic> mergeProfileGroupConfigs({
    required Map<String, dynamic> mainConfig,
    required List<Map<String, dynamic>?> subConfigs,
    List<String>? subTags,
  }) {
    final payload = json.encode({
      'mainConfig': mainConfig,
      'subConfigs': subConfigs,
      'subTags': subTags ?? const <String>[],
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_mergeGroup(ptr, len)),
    );
    if (text.isEmpty) {
      return Map<String, dynamic>.from(mainConfig);
    }
    return Map<String, dynamic>.from(json.decode(text) as Map);
  }

  ({List<String> providerPaths, Map<String, String> servers})
  extractNodeServers({
    required String configContent,
    List<String> providerContents = const [],
    String homeDir = '',
  }) {
    final payload = json.encode({
      'configContent': configContent,
      'providerContents': providerContents,
      'homeDir': homeDir,
    });
    final text = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeUtf8(_extractNodeServers(ptr, len)),
    );
    if (text.isEmpty) {
      return (providerPaths: const [], servers: const {});
    }
    final decoded = json.decode(text) as Map<String, Object?>;
    final rawPaths = decoded['providerPaths'];
    final rawServers = decoded['servers'];
    return (
      providerPaths: rawPaths is List
          ? [for (final item in rawPaths) item.toString()]
          : const [],
      servers: rawServers is Map
          ? {
              for (final entry in rawServers.entries)
                entry.key.toString(): entry.value.toString(),
            }
          : const {},
    );
  }
}
