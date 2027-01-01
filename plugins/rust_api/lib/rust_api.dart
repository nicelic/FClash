library;

import 'src/rust/frb_generated.dart';

export 'src/ffi_editor.dart';
export 'src/ffi_ipc.dart';
export 'src/ffi_live.dart';
export 'src/ffi_profile.dart';
export 'src/ffi_stats.dart';
export 'src/ffi_utils.dart';
export 'src/rust/api/config.dart';
export 'src/rust/api/core_control.dart';
export 'src/rust/api/core_proto.dart';
export 'src/rust/api/db.dart';
export 'src/rust/api/hotkey.dart';
export 'src/rust/api/net.dart';
export 'src/rust/api/script.dart';
export 'src/rust/api/security.dart';
export 'src/rust/api/yaml.dart';
export 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List, Uint64List;
export 'src/rust/frb_generated.dart' show RustLib;

bool get isRustLibInitialized => RustLib.instance.initialized;
