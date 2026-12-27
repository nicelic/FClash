import 'package:fl_clash/core/desktop/memory_trim.dart';
import 'package:test/test.dart';

void main() {
  setUp(resetWorkingSetTrimCooldownForTest);

  test('skips non-Windows platforms without calling trimmer', () {
    var calls = 0;
    final trimmed = trimWindowsWorkingSet(
      isWindows: false,
      trimmer: () {
        calls++;
        return true;
      },
    );
    expect(trimmed, isFalse);
    expect(calls, 0);
  });

  test('enforces cooldown between successful trims', () {
    var calls = 0;
    final base = DateTime.utc(2026, 12, 28, 2);

    expect(
      trimWindowsWorkingSet(
        isWindows: true,
        now: base,
        trimmer: () {
          calls++;
          return true;
        },
      ),
      isTrue,
    );
    expect(
      trimWindowsWorkingSet(
        isWindows: true,
        now: base.add(const Duration(minutes: 9, seconds: 59)),
        trimmer: () {
          calls++;
          return true;
        },
      ),
      isFalse,
    );
    expect(
      trimWindowsWorkingSet(
        isWindows: true,
        now: base.add(workingSetTrimCooldown),
        trimmer: () {
          calls++;
          return true;
        },
      ),
      isTrue,
    );
    expect(calls, 2);
  });
}
