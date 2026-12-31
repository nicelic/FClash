import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../setup.dart' as setup;

void main() {
  group('setup.dart', () {
    test('parses -v as verbose mode', () {
      final results = setup.createSetupArgParser().parse(['android', '-v']);

      expect(results['verbose'], isTrue);
      expect(results.rest, ['android']);
    });

    test('accepts dev application environment', () {
      final results = setup.createSetupArgParser().parse([
        'android',
        '--env',
        'dev',
      ]);

      expect(results['env'], 'dev');
    });

    test('Flutter build environment does not depend on Core SHA256', () {
      expect(setup.createBuildEnvironment('dev'), {'APP_ENV': 'dev'});
    });

    test('includes MIHOMO_VERSION and CONCORD_VERSION when provided', () {
      final env = setup.createBuildEnvironment(
        'dev',
        mihomoVersion: 'v1.19.36',
        concordVersion: 'v0.1.1+3',
      );

      expect(env, {
        'APP_ENV': 'dev',
        'MIHOMO_VERSION': 'v1.19.36',
        'CONCORD_VERSION': 'v0.1.1+3',
      });
    });

    test('reads and validates version files', () {
      final dir = Directory.systemTemp.createTempSync('flclash-setup-');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(() => setup.readMihomoVersion(dir.path), throwsStateError);
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
      final mihomo = File(p.join(dir.path, 'mihomo-version.txt'))
        ..writeAsStringSync('  \n');
      expect(() => setup.readMihomoVersion(dir.path), throwsStateError);
      mihomo.writeAsStringSync('\uFEFFv1.19.36\n');
      expect(() => setup.readMihomoVersion(dir.path), throwsStateError);
      mihomo.writeAsStringSync('v1.19.36+1\n');
      expect(() => setup.readMihomoVersion(dir.path), throwsStateError);
      mihomo.writeAsStringSync('v1.19.36\n');
      expect(setup.readMihomoVersion(dir.path), 'v1.19.36');
      final concord = File(p.join(dir.path, 'concord-version.txt'))
        ..writeAsStringSync('\uFEFFv0.1.1+3\n');
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
      concord.writeAsStringSync('bad-version\n');
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
      concord.writeAsStringSync('v01.1.3\n');
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
      concord.writeAsStringSync('v0.1.1+abc\n');
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
      concord.writeAsStringSync('v0.1.1+3\n');
      expect(setup.readConcordVersion(dir.path), 'v0.1.1+3');
      concord.writeAsStringSync('  \n');
      expect(() => setup.readConcordVersion(dir.path), throwsStateError);
    });

    test('omits verbose from flutter build args by default', () {
      final args = setup.createFlutterBuildArgs(
        platform: 'android',
        verbose: false,
      );

      expect(args, ['dart-define-from-file=env.json', 'split-per-abi']);
    });

    test('adds verbose to flutter build args with -v', () {
      final args = setup.createFlutterBuildArgs(
        platform: 'android',
        verbose: true,
      );

      expect(args, [
        'verbose',
        'dart-define-from-file=env.json',
        'split-per-abi',
      ]);
    });

    test('refuses to package while a native build hook is skipped', () {
      const pubspec = '''
hooks:
  user_defines:
    setup:
      build_assets: false
    rust_api:
      build_assets: true
''';

      expect(setup.packagesNotBuildingAssets(pubspec), ['setup']);
      expect(setup.packagesNotBuildingAssets('name: x\n'), isEmpty);
    });

    test('packages every Linux format on every architecture', () {
      expect(setup.createPackageTargets('linux', null), 'deb,appimage,rpm');
      expect(setup.createPackageTargets('linux', 'deb'), 'deb');
      expect(setup.createPackageTargets('macos', null), 'dmg');
    });

    test('downloads the appimagetool build matching the host', () {
      expect(setup.appImageToolArch('arm64'), 'aarch64');
      expect(setup.appImageToolArch('amd64'), 'x86_64');
    });
  });
}
