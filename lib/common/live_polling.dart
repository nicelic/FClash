import 'package:flutter/widgets.dart';

bool allowsLivePolling(
  AppLifecycleState? state, {
  required bool isWindows,
}) {
  return switch (state) {
    null || AppLifecycleState.resumed => true,
    AppLifecycleState.inactive => isWindows,
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
  };
}

bool isWindowFocused(AppLifecycleState? state) {
  return state == null || state == AppLifecycleState.resumed;
}
