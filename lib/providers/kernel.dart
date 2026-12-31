import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ActiveKernelNotifier extends Notifier<KernelKind> {
  final KernelKind _initial;

  ActiveKernelNotifier([this._initial = KernelKind.mihomo]);

  @override
  KernelKind build() => _initial;

  void setActive(KernelKind kind) {
    KernelSelection.setActive(kind);
    state = kind;
  }
}

final activeKernelProvider =
    NotifierProvider<ActiveKernelNotifier, KernelKind>(ActiveKernelNotifier.new);

final kernelCapabilitiesProvider = Provider<KernelCapabilities>((ref) {
  return KernelCapabilities.of(ref.watch(activeKernelProvider));
});

class KernelSwitchingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setSwitching(bool value) {
    state = value;
  }
}

final kernelSwitchingProvider =
    NotifierProvider<KernelSwitchingNotifier, bool>(
      KernelSwitchingNotifier.new,
    );
