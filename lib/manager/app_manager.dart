import 'dart:async';

import 'package:fl_clash/common/auto_update.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_info_cache.dart' show ipCacheStore;
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/core/desktop/memory_trim.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_risk.dart'
    show clearIpRiskKeepAlive;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/ip_detail.dart' show clearIpDetailKeepAlive;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/logs.dart' show clearLogPayloadCache;
import 'package:fl_clash/widgets/animated_visibility.dart';
import 'package:fl_clash/widgets/icon.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/sidebar.dart';
import 'package:fl_clash/widgets/text.dart' show clearEmojiCaches;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rust_api/rust_api.dart';

class AppStateManager extends ConsumerStatefulWidget {
  final Widget child;

  const AppStateManager({super.key, required this.child});

  @override
  ConsumerState<AppStateManager> createState() => _AppStateManagerState();
}

class _AppStateManagerState extends ConsumerState<AppStateManager>
    with WidgetsBindingObserver {
  static const _backgroundCoreGcCooldown = Duration(minutes: 10);

  AppLifecycleState? _lifecycleState;
  bool? _lastSyncedHostActive;
  Timer? _backgroundReclaimTimer;
  DateTime? _lastBackgroundCoreGcAt;
  Set<String> _lastGroupIconUrls = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(desktopWindowVisibleProvider, (_, _) {
      if (mounted) {
        _syncVisible();
      }
    });
    // A desktop build started to the tray mounts while hidden, and a paused
    // render never runs a post-frame callback.
    scheduleMicrotask(() {
      if (mounted) {
        _updateVisible(WidgetsBinding.instance.lifecycleState);
      }
    });
    ref.listenManual(configProvider, (prev, next) {
      if (prev != next) {
        ref.read(storeActionProvider.notifier).savePreferencesDebounce();
      }
    });
    ref.listenManual(groupsProvider, (prev, next) {
      if (prev == next) {
        return;
      }
      final urls = <String>{
        for (final group in next)
          if (group.icon.isNotEmpty) group.icon,
      };
      if (setEquals(urls, _lastGroupIconUrls)) {
        return;
      }
      _lastGroupIconUrls = urls;
      unawaited(precacheTargetIcons(urls));
    }, fireImmediately: true);
    if (!system.isAndroid) {
      ref.listenManual(iconSetsProvider, (_, next) {
        if (next.value case final iconSets?) {
          unawaited(
            precacheTargetIcons(iconSets.map((iconSet) => iconSet.cover)),
          );
        }
      }, fireImmediately: true);
    }
    ref.listenManual(needUpdateGroupsProvider, (prev, next) {
      if (prev != next) {
        ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
      }
    });
    ref.listenManual(suspendProvider, (prev, next) {
      if (prev != next) {
        ref.read(setupActionProvider.notifier).syncSuspend();
      }
    });
    ref.listenManual(coreStatusProvider, (prev, next) {
      if (next != CoreStatus.connected) {
        _lastSyncedHostActive = null;
      } else if (prev != CoreStatus.connected) {
        _syncHostActive(ref.read(appVisibleProvider), force: true);
      }
    });
    final systemDns = systemDnsCoordinator;
    if (systemDns != null) {
      ref.listenManual(shouldPatchSystemDnsProvider, (prev, next) {
        unawaited(systemDns.sync(next));
      }, fireImmediately: true);
    }
  }

  @override
  void dispose() {
    _cancelBackgroundReclaim();
    debouncer.cancel(FunctionTag.syncHostActive);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _scheduleBackgroundReclaim() {
    if (_backgroundReclaimTimer != null) {
      return;
    }
    _backgroundReclaimTimer = Timer(
      backgroundReclaimDelay,
      _runBackgroundReclaim,
    );
  }

  void _cancelBackgroundReclaim() {
    _backgroundReclaimTimer?.cancel();
    _backgroundReclaimTimer = null;
  }

  void _runBackgroundReclaim() {
    _backgroundReclaimTimer = null;
    if (!mounted || ref.read(appVisibleProvider)) {
      return;
    }
    _reclaimCaches(trimWorkingSet: true);
  }

  void _reclaimCaches({required bool trimWorkingSet}) {
    ref
        .read(logsProvider.notifier)
        .trimToRecent(backgroundTrimmedHistoryLength);
    ref
        .read(requestsProvider.notifier)
        .trimToRecent(backgroundTrimmedHistoryLength);
    clearIconMemoryCaches();
    clearLogPayloadCache();
    clearEmojiCaches();
    clearIpDetailKeepAlive();
    clearIpRiskKeepAlive();
    ipCacheStore.clearMemoryCache();
    RustStatsFfi.maybeInstance?.flush();
    service?.releaseIdleWorker();
    final imageCache = PaintingBinding.instance.imageCache;
    imageCache.clear();
    imageCache.clearLiveImages();

    final now = DateTime.now();
    if (ref.read(coreStatusProvider) == CoreStatus.connected) {
      if (!trimWorkingSet) {
        unawaited(
          ref
              .read(coreHandlerProvider)
              .flushDnsCache()
              .then<void>((_) {}, onError: (_) {}),
        );
      }
      if (_lastBackgroundCoreGcAt == null ||
          now.difference(_lastBackgroundCoreGcAt!) >=
              _backgroundCoreGcCooldown) {
        _lastBackgroundCoreGcAt = now;
        unawaited(
          ref
              .read(coreHandlerProvider)
              .requestGc()
              .then<void>((_) {}, onError: (_) {}),
        );
      }
    }
    if (trimWorkingSet && system.isWindows) {
      trimWindowsWorkingSet(now: now);
    }
  }

  @override
  void didHaveMemoryPressure() {
    if (!mounted) {
      return;
    }
    _reclaimCaches(trimWorkingSet: false);
  }

  void _syncHostActive(bool visible, {bool force = false}) {
    if (!force && _lastSyncedHostActive == visible) {
      return;
    }
    debouncer.call(FunctionTag.syncHostActive, () {
      if (mounted && ref.read(coreStatusProvider) == CoreStatus.connected) {
        if (!force && _lastSyncedHostActive == visible) {
          return;
        }
        _lastSyncedHostActive = visible;
        unawaited(
          ref
              .read(coreHandlerProvider)
              .setHostActive(visible)
              .then<void>((_) {}, onError: (_) {}),
        );
      }
    }, duration: const Duration(milliseconds: 250));
  }

  void _updateVisible(AppLifecycleState? state) {
    _lifecycleState = state;
    _syncVisible();
  }

  void _syncVisible() {
    final desktopVisible =
        !system.isDesktop || ref.read(desktopWindowVisibleProvider);
    final visible =
        desktopVisible &&
        allowsLivePolling(_lifecycleState, isWindows: system.isDesktop);
    ref.read(appVisibleProvider.notifier).value = visible;
    ref
        .read(appForegroundVisibleProvider.notifier)
        .setVisible(
          desktopVisible && allowsLivePolling(_lifecycleState, isWindows: true),
        );
    _syncHostActive(visible);
    if (visible) {
      _cancelBackgroundReclaim();
    } else {
      _scheduleBackgroundReclaim();
    }
  }

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    _updateVisible(state);
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      RustStatsFfi.maybeInstance?.flush();
    }
    if (state == AppLifecycleState.resumed) {
      notifyAutoUpdateAppResumed();
      unawaited(ref.read(locationPermissionsProvider.notifier).refresh());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        ref.read(routeTrackerProvider.notifier).markResumed();
      });
    }
  }

  @override
  void didChangePlatformBrightness() {
    ref.read(themeActionProvider.notifier).updateBrightness();
  }

  @override
  Widget build(BuildContext context) {
    final appVisible = ref.watch(appVisibleProvider);
    final foregroundVisible = ref.watch(appForegroundVisibleProvider);
    return PageActivityScope(
      isActive: true,
      isRouteVisible: appVisible,
      isForegroundVisible: foregroundVisible,
      child: widget.child,
    );
  }
}

