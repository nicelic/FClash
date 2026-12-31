import 'package:fl_clash/enum/enum.dart';

import 'constant.dart';

const activeKernelPrefsKey = 'active_kernel';
const concordTunCongestionControllers = ['cubic', 'reno', 'bbr'];
const defaultConcordTunCongestionController = 'cubic';

final class KernelCapabilities {
  final bool supportsGeodataLoader;
  final bool supportsTunStackSelection;
  final bool supportsGeoIpDat;
  final bool tunCongestionUsesNativeStack;
  final List<String> tunCongestionControllers;

  const KernelCapabilities({
    required this.supportsGeodataLoader,
    required this.supportsTunStackSelection,
    required this.supportsGeoIpDat,
    required this.tunCongestionUsesNativeStack,
    required this.tunCongestionControllers,
  });

  static const mihomo = KernelCapabilities(
    supportsGeodataLoader: true,
    supportsTunStackSelection: true,
    supportsGeoIpDat: true,
    tunCongestionUsesNativeStack: false,
    tunCongestionControllers: ['cubic', 'reno', 'bbr', 'bbr3'],
  );

  static const concord = KernelCapabilities(
    supportsGeodataLoader: false,
    supportsTunStackSelection: false,
    supportsGeoIpDat: false,
    tunCongestionUsesNativeStack: true,
    tunCongestionControllers: concordTunCongestionControllers,
  );

  static KernelCapabilities of(KernelKind kind) {
    return switch (kind) {
      KernelKind.mihomo => mihomo,
      KernelKind.concord => concord,
    };
  }
}

String normalizeTunCongestionForKernel(String value, KernelKind kernel) {
  final supported = KernelCapabilities.of(kernel).tunCongestionControllers;
  if (supported.contains(value)) {
    return value;
  }
  return defaultConcordTunCongestionController;
}

String kernelVersionRaw(KernelKind kind) {
  return switch (kind) {
    KernelKind.mihomo => mihomoVersion,
    KernelKind.concord => concordVersion,
  };
}

String kernelVersionLabel(KernelKind kind) {
  final version = kernelVersionRaw(kind);
  final prefix = switch (kind) {
    KernelKind.mihomo => 'mihomo',
    KernelKind.concord => 'concord',
  };
  return version.isEmpty ? prefix : '$prefix $version';
}

final class KernelSelection {
  KernelSelection._();

  static KernelKind _active = KernelKind.mihomo;

  static KernelKind get active => _active;

  static void setActive(KernelKind kind) {
    _active = kind;
  }

  static KernelCapabilities get capabilities => KernelCapabilities.of(_active);
}
