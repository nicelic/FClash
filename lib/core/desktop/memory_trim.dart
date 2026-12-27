import 'dart:ffi';
import 'dart:io';

const workingSetTrimCooldown = Duration(minutes: 10);

DateTime? _lastWorkingSetTrimAt;

bool _trimCurrentProcessWorkingSet() {
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final getCurrentProcess = kernel32
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'GetCurrentProcess',
      );
  final setProcessWorkingSetSize = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>, IntPtr, IntPtr),
        int Function(Pointer<Void>, int, int)
      >('SetProcessWorkingSetSize');
  return setProcessWorkingSetSize(getCurrentProcess(), -1, -1) != 0;
}

bool trimWindowsWorkingSet({
  DateTime? now,
  Duration cooldown = workingSetTrimCooldown,
  bool Function()? trimmer,
  bool? isWindows,
}) {
  if (!(isWindows ?? Platform.isWindows)) {
    return false;
  }
  final timestamp = now ?? DateTime.now();
  final last = _lastWorkingSetTrimAt;
  if (last != null && timestamp.difference(last) < cooldown) {
    return false;
  }
  final trimmed = (trimmer ?? _trimCurrentProcessWorkingSet)();
  if (trimmed) {
    _lastWorkingSetTrimAt = timestamp;
  }
  return trimmed;
}

void resetWorkingSetTrimCooldownForTest() {
  _lastWorkingSetTrimAt = null;
}
