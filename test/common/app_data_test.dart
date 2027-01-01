import 'dart:io';

import 'package:fl_clash/common/app_data.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;

  setUpAll(() {
    home = Directory.systemTemp.createTempSync('flclash-app-data-');
    AppPath.supportDirectory = () async => home;
    AppPath.temporaryDirectory = () async => home;
    AppPath.cacheDirectory = () async => home;
    AppPath.downloadDirectory = () async => home;
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  test('clears what a startup failure left behind without the Core', () async {
    db.database = db.Database.memory();
    await preferences.setVersion(7);
    final databaseFile = File(await appPath.databasePath)
      ..writeAsStringSync('not a database');
    final homeDir = await appPath.homeDirPath;
    final endpointsFile = File(join(homeDir, 'process_endpoints.json'))
      ..writeAsStringSync('{"v":1,"p":{}}');
    final endpointsBakFile = File(join(homeDir, 'process_endpoints.json.bak'))
      ..writeAsStringSync('{"v":1,"p":{}}');
    final profilesDir = Directory(join(await appPath.profilesPath, '1'))
      ..createSync(recursive: true);
    final broken = db.Database.failing(const FileSystemException('corrupt'));
    db.database = broken;
    await expectLater(broken.profilesDao.query().get(), throwsA(anything));

    await clearAppData();

    db.database = db.Database.memory();
    expect(await preferences.getVersion(), 0);
    expect(databaseFile.existsSync(), isFalse);
    expect(endpointsFile.existsSync(), isFalse);
    expect(endpointsBakFile.existsSync(), isFalse);
    expect(profilesDir.parent.existsSync(), isFalse);
  });
}
