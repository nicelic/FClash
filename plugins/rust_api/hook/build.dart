import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (input.userDefines['build_assets'] == false) {
      stdout.writeln('Skipping the Rust build: user-define build_assets=false');
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: '../../rust/crates/fc_ffi',
      extraCargoEnvironmentVariables: _bindgenEnvironment(input),
    ).run(input: input, output: output);
  });
}

// rquickjs runs bindgen on Android, which must load the NDK's libclang; Linux
// NDKs before r26 keep it under lib64, later ones and every macOS NDK under lib.
Map<String, String> _bindgenEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets ||
      input.config.code.targetOS != OS.android) {
    return const {};
  }
  final compiler = input.config.code.cCompiler?.compiler;
  if (compiler == null) {
    return const {};
  }
  final llvmRoot = File.fromUri(compiler).parent.parent;
  String? libclangPath;
  for (final name in const ['lib', 'lib64']) {
    final directory = Directory(
      '${llvmRoot.path}${Platform.pathSeparator}$name',
    );
    if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
      libclangPath = directory.path;
      break;
    }
  }
  if (libclangPath == null) {
    throw StateError(
      'No libclang under ${llvmRoot.path} (lib or lib64); the NDK Flutter '
      'passed cannot run bindgen for rquickjs',
    );
  }
  final env = <String, String>{'LIBCLANG_PATH': libclangPath};
  final targetEnv = _androidTargetEnv(input, compiler, llvmRoot);
  env.addAll(targetEnv);
  return env;
}

// NDK r30 rejects unversioned triples in sys/cdefs.h; forward the versioned
// clang triple for rquickjs bindgen and C++/ranlib/NDK root for aws-lc-sys.
Map<String, String> _androidTargetEnv(
  BuildInput input,
  Uri compiler,
  Directory llvmRoot,
) {
  final info = switch (input.config.code.targetArchitecture) {
    Architecture.arm => (
      rustEnv: 'armv7_linux_androideabi',
      clangBase: 'armv7a-linux-androideabi',
      includeDir: 'arm-linux-androideabi',
    ),
    Architecture.arm64 => (
      rustEnv: 'aarch64_linux_android',
      clangBase: 'aarch64-linux-android',
      includeDir: 'aarch64-linux-android',
    ),
    Architecture.x64 => (
      rustEnv: 'x86_64_linux_android',
      clangBase: 'x86_64-linux-android',
      includeDir: 'x86_64-linux-android',
    ),
    _ => null,
  };
  if (info == null) {
    return const {};
  }
  final compilerFile = File.fromUri(compiler);
  final compilerPath = compilerFile.path;
  final compilerName = compilerPath.split(Platform.pathSeparator).last;
  final match = RegExp(
    r'^([a-z0-9_]+-linux-android(?:eabi)?\d+)-clang(?:\.(?:exe|cmd))?$',
  ).firstMatch(compilerName);
  final versionedTriple =
      match?.group(1) ??
      '${info.clangBase}${input.config.code.android.targetNdkApi}';
  final sep = Platform.pathSeparator;
  final sysroot = '${llvmRoot.path}${sep}sysroot';
  final archInclude = '$sysroot${sep}usr${sep}include$sep${info.includeDir}';
  final binDir = compilerFile.parent.path;
  final ext = Platform.isWindows ? '.cmd' : '';
  final exeExt = Platform.isWindows ? '.exe' : '';
  final cxxPath = '$binDir$sep$versionedTriple-clang++$ext';
  final ranlibPath = '$binDir${sep}llvm-ranlib$exeExt';
  final ndkRoot = llvmRoot.parent.parent.parent.parent.path;
  return {
    'BINDGEN_EXTRA_CLANG_ARGS_${info.rustEnv}':
        '--target=$versionedTriple --sysroot=$sysroot -I$archInclude',
    if (File(cxxPath).existsSync()) 'CXX_${info.rustEnv}': cxxPath,
    if (File(ranlibPath).existsSync()) 'RANLIB_${info.rustEnv}': ranlibPath,
    if (Directory(ndkRoot).existsSync()) 'ANDROID_NDK_ROOT': ndkRoot,
  };
}

bool _isLibclang(FileSystemEntity entity) {
  return entity.path.split(Platform.pathSeparator).last.startsWith('libclang.');
}
