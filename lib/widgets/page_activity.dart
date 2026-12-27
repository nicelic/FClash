import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'inherited.dart';
import 'sheet_navigator.dart';

bool isCoveringRoute(Route<dynamic> route) {
  if (route is PageRoute<dynamic> || route is SheetCoverRouteMixin<dynamic>) {
    return true;
  }
  return route is PopupRoute<dynamic> && (route.barrierColor?.a ?? 0) > 0;
}

class PageActivityObserver extends NavigatorObserver {
  static final _byNavigator = Expando<PageActivityObserver>(
    'PageActivityObserver',
  );

  final List<Route<dynamic>> _routes = [];
  final _revision = ValueNotifier<int>(0);
  NavigatorState? _boundNavigator;
  bool _notifyScheduled = false;
  bool _disposed = false;

  static PageActivityObserver? of(NavigatorState navigator) {
    return _byNavigator[navigator];
  }

  ValueListenable<int> get listenable => _revision;

  bool isRouteCovered(Route<dynamic> route) {
    final index = _routes.indexOf(route);
    if (index == -1) {
      return false;
    }
    for (var i = index + 1; i < _routes.length; i++) {
      if (isCoveringRoute(_routes[i])) {
        return true;
      }
    }
    return false;
  }

  void _bindNavigator() {
    final nav = navigator;
    if (nav == null || identical(_boundNavigator, nav)) {
      return;
    }
    _boundNavigator = nav;
    _routes.clear();
    _byNavigator[nav] = this;
  }

  void _notify() {
    if (_disposed) {
      return;
    }
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _revision.value++;
      return;
    }
    if (_notifyScheduled) {
      return;
    }
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) {
        _revision.value++;
      }
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _bindNavigator();
    if (previousRoute != null && !_routes.contains(previousRoute)) {
      _routes.add(previousRoute);
    }
    _routes
      ..remove(route)
      ..add(route);
    _notify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _bindNavigator();
    _routes.remove(route);
    _notify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _bindNavigator();
    _routes.remove(route);
    _notify();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _bindNavigator();
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index != -1 && newRoute != null) {
      _routes[index] = newRoute;
    } else {
      if (oldRoute != null) {
        _routes.remove(oldRoute);
      }
      if (newRoute != null) {
        _routes.add(newRoute);
      }
    }
    _notify();
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _routes.clear();
    _revision.dispose();
  }
}

class PageActivityRouteScope extends StatefulWidget {
  final Widget child;

  const PageActivityRouteScope({super.key, required this.child});

  @override
  State<PageActivityRouteScope> createState() => _PageActivityRouteScopeState();
}

class _PageActivityRouteScopeState extends State<PageActivityRouteScope> {
  PageActivityObserver? _observer;
  ModalRoute<dynamic>? _route;
  bool _parentActive = true;
  bool _parentVisible = true;
  bool _parentForegroundVisible = true;
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _parentActive = PageActivityScope.isActiveOf(context);
    _parentVisible = PageActivityScope.isRouteVisibleOf(context);
    _parentForegroundVisible = PageActivityScope.isForegroundVisibleOf(context);
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    final observer = navigator != null
        ? PageActivityObserver.of(navigator)
        : null;
    if (!identical(_observer, observer)) {
      _observer?.listenable.removeListener(_handleObserverChanged);
      _observer = observer;
      _observer?.listenable.addListener(_handleObserverChanged);
    }
    _route = route;
    _covered = _computeCovered();
  }

  bool _computeCovered() {
    final observer = _observer;
    final route = _route;
    if (observer == null || route == null) {
      return false;
    }
    return observer.isRouteCovered(route);
  }

  void _handleObserverChanged() {
    if (!mounted) {
      return;
    }
    final nextCovered = _computeCovered();
    if (_covered == nextCovered) {
      return;
    }
    setState(() {
      _covered = nextCovered;
    });
  }

  @override
  void dispose() {
    _observer?.listenable.removeListener(_handleObserverChanged);
    _observer = null;
    _route = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageActivityScope(
      isActive: _parentActive,
      isRouteVisible: _parentVisible && !_covered,
      isForegroundVisible: _parentForegroundVisible && !_covered,
      child: widget.child,
    );
  }
}
