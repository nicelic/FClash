import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

Duration get backgroundReclaimDelay =>
    Duration(seconds: Platform.isAndroid ? 20 : 60);

final class DeferredReclaimer {
  Timer? _timer;
  final Duration Function() _delayProvider;

  DeferredReclaimer({Duration Function()? delay})
    : _delayProvider = delay ?? (() => backgroundReclaimDelay);

  bool get isScheduled => _timer != null;

  void schedule(VoidCallback callback, {Duration? delay}) {
    if (_timer != null) {
      return;
    }
    _timer = Timer(delay ?? _delayProvider(), () {
      _timer = null;
      callback();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

bool allowsLivePolling(AppLifecycleState? state, {required bool isWindows}) {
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
