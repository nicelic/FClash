import 'package:flutter_riverpod/flutter_riverpod.dart';

final desktopWindowVisibleProvider =
    NotifierProvider<DesktopWindowVisible, bool>(DesktopWindowVisible.new);

class DesktopWindowVisible extends Notifier<bool> {
  @override
  bool build() => true;

  void setVisible(bool visible) {
    if (state != visible) {
      state = visible;
    }
  }
}

final appForegroundVisibleProvider =
    NotifierProvider<AppForegroundVisible, bool>(AppForegroundVisible.new);

class AppForegroundVisible extends Notifier<bool> {
  @override
  bool build() => true;

  void setVisible(bool visible) {
    if (state != visible) {
      state = visible;
    }
  }
}