class AppEnvManager extends ConsumerWidget {
  final Widget child;

  const AppEnvManager({super.key, required this.child});

  String? _bannerMessage({required bool safeMode}) {
    if (safeMode) {
      return 'SAFE MODE';
    }
    if (!globalState.isPre) {
      return null;
    }
    return kDebugMode ? 'DEBUG' : globalState.appEnv.toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = _bannerMessage(safeMode: ref.watch(safeModeProvider));
    if (message == null) {
      return child;
    }
    return Banner(
      message: message,
      location: BannerLocation.topEnd,
      child: child,
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.items,
    required this.currentIndex,
    required this.viewMode,
    required this.onSelected,
  });

  final List<NavigationItem> items;
  final int currentIndex;
  final ViewMode viewMode;
  final void Function(int index) onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canExpand = canExpandSidebar(viewMode);
    final sidebarExpanded = ref.watch(
      appSettingProvider.select((state) => state.sidebarExpanded),
    );
    final version = ref.watch(versionProvider);
    return NavigationSidebar(
      destinations: [
        for (final item in items)
          SidebarDestination(glyph: item.glyph, label: item.label.label),
      ],
      selectedIndex: currentIndex,
      expanded: canExpand && sidebarExpanded,
      onSelected: onSelected,
      onToggle: canExpand
          ? () {
              ref
                  .read(appSettingProvider.notifier)
                  .update(
                    (state) =>
                        state.copyWith(sidebarExpanded: !state.sidebarExpanded),
                  );
            }
          : null,
      windowControls: windowControlsOverSidebar(
        isMacOS: system.isMacOS,
        version: version,
      ),
    );
  }
}

