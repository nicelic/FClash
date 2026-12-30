import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'ffi_common.dart';

const int editorFindRegex = 1;
const int editorFindCaseSensitive = 2;
const int editorFindWholeWord = 4;

final class EditorTokenSpan {
  final int start;
  final int end;
  final int kind;

  const EditorTokenSpan({
    required this.start,
    required this.end,
    required this.kind,
  });
}

final class EditorMatchRange {
  final int start;
  final int end;

  const EditorMatchRange({required this.start, required this.end});
}

typedef _HighlightLineNative =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> langPtr,
      ffi.Size langLen,
      ffi.Pointer<ffi.Uint8> linePtr,
      ffi.Size lineLen,
    );
typedef _HighlightLineDart =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> langPtr,
      int langLen,
      ffi.Pointer<ffi.Uint8> linePtr,
      int lineLen,
    );

typedef _FindNative =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> textPtr,
      ffi.Size textLen,
      ffi.Pointer<ffi.Uint8> queryPtr,
      ffi.Size queryLen,
      ffi.Uint32 flags,
      ffi.Uint32 maxMatches,
      ffi.Pointer<ffi.Int32> outErr,
    );
typedef _FindDart =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> textPtr,
      int textLen,
      ffi.Pointer<ffi.Uint8> queryPtr,
      int queryLen,
      int flags,
      int maxMatches,
      ffi.Pointer<ffi.Int32> outErr,
    );

typedef _UnarySliceNative =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len);
typedef _UnarySliceDart =
    FfiSlice Function(ffi.Pointer<ffi.Uint8> ptr, int len);

typedef _ReplaceAllNative =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> textPtr,
      ffi.Size textLen,
      ffi.Pointer<ffi.Uint8> queryPtr,
      ffi.Size queryLen,
      ffi.Pointer<ffi.Uint8> replPtr,
      ffi.Size replLen,
      ffi.Uint32 flags,
      ffi.Pointer<ffi.Int32> outErr,
    );
typedef _ReplaceAllDart =
    FfiSlice Function(
      ffi.Pointer<ffi.Uint8> textPtr,
      int textLen,
      ffi.Pointer<ffi.Uint8> queryPtr,
      int queryLen,
      ffi.Pointer<ffi.Uint8> replPtr,
      int replLen,
      int flags,
      ffi.Pointer<ffi.Int32> outErr,
    );

final class RustEditorFfi {
  final RustBufPool _buf;
  final _HighlightLineDart _highlightLine;
  final _FindDart _find;
  final _ReplaceAllDart _replaceAll;
  final _UnarySliceDart _rankCompletions;
  final _UnarySliceDart _parseYamlLine;
  final _UnarySliceDart _unquoteYaml;
  final _UnarySliceDart _relaxYamlScalar;

