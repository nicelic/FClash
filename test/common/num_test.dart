import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/common.dart';
import 'package:test/test.dart';

void main() {
  group('num.fixed', () {
    test('removes trailing zeros', () {
      expect(1.50.fixed(), '1.5');
    });

    test('keeps significant decimals', () {
      expect(1.23.fixed(), '1.23');
    });

    test('removes decimal point when all zeros', () {
      expect(5.00.fixed(), '5');
    });

    test('respects custom decimals', () {
      expect(1.2345.fixed(decimals: 3), '1.234');
    });

    test('handles integers', () {
      expect(42.fixed(), '42');
    });
  });

  group('num.traffic', () {
    test('bytes for small values', () {
      final result = 500.traffic;
      expect(result.value, '500');
      expect(result.unit, 'B');
    });

    test('kilobytes', () {
      final result = 1536.traffic;
      expect(result.value, '1.5');
      expect(result.unit, 'KB');
    });

    test('megabytes', () {
      final result = (1024 * 1024 * 2.5).traffic;
      expect(result.value, '2.5');
      expect(result.unit, 'MB');
    });

    test('gigabytes', () {
      final result = (1024 * 1024 * 1024 * 3.0).traffic;
      expect(result.value, '3');
      expect(result.unit, 'GB');
    });

    test('zero bytes', () {
      final result = 0.traffic;
      expect(result.value, '0');
      expect(result.unit, 'B');
    });
  });

  group('num.shortTraffic', () {
    test('no decimal places', () {
      final result = 1536.shortTraffic;
      expect(result.value, '2');
      expect(result.unit, ' KB');
    });

    test('bytes', () {
      final result = 500.shortTraffic;
      expect(result.value, '500');
      expect(result.unit, ' B');
    });
  });

  group('num.trafficUsage', () {
    test('formats zero, negative, non-finite, and sub-0.01KB values', () {
      expect(0.trafficUsage.show, '0.00KB');
      expect((-10).trafficUsage.show, '0.00KB');
      expect(double.nan.trafficUsage.show, '0.00KB');
      expect(double.infinity.trafficUsage.show, '0.00KB');
      expect(1.trafficUsage.show, '<0.01KB');
      expect(5.trafficUsage.show, '<0.01KB');
      expect(6.trafficUsage.show, '0.01KB');
      expect(512.trafficUsage.show, '0.50KB');
      expect(1023.trafficUsage.show, '1.00KB');
    });

    test('carries cleanly from KB to MB and GB and caps at GB', () {
      expect((1024 * 1024 - 6).trafficUsage.show, '1023.99KB');
      expect((1024 * 1024 - 5).trafficUsage.show, '1.000MB');
      expect((1024 * 1024).trafficUsage.show, '1.000MB');
      expect((1024 * 1024 * 1024 - 525).trafficUsage.show, '1023.999MB');
      expect((1024 * 1024 * 1024 - 524).trafficUsage.show, '1.000GB');
      expect((1024 * 1024 * 1024 * 1024).trafficUsage.show, '1024.000GB');
    });
  });

  group('num.networkSpeed', () {
    test('uses only KB/s and MB/s with no spaces', () {
      expect(0.networkSpeed.show, '0.00KB/s');
      expect(3.networkSpeed.show, '<0.01KB/s');
      expect(6.networkSpeed.show, '0.01KB/s');
      expect(512.networkSpeed.show, '0.50KB/s');
      expect((1024 * 1024 - 6).networkSpeed.show, '1023.99KB/s');
      expect((1024 * 1024 - 5).networkSpeed.show, '1.000MB/s');
      expect((1024 * 1024 * 1024).networkSpeed.show, '1024.000MB/s');
      expect((1024 * 1024 * 1024 * 1024).networkSpeed.show, '1048576.000MB/s');
    });
  });
}
