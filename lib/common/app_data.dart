import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

Future<void> clearAppData({
  bool? isAndroid,
  Future<bool> Function()? resetAndroidKernel,
}) async {
  await preferences.clearPreferences();
  if (isAndroid ?? Platform.isAndroid) {
    try {
      final cleared =
          await (resetAndroidKernel?.call() ??
              service?.resetActiveKernel() ??
              Future.value(false));
      if (!cleared) {
        commonPrint.log(
          'resetActiveKernel returned false during clearAppData',
          logLevel: LogLevel.warning,
        );
      }
    } catch (error) {
      commonPrint.log(
        'resetActiveKernel failed during clearAppData: $error',
        logLevel: LogLevel.warning,
      );
    }
  }
  try {
    await database.close();
  } catch (error) {
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  RustStatsFfi.maybeInstance?.close();
  await DiskWriteCenter.instance.flush();
  final homeDir = await appPath.homeDirPath;
  final dbPath = await appPath.databasePath;
  for (final suffix in const ['', '-wal', '-shm']) {
    await File('$dbPath$suffix').safeDelete(recursive: true);
  }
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
