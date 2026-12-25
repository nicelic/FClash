import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart';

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
  final homeDir = await appPath.homeDirPath;
  await File(await appPath.databasePath).safeDelete(recursive: true);
  await File(await appPath.seenProcessesPath).safeDelete(recursive: true);
  for (final suffix in const ['', '.bak', '.tmp', '.bak.tmp']) {
    await File(
      join(homeDir, 'process_traffic.json$suffix'),
    ).safeDelete(recursive: true);
  }
  await Directory(await appPath.profilesPath).safeDelete(recursive: true);
}
