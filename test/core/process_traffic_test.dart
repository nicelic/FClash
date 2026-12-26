import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app_access.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatProcessTrafficBytes', () {
    test('formats KB, MB, and GB with minimum unit KB', () {
      expect(formatProcessTrafficBytes(0), '0 KB');
      expect(formatProcessTrafficBytes(512), '<1 KB');
      expect(formatProcessTrafficBytes(1024), '1 KB');
      expect(formatProcessTrafficBytes(1536), '1.5 KB');
      expect(formatProcessTrafficBytes(1024 * 1024 - 1), '1 MB');
      expect(formatProcessTrafficBytes(1024 * 1024), '1 MB');
      expect(formatProcessTrafficBytes((2.5 * 1024 * 1024).round()), '2.5 MB');
      expect(formatProcessTrafficBytes(1024 * 1024 * 1024 - 1), '1 GB');
      expect(formatProcessTrafficBytes(3 * 1024 * 1024 * 1024), '3 GB');
    });
  });

  group('ProcessTrafficSnapshot', () {
    test('parses compact response and ignores zero-byte items in state', () {
      final snapshot = ProcessTrafficSnapshot.fromJson({
        'rev': 9,
        'resetDays': 7,
        'cycleStartMillis': 123456,
        'items': [
          {
            'key': r'c:\edge\msedge.exe',
            'directUp': 100,
            'directDown': 200,
            'proxyUp': 300,
            'proxyDown': 400,
          },
          {
            'key': r'd:\other\msedge.exe',
            'directUp': 10,
            'directDown': 20,
            'proxyUp': 30,
            'proxyDown': 40,
          },
          {'key': r'c:\idle\app.exe'},
        ],
      });
      final state = ProcessTrafficState.fromSnapshot(snapshot);
      expect(state.rev, 9);
      expect(state.resetDays, 7);
      expect(state.byKey.containsKey(r'c:\idle\app.exe'), isFalse);

      final byPath = state.lookup(
        id: r'C:\Edge\msedge.exe',
        processName: 'msedge.exe',
        processPath: r'C:\Edge\msedge.exe',
        matchType: AppAccessMatchType.processPath,
        isAndroid: false,
        isWindows: true,
      );
      expect(byPath?.directUp, 100);
      expect(byPath?.proxyDown, 400);
      expect(byPath?.total, 1000);
      expect(
        state.lookupTotal(
          id: r'C:\Edge\msedge.exe',
          processName: 'msedge.exe',
          processPath: r'C:\Edge\msedge.exe',
          matchType: AppAccessMatchType.processPath,
          isAndroid: false,
          isWindows: true,
        ),
        1000,
      );

      final byName = state.lookup(
        id: 'msedge.exe',
        processName: 'msedge.exe',
        processPath: r'C:\Edge\msedge.exe',
        matchType: AppAccessMatchType.processName,
        isAndroid: false,
        isWindows: true,
      );
      expect(byName?.directUp, 110);
      expect(byName?.directDown, 220);
      expect(byName?.proxyUp, 330);
      expect(byName?.proxyDown, 440);
      expect(byName?.total, 1100);
      expect(
        state.lookupTotal(
          id: 'msedge.exe',
          processName: 'msedge.exe',
          processPath: r'C:\Edge\msedge.exe',
          matchType: AppAccessMatchType.processName,
          isAndroid: false,
          isWindows: true,
        ),
        1100,
      );
    });

    test('looks up Android packages and clears total on reset', () {
      final snapshot = ProcessTrafficSnapshot.fromJson({
        'rev': 1,
        'items': [
          {'key': 'com.example.app', 'proxyUp': 2048, 'proxyDown': 8192},
        ],
      });
      final state = ProcessTrafficState.fromSnapshot(snapshot);
      final item = state.lookup(
        id: 'com.example.app',
        processName: 'com.example.app',
        processPath: '',
        matchType: AppAccessMatchType.processName,
        isAndroid: true,
        isWindows: false,
      );
      expect(item?.hasDirect, isFalse);
      expect(item?.hasProxy, isTrue);
      expect(item?.proxyDown, 8192);
      expect(item?.total, 10240);
      expect(
        state.lookupTotal(
          id: 'com.example.app',
          processName: 'com.example.app',
          processPath: '',
          matchType: AppAccessMatchType.processName,
          isAndroid: true,
          isWindows: false,
        ),
        10240,
      );
      expect(
        state.lookupTotal(
          id: 'app.missing.pkg',
          processName: 'app.missing.pkg',
          processPath: '',
          matchType: AppAccessMatchType.processName,
          isAndroid: true,
          isWindows: false,
        ),
        0,
      );

      final cleared = ProcessTrafficState.fromSnapshot(
        const ProcessTrafficSnapshot(rev: 2),
      );
      expect(
        cleared.lookupTotal(
          id: 'com.example.app',
          processName: 'com.example.app',
          processPath: '',
          matchType: AppAccessMatchType.processName,
          isAndroid: true,
          isWindows: false,
        ),
        0,
      );
    });
  });
}