class AppSidebarContainer extends ConsumerWidget {
  final Widget child;

  const AppSidebarContainer({super.key, required this.child});

  Widget _buildBackground({
    required Color color,
    required Color edge,
    required Widget child,
  }) {
    return Material(
      color: color,
      shape: BorderDirectional(end: BorderSide(color: edge)),
      child: child,
    );
  }

  void _updateSideBarWidth(WidgetRef ref, double contentWidth) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(sideWidthProvider.notifier).value =
          ref.read(viewSizeProvider.select((state) => state.width)) -
          contentWidth;
    });
  }

  void _handleToPage(WidgetRef ref, PageLabel pageLabel) {
    final focusNode = FocusManager.instance.primaryFocus;
    final focusContext = focusNode?.context;
    final preserveNavigationFocus =
        focusContext?.findAncestorWidgetOfExactType<NavigationSidebar>() !=
        null;
    ref.read(currentPageLabelProvider.notifier).toPage(pageLabel);
    if (!preserveNavigationFocus || focusNode == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focusNode.context != null && focusNode.canRequestFocus) {
        focusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigationState = ref.watch(navigationStateProvider);
    final navigationItems = navigationState.navigationItems;
    final viewMode = navigationState.viewMode;
    final currentIndex = navigationState.currentIndex;
    final blur = ref.watch(windowBlurProvider);
    final colorScheme = context.colorScheme;
    final surfaceContainer = colorScheme.surfaceContainer;
    void onSelected(int index) {
      _handleToPage(ref, navigationItems[index].label);
    }

    final hasSidebar = viewMode != ViewMode.mobile;
    final isLtr = Directionality.of(context) == TextDirection.ltr;
    return Container(
      color: blur ? Colors.transparent : surfaceContainer,
      child: Row(
        children: [
          AnimatedVisibility.sidebar(
            visible: hasSidebar,
            child: _buildBackground(
              color: blur
                  ? surfaceContainer.withValues(alpha: kSidebarBlurOpacity)
                  : surfaceContainer,
              edge: colorScheme.outlineVariant,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: !isLtr,
                removeRight: isLtr,
                child: _Sidebar(
                  items: navigationItems,
                  currentIndex: currentIndex,
                  viewMode: viewMode,
                  onSelected: onSelected,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: ClipRect(
              child: LayoutBuilder(
                builder: (_, constraints) {
                  _updateSideBarWidth(ref, constraints.maxWidth);
                  return MediaQuery.removePadding(
                    context: context,
                    removeLeft: hasSidebar && isLtr,
                    removeRight: hasSidebar && !isLtr,
                    child: child,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
