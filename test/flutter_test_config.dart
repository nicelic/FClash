import 'dart:async';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:rust_api/rust_api.dart' show RustLib, isRustLibInitialized;

const _libraryStem = 'rust_api';

String get _libraryFile {
  if (Platform.isWindows) return '$_libraryStem.dll';
  if (Platform.isMacOS) return 'lib$_libraryStem.dylib';
  return 'lib$_libraryStem.so';
}

List<String> get _libraryCandidates => [
  'build/native_assets/${Platform.operatingSystem}/$_libraryFile',
  '.dart_tool/lib/$_libraryFile',
];

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (!isRustLibInitialized) {
    final overrideDir =
        Platform.environment['FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR'];
    if (overrideDir != null) {
      await RustLib.init();
    } else {
      for (final candidate in _libraryCandidates) {
        final file = File(candidate);
        if (file.existsSync()) {
          await RustLib.init(
            externalLibrary: ExternalLibrary.open(file.absolute.path),
          );
          break;
        }
      }
    }
  }
  await testMain();
}
