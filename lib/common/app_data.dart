import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

Future<void> clearAppData() async {
  await preferences.clearPreferences();
  try {
    await database.close();
  } catch (error) {
    // Drift rethrows a failed open from close; that file still has to go.
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  RustStatsFfi.maybeInstance?.close();
  final homeDir = await appPath.homeDirPath;
  await File(await appPath.databasePath).safeDelete(recursive: true);
  await File(await appPath.seenProcessesPath).safeDelete(recursive: true);
  await File(join(homeDir, 'stats.redb')).safeDelete(recursive: true);
  for (final fileName in const [
    'process_traffic.json',
    'process_endpoints.json',
  ]) {
    for (final suffix in const ['', '.bak', '.tmp', '.bak.tmp']) {
      await File(join(homeDir, '$fileName$suffix')).safeDelete(recursive: true);
    }
  }
  await Directory(await appPath.profilesPath).safeDelete(recursive: true);
}