  RustEditorFfi._(ffi.DynamicLibrary lib)
    : _buf = RustBufPool(lib),
      _highlightLine = lib
          .lookupFunction<_HighlightLineNative, _HighlightLineDart>(
            'flclash_editor_highlight_line',
          ),
      _find = lib.lookupFunction<_FindNative, _FindDart>('flclash_editor_find'),
      _replaceAll = lib.lookupFunction<_ReplaceAllNative, _ReplaceAllDart>(
        'flclash_editor_replace_all',
      ),
      _rankCompletions = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_editor_rank_completions',
      ),
      _parseYamlLine = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_editor_parse_yaml_line',
      ),
      _unquoteYaml = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_editor_unquote_yaml',
      ),
      _relaxYamlScalar = lib.lookupFunction<_UnarySliceNative, _UnarySliceDart>(
        'flclash_editor_relax_yaml_scalar',
      );

  static RustEditorFfi? _cached;
  static bool _attempted = false;

  static RustEditorFfi? get maybeInstance {
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    final lib = openRustApiLibrary();
    if (lib == null) {
      return null;
    }
    try {
      _cached = RustEditorFfi._(lib);
    } catch (_) {
      _cached = null;
    }
    return _cached;
  }

  static RustEditorFfi get instance {
    final ffiBridge = maybeInstance;
    if (ffiBridge == null) {
      throw StateError('rust_api editor FFI library is unavailable');
    }
    return ffiBridge;
  }

  List<EditorTokenSpan> highlightLine(String lang, String line) {
    if (line.isEmpty) {
      return const [];
    }
    final bytes = _buf.withUtf8(
      lang,
      (langPtr, langLen) => _buf.withUtf8(
        line,
        (linePtr, lineLen) =>
            _buf.takeBytes(_highlightLine(langPtr, langLen, linePtr, lineLen)),
      ),
    );
    if (bytes.length < 12) {
      return const [];
    }
    final data = ByteData.sublistView(bytes);
    final count = bytes.length ~/ 12;
    return [
      for (var i = 0; i < count; i++)
        EditorTokenSpan(
          start: data.getUint32(i * 12, Endian.little),
          end: data.getUint32(i * 12 + 4, Endian.little),
          kind: data.getUint32(i * 12 + 8, Endian.little),
        ),
    ];
  }

  List<EditorMatchRange> find(
    String text,
    String query, {
    bool isRegex = false,
    bool caseSensitive = false,
    bool wholeWord = false,
    int maxMatches = 100000,
  }) {
    if (text.isEmpty || query.isEmpty || maxMatches <= 0) {
      return const [];
    }
    var flags = 0;
    if (isRegex) flags |= editorFindRegex;
    if (caseSensitive) flags |= editorFindCaseSensitive;
    if (wholeWord) flags |= editorFindWholeWord;

    return _buf.withI32((errPtr) {
      final bytes = _buf.withUtf8(
        text,
        (textPtr, textLen) => _buf.withUtf8(
          query,
          (queryPtr, queryLen) => _buf.takeBytes(
            _find(
              textPtr,
              textLen,
              queryPtr,
              queryLen,
              flags,
              maxMatches,
              errPtr,
            ),
          ),
        ),
      );
      if (errPtr.value != 0) {
        throw const FormatException('Invalid search pattern');
      }
      if (bytes.length < 8) {
        return const [];
      }
      final data = ByteData.sublistView(bytes);
      final count = bytes.length ~/ 8;
      return [
        for (var i = 0; i < count; i++)
          EditorMatchRange(
            start: data.getUint32(i * 8, Endian.little),
            end: data.getUint32(i * 8 + 4, Endian.little),
          ),
      ];
    });
  }

  List<int> rankCompletions(
    String typed,
    List<String> candidates, {
    List<bool> hasSnippet = const [],
  }) {
    if (typed.isEmpty || candidates.isEmpty) {
      return const [];
    }
    final payload = json.encode({
      'typed': typed,
      'candidates': candidates,
      if (hasSnippet.isNotEmpty) 'has_snippet': hasSnippet,
    });
    final bytes = _buf.withUtf8(
      payload,
      (ptr, len) => _buf.takeBytes(_rankCompletions(ptr, len)),
    );
    if (bytes.length < 4) {
      return const [];
    }
    final data = ByteData.sublistView(bytes);
    final count = bytes.length ~/ 4;
    return [
      for (var i = 0; i < count; i++) data.getUint32(i * 4, Endian.little),
    ];
  }

  Map<String, Object?>? parseYamlLine(String line) {
    if (line.isEmpty) {
      return null;
    }
    final text = _buf.withUtf8(
      line,
      (ptr, len) => _buf.takeUtf8(_parseYamlLine(ptr, len)),
    );
    if (text.isEmpty) {
      return null;
    }
    final decoded = json.decode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  String replaceAll(
    String text,
    String query,
    String replacement, {
    bool isRegex = false,
    bool caseSensitive = false,
    bool wholeWord = false,
  }) {
    if (text.isEmpty || query.isEmpty) {
      return text;
    }
    var flags = 0;
    if (isRegex) flags |= editorFindRegex;
    if (caseSensitive) flags |= editorFindCaseSensitive;
    if (wholeWord) flags |= editorFindWholeWord;

    return _buf.withI32((errPtr) {
      final result = _buf.withUtf8(
        text,
        (textPtr, textLen) => _buf.withUtf8(
          query,
          (queryPtr, queryLen) => _buf.withUtf8(
            replacement,
            (replPtr, replLen) => _buf.takeUtf8(
              _replaceAll(
                textPtr,
                textLen,
                queryPtr,
                queryLen,
                replPtr,
                replLen,
                flags,
                errPtr,
              ),
            ),
          ),
        ),
      );
      if (errPtr.value != 0) {
        throw const FormatException('Invalid search pattern');
      }
      return result;
    });
  }

  String unquoteYaml(String text) {
    if (text.isEmpty) {
      return text;
    }
    return _buf.withUtf8(
      text,
      (ptr, len) => _buf.takeUtf8(_unquoteYaml(ptr, len)),
    );
  }

  String relaxYamlScalar(String text) {
    if (text.isEmpty) {
      return text;
    }
    return _buf.withUtf8(
      text,
      (ptr, len) => _buf.takeUtf8(_relaxYamlScalar(ptr, len)),
    );
  }
}
